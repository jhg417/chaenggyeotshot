part of '../trips/trip_repository.dart';

class _BundleStore {
  _BundleStore(this.db);
  final Database db;
  static const _kindCheck =
      "('towel','toothbrush','water_bottle','folding_umbrella','charger','power_bank')";
  static const _verdictCheck = "('seen','not_seen','uncertain')";
  static Future<void> create(DatabaseExecutor db) async {
    await db.execute('''CREATE TABLE photo_sets (
      set_id TEXT PRIMARY KEY NOT NULL CHECK(length(set_id)=48 AND set_id NOT GLOB '*[^0-9a-f]*'),
      owner_id TEXT NOT NULL CHECK(length(trim(owner_id))>0),
      trip_id INTEGER NOT NULL REFERENCES trips(id) ON DELETE CASCADE,
      stage TEXT NOT NULL CHECK(stage IN ('departure','returning')),
      is_current INTEGER NOT NULL CHECK(is_current IN (0,1)),
      is_noop INTEGER NOT NULL DEFAULT 0 CHECK(is_noop IN (0,1)),
      confirmed_at_utc_ms INTEGER NOT NULL, utc_offset_minutes INTEGER NOT NULL CHECK(utc_offset_minutes BETWEEN -840 AND 840),
      member_count INTEGER NOT NULL CHECK(member_count BETWEEN 0 AND 3),
      edit_key TEXT NOT NULL, edit_payload_key TEXT NOT NULL, result_snapshot_json TEXT NOT NULL,
      CHECK(is_noop=0 OR is_current=0), UNIQUE(owner_id,edit_key))''');
    await db.execute(
      'CREATE UNIQUE INDEX current_photo_set_by_stage ON photo_sets(owner_id,trip_id,stage) WHERE is_current=1',
    );
    await db.execute(
      '''CREATE TABLE photo_set_members (
      set_id TEXT NOT NULL REFERENCES photo_sets(set_id) ON DELETE CASCADE,
      position INTEGER NOT NULL CHECK(position BETWEEN 0 AND 2),
      slot TEXT NOT NULL CHECK(slot IN ('P1','P2','P3')),
      photo_id TEXT NOT NULL CHECK(length(photo_id)=48 AND photo_id NOT GLOB '*[^0-9a-f]*'),
      source TEXT NOT NULL CHECK(source IN ('camera','gallery')),
      added_at_utc_ms INTEGER NOT NULL, utc_offset_minutes INTEGER NOT NULL CHECK(utc_offset_minutes BETWEEN -840 AND 840),
      mime_type TEXT NOT NULL CHECK(mime_type IN ('image/jpeg','image/png','image/webp')),
      byte_length INTEGER NOT NULL CHECK(byte_length>0 AND byte_length<=20971520),
      width INTEGER NOT NULL CHECK(width>0), height INTEGER NOT NULL CHECK(height>0 AND width*height<=50000000),
      CHECK(slot='P'||(position+1)),PRIMARY KEY(set_id,photo_id),UNIQUE(set_id,position))''',
    );
    await db.execute(
      '''CREATE TABLE pending_photo_set_request (
      singleton_id INTEGER PRIMARY KEY CHECK(singleton_id=1),
      edit_key TEXT NOT NULL CHECK(length(edit_key)=48 AND edit_key NOT GLOB '*[^0-9a-f]*'),
      owner_id TEXT NOT NULL CHECK(length(trim(owner_id))>0), trip_id INTEGER NOT NULL REFERENCES trips(id) ON DELETE CASCADE,
      stage TEXT NOT NULL CHECK(stage IN ('departure','returning')),
      expected_snapshot_json TEXT NOT NULL, manifest_json TEXT NOT NULL,
      state TEXT NOT NULL CHECK(state IN ('editing','awaitingPicker','ready')),
      launch_token TEXT CHECK(launch_token IS NULL OR (length(launch_token)=48 AND launch_token NOT GLOB '*[^0-9a-f]*')),
      started_at_utc_ms INTEGER NOT NULL,
      CHECK((state='awaitingPicker' AND launch_token IS NOT NULL) OR state<>'awaitingPicker'))''',
    );
    await db.execute(
      '''CREATE TABLE bundle_analyses (
      id INTEGER PRIMARY KEY AUTOINCREMENT,owner_id TEXT NOT NULL CHECK(length(trim(owner_id))>0),
      trip_id INTEGER NOT NULL REFERENCES trips(id) ON DELETE CASCADE,
      stage TEXT NOT NULL CHECK(stage IN ('departure','returning')),
      set_id TEXT NOT NULL REFERENCES photo_sets(set_id) ON DELETE CASCADE,
      purpose TEXT NOT NULL CHECK(purpose IN ('comparison','discovery')),
      request_id TEXT NOT NULL CHECK(length(trim(request_id))>0), input_key TEXT NOT NULL,
      snapshot_json TEXT NOT NULL,kinds_json TEXT NOT NULL,mappings_json TEXT NOT NULL,
      catalog_version TEXT NOT NULL, configured_model TEXT NOT NULL,prompt_version TEXT NOT NULL,
      schema_version INTEGER NOT NULL CHECK(schema_version=2),aggregation_version TEXT NOT NULL CHECK(aggregation_version='any_seen_v1'),
      state TEXT NOT NULL CHECK(state IN ('pending','succeeded','failed','cancelled','interrupted','discarded')),
      requested_at_utc_ms INTEGER NOT NULL,completed_at_utc_ms INTEGER,
      failure_code TEXT CHECK(failure_code IS NULL OR length(failure_code)<=64),model_version TEXT,response_id TEXT,
      apply_payload_key TEXT,applied_at_utc_ms INTEGER,
      CHECK((apply_payload_key IS NULL AND applied_at_utc_ms IS NULL) OR (purpose='discovery' AND state='succeeded' AND apply_payload_key IS NOT NULL AND applied_at_utc_ms IS NOT NULL)),
      CHECK(state<>'succeeded' OR completed_at_utc_ms IS NOT NULL),UNIQUE(owner_id,request_id))''',
    );
    await db.execute(
      'CREATE INDEX bundle_analyses_by_context ON bundle_analyses(owner_id,trip_id,stage,set_id,purpose,id DESC)',
    );
    await db.execute('''CREATE TABLE bundle_photo_findings (
      analysis_id INTEGER NOT NULL REFERENCES bundle_analyses(id) ON DELETE CASCADE,
      slot TEXT NOT NULL CHECK(slot IN ('P1','P2','P3')), photo_id TEXT NOT NULL,
      type_key TEXT NOT NULL CHECK(type_key IN $_kindCheck),
      original_verdict TEXT NOT NULL CHECK(original_verdict IN $_verdictCheck),
      original_reason TEXT NOT NULL CHECK(length(trim(original_reason))>0 AND length(original_reason)<=120),
      PRIMARY KEY(analysis_id,slot,type_key))''');
    await db.execute('''CREATE TABLE bundle_analysis_items (
      analysis_id INTEGER NOT NULL REFERENCES bundle_analyses(id) ON DELETE CASCADE,
      source_item_id INTEGER NOT NULL CHECK(source_item_id>0),type_key TEXT NOT NULL CHECK(type_key IN $_kindCheck),
      mapping_revision INTEGER NOT NULL CHECK(mapping_revision>0),role TEXT NOT NULL CHECK(role IN ('comparison','discovered')),
      original_verdict TEXT CHECK(original_verdict IS NULL OR original_verdict IN $_verdictCheck),
      user_verdict TEXT CHECK(user_verdict IS NULL OR user_verdict IN $_verdictCheck),user_updated_at_utc_ms INTEGER,
      CHECK((user_verdict IS NULL AND user_updated_at_utc_ms IS NULL) OR (original_verdict IS NOT NULL AND user_verdict IS NOT NULL AND user_updated_at_utc_ms IS NOT NULL)),
      PRIMARY KEY(analysis_id,source_item_id))''');
    await db.execute(
      "CREATE UNIQUE INDEX bundle_discovered_kind ON bundle_analysis_items(analysis_id,type_key) WHERE role='discovered'",
    );
    await db.execute(
      "CREATE UNIQUE INDEX bundle_discovery_origin ON bundle_analysis_items(source_item_id) WHERE role='discovered'",
    );
    await _BundleRecordStore.create(db);
  }

  static void _guard(bool Function() current) {
    if (!current()) throw const AnalysisFailure('STALE_CONTEXT');
  }

  static int get _now => DateTime.now().toUtc().millisecondsSinceEpoch;
  static Map<String, Object?> _photoJson(StagePhoto p) =>
      _PhotoStore._photoValues(p);
  static StagePhoto _parsePhoto(dynamic row) => _decodeStored(
    () => _PhotoStore._photoFromRow(Map<String, Object?>.from(row as Map)),
  );
  static Map<String, Object?> _setJson(BundlePhotoSet s) => {
    'ownerId': s.ownerId,
    'tripId': s.tripId,
    'stage': s.stage.name,
    'setId': s.setId,
    'legacyPhoto': s.legacyPhoto == null ? null : _photoJson(s.legacyPhoto!),
    'photos': s.photos.map(_photoJson).toList(),
    'confirmedAtUtcMs': s.confirmedAtUtcMs,
    'utcOffsetMinutes': s.utcOffsetMinutes,
  };
  static BundlePhotoSet _parseSet(String text) => _decodeStored(() {
    final s = jsonDecode(text) as Map<String, dynamic>;
    return BundlePhotoSet(
      ownerId: s['ownerId'] as String,
      tripId: s['tripId'] as int,
      stage: ChecklistStage.values.byName(s['stage'] as String),
      setId: s['setId'] as String?,
      legacyPhoto: s['legacyPhoto'] == null
          ? null
          : _parsePhoto(s['legacyPhoto']),
      photos: (s['photos'] as List).map(_parsePhoto).toList(),
      confirmedAtUtcMs: s['confirmedAtUtcMs'] as int?,
      utcOffsetMinutes: s['utcOffsetMinutes'] as int?,
    );
  });

  static void _validatePhotos(
    BundlePhotoSet expected,
    List<StagePhoto> photos,
  ) {
    if (photos.length > 3 ||
        photos.map((p) => p.id).toSet().length != photos.length) {
      throw const AnalysisFailure('INVALID_INPUT');
    }
    for (final p in photos) {
      _PhotoStore._validatePhoto(p);
      if (p.ownerId != expected.ownerId ||
          p.tripId != expected.tripId ||
          p.stage != expected.stage) {
        throw const TripAccessException();
      }
    }
  }

  Future<BundlePhotoSet> get(String uid, int trip, ChecklistStage stage) =>
      db.transaction((txn) => _get(txn, uid, trip, stage));
  Future<BundlePhotoSet> _get(
    DatabaseExecutor txn,
    String uid,
    int trip,
    ChecklistStage stage,
  ) async {
    await SqliteTripRepository._checkTrip(txn, uid, trip);
    final rows = await txn.query(
      'photo_sets',
      where: 'owner_id=? AND trip_id=? AND stage=? AND is_current=1',
      whereArgs: [uid, trip, stage.name],
    );
    if (rows.isEmpty) {
      final photo = await _PhotoStore._current(txn, uid, trip, stage);
      return BundlePhotoSet(
        ownerId: uid,
        tripId: trip,
        stage: stage,
        legacyPhoto: photo,
        photos: photo == null ? [] : [photo],
      );
    }
    final row = rows.single;
    final members = await txn.query(
      'photo_set_members',
      where: 'set_id=?',
      whereArgs: [row['set_id']],
      orderBy: 'position',
    );
    if (members.length != row['member_count'] ||
        !members.asMap().entries.every((e) => e.value['position'] == e.key)) {
      throw const AnalysisFailure('INVALID_INPUT');
    }
    final photos = [
      for (final m in members)
        _parsePhoto({
          ...m,
          'owner_id': uid,
          'trip_id': trip,
          'stage': stage.name,
        }),
    ];
    _validatePhotos(
      BundlePhotoSet(ownerId: uid, tripId: trip, stage: stage, photos: []),
      photos,
    );
    return BundlePhotoSet(
      ownerId: uid,
      tripId: trip,
      stage: stage,
      setId: row['set_id'] as String,
      photos: photos,
      confirmedAtUtcMs: row['confirmed_at_utc_ms'] as int,
      utcOffsetMinutes: row['utc_offset_minutes'] as int,
    );
  }

  Future<BundlePhotoSet> publish(
    BundlePhotoSet expected,
    String key,
    List<StagePhoto> photos,
    bool Function() current,
  ) async {
    final frozenPhotos = List<StagePhoto>.unmodifiable(photos);
    _PhotoStore._validateToken(key);
    _validatePhotos(expected, frozenPhotos);
    final payload = jsonEncode([
      expected.contextKey,
      frozenPhotos.map(_photoJson).toList(),
    ]);
    return db.transaction((txn) async {
      _guard(current);
      await SqliteTripRepository._checkTrip(
        txn,
        expected.ownerId,
        expected.tripId,
      );
      final receipts = await txn.query(
        'photo_sets',
        where: 'owner_id=? AND edit_key=?',
        whereArgs: [expected.ownerId, key],
      );
      if (receipts.isNotEmpty) {
        final r = receipts.single;
        if (r['edit_payload_key'] != payload ||
            r['trip_id'] != expected.tripId ||
            r['stage'] != expected.stage.name) {
          throw const AnalysisFailure('RECEIPT_MISMATCH');
        }
        _guard(current);
        return _parseSet(r['result_snapshot_json'] as String);
      }
      final actual = await _get(
        txn,
        expected.ownerId,
        expected.tripId,
        expected.stage,
      );
      if (actual.contextKey != expected.contextKey) {
        throw const AnalysisFailure('STALE_CONTEXT');
      }
      final oldPending = await txn.query('pending_photo_request');
      if (oldPending.isNotEmpty) throw const AnalysisFailure('BUSY');
      final same =
          jsonEncode(actual.photos.map(_photoJson).toList()) ==
          jsonEncode(frozenPhotos.map(_photoJson).toList());
      // Explicitly confirming no photos converts a legacy no-photo stage to an empty set.
      final noop = same && (!actual.isLegacy || frozenPhotos.isNotEmpty);
      final now = DateTime.now();
      final result = noop
          ? actual
          : BundlePhotoSet(
              ownerId: expected.ownerId,
              tripId: expected.tripId,
              stage: expected.stage,
              setId: key,
              photos: frozenPhotos,
              confirmedAtUtcMs: now.toUtc().millisecondsSinceEpoch,
              utcOffsetMinutes: now.timeZoneOffset.inMinutes,
            );
      if (!noop) {
        await txn.update(
          'photo_sets',
          {'is_current': 0},
          where: 'owner_id=? AND trip_id=? AND stage=? AND is_current=1',
          whereArgs: [expected.ownerId, expected.tripId, expected.stage.name],
        );
      }
      await txn.insert('photo_sets', {
        'set_id': key,
        'owner_id': expected.ownerId,
        'trip_id': expected.tripId,
        'stage': expected.stage.name,
        'is_current': noop ? 0 : 1,
        'is_noop': noop ? 1 : 0,
        'confirmed_at_utc_ms': _now,
        'utc_offset_minutes': now.timeZoneOffset.inMinutes,
        'member_count': noop ? 0 : frozenPhotos.length,
        'edit_key': key,
        'edit_payload_key': payload,
        'result_snapshot_json': jsonEncode(_setJson(result)),
      });
      if (!noop) {
        for (var i = 0; i < frozenPhotos.length; i++) {
          final values = _photoJson(frozenPhotos[i])
            ..remove('owner_id')
            ..remove('trip_id')
            ..remove('stage');
          await txn.insert('photo_set_members', {
            'set_id': key,
            'position': i,
            'slot': 'P${i + 1}',
            ...values,
          });
        }
        await txn.delete(
          'stage_photos',
          where: 'owner_id=? AND trip_id=? AND stage=?',
          whereArgs: [expected.ownerId, expected.tripId, expected.stage.name],
        );
      }
      await txn.delete(
        'pending_photo_set_request',
        where: 'owner_id=? AND edit_key=?',
        whereArgs: [expected.ownerId, key],
      );
      _guard(current);
      return result;
    });
  }

  static PendingPhotoSetRequest _pendingFromRow(Map<String, Object?> r) =>
      PendingPhotoSetRequest(
        expected: _parseSet(r['expected_snapshot_json'] as String),
        editKey: r['edit_key'] as String,
        startedAtUtcMs: r['started_at_utc_ms'] as int,
        state: PendingPhotoSetState.values.byName(r['state'] as String),
        launchToken: r['launch_token'] as String?,
        photos: (jsonDecode(r['manifest_json'] as String) as List)
            .map(_parsePhoto)
            .toList(),
      );
  Future<PendingPhotoSetRequest?> pending() => db.transaction((txn) async {
    final rows = await txn.query('pending_photo_set_request');
    if (rows.isEmpty) return null;
    final p = _pendingFromRow(rows.single);
    await SqliteTripRepository._checkTrip(txn, p.ownerId, p.tripId);
    _validatePhotos(p.expected, p.photos);
    return p;
  });
  Future<void> savePending(
    PendingPhotoSetRequest p,
    bool Function() current,
  ) async {
    _PhotoStore._validateToken(p.editKey);
    if (p.launchToken != null) _PhotoStore._validateToken(p.launchToken!);
    _validatePhotos(p.expected, p.photos);
    await db.transaction((txn) async {
      _guard(current);
      final set = await _get(txn, p.ownerId, p.tripId, p.stage);
      if (set.contextKey != p.expected.contextKey) {
        throw const AnalysisFailure('STALE_CONTEXT');
      }
      if ((await txn.query('pending_photo_request')).isNotEmpty) {
        throw const AnalysisFailure('BUSY');
      }
      final old = await txn.query('pending_photo_set_request');
      if (old.isNotEmpty &&
          (old.single['owner_id'] != p.ownerId ||
              old.single['edit_key'] != p.editKey)) {
        throw const AnalysisFailure('BUSY');
      }
      final values = {
        'singleton_id': 1,
        'edit_key': p.editKey,
        'owner_id': p.ownerId,
        'trip_id': p.tripId,
        'stage': p.stage.name,
        'expected_snapshot_json': jsonEncode(_setJson(p.expected)),
        'manifest_json': jsonEncode(p.photos.map(_photoJson).toList()),
        'state': p.state.name,
        'launch_token': p.launchToken,
        'started_at_utc_ms': p.startedAtUtcMs,
      };
      if (old.isEmpty) {
        await txn.insert('pending_photo_set_request', values);
      } else {
        await txn.update(
          'pending_photo_set_request',
          values,
          where: 'singleton_id=1',
        );
      }
      _guard(current);
    });
  }

  Future<void> cancelPending(String uid, String key) =>
      db.transaction((txn) async {
        SqliteTripRepository._validateOwner(uid);
        final rows = await txn.query(
          'pending_photo_set_request',
          where: 'edit_key=?',
          whereArgs: [key],
        );
        if (rows.isEmpty) return;
        if (rows.single['owner_id'] != uid) throw const TripAccessException();
        await txn.delete(
          'pending_photo_set_request',
          where: 'edit_key=? AND owner_id=?',
          whereArgs: [key, uid],
        );
      });
  Future<Set<String>> protectedIds() => db.transaction((txn) async {
    final ids = <String>{};
    final sets = await txn.query('photo_sets', where: 'is_current=1');
    for (final s in sets) {
      final current = await _get(
        txn,
        s['owner_id'] as String,
        s['trip_id'] as int,
        ChecklistStage.values.byName(s['stage'] as String),
      );
      ids.addAll(current.photos.map((p) => p.id));
    }
    for (final r in await txn.query('pending_photo_set_request')) {
      final p = _pendingFromRow(r);
      await SqliteTripRepository._checkTrip(txn, p.ownerId, p.tripId);
      _validatePhotos(p.expected, p.photos);
      ids.addAll(p.photos.map((p) => p.id));
      ids.addAll(p.expected.photos.map((p) => p.id));
    }
    return ids;
  });
  Future<List<AnalysisMapping>> _mappings(
    DatabaseExecutor txn,
    String uid,
    int trip,
    ChecklistStage stage,
  ) async {
    final context = await _AnalysisStore(db)._context(txn, uid, trip, stage);
    return context.mappings;
  }

  static String _mappingJson(List<AnalysisMapping> mappings) => jsonEncode([
    for (final m in mappings) [m.itemId, m.kind?.key, m.revision],
  ]);
  static String _input(
    BundlePhotoSet set,
    List<AnalysisMapping> mappings,
    BundlePurpose purpose,
  ) => jsonEncode([
    set.contextKey,
    purpose.name,
    analysisCatalogVersion,
    _mappingJson(mappings),
  ]);
  BundleAnalysisRequest _request(Map<String, Object?> r) => _decodeStored(
    () => BundleAnalysisRequest(
      id: r['id'] as int,
      set: _parseSet(r['snapshot_json'] as String),
      requestId: r['request_id'] as String,
      inputKey: r['input_key'] as String,
      purpose: BundlePurpose.values.byName(r['purpose'] as String),
      mappings: [
        for (final m in jsonDecode(r['mappings_json'] as String) as List)
          AnalysisMapping(
            m[0] as int,
            AnalysisKind.fromKey(m[1] as String?),
            m[2] as int,
          ),
      ],
      kinds: [
        for (final k in jsonDecode(r['kinds_json'] as String) as List)
          AnalysisKind.fromKey(k as String)!,
      ],
      catalogVersion: r['catalog_version'] as String,
      model: r['configured_model'] as String,
    ),
  );
  Future<BundleAnalysisRequest> begin(
    String uid,
    int trip,
    ChecklistStage stage,
    String key,
    BundlePurpose purpose,
  ) => db.transaction((txn) async {
    if (key.trim().isEmpty ||
        (purpose == BundlePurpose.discovery &&
            stage != ChecklistStage.departure)) {
      throw const AnalysisFailure('INVALID_INPUT');
    }
    final set = await _get(txn, uid, trip, stage);
    if (set.isLegacy || set.photos.isEmpty) {
      throw const AnalysisFailure('NO_PHOTO');
    }
    final mappings = await _mappings(txn, uid, trip, stage);
    final kinds = purpose == BundlePurpose.discovery
        ? AnalysisKind.values
        : orderedKinds(mappings.map((m) => m.kind).whereType<AnalysisKind>());
    if (kinds.isEmpty) throw const AnalysisFailure('NO_KINDS');
    final input = _input(set, mappings, purpose);
    final old = await txn.query(
      'bundle_analyses',
      where: 'owner_id=? AND request_id=?',
      whereArgs: [uid, key],
    );
    if (old.isNotEmpty) {
      if (old.single['input_key'] != input ||
          old.single['trip_id'] != trip ||
          old.single['stage'] != stage.name ||
          old.single['purpose'] != purpose.name) {
        throw const AnalysisFailure('STALE_CONTEXT');
      }
      return _request(old.single);
    }
    final values = <String, Object?>{
      'owner_id': uid,
      'trip_id': trip,
      'stage': stage.name,
      'set_id': set.setId,
      'purpose': purpose.name,
      'request_id': key,
      'input_key': input,
      'snapshot_json': jsonEncode(_setJson(set)),
      'kinds_json': jsonEncode(kinds.map((k) => k.key).toList()),
      'mappings_json': _mappingJson(mappings),
      'catalog_version': analysisCatalogVersion,
      'configured_model': analysisModel,
      'prompt_version': bundlePromptVersion,
      'schema_version': 2,
      'aggregation_version': bundleAggregationVersion,
      'state': 'pending',
      'requested_at_utc_ms': _now,
    };
    final id = await txn.insert('bundle_analyses', values);
    if (purpose == BundlePurpose.comparison) {
      for (final m in mappings.where((m) => m.kind != null)) {
        await txn.insert('bundle_analysis_items', {
          'analysis_id': id,
          'source_item_id': m.itemId,
          'type_key': m.kind!.key,
          'mapping_revision': m.revision,
          'role': 'comparison',
        });
      }
    }
    return _request({...values, 'id': id});
  });
  Future<List<Map<String, Object?>>> _headers(
    DatabaseExecutor txn,
    BundlePhotoSet set,
    BundlePurpose purpose,
  ) => txn.query(
    'bundle_analyses',
    where: 'owner_id=? AND trip_id=? AND stage=? AND set_id=? AND purpose=? AND catalog_version=?',
    whereArgs: [
      set.ownerId,
      set.tripId,
      set.stage.name,
      set.setId ?? '',
      purpose.name,
      analysisCatalogVersion,
    ],
    orderBy: 'id DESC',
  );
  Future<void> _checkRequest(
    DatabaseExecutor txn,
    BundleAnalysisRequest request, {
    bool checkCurrentMappings = true,
  }) async {
    if (!checkCurrentMappings && request.purpose != BundlePurpose.discovery) {
      throw const AnalysisFailure('STALE_CONTEXT');
    }
    final set = await _get(txn, request.ownerId, request.tripId, request.stage);
    final mappings = await _mappings(
      txn,
      request.ownerId,
      request.tripId,
      request.stage,
    );
    if (set.contextKey != request.set.contextKey ||
        (checkCurrentMappings &&
            _input(set, mappings, request.purpose) != request.inputKey) ||
        request.catalogVersion != analysisCatalogVersion) {
      throw const AnalysisFailure('STALE_CONTEXT');
    }
    final headers = await _headers(txn, set, request.purpose);
    final latest = checkCurrentMappings
        ? headers.firstOrNull
        : _discoverySource(headers);
    if (latest == null ||
        latest['id'] != request.id ||
        latest['request_id'] != request.requestId ||
        latest['input_key'] != request.inputKey ||
        latest['snapshot_json'] != jsonEncode(_setJson(request.set)) ||
        latest['mappings_json'] != _mappingJson(request.mappings) ||
        latest['kinds_json'] !=
            jsonEncode(request.kinds.map((k) => k.key).toList()) ||
        latest['configured_model'] != request.model) {
      throw const AnalysisFailure('STALE_CONTEXT');
    }
  }

  Future<void> publishAnalysis(
    BundleAnalysisRequest request,
    BundleAnalysisResponse response,
    bool Function() current,
  ) => db.transaction((txn) async {
    _guard(current);
    response.requireInput(request.set.slots, request.kinds);
    await _checkRequest(txn, request);
    final rows = await txn.query(
      'bundle_analyses',
      where: 'id=? AND owner_id=?',
      whereArgs: [request.id, request.ownerId],
    );
    if (rows.single['state'] == 'succeeded') {
      _guard(current);
      return;
    }
    if (rows.single['state'] != 'pending') {
      throw const AnalysisFailure('STALE_CONTEXT');
    }
    for (var i = 0; i < request.set.photos.length; i++) {
      final slot = 'P${i + 1}';
      for (final kind in request.kinds) {
        final finding = response.photoFindings[slot]![kind]!;
        await txn.insert('bundle_photo_findings', {
          'analysis_id': request.id,
          'slot': slot,
          'photo_id': request.set.photos[i].id,
          'type_key': kind.key,
          'original_verdict': finding.verdict.key,
          'original_reason': finding.reason,
        });
      }
    }
    if (request.purpose == BundlePurpose.comparison) {
      for (final m in request.mappings.where((m) => m.kind != null)) {
        final count = await txn.update(
          'bundle_analysis_items',
          {'original_verdict': response.aggregate(m.kind!).key},
          where: 'analysis_id=? AND source_item_id=? AND type_key=? AND mapping_revision=?',
          whereArgs: [request.id, m.itemId, m.kind!.key, m.revision],
        );
        if (count != 1) throw const AnalysisFailure('STALE_CONTEXT');
      }
    }
    await txn.update(
      'bundle_analyses',
      {
        'state': 'succeeded',
        'completed_at_utc_ms': _now,
        'model_version': response.modelVersion,
        'response_id': response.responseId,
      },
      where: 'id=?',
      whereArgs: [request.id],
    );
    _guard(current);
  });
  Future<void> finish(
    String uid,
    String requestId,
    AnalysisRunState state,
    String? code,
  ) async {
    SqliteTripRepository._validateOwner(uid);
    if (state == AnalysisRunState.pending ||
        state == AnalysisRunState.succeeded) {
      throw const AnalysisFailure('INVALID_INPUT');
    }
    await db.update(
      'bundle_analyses',
      {'state': state.name, 'failure_code': code ?? state.name.toUpperCase()},
      where: "owner_id=? AND request_id=? AND state='pending'",
      whereArgs: [uid, requestId],
    );
  }

  Future<void> interrupt(String uid) async {
    SqliteTripRepository._validateOwner(uid);
    await db.update(
      'bundle_analyses',
      {'state': 'interrupted', 'failure_code': 'INTERRUPTED'},
      where: "owner_id=? AND state='pending'",
      whereArgs: [uid],
    );
  }

  Future<BundleAnalysisResponse> _response(
    DatabaseExecutor txn,
    BundleAnalysisRequest request,
  ) => _decodeStoredAsync(() async {
    final rows = await txn.query(
      'bundle_photo_findings',
      where: 'analysis_id=?',
      whereArgs: [request.id],
      orderBy: 'slot,type_key',
    );
    final result = <String, Map<AnalysisKind, AnalysisFinding>>{};
    for (final row in rows) {
      final slot = row['slot'] as String;
      final index = request.set.slots.indexOf(slot);
      if (index < 0 || row['photo_id'] != request.set.photos[index].id) {
        throw const AnalysisFailure('INVALID_AI_RESPONSE');
      }
      (result[slot] ??= {})[AnalysisKind.fromKey(
        row['type_key'] as String,
      )!] = AnalysisFinding(
        AnalysisVerdict.fromKey(row['original_verdict'] as String),
        row['original_reason'] as String,
      );
    }
    final response = BundleAnalysisResponse(result);
    response.requireInput(request.set.slots, request.kinds);
    return response;
  });

  Future<BundleAnalysisOverview> overview(
    String uid,
    int trip,
    ChecklistStage stage,
  ) => db.transaction((txn) => _overview(txn, uid, trip, stage));
  Future<BundleAnalysisOverview> _overview(
    DatabaseExecutor txn,
    String uid,
    int trip,
    ChecklistStage stage,
  ) => _decodeStoredAsync(() async {
    final set = await _get(txn, uid, trip, stage);
    final mappings = await _mappings(txn, uid, trip, stage);
    final comparisons = await _headers(txn, set, BundlePurpose.comparison),
        discoveries = await _headers(txn, set, BundlePurpose.discovery);
    final results = <int, BundleItemResult>{};
    // Only the latest successful comparison is authoritative; discovery fallback is item-origin specific.
    final successes = comparisons.where((r) => r['state'] == 'succeeded');
    final headers = <Map<String, Object?>>[
      if (successes.isNotEmpty) successes.first,
      ...discoveries.where(
        (r) => r['state'] == 'succeeded' && r['apply_payload_key'] != null,
      ),
    ];
    for (final header in headers) {
      final request = _request(header);
      final response = await _response(txn, request);
      final items = await txn.query(
        'bundle_analysis_items',
        where: 'analysis_id=?',
        whereArgs: [request.id],
      );
      for (final row in items) {
        final itemId = row['source_item_id'] as int;
        final mapping = mappings.where((m) => m.itemId == itemId);
        if (results.containsKey(itemId) ||
            mapping.isEmpty ||
            mapping.single.kind?.key != row['type_key'] ||
            mapping.single.revision != row['mapping_revision'] ||
            row['original_verdict'] == null) {
          continue;
        }
        final kind = mapping.single.kind!;
        results[itemId] = BundleItemResult(
          analysisId: request.id,
          itemId: itemId,
          setId: set.setId!,
          purpose: request.purpose,
          kind: kind,
          revision: mapping.single.revision,
          original: AnalysisVerdict.fromKey(row['original_verdict'] as String),
          override: row['user_verdict'] == null
              ? null
              : AnalysisVerdict.fromKey(row['user_verdict'] as String),
          userUpdatedAtUtcMs: row['user_updated_at_utc_ms'] as int?,
          completedAtUtcMs: header['completed_at_utc_ms'] as int,
          model: request.model,
          catalogVersion: request.catalogVersion,
          promptVersion: header['prompt_version'] as String,
          aggregationVersion: header['aggregation_version'] as String,
          findings: [
            for (var i = 0; i < set.photos.length; i++)
              BundlePhotoFinding(
                slot: 'P${i + 1}',
                photoId: set.photos[i].id,
                kind: kind,
                finding: response.photoFindings['P${i + 1}']![kind]!,
              ),
          ],
        );
      }
    }
    return BundleAnalysisOverview(
      set: set,
      mappings: mappings,
      results: results,
      latestState: comparisons.isEmpty
          ? null
          : AnalysisRunState.values.byName(
              comparisons.first['state'] as String,
            ),
      latestRequestId: comparisons.isEmpty
          ? null
          : comparisons.first['request_id'] as String,
      latestFailureCode: comparisons.isEmpty
          ? null
          : comparisons.first['failure_code'] as String?,
      discoveryState: discoveries.isEmpty
          ? null
          : AnalysisRunState.values.byName(
              discoveries.first['state'] as String,
            ),
      discoveryRequestId: discoveries.isEmpty
          ? null
          : discoveries.first['request_id'] as String,
    );
  }, allowBusiness: true);

  Future<void> setVerdict(
    String uid,
    int trip,
    ChecklistStage stage,
    BundleItemResult expected,
    AnalysisVerdict? value,
    bool Function() current,
  ) => db.transaction((txn) async {
    _guard(current);
    final overview = await _overview(txn, uid, trip, stage);
    final result = overview.results[expected.itemId];
    if (overview.latestState == AnalysisRunState.pending ||
        overview.discoveryState == AnalysisRunState.pending ||
        result == null ||
        result.analysisId != expected.analysisId ||
        result.purpose != expected.purpose ||
        result.setId != expected.setId ||
        result.kind != expected.kind ||
        result.revision != expected.revision) {
      throw const AnalysisFailure('STALE_CONTEXT');
    }
    final effective = value == result.original ? null : value;
    final count = await txn.update(
      'bundle_analysis_items',
      {
        'user_verdict': effective?.key,
        'user_updated_at_utc_ms': effective == null ? null : _now,
      },
      where: 'analysis_id=? AND source_item_id=?',
      whereArgs: [result.analysisId, result.itemId],
    );
    if (count != 1) throw const AnalysisFailure('STALE_CONTEXT');
    _guard(current);
  });
  Future<List<DiscoveryExistingItem>> _existing(
    DatabaseExecutor txn,
    String uid,
    int trip,
  ) async {
    final rows = await txn.rawQuery(
      'SELECT p.id,p.name,m.type_key,m.mapping_revision FROM packing_items p LEFT JOIN packing_item_ai_types m ON m.item_id=p.id AND m.owner_id=? AND m.trip_id=p.trip_id WHERE p.trip_id=? ORDER BY p.id',
      [uid, trip],
    );
    return [
      for (final r in rows)
        DiscoveryExistingItem(
          itemId: r['id'] as int,
          name: r['name'] as String,
          kind: AnalysisKind.fromKey(r['type_key'] as String?),
          revision: r['mapping_revision'] as int? ?? 0,
        ),
    ];
  }

  static Map<String, Object?>? _discoverySource(
    List<Map<String, Object?>> headers,
  ) {
    if (headers.isEmpty || headers.first['state'] == 'pending') return null;
    // A failed/cancelled attempt cannot hide a valid previous success. Choose
    // the newest success even if applied, so older unused batches never revive.
    return headers.where((row) => row['state'] == 'succeeded').firstOrNull;
  }

  Future<BundleDiscoveryReview?> review(String uid, int trip) =>
      db.transaction((txn) async {
        final set = await _get(txn, uid, trip, ChecklistStage.departure);
        final headers = await _headers(txn, set, BundlePurpose.discovery);
        final source = _discoverySource(headers);
        if (source == null || source['apply_payload_key'] != null) {
          return null;
        }
        final request = _request(source);
        return BundleDiscoveryReview(
          request: request,
          response: await _response(txn, request),
          existingItems: await _existing(txn, uid, trip),
        );
      });
  Future<DiscoveryReceipt> _receipt(DatabaseExecutor txn, int id) async {
    final rows = await txn.query(
      'bundle_analysis_items',
      where: "analysis_id=? AND role='discovered'",
      whereArgs: [id],
    );
    return DiscoveryReceipt(
      batchId: id,
      itemIds: {
        for (final row in rows)
          AnalysisKind.fromKey(row['type_key'] as String)!:
              row['source_item_id'] as int,
      },
    );
  }

  Future<DiscoveryReceipt> apply(
    BundleDiscoveryReview review,
    List<BundleDiscoveryChoice> choices,
    bool Function() current,
  ) async {
    final selected = choices.where((c) => c.selected).toList();
    if (selected.any((c) => !c.quantityConfirmed)) {
      throw const AnalysisFailure('QUANTITY_CONFIRMATION_REQUIRED');
    }
    final key = discoveryPayloadKey(choices);
    final request = review.request;
    return db.transaction((txn) async {
      _guard(current);
      await SqliteTripRepository._checkTrip(
        txn,
        request.ownerId,
        request.tripId,
      );
      final rows = await txn.query(
        'bundle_analyses',
        where: 'id=? AND owner_id=?',
        whereArgs: [request.id, request.ownerId],
      );
      if (rows.isEmpty) throw const AnalysisFailure('STALE_CONTEXT');
      final header = rows.single;
      if (header['apply_payload_key'] != null) {
        if (header['apply_payload_key'] != key) {
          throw const AnalysisFailure('RECEIPT_MISMATCH');
        }
        final receipt = await _receipt(txn, request.id);
        _guard(current);
        return receipt;
      }
      if (request.purpose != BundlePurpose.discovery ||
          header['purpose'] != 'discovery' ||
          header['state'] != 'succeeded') {
        throw const AnalysisFailure('STALE_CONTEXT');
      }
      // Saved discovery findings depend on this set and candidate kinds. The
      // fresh collision review below guards later item CRUD without another AI
      // request; publishing an in-flight response keeps the strict snapshot.
      await _checkRequest(txn, request, checkCurrentMappings: false);
      final response = await _response(txn, request);
      final existing = await _existing(txn, request.ownerId, request.tripId);
      String collisionKey(
        List<DiscoveryExistingItem> items,
        BundleDiscoveryChoice c,
      ) => jsonEncode([
        for (final e in items.where(
          (e) => e.kind == c.kind || e.name.trim() == c.name.trim(),
        ))
          [e.itemId, e.name.trim(), e.kind?.key, e.revision],
      ]);
      if (selected.any(
        (c) =>
            collisionKey(review.existingItems, c) != collisionKey(existing, c),
      )) {
        throw const AnalysisFailure('STALE_CONTEXT');
      }
      for (final choice in selected) {
        if (!request.kinds.contains(choice.kind) ||
            response.aggregate(choice.kind) == AnalysisVerdict.notSeen) {
          throw const AnalysisFailure('INVALID_INPUT');
        }
        final duplicate =
            existing.any(
              (e) =>
                  e.kind == choice.kind || e.name.trim() == choice.name.trim(),
            ) ||
            selected.any(
              (other) =>
                  !identical(choice, other) &&
                  other.name.trim() == choice.name.trim(),
            );
        if (duplicate && !choice.allowDuplicate) {
          throw const AnalysisFailure('DUPLICATE_CONFIRMATION_REQUIRED');
        }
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
        await txn.insert('bundle_analysis_items', {
          'analysis_id': request.id,
          'source_item_id': id,
          'type_key': choice.kind.key,
          'mapping_revision': 1,
          'role': 'discovered',
          'original_verdict': response.aggregate(choice.kind).key,
        });
      }
      await txn.update(
        'bundle_analyses',
        {'apply_payload_key': key, 'applied_at_utc_ms': _now},
        where: 'id=?',
        whereArgs: [request.id],
      );
      final receipt = await _receipt(txn, request.id);
      _guard(current);
      return receipt;
    });
  }
}
