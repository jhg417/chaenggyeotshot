import 'dart:convert';

import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import 'trip_models.dart';
import 'return_review_models.dart';
import '../records/inspection_record.dart';
import '../records/record_evidence_models.dart';
import '../records/record_evidence_repository.dart';
import '../photos/photo_models.dart';
import '../photos/photo_repository.dart';
import '../analysis/analysis_models.dart';
import '../analysis/analysis_repository.dart';
import '../analysis/discovery_models.dart';
import '../analysis/discovery_repository.dart';

part '../records/inspection_record_store.dart';
part '../records/record_evidence_store.dart';
part '../photos/photo_store.dart';
part '../analysis/analysis_store.dart';
part '../analysis/discovery_store.dart';
part 'return_review_store.dart';

class RegistrationException implements Exception {
  const RegistrationException(this.message);
  final String message;
}

class TripAccessException implements Exception {
  const TripAccessException();
}

abstract interface class TripRepository {
  Future<List<Trip>> listTrips(String ownerId);
  Future<Trip> createTrip(String ownerId, String name);
  Future<List<PackingItem>> listItems(String ownerId, int tripId);
  Future<PackingItem> addItem(
    String ownerId,
    int tripId,
    String name,
    int quantity,
    String memo,
  );
  Future<Trip> updateTrip(String ownerId, int tripId, String name);
  Future<void> deleteTrip(String ownerId, int tripId);
  Future<PackingItem> updateItem(
    String ownerId,
    int tripId,
    int itemId,
    String name,
    int quantity,
    String memo,
  );
  Future<void> deleteItem(String ownerId, int tripId, int itemId);
  Future<PackingItem> setDepartureChecked(
    String ownerId,
    int tripId,
    int itemId,
    bool checked,
  );
  Future<PackingItem> addReturnItem(
    String ownerId,
    int tripId,
    String name,
    int quantity,
    String memo,
  );
  Future<PackingItem> setReturnChecked(
    String ownerId,
    int tripId,
    int itemId,
    bool checked,
  );
  Future<PackingItem> setReturnTarget(
    String ownerId,
    int tripId,
    int itemId,
    bool target,
  );
  Future<InspectionRecordDetail> saveInspectionRecord(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    String requestKey,
  );
  Future<RecordPage> listInspectionRecords(
    String ownerId, {
    int? tripId,
    ChecklistStage? stage,
    RecordCursor? cursor,
    int limit = 30,
  });
  Future<InspectionRecordDetail> getInspectionRecord(
    String ownerId,
    int recordId,
  );
  Future<void> deleteInspectionRecord(String ownerId, int recordId);
}

class SqliteTripRepository
    implements
        TripRepository,
        PhotoRepository,
        AnalysisRepository,
        DepartureDiscoveryRepository,
        ReturnCheckReviewRepository,
        RecordEvidenceRepository {
  SqliteTripRepository._(this._database);
  final Database _database;
  late final _records = _InspectionRecordStore(_database);
  late final _evidence = _RecordEvidenceStore(_database);
  @override
  Future<InspectionRecordDetail?> findInspectionRecordByRequest(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    String requestKey,
  ) => _evidence.find(ownerId, tripId, stage, requestKey);
  @override
  Future<RecordEvidenceDraft> prepareRecordEvidence(
    String ownerId,
    int tripId,
    ChecklistStage stage,
  ) => _evidence.prepare(ownerId, tripId, stage);
  @override
  Future<InspectionRecordDetail> saveInspectionRecordEvidence(
    RecordEvidenceDraft draft,
    String requestKey, {
    String? photoToken,
    RecordPhotoStatus? photoStatus,
    required bool Function() isCurrent,
  }) => _evidence.save(draft, requestKey, photoToken, photoStatus, isCurrent);
  @override
  Future<Set<String>> allRecordPhotoTokens() => _evidence.tokens();
  @override
  Future<String?> deleteInspectionRecordWithEvidence(
    String ownerId,
    int recordId, {
    bool Function()? isCurrent,
  }) => _evidence.delete(ownerId, recordId, isCurrent);
  late final _photos = _PhotoStore(_database);
  late final _analyses = _AnalysisStore(_database);
  late final _discoveries = _DiscoveryStore(_database);
  late final _returnReviews = _ReturnReviewStore(_database);
  @override
  Future<ReturnCheckReview> prepareReturnReview(String ownerId, int tripId) =>
      _returnReviews.prepare(ownerId, tripId);
  @override
  Future<List<PackingItem>> applyReturnReview(
    ReturnCheckReview review,
    Map<int, bool> choices, {
    required bool Function() isCurrent,
  }) => _returnReviews.apply(review, choices, isCurrent);
  @override
  Future<DiscoveryRequest> beginDiscovery(
    String ownerId,
    int tripId,
    String requestId,
  ) => _discoveries.begin(ownerId, tripId, requestId);
  @override
  Future<void> publishDiscovery(
    DiscoveryRequest request,
    AnalysisResponse response, {
    required bool Function() isCurrent,
  }) => _discoveries.publish(request, response, isCurrent);
  @override
  Future<void> finishDiscovery(
    String ownerId,
    String requestId,
    DiscoveryState state, {
    String? failureCode,
  }) => _discoveries.finish(ownerId, requestId, state, failureCode);
  @override
  Future<void> interruptDiscoveries(String ownerId) =>
      _discoveries.interrupt(ownerId);
  @override
  Future<DiscoveryReview?> getDiscoveryReview(String ownerId, int tripId) =>
      _discoveries.get(ownerId, tripId);
  @override
  Future<DiscoveryReceipt> applyDiscovery(
    DiscoveryReview review,
    List<DiscoveryChoice> choices, {
    required bool Function() isCurrent,
  }) => _discoveries.apply(review, choices, isCurrent);

  @override
  Future<AnalysisOverview> getAnalysis(
    String ownerId,
    int tripId,
    ChecklistStage stage,
  ) => _analyses.get(ownerId, tripId, stage);
  @override
  Future<void> setAnalysisKind(
    String ownerId,
    int tripId,
    int itemId,
    AnalysisKind? kind,
  ) => _analyses.setKind(ownerId, tripId, itemId, kind);
  @override
  Future<AnalysisRequest> beginAnalysis(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    String requestId,
  ) => _analyses.begin(ownerId, tripId, stage, requestId);
  @override
  Future<void> publishAnalysis(
    AnalysisRequest request,
    AnalysisResponse response, {
    required bool Function() isCurrent,
  }) => _analyses.publish(request, response, isCurrent);
  @override
  Future<void> finishAnalysis(
    String ownerId,
    String requestId,
    AnalysisRunState state, {
    String? failureCode,
  }) => _analyses.finish(ownerId, requestId, state, failureCode);
  @override
  Future<void> interruptAnalyses(String ownerId) =>
      _analyses.interrupt(ownerId);
  @override
  Future<void> setAnalysisVerdict(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    AnalysisItemResult expected,
    AnalysisVerdict? verdict,
  ) => _analyses.setVerdict(ownerId, tripId, stage, expected, verdict);

  @override
  Future<StagePhoto?> getPhoto(
    String ownerId,
    int tripId,
    ChecklistStage stage,
  ) => _photos.get(ownerId, tripId, stage);
  @override
  Future<PendingPhotoRequest?> getPendingPhotoRequest() => _photos.pending();
  @override
  Future<void> beginPhotoRequest(PendingPhotoRequest request) =>
      _photos.begin(request);
  @override
  Future<void> cancelPhotoRequest(String ownerId, String token) =>
      _photos.cancel(ownerId, token);
  @override
  Future<StagePhoto> commitPhoto(
    PendingPhotoRequest request,
    StagePhoto photo,
  ) => _photos.commit(request, photo);
  @override
  Future<Set<String>> protectedPhotoIds() => _photos.protectedIds();

  @override
  Future<InspectionRecordDetail> saveInspectionRecord(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    String requestKey,
  ) => _records.save(ownerId, tripId, stage, requestKey);
  @override
  Future<RecordPage> listInspectionRecords(
    String ownerId, {
    int? tripId,
    ChecklistStage? stage,
    RecordCursor? cursor,
    int limit = 30,
  }) => _records.list(
    ownerId,
    tripId: tripId,
    stage: stage,
    cursor: cursor,
    limit: limit,
  );
  @override
  Future<InspectionRecordDetail> getInspectionRecord(
    String ownerId,
    int recordId,
  ) => _records.get(ownerId, recordId);
  @override
  Future<void> deleteInspectionRecord(String ownerId, int recordId) =>
      _records.delete(ownerId, recordId);

  static Future<SqliteTripRepository> open({
    DatabaseFactory? factory,
    String? databasePath,
  }) async {
    final selectedFactory = factory ?? databaseFactory;
    final file =
        databasePath ??
        path.join(
          await selectedFactory.getDatabasesPath(),
          'chaenggyeotshot.db',
        );
    final db = await selectedFactory.openDatabase(
      file,
      options: OpenDatabaseOptions(
        version: 8,
        onUpgrade: upgradeTripDatabase,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, version) async {
          await db.execute(
            'CREATE TABLE trips (id INTEGER PRIMARY KEY AUTOINCREMENT, owner_id TEXT NOT NULL CHECK(length(trim(owner_id)) > 0), name TEXT NOT NULL CHECK(length(trim(name)) > 0))',
          );
          await db.execute(
            'CREATE INDEX trips_by_owner ON trips(owner_id, id)',
          );
          await db.execute(
            "CREATE TABLE packing_items (id INTEGER PRIMARY KEY AUTOINCREMENT, trip_id INTEGER NOT NULL REFERENCES trips(id) ON DELETE RESTRICT, name TEXT NOT NULL CHECK(length(trim(name)) > 0), quantity INTEGER NOT NULL CHECK(typeof(quantity) = 'integer' AND quantity > 0), memo TEXT NOT NULL DEFAULT '', departure_checked INTEGER NOT NULL DEFAULT 0 CHECK(departure_checked IN (0, 1)), return_checked INTEGER NOT NULL DEFAULT 0 CHECK(return_checked IN (0, 1)), return_target INTEGER NOT NULL DEFAULT 1 CHECK(return_target IN (0, 1)), is_return_only INTEGER NOT NULL DEFAULT 0 CHECK(is_return_only IN (0, 1)))",
          );
          await db.execute(
            'CREATE INDEX items_by_trip ON packing_items(trip_id, id)',
          );
          await _InspectionRecordStore.create(db);
          await _PhotoStore.create(db);
          await _AnalysisStore.create(db);
          await _DiscoveryStore.create(db);
          await _RecordEvidenceStore.create(db);
        },
      ),
    );
    return SqliteTripRepository._(db);
  }

  Future<void> close() => _database.close();
  @override
  Future<List<Trip>> listTrips(String ownerId) async {
    _validateOwner(ownerId);
    final rows = await _database.rawQuery(
      'SELECT t.id, t.name, $_counts FROM trips t LEFT JOIN packing_items p ON p.trip_id = t.id WHERE t.owner_id = ? GROUP BY t.id, t.name ORDER BY t.id',
      [ownerId],
    );
    return rows.map(_tripFromRow).toList(growable: false);
  }

  static const _counts =
      'COUNT(p.id) AS item_count, '
      'SUM(CASE WHEN p.is_return_only = 0 THEN 1 ELSE 0 END) AS departure_count, '
      'SUM(CASE WHEN p.is_return_only = 0 AND p.departure_checked = 1 THEN 1 ELSE 0 END) AS completed_count, '
      'SUM(CASE WHEN p.return_target = 1 THEN 1 ELSE 0 END) AS return_count, '
      'SUM(CASE WHEN p.return_target = 1 AND p.return_checked = 1 THEN 1 ELSE 0 END) AS return_completed_count';

  static Trip _tripFromRow(Map<String, Object?> row) => Trip(
    id: row['id'] as int,
    name: row['name'] as String,
    itemCount: row['item_count'] as int,
    completedCount: row['completed_count'] as int,
    departureItemCount: row['departure_count'] as int,
    returnItemCount: row['return_count'] as int,
    returnCompletedCount: row['return_completed_count'] as int,
  );

  @override
  Future<Trip> createTrip(String ownerId, String name) async {
    _validateOwner(ownerId);
    final normalized = _name(name, '여행');
    final id = await _database.insert('trips', {
      'owner_id': ownerId,
      'name': normalized,
    });
    return Trip(id: id, name: normalized);
  }

  @override
  Future<List<PackingItem>> listItems(String ownerId, int tripId) =>
      _database.transaction((txn) async {
        await _checkTrip(txn, ownerId, tripId);
        final rows = await txn.query(
          'packing_items',
          where: 'trip_id = ?',
          whereArgs: [tripId],
          orderBy: 'id',
        );
        return rows.map(_itemFromRow).toList(growable: false);
      });
  @override
  Future<PackingItem> addItem(
    String ownerId,
    int tripId,
    String name,
    int quantity,
    String memo,
  ) => _addItem(ownerId, tripId, name, quantity, memo, false);
  @override
  Future<PackingItem> addReturnItem(
    String ownerId,
    int tripId,
    String name,
    int quantity,
    String memo,
  ) => _addItem(ownerId, tripId, name, quantity, memo, true);

  Future<PackingItem> _addItem(
    String ownerId,
    int tripId,
    String name,
    int quantity,
    String memo,
    bool returnOnly,
  ) async {
    final normalized = _name(name, '물품');
    if (quantity < 1) {
      throw const RegistrationException('수량은 1 이상의 정수로 입력해주세요.');
    }
    return _database.transaction((txn) async {
      await _checkTrip(txn, ownerId, tripId);
      final id = await txn.insert('packing_items', {
        'trip_id': tripId,
        'name': normalized,
        'quantity': quantity,
        'memo': memo.trim(),
        'is_return_only': returnOnly ? 1 : 0,
      });
      return _readItem(txn, tripId, id);
    });
  }

  static void _validateOwner(String ownerId) {
    if (ownerId.trim().isEmpty) throw const TripAccessException();
  }

  @override
  Future<Trip> updateTrip(String ownerId, int tripId, String name) async {
    final normalized = _name(name, '여행');
    return _database.transaction((txn) async {
      await _checkTrip(txn, ownerId, tripId);
      _requireChanged(
        await txn.update(
          'trips',
          {'name': normalized},
          where: 'id = ? AND owner_id = ?',
          whereArgs: [tripId, ownerId],
        ),
      );
      final rows = await txn.rawQuery(
        'SELECT t.id, t.name, $_counts FROM trips t LEFT JOIN packing_items p ON p.trip_id = t.id WHERE t.id = ? AND t.owner_id = ? GROUP BY t.id, t.name',
        [tripId, ownerId],
      );
      return _tripFromRow(rows.single);
    });
  }

  @override
  Future<void> deleteTrip(String ownerId, int tripId) =>
      _database.transaction((txn) async {
        await _checkTrip(txn, ownerId, tripId);
        await txn.delete(
          'packing_items',
          where: 'trip_id = ?',
          whereArgs: [tripId],
        );
        _requireChanged(
          await txn.delete(
            'trips',
            where: 'id = ? AND owner_id = ?',
            whereArgs: [tripId, ownerId],
          ),
        );
      });

  @override
  Future<PackingItem> updateItem(
    String ownerId,
    int tripId,
    int itemId,
    String name,
    int quantity,
    String memo,
  ) async {
    final normalized = _name(name, '준비물');
    if (quantity < 1) {
      throw const RegistrationException('수량은 1 이상의 정수로 입력해주세요.');
    }
    return _database.transaction((txn) async {
      await _checkTrip(txn, ownerId, tripId);
      _requireChanged(
        await txn.update(
          'packing_items',
          {'name': normalized, 'quantity': quantity, 'memo': memo.trim()},
          where: 'id = ? AND trip_id = ?',
          whereArgs: [itemId, tripId],
        ),
      );
      return _readItem(txn, tripId, itemId);
    });
  }

  @override
  Future<void> deleteItem(String ownerId, int tripId, int itemId) =>
      _database.transaction((txn) async {
        await _checkTrip(txn, ownerId, tripId);
        _requireChanged(
          await txn.delete(
            'packing_items',
            where: 'id = ? AND trip_id = ?',
            whereArgs: [itemId, tripId],
          ),
        );
      });

  @override
  Future<PackingItem> setDepartureChecked(
    String ownerId,
    int tripId,
    int itemId,
    bool checked,
  ) => _setFlag(
    ownerId,
    tripId,
    itemId,
    'departure_checked',
    checked,
    ' AND is_return_only = 0',
  );
  @override
  Future<PackingItem> setReturnChecked(
    String ownerId,
    int tripId,
    int itemId,
    bool checked,
  ) => _setFlag(
    ownerId,
    tripId,
    itemId,
    'return_checked',
    checked,
    ' AND return_target = 1',
  );
  @override
  Future<PackingItem> setReturnTarget(
    String ownerId,
    int tripId,
    int itemId,
    bool target,
  ) => _setFlag(ownerId, tripId, itemId, 'return_target', target, '');

  Future<PackingItem> _setFlag(
    String ownerId,
    int tripId,
    int itemId,
    String column,
    bool value,
    String eligibility,
  ) => _database.transaction((txn) async {
    await _checkTrip(txn, ownerId, tripId);
    _requireChanged(
      await txn.update(
        'packing_items',
        {column: value ? 1 : 0},
        where: 'id = ? AND trip_id = ?$eligibility',
        whereArgs: [itemId, tripId],
      ),
    );
    return _readItem(txn, tripId, itemId);
  });

  static void _requireChanged(int count) {
    if (count != 1) throw const TripAccessException();
  }

  static Future<PackingItem> _readItem(
    DatabaseExecutor txn,
    int tripId,
    int itemId,
  ) async {
    final rows = await txn.query(
      'packing_items',
      where: 'id = ? AND trip_id = ?',
      whereArgs: [itemId, tripId],
    );
    if (rows.length != 1) throw const TripAccessException();
    return _itemFromRow(rows.single);
  }

  static PackingItem _itemFromRow(Map<String, Object?> row) => PackingItem(
    id: row['id'] as int,
    tripId: row['trip_id'] as int,
    name: row['name'] as String,
    quantity: row['quantity'] as int,
    memo: row['memo'] as String,
    departureChecked: row['departure_checked'] == 1,
    returnChecked: row['return_checked'] == 1,
    returnTarget: row['return_target'] == 1,
    isReturnOnly: row['is_return_only'] == 1,
  );

  static String _name(String value, String label) {
    final name = value.trim();
    if (name.isEmpty) throw RegistrationException('$label 이름을 입력해주세요.');
    return name;
  }

  static Future<void> _checkTrip(
    DatabaseExecutor db,
    String ownerId,
    int tripId,
  ) async {
    _validateOwner(ownerId);
    final rows = await db.query(
      'trips',
      columns: ['id'],
      where: 'id = ? AND owner_id = ?',
      whereArgs: [tripId, ownerId],
      limit: 1,
    );
    if (rows.isEmpty) throw const TripAccessException();
  }
}

Future<void> upgradeTripDatabase(
  Database db,
  int oldVersion,
  int newVersion,
) async {
  // sqflite already wraps onUpgrade in a transaction.
  if (oldVersion < 2 && newVersion >= 2) {
    await db.execute(
      'ALTER TABLE packing_items ADD COLUMN departure_checked INTEGER NOT NULL DEFAULT 0 CHECK(departure_checked IN (0, 1))',
    );
  }
  if (oldVersion < 3 && newVersion >= 3) {
    await db.execute(
      'ALTER TABLE packing_items ADD COLUMN return_checked INTEGER NOT NULL DEFAULT 0 CHECK(return_checked IN (0, 1))',
    );
    await db.execute(
      'ALTER TABLE packing_items ADD COLUMN return_target INTEGER NOT NULL DEFAULT 1 CHECK(return_target IN (0, 1))',
    );
    await db.execute(
      'ALTER TABLE packing_items ADD COLUMN is_return_only INTEGER NOT NULL DEFAULT 0 CHECK(is_return_only IN (0, 1))',
    );
  }
  if (oldVersion < 4 && newVersion >= 4) {
    await _InspectionRecordStore.create(db);
  }
  if (oldVersion < 5 && newVersion >= 5) {
    await _PhotoStore.create(db);
  }
  if (oldVersion < 6 && newVersion >= 6) {
    await _AnalysisStore.create(db);
  }
  if (oldVersion < 7 && newVersion >= 7) {
    await _DiscoveryStore.create(db);
  }
  if (oldVersion < 8 && newVersion >= 8) {
    await _RecordEvidenceStore.create(db);
  }
}
