part of '../trips/trip_repository.dart';

class _DiscoveryStore {
  _DiscoveryStore(this.db);
  final Database db;
  static Future<void> create(DatabaseExecutor db) async {
    await db.execute('''CREATE TABLE departure_discovery_batches (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      owner_id TEXT NOT NULL CHECK(length(trim(owner_id))>0),
      trip_id INTEGER NOT NULL REFERENCES trips(id) ON DELETE CASCADE,
      photo_id TEXT NOT NULL, request_id TEXT NOT NULL CHECK(length(trim(request_id))>0),
      catalog_version TEXT NOT NULL, configured_model TEXT NOT NULL,
      prompt_version TEXT NOT NULL, schema_version INTEGER NOT NULL CHECK(schema_version=1),
      state TEXT NOT NULL CHECK(state IN ('pending','ready','applied','failed','cancelled','interrupted','discarded')),
      requested_at_utc_ms INTEGER NOT NULL, completed_at_utc_ms INTEGER,
      applied_at_utc_ms INTEGER, failure_code TEXT CHECK(failure_code IS NULL OR length(failure_code)<=64),
      apply_payload_key TEXT,
      CHECK((state='applied' AND apply_payload_key IS NOT NULL AND applied_at_utc_ms IS NOT NULL) OR (state<>'applied' AND apply_payload_key IS NULL AND applied_at_utc_ms IS NULL)),
      CHECK(state NOT IN ('ready','applied') OR completed_at_utc_ms IS NOT NULL),
      UNIQUE(owner_id,request_id))''');
    await db.execute('''CREATE TABLE departure_discovery_kinds (
      batch_id INTEGER NOT NULL REFERENCES departure_discovery_batches(id) ON DELETE CASCADE,
      type_key TEXT NOT NULL CHECK(type_key IN ('towel','toothbrush','water_bottle','folding_umbrella','charger','power_bank')),
      original_verdict TEXT NOT NULL CHECK(original_verdict IN ('seen','not_seen','uncertain')),
      original_reason TEXT NOT NULL CHECK(length(trim(original_reason))>0 AND length(original_reason)<=120),
      applied_item_id INTEGER, applied_mapping_revision INTEGER,
      user_verdict TEXT CHECK(user_verdict IS NULL OR user_verdict IN ('seen','not_seen','uncertain')),
      user_updated_at_utc_ms INTEGER,
      CHECK((applied_item_id IS NULL AND applied_mapping_revision IS NULL) OR (applied_item_id IS NOT NULL AND applied_mapping_revision IS NOT NULL AND applied_item_id>0 AND applied_mapping_revision>0)),
      CHECK((user_verdict IS NULL AND user_updated_at_utc_ms IS NULL) OR (user_verdict IS NOT NULL AND user_updated_at_utc_ms IS NOT NULL AND applied_item_id IS NOT NULL)),
      PRIMARY KEY(batch_id,type_key))''');
    await db.execute(
      'CREATE INDEX discoveries_by_owner_trip ON departure_discovery_batches(owner_id,trip_id,id DESC)',
    );
    await db.execute(
      'CREATE INDEX discoveries_by_trip ON departure_discovery_batches(trip_id)',
    );
    await db.execute(
      'CREATE UNIQUE INDEX discovery_origin_by_item ON departure_discovery_kinds(applied_item_id)',
    );
  }

  Future<StagePhoto> _photo(
    DatabaseExecutor txn,
    String uid,
    int tripId,
  ) async {
    await SqliteTripRepository._checkTrip(txn, uid, tripId);
    final rows = await txn.query(
      'stage_photos',
      where: "owner_id=? AND trip_id=? AND stage='departure'",
      whereArgs: [uid, tripId],
    );
    if (rows.isEmpty) throw const AnalysisFailure('NO_PHOTO');
    return _PhotoStore._photoFromRow(rows.single);
  }

  DiscoveryRequest _request(Map<String, Object?> row, StagePhoto photo) =>
      DiscoveryRequest(
        id: row['id'] as int,
        ownerId: row['owner_id'] as String,
        tripId: row['trip_id'] as int,
        photo: photo,
        requestId: row['request_id'] as String,
        catalogVersion: row['catalog_version'] as String,
        model: row['configured_model'] as String,
      );
  Future<List<Map<String, Object?>>> _headers(
    DatabaseExecutor txn,
    String uid,
    int tripId,
  ) => txn.query(
    'departure_discovery_batches',
    where: 'owner_id=? AND trip_id=?',
    whereArgs: [uid, tripId],
    orderBy: 'id DESC',
  );
  Future<DiscoveryRequest> begin(String uid, int tripId, String requestId) =>
      db.transaction((txn) async {
        if (requestId.trim().isEmpty) {
          throw const AnalysisFailure('INVALID_INPUT');
        }
        final photo = await _photo(txn, uid, tripId);
        final existing = await txn.query(
          'departure_discovery_batches',
          where: 'owner_id=? AND request_id=?',
          whereArgs: [uid, requestId],
        );
        if (existing.isNotEmpty) {
          if (existing.single['trip_id'] != tripId ||
              existing.single['photo_id'] != photo.id ||
              existing.single['catalog_version'] != analysisCatalogVersion) {
            throw const AnalysisFailure('STALE_CONTEXT');
          }
          return _request(existing.single, photo);
        }
        final id = await txn.insert('departure_discovery_batches', {
          'owner_id': uid,
          'trip_id': tripId,
          'photo_id': photo.id,
          'request_id': requestId,
          'catalog_version': analysisCatalogVersion,
          'configured_model': analysisModel,
          'prompt_version': analysisPromptVersion,
          'schema_version': 1,
          'state': 'pending',
          'requested_at_utc_ms': DateTime.now().toUtc().millisecondsSinceEpoch,
        });
        return DiscoveryRequest(
          id: id,
          ownerId: uid,
          tripId: tripId,
          photo: photo,
          requestId: requestId,
        );
      });
  Future<void> publish(
    DiscoveryRequest request,
    AnalysisResponse response,
    bool Function() isCurrent,
  ) => db.transaction((txn) async {
    void guard() {
      if (!isCurrent()) throw const AnalysisFailure('STALE_CONTEXT');
    }

    guard();
    response.requireKinds(AnalysisKind.values);
    final photo = await _photo(txn, request.ownerId, request.tripId);
    final rows = await _headers(txn, request.ownerId, request.tripId);
    if (rows.isEmpty ||
        rows.first['id'] != request.id ||
        rows.first['request_id'] != request.requestId ||
        rows.first['photo_id'] != request.photo.id ||
        photo.id != request.photo.id ||
        request.catalogVersion != analysisCatalogVersion ||
        rows.first['catalog_version'] != analysisCatalogVersion) {
      throw const AnalysisFailure('STALE_CONTEXT');
    }
    if (rows.first['state'] == 'ready') {
      guard();
      return;
    }
    if (rows.first['state'] != 'pending') {
      throw const AnalysisFailure('STALE_CONTEXT');
    }
    for (final kind in AnalysisKind.values) {
      final finding = response.findings[kind]!;
      await txn.insert('departure_discovery_kinds', {
        'batch_id': request.id,
        'type_key': kind.key,
        'original_verdict': finding.verdict.key,
        'original_reason': finding.reason,
      });
    }
    await txn.update(
      'departure_discovery_batches',
      {
        'state': 'ready',
        'completed_at_utc_ms': DateTime.now().toUtc().millisecondsSinceEpoch,
      },
      where: 'id=?',
      whereArgs: [request.id],
    );
    guard();
  });
  Future<void> finish(
    String uid,
    String requestId,
    DiscoveryState state,
    String? failure,
  ) async {
    SqliteTripRepository._validateOwner(uid);
    if ([
      DiscoveryState.pending,
      DiscoveryState.ready,
      DiscoveryState.applied,
    ].contains(state)) {
      throw const AnalysisFailure('INVALID_INPUT');
    }
    await db.update(
      'departure_discovery_batches',
      {
        'state': state.name,
        'failure_code': failure ?? state.name.toUpperCase(),
      },
      where: "owner_id=? AND request_id=? AND state='pending'",
      whereArgs: [uid, requestId],
    );
  }

  Future<void> interrupt(String uid) async {
    SqliteTripRepository._validateOwner(uid);
    await db.update(
      'departure_discovery_batches',
      {'state': 'interrupted', 'failure_code': 'INTERRUPTED'},
      where: "owner_id=? AND state='pending'",
      whereArgs: [uid],
    );
  }

  Future<List<DiscoveryExistingItem>> _items(
    DatabaseExecutor txn,
    String uid,
    int tripId,
  ) async {
    final rows = await txn.rawQuery(
      '''SELECT p.id,p.name,m.type_key,m.mapping_revision FROM packing_items p LEFT JOIN packing_item_ai_types m ON m.item_id=p.id AND m.trip_id=p.trip_id AND m.owner_id=? WHERE p.trip_id=? ORDER BY p.id''',
      [uid, tripId],
    );
    return [
      for (final row in rows)
        DiscoveryExistingItem(
          itemId: row['id'] as int,
          name: row['name'] as String,
          kind: AnalysisKind.fromKey(row['type_key'] as String?),
          revision: row['mapping_revision'] as int? ?? 0,
        ),
    ];
  }

  Future<DiscoveryReview?> get(String uid, int tripId) =>
      db.transaction((txn) => _review(txn, uid, tripId));
  Future<DiscoveryReview?> _review(
    DatabaseExecutor txn,
    String uid,
    int tripId,
  ) => _decodeStoredAsync(() async {
    await SqliteTripRepository._checkTrip(txn, uid, tripId);
    final photos = await txn.query(
      'stage_photos',
      where: "owner_id=? AND trip_id=? AND stage='departure'",
      whereArgs: [uid, tripId],
    );
    if (photos.isEmpty) return null;
    final photo = _PhotoStore._photoFromRow(photos.single);
    final headers = (await _headers(txn, uid, tripId))
        .where(
          (r) =>
              r['photo_id'] == photo.id &&
              r['catalog_version'] == analysisCatalogVersion,
        )
        .toList();
    if (headers.isEmpty) return null;
    if (headers.first['state'] == 'pending') {
      throw const AnalysisFailure('BUSY');
    }
    // Applied results must not expose an older batch for new additions.
    final usable = headers.where(
      (r) => r['state'] == 'ready' || r['state'] == 'applied',
    );
    if (usable.isEmpty || usable.first['state'] == 'applied') return null;
    final header = usable.first;
    final rows = await txn.query(
      'departure_discovery_kinds',
      where: 'batch_id=?',
      whereArgs: [header['id']],
    );
    final findings = {
      for (final row in rows)
        AnalysisKind.fromKey(row['type_key'] as String)!: AnalysisFinding(
          AnalysisVerdict.fromKey(row['original_verdict'] as String),
          row['original_reason'] as String,
        ),
    };
    return DiscoveryReview(
      batch: DiscoveryBatch(
        request: _request(header, photo),
        state: DiscoveryState.ready,
        findings: findings,
        completedAtUtcMs: header['completed_at_utc_ms'] as int?,
      ),
      existingItems: await _items(txn, uid, tripId),
    );
  }, allowBusiness: true);

  Future<DiscoveryReceipt> _receipt(DatabaseExecutor txn, int id) async {
    final rows = await txn.query(
      'departure_discovery_kinds',
      where: 'batch_id=? AND applied_item_id IS NOT NULL',
      whereArgs: [id],
    );
    return DiscoveryReceipt(
      batchId: id,
      itemIds: {
        for (final row in rows)
          AnalysisKind.fromKey(row['type_key'] as String)!:
              row['applied_item_id'] as int,
      },
    );
  }

  String _collisionKey(DiscoveryReview review, DiscoveryChoice choice) =>
      jsonEncode([
        for (final item in review.conflictsFor(choice.kind, choice.name))
          [item.itemId, item.name.trim(), item.kind?.key, item.revision],
      ]);
  Future<DiscoveryReceipt> apply(
    DiscoveryReview review,
    List<DiscoveryChoice> choices,
    bool Function() isCurrent,
  ) async {
    final selected = List<DiscoveryChoice>.unmodifiable(
      choices.where((choice) => choice.selected),
    );
    final key = discoveryPayloadKey(selected);
    return db.transaction((txn) async {
      void guard() {
        if (!isCurrent()) throw const AnalysisFailure('STALE_CONTEXT');
      }

      guard();
      final request = review.batch.request;
      await SqliteTripRepository._checkTrip(
        txn,
        request.ownerId,
        request.tripId,
      );
      final rows = await txn.query(
        'departure_discovery_batches',
        where: 'id=? AND owner_id=? AND trip_id=?',
        whereArgs: [request.id, request.ownerId, request.tripId],
      );
      if (rows.isEmpty) throw const AnalysisFailure('STALE_CONTEXT');
      if (rows.single['state'] == 'applied') {
        if (rows.single['apply_payload_key'] != key) {
          throw const AnalysisFailure('STALE_CONTEXT');
        }
        final receipt = await _receipt(txn, request.id);
        guard();
        return receipt;
      }
      final current = await _review(txn, request.ownerId, request.tripId);
      if (current == null ||
          current.batch.id != request.id ||
          rows.single['state'] != 'ready' ||
          current.batch.request.photo.id != request.photo.id ||
          request.catalogVersion != analysisCatalogVersion) {
        throw const AnalysisFailure('STALE_CONTEXT');
      }
      for (final choice in selected) {
        final finding = current.batch.findings[choice.kind];
        if (finding == null || finding.verdict == AnalysisVerdict.notSeen) {
          throw const AnalysisFailure('INVALID_INPUT');
        }
        if (_collisionKey(review, choice) != _collisionKey(current, choice) ||
            (!choice.allowDuplicate &&
                current.conflictsFor(choice.kind, choice.name).isNotEmpty)) {
          throw DiscoveryConflict(current);
        }
      }
      // New choices can also collide with each other after editing their names.
      if (selected.any(
        (a) =>
            !a.allowDuplicate &&
            selected.any(
              (b) => !identical(a, b) && a.name.trim() == b.name.trim(),
            ),
      )) {
        throw DiscoveryConflict(current);
      }
      for (final choice in selected) {
        final id = await txn.insert('packing_items', {
          'trip_id': request.tripId,
          'name': choice.name.trim(),
          'quantity': choice.quantity,
          'memo': choice.memo.trim(),
          'departure_checked': 0,
          'return_checked': 0,
          'return_target': 1,
          'is_return_only': 0,
        });
        await txn.insert('packing_item_ai_types', {
          'item_id': id,
          'owner_id': request.ownerId,
          'trip_id': request.tripId,
          'type_key': choice.kind.key,
          'mapping_revision': 1,
        });
        final count = await txn.update(
          'departure_discovery_kinds',
          {'applied_item_id': id, 'applied_mapping_revision': 1},
          where: 'batch_id=? AND type_key=? AND applied_item_id IS NULL',
          whereArgs: [request.id, choice.kind.key],
        );
        if (count != 1) throw const AnalysisFailure('STALE_CONTEXT');
      }
      await txn.update(
        'departure_discovery_batches',
        {
          'state': 'applied',
          'applied_at_utc_ms': DateTime.now().toUtc().millisecondsSinceEpoch,
          'apply_payload_key': key,
        },
        where: 'id=?',
        whereArgs: [request.id],
      );
      final receipt = await _receipt(txn, request.id);
      guard();
      return receipt;
    });
  }

  static Future<void> addFallback(
    DatabaseExecutor txn,
    String uid,
    int tripId,
    _AnalysisContext context,
    Map<int, AnalysisItemResult> results,
  ) async {
    if (context.photo == null) return;
    final rows = await txn.rawQuery(
      '''SELECT b.*,k.* FROM departure_discovery_batches b JOIN departure_discovery_kinds k ON k.batch_id=b.id WHERE b.owner_id=? AND b.trip_id=? AND b.photo_id=? AND b.catalog_version=? AND b.state='applied' AND k.applied_item_id IS NOT NULL''',
      [uid, tripId, context.photo!.id, analysisCatalogVersion],
    );
    for (final row in rows) {
      final id = row['applied_item_id'] as int;
      final mappings = context.mappings.where((m) => m.itemId == id);
      if (results.containsKey(id) || mappings.isEmpty) continue;
      final mapping = mappings.single;
      if (mapping.kind?.key != row['type_key'] ||
          mapping.revision != row['applied_mapping_revision']) {
        continue;
      }
      results[id] = AnalysisItemResult(
        source: AnalysisResultSource.discovery,
        analysisId: row['batch_id'] as int,
        itemId: id,
        photoId: context.photo!.id,
        kind: mapping.kind!,
        revision: mapping.revision,
        original: AnalysisVerdict.fromKey(row['original_verdict'] as String),
        reason: row['original_reason'] as String,
        override: row['user_verdict'] == null
            ? null
            : AnalysisVerdict.fromKey(row['user_verdict'] as String),
        completedAtUtcMs: row['completed_at_utc_ms'] as int,
        model: row['configured_model'] as String,
        photoAddedAtUtcMs: context.photo!.addedAtUtcMs,
      );
    }
  }
}
