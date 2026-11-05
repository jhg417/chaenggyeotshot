part of '../trips/trip_repository.dart';

class _AnalysisStore {
  _AnalysisStore(this.db);
  final Database db;

  static Future<void> create(DatabaseExecutor db) async {
    await db.execute('''CREATE TABLE packing_item_ai_types (
      item_id INTEGER PRIMARY KEY REFERENCES packing_items(id) ON DELETE CASCADE,
      owner_id TEXT NOT NULL CHECK(length(trim(owner_id))>0),
      trip_id INTEGER NOT NULL REFERENCES trips(id) ON DELETE CASCADE,
      type_key TEXT CHECK(type_key IS NULL OR type_key IN ('towel','toothbrush','water_bottle','folding_umbrella','charger','power_bank')),
      mapping_revision INTEGER NOT NULL CHECK(mapping_revision>0))''');
    await db.execute('''CREATE TABLE ai_analyses (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      owner_id TEXT NOT NULL CHECK(length(trim(owner_id))>0),
      trip_id INTEGER NOT NULL REFERENCES trips(id) ON DELETE CASCADE,
      stage TEXT NOT NULL CHECK(stage IN ('departure','returning')),
      photo_id TEXT NOT NULL,
      request_id TEXT NOT NULL CHECK(length(trim(request_id))>0),
      input_key TEXT NOT NULL,
      catalog_version TEXT NOT NULL,
      state TEXT NOT NULL CHECK(state IN ('pending','succeeded','failed','cancelled','interrupted','discarded')),
      requested_at_utc_ms INTEGER NOT NULL,
      completed_at_utc_ms INTEGER,
      provider TEXT NOT NULL,
      configured_model TEXT NOT NULL,
      prompt_version TEXT NOT NULL,
      schema_version INTEGER NOT NULL CHECK(schema_version=1),
      failure_code TEXT CHECK(failure_code IS NULL OR length(failure_code)<=64),
      model_version TEXT, response_id TEXT,
      UNIQUE(owner_id,request_id))''');
    await db.execute('''CREATE TABLE ai_analysis_items (
      analysis_id INTEGER NOT NULL REFERENCES ai_analyses(id) ON DELETE CASCADE,
      source_item_id INTEGER NOT NULL,
      type_key TEXT NOT NULL,
      mapping_revision INTEGER NOT NULL CHECK(mapping_revision>0),
      original_verdict TEXT CHECK(original_verdict IS NULL OR original_verdict IN ('seen','not_seen','uncertain')),
      original_reason TEXT,
      user_verdict TEXT CHECK(user_verdict IS NULL OR user_verdict IN ('seen','not_seen','uncertain')),
      user_updated_at_utc_ms INTEGER,
      CHECK(original_verdict IS NOT NULL OR (original_reason IS NULL AND user_verdict IS NULL AND user_updated_at_utc_ms IS NULL)),
      PRIMARY KEY(analysis_id,source_item_id))''');
    await db.execute(
      'CREATE INDEX ai_types_by_trip ON packing_item_ai_types(trip_id,owner_id)',
    );
    await db.execute(
      'CREATE INDEX analyses_by_owner_trip_stage ON ai_analyses(owner_id,trip_id,stage,id DESC)',
    );
    await db.execute('CREATE INDEX analyses_by_trip ON ai_analyses(trip_id)');
  }

  Future<_AnalysisContext> _context(
    DatabaseExecutor txn,
    String uid,
    int tripId,
    ChecklistStage stage,
  ) => _decodeStoredAsync(() async {
    await SqliteTripRepository._checkTrip(txn, uid, tripId);
    final rows = await txn.rawQuery(
      '''SELECT p.*, m.type_key, m.mapping_revision
      FROM packing_items p LEFT JOIN packing_item_ai_types m
      ON m.item_id=p.id AND m.trip_id=p.trip_id AND m.owner_id=?
      WHERE p.trip_id=? ORDER BY p.id''',
      [uid, tripId],
    );
    final mappings = <AnalysisMapping>[];
    for (final row in rows) {
      if (!SqliteTripRepository._itemFromRow(row).isTargetFor(stage)) continue;
      mappings.add(
        AnalysisMapping(
          row['id'] as int,
          AnalysisKind.fromKey(row['type_key'] as String?),
          row['mapping_revision'] as int? ?? 0,
        ),
      );
    }
    final photos = await txn.query(
      'stage_photos',
      where: 'owner_id=? AND trip_id=? AND stage=?',
      whereArgs: [uid, tripId, stage.name],
    );
    return _AnalysisContext(
      photos.isEmpty ? null : _PhotoStore._photoFromRow(photos.single),
      mappings,
    );
  }, allowBusiness: true);

  Future<AnalysisOverview> get(String uid, int tripId, ChecklistStage stage) =>
      db.transaction((txn) => _overview(txn, uid, tripId, stage));

  Future<AnalysisOverview> _overview(
    DatabaseExecutor txn,
    String uid,
    int tripId,
    ChecklistStage stage,
  ) => _decodeStoredAsync(() async {
    final context = await _context(txn, uid, tripId, stage);
    final headers = await txn.query(
      'ai_analyses',
      where: 'owner_id=? AND trip_id=? AND stage=? AND photo_id=? AND catalog_version=?',
      whereArgs: [
        uid,
        tripId,
        stage.name,
        context.photo?.id ?? '',
        analysisCatalogVersion,
      ],
      orderBy: 'id DESC',
    );
    final results = <int, AnalysisItemResult>{};
    final successes = headers.where((row) => row['state'] == 'succeeded');
    final oldCatalog = context.photo == null || successes.isNotEmpty
        ? <Map<String, Object?>>[]
        : await txn.query(
            'ai_analyses',
            columns: ['id'],
            where: "owner_id=? AND trip_id=? AND stage=? AND photo_id=? AND catalog_version<>? AND state='succeeded'",
            whereArgs: [
              uid,
              tripId,
              stage.name,
              context.photo!.id,
              analysisCatalogVersion,
            ],
            limit: 1,
          );
    if (successes.isNotEmpty) {
      final header = successes.first;
      final rows = await txn.query(
        'ai_analysis_items',
        where: 'analysis_id=?',
        whereArgs: [header['id']],
      );
      for (final row in rows) {
        final id = row['source_item_id'] as int;
        final current = context.mappings.where((m) => m.itemId == id);
        if (current.isEmpty ||
            current.single.kind == null ||
            current.single.kind!.key != row['type_key'] ||
            current.single.revision != row['mapping_revision'] ||
            row['original_verdict'] == null) {
          continue;
        }
        results[id] = AnalysisItemResult(
          analysisId: header['id'] as int,
          itemId: id,
          photoId: header['photo_id'] as String,
          kind: current.single.kind!,
          revision: current.single.revision,
          original: AnalysisVerdict.fromKey(row['original_verdict'] as String),
          reason: row['original_reason'] as String,
          override: row['user_verdict'] == null
              ? null
              : AnalysisVerdict.fromKey(row['user_verdict'] as String),
          completedAtUtcMs: header['completed_at_utc_ms'] as int,
          model: header['configured_model'] as String,
          photoAddedAtUtcMs: context.photo!.addedAtUtcMs,
        );
      }
    }
    if (stage == ChecklistStage.departure) {
      await _DiscoveryStore.addFallback(txn, uid, tripId, context, results);
    }
    return AnalysisOverview(
      catalogChanged: oldCatalog.isNotEmpty,
      photoId: context.photo?.id,
      mappings: context.mappings,
      results: results,
      latestState: headers.isEmpty
          ? null
          : AnalysisRunState.values.byName(headers.first['state'] as String),
      latestRequestId: headers.isEmpty
          ? null
          : headers.first['request_id'] as String,
      latestFailureCode: headers.isEmpty
          ? null
          : headers.first['failure_code'] as String?,
    );
  }, allowBusiness: true);

  Future<void> setKind(
    String uid,
    int tripId,
    int itemId,
    AnalysisKind? kind,
  ) => db.transaction((txn) async {
    await SqliteTripRepository._checkTrip(txn, uid, tripId);
    await SqliteTripRepository._readItem(txn, tripId, itemId);
    final rows = await txn.query(
      'packing_item_ai_types',
      where: 'item_id=?',
      whereArgs: [itemId],
    );
    if (rows.isNotEmpty &&
        (rows.single['owner_id'] != uid || rows.single['trip_id'] != tripId)) {
      throw const TripAccessException();
    }
    if (rows.isNotEmpty && rows.single['type_key'] == kind?.key) return;
    final values = {
      'item_id': itemId,
      'owner_id': uid,
      'trip_id': tripId,
      'type_key': kind?.key,
      'mapping_revision': rows.isEmpty
          ? 1
          : (rows.single['mapping_revision'] as int) + 1,
    };
    if (rows.isEmpty) {
      await txn.insert('packing_item_ai_types', values);
    } else {
      await txn.update(
        'packing_item_ai_types',
        values,
        where: 'item_id=?',
        whereArgs: [itemId],
      );
    }
  });

  Future<AnalysisRequest> begin(
    String uid,
    int tripId,
    ChecklistStage stage,
    String requestId,
  ) => db.transaction((txn) async {
    if (requestId.trim().isEmpty) throw const AnalysisFailure('INVALID_INPUT');
    final context = await _context(txn, uid, tripId, stage);
    if (context.photo == null) throw const AnalysisFailure('NO_PHOTO');
    if (context.selected.isEmpty) throw const AnalysisFailure('NO_KINDS');
    if (orderedKinds(context.selected.map((m) => m.kind!)).length > 6) {
      throw const AnalysisFailure('INVALID_INPUT');
    }
    final existing = await txn.query(
      'ai_analyses',
      where: 'owner_id=? AND request_id=?',
      whereArgs: [uid, requestId],
    );
    if (existing.isNotEmpty) {
      if (existing.single['trip_id'] != tripId ||
          existing.single['stage'] != stage.name ||
          existing.single['input_key'] != context.inputKey) {
        throw const AnalysisFailure('STALE_CONTEXT');
      }
      return context.request(
        existing.single['id'] as int,
        uid,
        tripId,
        stage,
        requestId,
      );
    }
    final id = await txn.insert('ai_analyses', {
      'owner_id': uid,
      'trip_id': tripId,
      'stage': stage.name,
      'photo_id': context.photo!.id,
      'request_id': requestId,
      'input_key': context.inputKey,
      'catalog_version': analysisCatalogVersion,
      'state': 'pending',
      'requested_at_utc_ms': DateTime.now().toUtc().millisecondsSinceEpoch,
      'provider': 'firebase-google-ai',
      'configured_model': analysisModel,
      'prompt_version': analysisPromptVersion,
      'schema_version': 1,
    });
    for (final mapping in context.selected) {
      await txn.insert('ai_analysis_items', {
        'analysis_id': id,
        'source_item_id': mapping.itemId,
        'type_key': mapping.kind!.key,
        'mapping_revision': mapping.revision,
      });
    }
    final previous = await txn.query(
      'ai_analyses',
      columns: ['id'],
      where: "owner_id=? AND trip_id=? AND stage=? AND state='succeeded' AND photo_id=? AND catalog_version=?",
      whereArgs: [
        uid,
        tripId,
        stage.name,
        context.photo!.id,
        analysisCatalogVersion,
      ],
      orderBy: 'id DESC',
      limit: 1,
    );
    await txn.delete(
      'ai_analyses',
      where: 'owner_id=? AND trip_id=? AND stage=? AND id<>? AND id<>?',
      whereArgs: [
        uid,
        tripId,
        stage.name,
        id,
        previous.isEmpty ? -1 : previous.single['id'],
      ],
    );
    return context.request(id, uid, tripId, stage, requestId);
  });

  Future<void> publish(
    AnalysisRequest request,
    AnalysisResponse response,
    bool Function() isCurrent,
  ) => db.transaction((txn) async {
    void guard() {
      if (!isCurrent()) throw const AnalysisFailure('STALE_CONTEXT');
    }

    guard();
    response.requireKinds(request.kinds);
    final context = await _context(
      txn,
      request.ownerId,
      request.tripId,
      request.stage,
    );
    final rows = await txn.query(
      'ai_analyses',
      where: 'owner_id=? AND trip_id=? AND stage=?',
      whereArgs: [request.ownerId, request.tripId, request.stage.name],
      orderBy: 'id DESC',
      limit: 1,
    );
    if (rows.isEmpty ||
        rows.single['id'] != request.id ||
        rows.single['request_id'] != request.requestId ||
        rows.single['input_key'] != request.inputKey ||
        rows.single['catalog_version'] != analysisCatalogVersion ||
        context.inputKey != request.inputKey ||
        context.photo?.id != request.photo.id ||
        request.catalogVersion != analysisCatalogVersion) {
      throw const AnalysisFailure('STALE_CONTEXT');
    }
    if (rows.single['state'] == 'succeeded') {
      guard();
      return;
    }
    if (rows.single['state'] != 'pending') {
      throw const AnalysisFailure('STALE_CONTEXT');
    }
    for (final mapping in request.mappings) {
      final finding = response.findings[mapping.kind]!;
      final count = await txn.update(
        'ai_analysis_items',
        {
          'original_verdict': finding.verdict.key,
          'original_reason': finding.reason,
        },
        where: 'analysis_id=? AND source_item_id=? AND type_key=? AND mapping_revision=?',
        whereArgs: [
          request.id,
          mapping.itemId,
          mapping.kind!.key,
          mapping.revision,
        ],
      );
      if (count != 1) throw const AnalysisFailure('STALE_CONTEXT');
    }
    await txn.update(
      'ai_analyses',
      {
        'state': 'succeeded',
        'completed_at_utc_ms': DateTime.now().toUtc().millisecondsSinceEpoch,
        'model_version': response.modelVersion,
        'response_id': response.responseId,
      },
      where: 'id=?',
      whereArgs: [request.id],
    );
    await txn.delete(
      'ai_analyses',
      where: 'owner_id=? AND trip_id=? AND stage=? AND id<>?',
      whereArgs: [
        request.ownerId,
        request.tripId,
        request.stage.name,
        request.id,
      ],
    );
    guard();
  });

  Future<void> finish(
    String uid,
    String requestId,
    AnalysisRunState state,
    String? failureCode,
  ) async {
    SqliteTripRepository._validateOwner(uid);
    if (state == AnalysisRunState.succeeded ||
        state == AnalysisRunState.pending) {
      throw const AnalysisFailure('INVALID_INPUT');
    }
    await db.update(
      'ai_analyses',
      {
        'state': state.name,
        'failure_code': failureCode ?? state.name.toUpperCase(),
      },
      where: "owner_id=? AND request_id=? AND state='pending'",
      whereArgs: [uid, requestId],
    );
  }

  Future<void> interrupt(String uid) async {
    SqliteTripRepository._validateOwner(uid);
    await db.update(
      'ai_analyses',
      {'state': 'interrupted', 'failure_code': 'INTERRUPTED'},
      where: "owner_id=? AND state='pending'",
      whereArgs: [uid],
    );
  }

  Future<void> setVerdict(
    String uid,
    int tripId,
    ChecklistStage stage,
    AnalysisItemResult expected,
    AnalysisVerdict? verdict,
  ) => db.transaction((txn) async {
    final overview = await _overview(txn, uid, tripId, stage);
    final result = overview.results[expected.itemId];
    if (overview.latestState == AnalysisRunState.pending ||
        result == null ||
        result.source != expected.source ||
        result.analysisId != expected.analysisId ||
        result.photoId != expected.photoId ||
        result.revision != expected.revision ||
        result.kind != expected.kind) {
      throw const AnalysisFailure('STALE_CONTEXT');
    }
    final pendingDiscovery = await txn.query(
      'departure_discovery_batches',
      columns: ['state'],
      where: 'owner_id=? AND trip_id=? AND photo_id=? AND catalog_version=?',
      whereArgs: [uid, tripId, overview.photoId ?? '', analysisCatalogVersion],
      orderBy: 'id DESC',
      limit: 1,
    );
    if (stage == ChecklistStage.departure &&
        pendingDiscovery.isNotEmpty &&
        pendingDiscovery.single['state'] == 'pending') {
      throw const AnalysisFailure('STALE_CONTEXT');
    }
    final override = verdict == result.original ? null : verdict;
    if (result.source == AnalysisResultSource.discovery) {
      final count = await txn.update(
        'departure_discovery_kinds',
        {
          'user_verdict': override?.key,
          'user_updated_at_utc_ms': override == null
              ? null
              : DateTime.now().toUtc().millisecondsSinceEpoch,
        },
        where: 'batch_id=? AND type_key=? AND applied_item_id=? AND applied_mapping_revision=?',
        whereArgs: [
          result.analysisId,
          result.kind.key,
          result.itemId,
          result.revision,
        ],
      );
      if (count != 1) throw const AnalysisFailure('STALE_CONTEXT');
      return;
    }
    final count = await txn.update(
      'ai_analysis_items',
      {
        'user_verdict': override?.key,
        'user_updated_at_utc_ms': override == null
            ? null
            : DateTime.now().toUtc().millisecondsSinceEpoch,
      },
      where: 'analysis_id=? AND source_item_id=?',
      whereArgs: [result.analysisId, result.itemId],
    );
    if (count != 1) throw const AnalysisFailure('STALE_CONTEXT');
  });
}

class _AnalysisContext {
  _AnalysisContext(this.photo, this.mappings);
  final StagePhoto? photo;
  final List<AnalysisMapping> mappings;
  List<AnalysisMapping> get selected =>
      mappings.where((m) => m.kind != null).toList(growable: false);
  String get inputKey => jsonEncode([
    analysisCatalogVersion,
    photo?.id,
    [
      for (final m in selected) [m.itemId, m.kind!.key, m.revision],
    ],
  ]);
  AnalysisRequest request(
    int id,
    String uid,
    int tripId,
    ChecklistStage stage,
    String requestId,
  ) => AnalysisRequest(
    id: id,
    ownerId: uid,
    tripId: tripId,
    stage: stage,
    photo: photo!,
    requestId: requestId,
    inputKey: inputKey,
    mappings: List.unmodifiable(selected),
  );
}
