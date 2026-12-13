part of 'trip_repository.dart';

class _TripImportStore {
  _TripImportStore(this.db);
  final Database db;

  static const tableSql = '''CREATE TABLE trip_import_receipts (
    owner_id TEXT NOT NULL CHECK(length(trim(owner_id))>0),
    request_id TEXT NOT NULL CHECK(length(trim(request_id))>0),
    request_payload TEXT,
    created_trip_id INTEGER NOT NULL CHECK(created_trip_id>0),
    state TEXT NOT NULL CHECK(state IN ('saved','deleted')),
    CHECK((state='saved' AND request_payload IS NOT NULL) OR (state='deleted' AND request_payload IS NULL)),
    PRIMARY KEY(owner_id,request_id))''';

  static Future<void> create(DatabaseExecutor db) => db.execute(tableSql);

  Future<TripImportSource> prepare(String ownerId, int tripId) =>
      db.transaction((txn) async {
        await SqliteTripRepository._checkTrip(txn, ownerId, tripId);
        final trip = await _trip(txn, ownerId, tripId);
        final rows = await txn.query(
          'packing_items',
          where: 'trip_id=?',
          whereArgs: [tripId],
          orderBy: 'id',
        );
        return TripImportSource(
          trip: trip!,
          items: rows
              .map(SqliteTripRepository._itemFromRow)
              .toList(growable: false),
        );
      });

  static void _guard(bool Function() isCurrent) {
    if (!isCurrent()) throw const TripAccessException();
  }

  static void _validate(TripImportRequest request) {
    SqliteTripRepository._validateOwner(request.ownerId);
    SqliteTripRepository._name(request.name, '여행');
    SqliteTripRepository._planValues(request.plan);
    if (request.requestId.trim().isEmpty ||
        request.sourceTripId < 1 ||
        request.selectedItems.isEmpty ||
        request.selectedItems.map((item) => item.id).toSet().length !=
            request.selectedItems.length) {
      throw const RegistrationException('가져올 준비물을 다시 선택해주세요.');
    }
    for (final item in request.selectedItems) {
      if (item.id < 1 ||
          item.tripId != request.sourceTripId ||
          item.name.trim().isEmpty ||
          item.quantity < 1) {
        throw const TripImportStaleException();
      }
    }
  }

  Future<TripImportReceipt?> find(
    TripImportRequest request,
    bool Function() isCurrent,
  ) => db.transaction((txn) async {
    _guard(isCurrent);
    _validate(request);
    final receipt = await _findLocalImport(txn, request);
    _guard(isCurrent);
    return receipt;
  });

  Future<TripImportReceipt> save(
    TripImportRequest request,
    bool Function() isCurrent,
  ) => db.transaction((txn) async {
    _guard(isCurrent);
    _validate(request);
    final existing = await _findLocalImport(txn, request);
    if (existing != null) {
      _guard(isCurrent);
      return existing;
    }
    try {
      await SqliteTripRepository._checkTrip(
        txn,
        request.ownerId,
        request.sourceTripId,
      );
    } on TripAccessException {
      // A different owner's trip is never exposed as an import source.
      final rows = await txn.query(
        'trips',
        columns: ['id'],
        where: 'id=?',
        whereArgs: [request.sourceTripId],
      );
      if (rows.isNotEmpty) rethrow;
      throw const TripImportStaleException();
    }
    final rows = await txn.query(
      'packing_items',
      where: 'trip_id=?',
      whereArgs: [request.sourceTripId],
    );
    final byId = {for (final row in rows) row['id'] as int: row};
    for (final item in request.selectedItems) {
      final row = byId[item.id];
      if (row == null ||
          row['name'] != item.name ||
          row['quantity'] != item.quantity ||
          row['memo'] != item.memo) {
        throw const TripImportStaleException();
      }
    }
    final tripId = await txn.insert('trips', {
      'owner_id': request.ownerId,
      'name': request.name,
      ...SqliteTripRepository._planValues(request.plan),
    });
    await SqliteTripRepository._insertCover(txn, tripId, request.plan.newCover);
    for (final item in request.selectedItems) {
      await txn.insert('packing_items', {
        'trip_id': tripId,
        'name': item.name,
        'quantity': item.quantity,
        'memo': item.memo,
        'departure_checked': 0,
        'return_checked': 0,
        'return_target': 1,
        'is_return_only': 0,
      });
    }
    await _recordReceipt(
      txn,
      request.ownerId,
      request.requestId,
      request.payload,
      tripId,
    );
    final trip = await _trip(txn, request.ownerId, tripId);
    _guard(isCurrent);
    return TripImportReceipt.saved(trip!);
  });

  // Both import paths create a personal trip. The receipt records what the user
  // accepted, independently of subsequent edits to the destination.
  static const _copyFormat = 'checklist-copy-v1';
  static final _copyKey = RegExp(r'^copy-[0-9a-f]{32}$');

  static bool _copyName(String value) =>
      value.isNotEmpty && value.trim() == value && !value.contains('\u0000');

  Future<Trip> saveChecklistCopy(
    String ownerId,
    String name,
    List<({String name, int quantity})> items,
    String requestKey,
    void Function() ensureActive,
  ) => db.transaction((txn) async {
    ensureActive();
    SqliteTripRepository._validateOwner(ownerId);
    if (!_copyKey.hasMatch(requestKey) ||
        !_copyName(name) ||
        items.isEmpty ||
        items.length > 100 ||
        items.any((item) => !_copyName(item.name) || item.quantity < 1)) {
      throw const RegistrationException('공유받은 목록의 이름과 수량을 확인해주세요.');
    }
    final payload = jsonEncode([
      name,
      _copyFormat,
      [
        for (final item in items) [item.name, item.quantity],
      ],
    ]);
    final existing = await _find(txn, ownerId, requestKey, payload);
    if (existing != null) {
      ensureActive();
      return existing.trip ??
          (throw const RegistrationException('이미 복사한 뒤 삭제한 목록이에요.'));
    }
    final tripId = await txn.insert('trips', {
      'owner_id': ownerId,
      'name': name,
    });
    for (final item in items) {
      await txn.insert('packing_items', {
        'trip_id': tripId,
        'name': item.name,
        'quantity': item.quantity,
      });
    }
    await _recordReceipt(txn, ownerId, requestKey, payload, tripId);
    final trip = await _trip(txn, ownerId, tripId);
    ensureActive();
    return trip!;
  });

  Future<void> _recordReceipt(
    DatabaseExecutor txn,
    String ownerId,
    String requestId,
    String payload,
    int tripId,
  ) async {
    await txn.insert('trip_import_receipts', {
      'owner_id': ownerId,
      'request_id': requestId,
      'request_payload': payload,
      'created_trip_id': tripId,
      'state': 'saved',
    });
  }

  Future<TripImportReceipt?> _findLocalImport(
    DatabaseExecutor txn,
    TripImportRequest request,
  ) => _find(
    txn,
    request.ownerId,
    request.requestId,
    request.payload,
    localImport: request,
  );

  Future<TripImportReceipt?> _find(
    DatabaseExecutor txn,
    String ownerId,
    String requestId,
    String payload, {
    TripImportRequest? localImport,
  }) async {
    final rows = await txn.query(
      'trip_import_receipts',
      where: 'owner_id=? AND request_id=?',
      whereArgs: [ownerId, requestId],
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    _validateRow(row);
    if (row['state'] == 'deleted') return const TripImportReceipt.deleted();
    if (row['request_payload'] != payload) {
      throw const RegistrationException('이미 사용한 저장 요청이에요. 저장 결과를 먼저 확인해주세요.');
    }
    if (localImport != null) {
      final cover = localImport.plan.newCover;
      final coverMatches = await txn.rawQuery(
        cover == null
            ? 'SELECT 1 WHERE NOT EXISTS (SELECT 1 FROM trip_covers WHERE trip_id=?)'
            : 'SELECT 1 FROM trip_covers WHERE trip_id=? AND credit=? AND image=?',
        [
          row['created_trip_id'],
          if (cover != null) ...[cover.credit, cover.bytes],
        ],
      );
      if (coverMatches.isEmpty) {
        throw const RegistrationException('이미 사용한 저장 요청이에요. 저장 결과를 먼저 확인해주세요.');
      }
    }
    final trip = await _trip(txn, ownerId, row['created_trip_id'] as int);
    return trip == null
        ? const TripImportReceipt.deleted()
        : TripImportReceipt.saved(trip);
  }

  static Future<Trip?> _trip(
    DatabaseExecutor txn,
    String ownerId,
    int tripId,
  ) async {
    final rows = await txn.rawQuery(
      'SELECT t.*, ${SqliteTripRepository._counts} FROM trips t LEFT JOIN packing_items p ON p.trip_id=t.id WHERE t.id=? GROUP BY t.id',
      [tripId],
    );
    if (rows.isEmpty) return null;
    final owners = await txn.query(
      'trips',
      columns: ['owner_id'],
      where: 'id=?',
      whereArgs: [tripId],
    );
    if (owners.single['owner_id'] != ownerId) {
      throw const StorageFailure(StorageFailureCause.incompatibleData);
    }
    return SqliteTripRepository._tripFromRow(rows.single);
  }

  static void _validateRow(Map<String, Object?> row) {
    _decodeStored(() {
      if ((row['owner_id'] as String).trim().isEmpty ||
          (row['request_id'] as String).trim().isEmpty ||
          (row['created_trip_id'] as int) < 1) {
        throw const FormatException();
      }
      if (row['state'] == 'deleted') {
        if (row['request_payload'] != null) throw const FormatException();
        return;
      }
      if (row['state'] != 'saved') throw const FormatException();
      final payload = jsonDecode(row['request_payload'] as String) as List;
      if (payload.length == 3 && payload[1] == _copyFormat) {
        final items = payload[2] as List;
        if (!_copyKey.hasMatch(row['request_id'] as String) ||
            !_copyName(payload[0] as String) ||
            items.isEmpty ||
            items.length > 100 ||
            jsonEncode(payload) != row['request_payload']) {
          throw const FormatException();
        }
        for (final raw in items) {
          final item = raw as List;
          if (item.length != 2 ||
              !_copyName(item[0] as String) ||
              (item[1] as int) < 1) {
            throw const FormatException();
          }
        }
        return;
      }
      if ((payload.length != 3 && payload.length != 4) ||
          (payload[0] as String).trim().isEmpty ||
          payload[0] != (payload[0] as String).trim() ||
          (payload[1] as int) < 1 ||
          (payload[2] as List).isEmpty) {
        throw const FormatException();
      }
      var previous = 0;
      for (final raw in payload[2] as List) {
        final item = raw as List;
        if (item.length != 4 ||
            (item[0] as int) <= previous ||
            (item[1] as String).trim().isEmpty ||
            (item[2] as int) < 1 ||
            item[3] is! String) {
          throw const FormatException();
        }
        previous = item[0] as int;
      }
      if (payload.length == 4) {
        final plan = payload[3] as List;
        if ((plan.length != 3 && plan.length != 4) ||
            SqliteTripRepository._planFromRow({
              'destination': plan[0],
              'start_date': plan[1],
              'end_date': plan[2],
              if (plan.length == 4) 'weather_selection': plan[3],
            }).isEmpty) {
          throw const FormatException();
        }
      }
      if (jsonEncode(payload) != row['request_payload']) {
        throw const FormatException();
      }
    });
  }

  Future<void> checkAll() async {
    for (final row in await db.query('trip_import_receipts')) {
      _validateRow(row);
      final trip = await _trip(
        db,
        row['owner_id'] as String,
        row['created_trip_id'] as int,
      );
      if (row['state'] == 'deleted' && trip != null) {
        throw const StorageFailure(StorageFailureCause.incompatibleData);
      }
    }
  }
}
