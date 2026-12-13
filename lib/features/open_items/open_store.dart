part of '../trips/trip_repository.dart';

class _OpenStore {
  _OpenStore(this.db);
  final Database db;
  static int get _now => DateTime.now().toUtc().millisecondsSinceEpoch;
  static void _guard(bool Function() current) {
    if (!current()) throw const AnalysisFailure('STALE_CONTEXT');
  }

  static String _norm(String value) =>
      value.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
  static String _text(String value, int max, {bool required = false}) {
    final result = value.trim();
    if ((required && result.isEmpty) ||
        result.runes.length > max ||
        RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]').hasMatch(result)) {
      throw const AnalysisFailure('INVALID_INPUT');
    }
    return result;
  }

  static Future<void> create(DatabaseExecutor db) async {
    await db.execute(
      '''CREATE TABLE open_item_profiles (
      item_id INTEGER PRIMARY KEY REFERENCES packing_items(id) ON DELETE CASCADE,
      owner_id TEXT NOT NULL,trip_id INTEGER NOT NULL REFERENCES trips(id) ON DELETE CASCADE,
      comparison_name TEXT NOT NULL CHECK(length(trim(comparison_name))>0 AND length(comparison_name)<=80),
      hint TEXT NOT NULL DEFAULT '' CHECK(length(hint)<=160),profile_revision INTEGER NOT NULL CHECK(profile_revision>0),
      departure_context_revision INTEGER NOT NULL CHECK(departure_context_revision>0),return_context_revision INTEGER NOT NULL CHECK(return_context_revision>0),source TEXT NOT NULL)''',
    );
    await db.execute(
      'CREATE INDEX open_profiles_by_trip ON open_item_profiles(owner_id,trip_id,item_id)',
    );
    await db.execute(
      '''CREATE TABLE open_analysis_runs (
      id INTEGER PRIMARY KEY AUTOINCREMENT,owner_id TEXT NOT NULL,trip_id INTEGER NOT NULL REFERENCES trips(id) ON DELETE CASCADE,
      stage TEXT NOT NULL CHECK(stage IN ('departure','returning')),purpose TEXT NOT NULL CHECK(purpose IN ('comparison','discovery')),
      request_id TEXT NOT NULL,input_key TEXT NOT NULL,photo_context_key TEXT NOT NULL,full_context_key TEXT NOT NULL,snapshot_json TEXT NOT NULL,
      configured_model TEXT NOT NULL,prompt_version TEXT NOT NULL,schema_version INTEGER NOT NULL CHECK(schema_version=3),aggregation_version TEXT NOT NULL,
      state TEXT NOT NULL CHECK(state IN ('pending','succeeded','failed','cancelled','interrupted','discarded')),requested_at_utc_ms INTEGER NOT NULL,completed_at_utc_ms INTEGER,
      failure_code TEXT,model_version TEXT,response_id TEXT,apply_payload_key TEXT,applied_at_utc_ms INTEGER,UNIQUE(owner_id,request_id))''',
    );
    await db.execute(
      'CREATE INDEX open_runs_by_context ON open_analysis_runs(owner_id,trip_id,stage,id DESC)',
    );
    await db.execute(
      '''CREATE TABLE open_analysis_subjects (
      analysis_id INTEGER NOT NULL REFERENCES open_analysis_runs(id) ON DELETE CASCADE,subject_key TEXT NOT NULL,source_item_id INTEGER,
      comparison_name TEXT NOT NULL,hint TEXT NOT NULL,profile_revision INTEGER NOT NULL,context_revision INTEGER NOT NULL,
      indistinguishable INTEGER NOT NULL CHECK(indistinguishable IN (0,1)),PRIMARY KEY(analysis_id,subject_key))''',
    );
    await db.execute(
      '''CREATE TABLE open_photo_findings (
      analysis_id INTEGER NOT NULL,subject_key TEXT NOT NULL,slot TEXT NOT NULL CHECK(slot IN ('P1','P2','P3')),photo_id TEXT NOT NULL,
      original_verdict TEXT NOT NULL CHECK(original_verdict IN ('seen','not_seen','uncertain')),original_reason TEXT NOT NULL CHECK(length(trim(original_reason))>0 AND length(original_reason)<=120),
      PRIMARY KEY(analysis_id,subject_key,slot),FOREIGN KEY(analysis_id,subject_key) REFERENCES open_analysis_subjects(analysis_id,subject_key) ON DELETE CASCADE)''',
    );
    await db.execute(
      '''CREATE TABLE open_analysis_item_results (
      analysis_id INTEGER NOT NULL,source_item_id INTEGER NOT NULL,subject_key TEXT NOT NULL,
      comparison_name TEXT NOT NULL,hint TEXT NOT NULL,profile_revision INTEGER NOT NULL,context_revision INTEGER NOT NULL,
      original_verdict TEXT NOT NULL CHECK(original_verdict IN ('seen','not_seen','uncertain')),user_verdict TEXT CHECK(user_verdict IS NULL OR user_verdict IN ('seen','not_seen','uncertain')),user_updated_at_utc_ms INTEGER,
      PRIMARY KEY(analysis_id,source_item_id),FOREIGN KEY(analysis_id,subject_key) REFERENCES open_analysis_subjects(analysis_id,subject_key) ON DELETE CASCADE)''',
    );
  }

  OpenProfile _profile(Map<String, Object?> r) => _decodeStored(
    () => OpenProfile(
      itemId: r['item_id'] as int,
      comparisonName: r['comparison_name'] as String,
      hint: r['hint'] as String,
      revision: r['profile_revision'] as int,
      departureContextRevision: r['departure_context_revision'] as int,
      returnContextRevision: r['return_context_revision'] as int,
      source: r['source'] as String,
    ),
  );
  Future<List<OpenProfile>> _profiles(
    DatabaseExecutor txn,
    String uid,
    int trip,
    ChecklistStage stage,
  ) async {
    await SqliteTripRepository._checkTrip(txn, uid, trip);
    final rows = await txn.rawQuery(
      'SELECT o.* FROM open_item_profiles o JOIN packing_items p ON p.id=o.item_id AND p.trip_id=o.trip_id WHERE o.owner_id=? AND o.trip_id=? AND ${stage == ChecklistStage.departure ? 'p.is_return_only=0' : 'p.return_target=1'} ORDER BY o.item_id',
      [uid, trip],
    );
    return rows.map(_profile).toList();
  }

  Future<List<OpenProfile>> profiles(
    String uid,
    int trip,
    ChecklistStage stage,
  ) => db.transaction((txn) => _profiles(txn, uid, trip, stage));
  static String _contextKey(List<OpenProfile> ps, ChecklistStage stage) =>
      jsonEncode([
        for (final p in ps)
          [
            p.itemId,
            p.comparisonName,
            p.hint,
            p.revision,
            p.contextRevisionFor(stage),
          ],
      ]);
  Future<Map<ChecklistStage, List<OpenProfile>>> capture(
    DatabaseExecutor txn,
    String uid,
    int trip,
  ) async => {
    for (final s in ChecklistStage.values)
      s: await _profiles(txn, uid, trip, s),
  };
  static String _groupKey(OpenProfile p, List<OpenProfile> ps) => jsonEncode([
    for (final q in ps.where(
      (q) => _norm(q.comparisonName) == _norm(p.comparisonName),
    ))
      [q.itemId, q.revision, _norm(q.hint)],
  ]);
  Future<void> changed(
    DatabaseExecutor txn,
    String uid,
    int trip,
    Map<ChecklistStage, List<OpenProfile>> before,
  ) async {
    for (final stage in ChecklistStage.values) {
      final after = await _profiles(txn, uid, trip, stage),
          old = before[stage]!;
      final ids = {...old.map((p) => p.itemId), ...after.map((p) => p.itemId)};
      for (final id in ids) {
        final a = after.where((p) => p.itemId == id).firstOrNull,
            b = old.where((p) => p.itemId == id).firstOrNull;
        if (a == null ||
            b == null ||
            _groupKey(a, after) != _groupKey(b, old)) {
          final column = stage == ChecklistStage.departure
              ? 'departure_context_revision'
              : 'return_context_revision';
          await txn.rawUpdate(
            'UPDATE open_item_profiles SET $column=$column+1 WHERE item_id=? AND owner_id=? AND trip_id=?',
            [id, uid, trip],
          );
        }
      }
    }
  }

  Future<OpenProfile> saveProfile(
    String uid,
    int trip,
    int id,
    String name,
    String hint,
    bool Function() current,
  ) => db.transaction((txn) async {
    _guard(current);
    await SqliteTripRepository._checkTrip(txn, uid, trip);
    await SqliteTripRepository._readItem(txn, trip, id);
    name = _text(name, 80, required: true);
    hint = _text(hint, 160);
    final before = await capture(txn, uid, trip);
    final rows = await txn.query(
      'open_item_profiles',
      where: 'item_id=?',
      whereArgs: [id],
    );
    if (rows.isEmpty) {
      await txn.insert('open_item_profiles', {
        'item_id': id,
        'owner_id': uid,
        'trip_id': trip,
        'comparison_name': name,
        'hint': hint,
        'profile_revision': 1,
        'departure_context_revision': 1,
        'return_context_revision': 1,
        'source': 'manual',
      });
    } else if (rows.single['comparison_name'] != name ||
        rows.single['hint'] != hint) {
      await txn.update(
        'open_item_profiles',
        {
          'comparison_name': name,
          'hint': hint,
          'profile_revision': (rows.single['profile_revision'] as int) + 1,
        },
        where: 'item_id=? AND owner_id=? AND trip_id=?',
        whereArgs: [id, uid, trip],
      );
    }
    await changed(txn, uid, trip, before);
    _guard(current);
    return _profile(
      (await txn.query(
        'open_item_profiles',
        where: 'item_id=? AND owner_id=?',
        whereArgs: [id, uid],
      )).single,
    );
  });
  static Map<String, Object?> _subjectJson(OpenSubject s) => {
    'subject_key': s.key,
    'source_item_id': s.itemId,
    'comparison_name': s.comparisonName,
    'hint': s.hint,
    'profile_revision': s.profileRevision,
    'context_revision': s.contextRevision,
    'indistinguishable': s.indistinguishable ? 1 : 0,
    if (s.suggestedCategory != null)
      'suggested_category': s.suggestedCategory!.name,
  };
  static OpenSubject _subject(Map<String, Object?> r) => _decodeStored(
    () => OpenSubject(
      key: r['subject_key'] as String,
      itemId: r['source_item_id'] as int?,
      comparisonName: r['comparison_name'] as String,
      hint: r['hint'] as String,
      profileRevision: r['profile_revision'] as int,
      contextRevision: r['context_revision'] as int,
      indistinguishable: r['indistinguishable'] == 1,
      suggestedCategory: parseSuggestedPackingCategory(r['suggested_category']),
    ),
  );
  Future<OpenRequest> _request(DatabaseExecutor txn, Map<String, Object?> r) =>
      _decodeStoredAsync(
        () async => OpenRequest(
          id: r['id'] as int,
          set: _BundleStore._parseSet(r['snapshot_json'] as String),
          requestId: r['request_id'] as String,
          inputKey: r['input_key'] as String,
          fullContextKey: r['full_context_key'] as String,
          purpose: BundlePurpose.values.byName(r['purpose'] as String),
          subjects: (await txn.query(
            'open_analysis_subjects',
            where: 'analysis_id=?',
            whereArgs: [r['id']],
            orderBy: 'rowid',
          )).map(_subject).toList(),
          model: r['configured_model'] as String,
          promptVersion: r['prompt_version'] as String,
        ),
      );
  Future<OpenRequest> begin(
    String uid,
    int trip,
    ChecklistStage stage,
    String key,
    BundlePurpose purpose,
    List<int>? itemIds,
    List<OpenProfile>? expectedProfiles,
    String? expectedPhoto,
  ) => db.transaction((txn) async {
    if (key.trim().isEmpty ||
        (purpose == BundlePurpose.discovery &&
            stage != ChecklistStage.departure)) {
      throw const AnalysisFailure('INVALID_INPUT');
    }
    final set = await _BundleStore(db)._get(txn, uid, trip, stage),
        ps = await _profiles(txn, uid, trip, stage);
    if (set.photos.isEmpty) throw const AnalysisFailure('NO_PHOTO');
    if ((expectedPhoto != null && expectedPhoto != set.contextKey) ||
        (expectedProfiles != null &&
            _contextKey(ps, stage) != _contextKey(expectedProfiles, stage))) {
      throw const AnalysisFailure('STALE_CONTEXT');
    }
    final ids = itemIds ?? ps.map((p) => p.itemId).toList();
    if (purpose == BundlePurpose.comparison &&
        (ids.isEmpty ||
            ids.length > openMaximumSubjects ||
            ids.toSet().length != ids.length)) {
      throw const AnalysisFailure('INVALID_INPUT');
    }
    final subjects = purpose == BundlePurpose.comparison
        ? openComparisonSubjects(ps, ids, stage)
        : <OpenSubject>[];
    encodeOpenSubjects(purpose, subjects);
    final full = _contextKey(ps, stage),
        input = jsonEncode([
          set.contextKey,
          purpose.name,
          full,
          subjects.map(_subjectJson).toList(),
        ]);
    final old = await txn.query(
      'open_analysis_runs',
      where: 'owner_id=? AND request_id=?',
      whereArgs: [uid, key],
    );
    if (old.isNotEmpty) {
      if (old.single['input_key'] != input) {
        throw const AnalysisFailure('STALE_CONTEXT');
      }
      return _request(txn, old.single);
    }
    final values = <String, Object?>{
      'owner_id': uid,
      'trip_id': trip,
      'stage': stage.name,
      'purpose': purpose.name,
      'request_id': key,
      'input_key': input,
      'photo_context_key': set.contextKey,
      'full_context_key': full,
      'snapshot_json': jsonEncode(_BundleStore._setJson(set)),
      'configured_model': analysisModel,
      'prompt_version': openPromptVersion,
      'schema_version': 3,
      'aggregation_version': openAggregationVersion,
      'state': 'pending',
      'requested_at_utc_ms': _now,
    };
    final id = await txn.insert('open_analysis_runs', values);
    for (final s in subjects) {
      await txn.insert('open_analysis_subjects', {
        'analysis_id': id,
        ..._subjectJson(s),
      });
    }
    return _request(txn, {...values, 'id': id});
  });
  Future<List<Map<String, Object?>>> _headers(
    DatabaseExecutor txn,
    BundlePhotoSet set,
    BundlePurpose purpose,
  ) => txn.query(
    'open_analysis_runs',
    where: 'owner_id=? AND trip_id=? AND stage=? AND photo_context_key=? AND purpose=?',
    whereArgs: [
      set.ownerId,
      set.tripId,
      set.stage.name,
      set.contextKey,
      purpose.name,
    ],
    orderBy: 'id DESC',
  );
  Future<Map<String, Object?>> _checkRequest(
    DatabaseExecutor txn,
    OpenRequest request, {
    bool discoveryReview = false,
  }) async {
    final set = await _BundleStore(db)
        ._get(txn, request.ownerId, request.tripId, request.stage);
    final ps = await _profiles(
      txn,
      request.ownerId,
      request.tripId,
      request.stage,
    );
    final rows = await txn.query(
      'open_analysis_runs',
      where: 'id=? AND owner_id=?',
      whereArgs: [request.id, request.ownerId],
    );
    if (rows.length != 1 ||
        set.contextKey != request.set.contextKey ||
        rows.single['input_key'] != request.inputKey ||
        rows.single['request_id'] != request.requestId ||
        rows.single['trip_id'] != request.tripId ||
        rows.single['stage'] != request.stage.name ||
        rows.single['purpose'] != request.purpose.name ||
        rows.single['configured_model'] != request.model ||
        rows.single['prompt_version'] != request.promptVersion ||
        rows.single['snapshot_json'] !=
            jsonEncode(_BundleStore._setJson(request.set)) ||
        rows.single['full_context_key'] != request.fullContextKey ||
        _contextKey(ps, request.stage) != request.fullContextKey) {
      throw const AnalysisFailure('STALE_CONTEXT');
    }
    final stored = await _request(txn, rows.single);
    // Discovery subjects are filled by publication, unlike the empty request.
    if (request.purpose == BundlePurpose.comparison &&
        jsonEncode(stored.subjects.map(_subjectJson).toList()) !=
            jsonEncode(request.subjects.map(_subjectJson).toList())) {
      throw const AnalysisFailure('STALE_CONTEXT');
    }
    final headers = await _headers(txn, set, request.purpose);
    final latest = discoveryReview && headers.firstOrNull?['state'] != 'pending'
        ? headers.where((r) => r['state'] == 'succeeded').firstOrNull
        : headers.firstOrNull;
    if (latest == null || latest['id'] != request.id) {
      throw const AnalysisFailure('STALE_CONTEXT');
    }
    return rows.single;
  }

  Future<void> publish(
    OpenRequest request,
    OpenAnalysisResponse response,
    bool Function() current,
  ) => db.transaction((txn) async {
    _guard(current);
    if (response.purpose != request.purpose) {
      throw const AnalysisFailure('INVALID_AI_RESPONSE');
    }
    response.requireInput(request.set.slots, request.subjects);
    final row = await _checkRequest(txn, request);
    if (row['state'] == 'succeeded') {
      _guard(current);
      return;
    }
    if (row['state'] != 'pending') throw const AnalysisFailure('STALE_CONTEXT');
    final subjects = request.purpose == BundlePurpose.discovery
        ? [
            for (final c in response.candidates)
              OpenSubject(
                key: c.key,
                comparisonName: c.name,
                suggestedCategory: c.suggestedCategory,
              ),
          ]
        : request.subjects;
    for (final s in subjects) {
      if (request.purpose == BundlePurpose.discovery) {
        await txn.insert('open_analysis_subjects', {
          'analysis_id': request.id,
          ..._subjectJson(s),
        });
      }
      final findings = request.purpose == BundlePurpose.discovery
          ? response.candidates.singleWhere((c) => c.key == s.key).observations
          : {
              for (final slot in request.set.slots)
                slot: response.photoFindings[slot]![s.key]!,
            };
      for (final entry in findings.entries) {
        await txn.insert('open_photo_findings', {
          'analysis_id': request.id,
          'subject_key': s.key,
          'slot': entry.key,
          'photo_id':
              request.set.photos[request.set.slots.indexOf(entry.key)].id,
          'original_verdict': entry.value.verdict.key,
          'original_reason': entry.value.reason,
          if (entry.value.verdict == AnalysisVerdict.seen &&
              entry.value.box != null)
            'bounding_box': jsonEncode(entry.value.box!.toJson()),
        });
      }
      if (s.itemId != null) {
        await txn.insert('open_analysis_item_results', {
          'analysis_id': request.id,
          'source_item_id': s.itemId,
          'subject_key': s.key,
          'comparison_name': s.comparisonName,
          'hint': s.hint,
          'profile_revision': s.profileRevision,
          'context_revision': s.contextRevision,
          'original_verdict': response
              .aggregate(s.key, indistinguishable: s.indistinguishable)
              .key,
        });
      }
    }
    await txn.update(
      'open_analysis_runs',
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
    String key,
    AnalysisRunState state,
    String? code,
  ) async {
    SqliteTripRepository._validateOwner(uid);
    if (state == AnalysisRunState.pending ||
        state == AnalysisRunState.succeeded) {
      throw const AnalysisFailure('INVALID_INPUT');
    }
    await db.update(
      'open_analysis_runs',
      {'state': state.name, 'failure_code': code ?? state.name.toUpperCase()},
      where: "owner_id=? AND request_id=? AND state='pending'",
      whereArgs: [uid, key],
    );
  }

  Future<void> interrupt(String uid) async {
    SqliteTripRepository._validateOwner(uid);
    await db.update(
      'open_analysis_runs',
      {'state': 'interrupted', 'failure_code': 'INTERRUPTED'},
      where: "owner_id=? AND state='pending'",
      whereArgs: [uid],
    );
  }

  Future<OpenAnalysisResponse> _response(
    DatabaseExecutor txn,
    OpenRequest request,
  ) => _decodeStoredAsync(() async {
    final findings = await txn.query(
      'open_photo_findings',
      where: 'analysis_id=?',
      whereArgs: [request.id],
      orderBy: 'slot',
    );
    final matrix = <String, Map<String, AnalysisFinding>>{};
    final observations = <String, Map<String, AnalysisFinding>>{};
    for (final f in findings) {
      final slot = f['slot'] as String, key = f['subject_key'] as String;
      final index = request.set.slots.indexOf(slot);
      if (index < 0 || request.set.photos[index].id != f['photo_id']) {
        throw const AnalysisFailure('INVALID_AI_RESPONSE');
      }
      final finding = _storedFinding(f);
      (matrix[slot] ??= {})[key] = finding;
      (observations[key] ??= {})[slot] = finding;
    }
    final response = OpenAnalysisResponse(
      purpose: request.purpose,
      candidates: request.purpose == BundlePurpose.discovery
          ? [
              for (final s in request.subjects)
                OpenCandidate(
                  key: s.key,
                  name: s.comparisonName,
                  observations: observations[s.key] ?? {},
                  suggestedCategory: s.suggestedCategory,
                ),
            ]
          : [],
      photoFindings: request.purpose == BundlePurpose.comparison ? matrix : {},
    );
    response.requireInput(
      request.set.slots,
      request.purpose == BundlePurpose.discovery ? [] : request.subjects,
    );
    return response;
  });

  static AnalysisFinding _storedFinding(Map<String, Object?> row) {
    final verdict = AnalysisVerdict.fromKey(row['original_verdict'] as String);
    return AnalysisFinding(
      verdict,
      row['original_reason'] as String,
      box: verdict == AnalysisVerdict.seen
          ? decodeStoredOpenBox(row['bounding_box'])
          : null,
    );
  }

  Future<OpenOverview> overview(String uid, int trip, ChecklistStage stage) =>
      db.transaction((txn) => _overview(txn, uid, trip, stage));
  Future<OpenOverview> _overview(
    DatabaseExecutor txn,
    String uid,
    int trip,
    ChecklistStage stage,
  ) => _decodeStoredAsync(() async {
    final set = await _BundleStore(db)._get(txn, uid, trip, stage),
        ps = await _profiles(txn, uid, trip, stage);
    final comparisons = await _headers(txn, set, BundlePurpose.comparison),
        discoveries = await _headers(txn, set, BundlePurpose.discovery);
    final rows = await txn.rawQuery(
      "SELECT r.*,a.photo_context_key,a.snapshot_json,a.purpose,a.completed_at_utc_ms,a.configured_model,a.prompt_version,a.aggregation_version,s.indistinguishable FROM open_analysis_item_results r JOIN open_analysis_runs a ON a.id=r.analysis_id JOIN open_analysis_subjects s ON s.analysis_id=r.analysis_id AND s.subject_key=r.subject_key WHERE a.owner_id=? AND a.trip_id=? AND a.stage=? AND a.state='succeeded' ORDER BY a.id DESC",
      [uid, trip, stage.name],
    );
    final results = <int, OpenResult>{}, stale = <int, OpenResult>{};
    final analysisPhotos = <int, BundlePhotoSet>{};
    final visited = <int>{};
    for (final r in rows) {
      final id = r['source_item_id'] as int;
      if (!visited.add(id)) continue;
      final p = ps.where((p) => p.itemId == id).firstOrNull;
      if (p == null) continue;
      final invalid =
          r['photo_context_key'] != set.contextKey ||
          r['profile_revision'] != p.revision ||
          r['context_revision'] != p.contextRevisionFor(stage) ||
          r['comparison_name'] != p.comparisonName ||
          r['hint'] != p.hint;
      final fs = await txn.query(
        'open_photo_findings',
        where: 'analysis_id=? AND subject_key=?',
        whereArgs: [r['analysis_id'], r['subject_key']],
        orderBy: 'slot',
      );
      final result = OpenResult(
        analysisId: r['analysis_id'] as int,
        itemId: id,
        subjectKey: r['subject_key'] as String,
        photoContextKey: r['photo_context_key'] as String,
        purpose: BundlePurpose.values.byName(r['purpose'] as String),
        comparisonName: r['comparison_name'] as String,
        hint: r['hint'] as String,
        profileRevision: r['profile_revision'] as int,
        contextRevision: r['context_revision'] as int,
        original: AnalysisVerdict.fromKey(r['original_verdict'] as String),
        override: r['user_verdict'] == null
            ? null
            : AnalysisVerdict.fromKey(r['user_verdict'] as String),
        userUpdatedAtUtcMs: r['user_updated_at_utc_ms'] as int?,
        completedAtUtcMs: r['completed_at_utc_ms'] as int,
        model: r['configured_model'] as String,
        promptVersion: r['prompt_version'] as String,
        aggregationVersion: r['aggregation_version'] as String,
        stale: invalid,
        indistinguishable: r['indistinguishable'] == 1,
        analysisPhotos: analysisPhotos.putIfAbsent(
          r['analysis_id'] as int,
          () => _BundleStore._parseSet(r['snapshot_json'] as String),
        ),
        findings: [
          for (final f in fs)
            OpenPhotoFinding(
              slot: f['slot'] as String,
              photoId: f['photo_id'] as String,
              finding: _storedFinding(f),
            ),
        ],
      );
      (invalid ? stale : results)[id] = result;
    }
    return OpenOverview(
      set: set,
      profiles: ps,
      results: results,
      staleResults: stale,
      latestState: comparisons.isEmpty
          ? null
          : AnalysisRunState.values.byName(
              comparisons.first['state'] as String,
            ),
      latestRequestId: comparisons.firstOrNull?['request_id'] as String?,
      latestFailureCode: comparisons.firstOrNull?['failure_code'] as String?,
      discoveryState: discoveries.isEmpty
          ? null
          : AnalysisRunState.values.byName(
              discoveries.first['state'] as String,
            ),
      discoveryRequestId: discoveries.firstOrNull?['request_id'] as String?,
    );
  }, allowBusiness: true);

  Future<void> setVerdict(
    String uid,
    int trip,
    ChecklistStage stage,
    OpenResult expected,
    AnalysisVerdict? value,
    bool Function() current,
  ) => db.transaction((txn) async {
    _guard(current);
    final view = await _overview(txn, uid, trip, stage),
        r = view.results[expected.itemId];
    if (view.latestState == AnalysisRunState.pending ||
        view.discoveryState == AnalysisRunState.pending ||
        r == null ||
        r.analysisId != expected.analysisId ||
        r.subjectKey != expected.subjectKey ||
        r.purpose != expected.purpose ||
        r.photoContextKey != expected.photoContextKey ||
        r.profileRevision != expected.profileRevision ||
        r.contextRevision != expected.contextRevision ||
        r.override != expected.override ||
        r.userUpdatedAtUtcMs != expected.userUpdatedAtUtcMs) {
      throw const AnalysisFailure('STALE_CONTEXT');
    }
    final override = value == r.original ? null : value;
    await txn.update(
      'open_analysis_item_results',
      {
        'user_verdict': override?.key,
        'user_updated_at_utc_ms': override == null ? null : _now,
      },
      where: 'analysis_id=? AND source_item_id=? AND subject_key=?',
      whereArgs: [r.analysisId, r.itemId, r.subjectKey],
    );
    _guard(current);
  });
  Future<List<OpenExistingItem>> _existing(
    DatabaseExecutor txn,
    String uid,
    int trip,
  ) async => [
    for (final r in await txn.rawQuery(
      'SELECT p.id,p.name,o.comparison_name FROM packing_items p LEFT JOIN open_item_profiles o ON o.item_id=p.id AND o.owner_id=? WHERE p.trip_id=? ORDER BY p.id',
      [uid, trip],
    ))
      OpenExistingItem(
        itemId: r['id'] as int,
        name: r['name'] as String,
        comparisonName: r['comparison_name'] as String?,
      ),
  ];
  Future<OpenReview?> review(String uid, int trip) => db.transaction((
    txn,
  ) async {
    final set = await _BundleStore(db)
            ._get(txn, uid, trip, ChecklistStage.departure),
        headers = await _headers(
          txn,
          await _BundleStore(db)._get(txn, uid, trip, ChecklistStage.departure),
          BundlePurpose.discovery,
        );
    if (set.photos.isEmpty ||
        headers.isEmpty ||
        headers.first['state'] == 'pending') {
      return null;
    }
    final source = headers.where((r) => r['state'] == 'succeeded').firstOrNull;
    if (source == null || source['apply_payload_key'] != null) return null;
    final request = await _request(txn, source);
    return OpenReview(
      request: request,
      response: await _response(txn, request),
      existingItems: await _existing(txn, uid, trip),
    );
  });
  Future<OpenReceipt> apply(
    OpenReview review,
    List<OpenChoice> choices,
    bool Function() current,
  ) async {
    final selected = List<OpenChoice>.of(choices.where((c) => c.selected))
      ..sort((a, b) => a.candidateKey.compareTo(b.candidateKey));
    if (selected.isEmpty ||
        selected.length > 20 ||
        selected.map((c) => c.candidateKey).toSet().length != selected.length) {
      throw const AnalysisFailure('INVALID_INPUT');
    }
    final payload = jsonEncode([
      for (final c in selected)
        [
          c.candidateKey,
          _text(c.name, 80, required: true),
          c.quantity,
          c.memo.trim(),
          c.allowDuplicate,
          c.quantityConfirmed,
          _text(c.hint, 160),
          if (c.category != PackingCategory.unclassified) c.category.name,
        ],
    ]);
    return db.transaction((txn) async {
      _guard(current);
      final request = review.request;
      await SqliteTripRepository._checkTrip(
        txn,
        request.ownerId,
        request.tripId,
      );
      final rows = await txn.query(
        'open_analysis_runs',
        where: 'id=? AND owner_id=? AND trip_id=?',
        whereArgs: [request.id, request.ownerId, request.tripId],
      );
      if (rows.length != 1 ||
          rows.single['state'] != 'succeeded' ||
          request.purpose != BundlePurpose.discovery) {
        throw const AnalysisFailure('STALE_CONTEXT');
      }
      final row = rows.single;
      if (row['apply_payload_key'] != null) {
        if (row['apply_payload_key'] != payload) {
          throw const AnalysisFailure('STALE_CONTEXT');
        }
        final ids = await txn.query(
          'open_analysis_item_results',
          columns: ['subject_key', 'source_item_id'],
          where: 'analysis_id=?',
          whereArgs: [request.id],
        );
        _guard(current);
        return OpenReceipt(
          analysisId: request.id,
          inputKey: payload,
          itemIds: {
            for (final r in ids)
              r['subject_key'] as String: r['source_item_id'] as int,
          },
        );
      }
      await _checkRequest(txn, request, discoveryReview: true);
      final response = await _response(txn, await _request(txn, row));
      final existing = await _existing(txn, request.ownerId, request.tripId);
      final names = <String, int>{};
      for (final c in selected) {
        names.update(_norm(c.name), (n) => n + 1, ifAbsent: () => 1);
      }
      for (final c in selected) {
        if (!c.quantityConfirmed ||
            c.quantity < 1 ||
            !response.candidates.any((x) => x.key == c.candidateKey)) {
          throw const AnalysisFailure('INVALID_INPUT');
        }
        if (!c.allowDuplicate &&
            ((names[_norm(c.name)] ?? 0) > 1 ||
                existing.any(
                  (e) =>
                      _norm(e.name) == _norm(c.name) ||
                      (e.comparisonName != null &&
                          _norm(e.comparisonName!) == _norm(c.name)),
                ))) {
          throw const AnalysisFailure('DUPLICATE_ITEM');
        }
      }
      final before = await capture(txn, request.ownerId, request.tripId),
          ids = <String, int>{};
      for (final c in selected) {
        final name = c.name.trim(), hint = c.hint.trim();
        final id = await txn.insert('packing_items', {
          'trip_id': request.tripId,
          'name': name,
          'quantity': c.quantity,
          'memo': c.memo.trim(),
          'departure_checked': 0,
          'return_checked': 0,
          'return_target': 1,
          'is_return_only': 0,
          'category': c.category.name,
        });
        ids[c.candidateKey] = id;
        await txn.insert('open_item_profiles', {
          'item_id': id,
          'owner_id': request.ownerId,
          'trip_id': request.tripId,
          'comparison_name': name,
          'hint': hint,
          'profile_revision': 1,
          'departure_context_revision': 1,
          'return_context_revision': 1,
          'source': 'discovery',
        });
      }
      await changed(txn, request.ownerId, request.tripId, before);
      final ps = await _profiles(
        txn,
        request.ownerId,
        request.tripId,
        ChecklistStage.departure,
      );
      for (final c in selected) {
        final p = ps.singleWhere((p) => p.itemId == ids[c.candidateKey]);
        await txn.insert('open_analysis_item_results', {
          'analysis_id': request.id,
          'source_item_id': p.itemId,
          'subject_key': c.candidateKey,
          'comparison_name': p.comparisonName,
          'hint': p.hint,
          'profile_revision': p.revision,
          'context_revision': p.departureContextRevision,
          'original_verdict': response.aggregate(c.candidateKey).key,
        });
      }
      await txn.update(
        'open_analysis_runs',
        {'apply_payload_key': payload, 'applied_at_utc_ms': _now},
        where: 'id=?',
        whereArgs: [request.id],
      );
      _guard(current);
      return OpenReceipt(
        analysisId: request.id,
        inputKey: payload,
        itemIds: ids,
      );
    });
  }
}
