part of '../trips/trip_repository.dart';

class _RecordEvidenceStore {
  _RecordEvidenceStore(this.db);
  final Database db;
  static final _token = RegExp(r'^[0-9a-f]{48}$');
  static const _failureCodes = {
    'NO_PHOTO',
    'NO_KINDS',
    'BUSY',
    'INVALID_INPUT',
    'IMAGE_TOO_LARGE',
    'AUTH_REQUIRED',
    'SESSION_CHANGED',
    'APP_CHECK_FAILED',
    'AI_NOT_CONFIGURED',
    'RATE_LIMITED',
    'MODEL_UNAVAILABLE',
    'USAGE_UNAVAILABLE',
    'BLOCKED',
    'INVALID_AI_RESPONSE',
    'ANALYSIS_TIMEOUT',
    'NETWORK_ERROR',
    'RESULT_SAVE_FAILED',
    'SAVE_FAILED',
    'CANCELLED',
    'INTERRUPTED',
    'DISCARDED',
    'STALE_CONTEXT',
  };
  static String? _failure(Object? value) =>
      value is String && _failureCodes.contains(value) ? value : null;
  static String _photoKey(RecordPhotoStatus status) => switch (status) {
    RecordPhotoStatus.omittedByUser => 'omitted_by_user',
    RecordPhotoStatus.omittedUnavailable => 'omitted_unavailable',
    _ => status.name,
  };
  static RecordPhotoStatus _photoStatus(Object? value) => switch (value) {
    'legacy' => RecordPhotoStatus.legacy,
    'saved' => RecordPhotoStatus.saved,
    'none' => RecordPhotoStatus.none,
    'omitted_by_user' => RecordPhotoStatus.omittedByUser,
    'omitted_unavailable' => RecordPhotoStatus.omittedUnavailable,
    _ => throw const FormatException('Invalid record photo status'),
  };

  static Future<void> create(DatabaseExecutor db) async {
    final codes = _failureCodes.map((c) => "'$c'").join(',');
    await db.execute(
      '''CREATE TABLE inspection_record_evidence (
      record_id INTEGER PRIMARY KEY REFERENCES inspection_records(id) ON DELETE CASCADE,
      evidence_format INTEGER NOT NULL CHECK(evidence_format IN (0,1)),
      photo_status TEXT NOT NULL CHECK(photo_status IN ('legacy','saved','none','omitted_by_user','omitted_unavailable')),
      photo_token TEXT UNIQUE CHECK(photo_token IS NULL OR (length(photo_token)=48 AND photo_token NOT GLOB '*[^0-9a-f]*')),
      source_photo_id TEXT CHECK(source_photo_id IS NULL OR (length(source_photo_id)=48 AND source_photo_id NOT GLOB '*[^0-9a-f]*')),
      photo_source TEXT CHECK(photo_source IS NULL OR photo_source IN ('camera','gallery')),
      photo_added_at_utc_ms INTEGER, photo_utc_offset_minutes INTEGER CHECK(photo_utc_offset_minutes IS NULL OR photo_utc_offset_minutes BETWEEN -840 AND 840),
      mime_type TEXT CHECK(mime_type IS NULL OR mime_type IN ('image/jpeg','image/png','image/webp')),
      byte_length INTEGER CHECK(byte_length IS NULL OR (byte_length>0 AND byte_length<=20971520)),
      width INTEGER CHECK(width IS NULL OR width>0), height INTEGER CHECK(height IS NULL OR height>0),
      comparison_state TEXT NOT NULL DEFAULT 'not_requested' CHECK(comparison_state IN ('not_requested','pending','succeeded','failed','cancelled','interrupted','discarded')),
      comparison_failure_code TEXT CHECK(comparison_failure_code IS NULL OR comparison_failure_code IN ($codes)),
      discovery_state TEXT NOT NULL DEFAULT 'not_requested' CHECK(discovery_state IN ('not_applicable','not_requested','pending','ready','applied','failed','cancelled','interrupted','discarded')),
      discovery_failure_code TEXT CHECK(discovery_failure_code IS NULL OR discovery_failure_code IN ($codes)),
      catalog_changed INTEGER NOT NULL DEFAULT 0 CHECK(catalog_changed IN (0,1)),
      CHECK((evidence_format=0 AND photo_status='legacy' AND source_photo_id IS NULL AND comparison_state='not_requested' AND discovery_state='not_requested' AND catalog_changed=0 AND comparison_failure_code IS NULL AND discovery_failure_code IS NULL) OR (evidence_format=1 AND photo_status<>'legacy')),
      CHECK((photo_status='saved' AND photo_token IS NOT NULL) OR (photo_status<>'saved' AND photo_token IS NULL)),
      CHECK((source_photo_id IS NULL AND photo_source IS NULL AND photo_added_at_utc_ms IS NULL AND photo_utc_offset_minutes IS NULL AND mime_type IS NULL AND byte_length IS NULL AND width IS NULL AND height IS NULL AND photo_status IN ('legacy','none')) OR
        (source_photo_id IS NOT NULL AND photo_source IS NOT NULL AND photo_added_at_utc_ms IS NOT NULL AND photo_utc_offset_minutes IS NOT NULL AND mime_type IS NOT NULL AND byte_length IS NOT NULL AND width IS NOT NULL AND height IS NOT NULL AND width*height<=50000000 AND photo_status IN ('saved','omitted_by_user','omitted_unavailable'))))''',
    );
    await db.execute(
      '''CREATE TABLE inspection_record_ai_results (
      record_id INTEGER NOT NULL REFERENCES inspection_record_evidence(record_id) ON DELETE CASCADE,
      source_item_id INTEGER NOT NULL CHECK(source_item_id>0),
      result_state TEXT NOT NULL CHECK(result_state IN ('result','unmapped','unanalyzed')),
      kind_key TEXT, kind_label TEXT, mapping_revision INTEGER,
      result_source TEXT CHECK(result_source IS NULL OR result_source IN ('comparison','discovery')),
      source_local_id INTEGER CHECK(source_local_id IS NULL OR source_local_id>0),
      original_verdict TEXT CHECK(original_verdict IS NULL OR original_verdict IN ('seen','not_seen','uncertain')),
      original_reason TEXT CHECK(original_reason IS NULL OR (length(trim(original_reason))>0 AND length(original_reason)<=120)),
      user_verdict TEXT CHECK(user_verdict IS NULL OR user_verdict IN ('seen','not_seen','uncertain')),
      user_updated_at_utc_ms INTEGER, completed_at_utc_ms INTEGER,
      configured_model TEXT, catalog_version TEXT, prompt_version TEXT, schema_version INTEGER,
      PRIMARY KEY(record_id,source_item_id),
      FOREIGN KEY(record_id,source_item_id) REFERENCES inspection_record_items(record_id,source_item_id) ON DELETE CASCADE,
      CHECK((result_state='unmapped' AND kind_key IS NULL AND kind_label IS NULL AND mapping_revision IS NULL) OR (result_state<>'unmapped' AND kind_key IS NOT NULL AND length(trim(kind_key))>0 AND kind_label IS NOT NULL AND length(trim(kind_label))>0 AND mapping_revision IS NOT NULL AND mapping_revision>0)),
      CHECK((user_verdict IS NULL AND user_updated_at_utc_ms IS NULL) OR (user_verdict IS NOT NULL AND user_updated_at_utc_ms IS NOT NULL)),
      CHECK((result_state='result' AND result_source IS NOT NULL AND source_local_id IS NOT NULL AND original_verdict IS NOT NULL AND original_reason IS NOT NULL AND completed_at_utc_ms IS NOT NULL AND configured_model IS NOT NULL AND length(trim(configured_model))>0 AND catalog_version IS NOT NULL AND length(trim(catalog_version))>0 AND prompt_version IS NOT NULL AND length(trim(prompt_version))>0 AND schema_version IS NOT NULL AND schema_version>0) OR
        (result_state<>'result' AND result_source IS NULL AND source_local_id IS NULL AND original_verdict IS NULL AND original_reason IS NULL AND user_verdict IS NULL AND user_updated_at_utc_ms IS NULL AND completed_at_utc_ms IS NULL AND configured_model IS NULL AND catalog_version IS NULL AND prompt_version IS NULL AND schema_version IS NULL)))''',
    );
    await db.execute(
      "INSERT INTO inspection_record_evidence(record_id,evidence_format,photo_status) SELECT id,0,'legacy' FROM inspection_records",
    );
  }

  Future<InspectionRecordDetail?> find(
    String owner,
    int trip,
    ChecklistStage stage,
    String key,
  ) => db.transaction((txn) => _find(txn, owner, trip, stage, key));
  static Future<InspectionRecordDetail?> _find(
    DatabaseExecutor txn,
    String owner,
    int trip,
    ChecklistStage stage,
    String key,
  ) async {
    SqliteTripRepository._validateOwner(owner);
    if (key.trim().isEmpty) {
      throw const RegistrationException('저장 요청을 다시 열어주세요.');
    }
    final rows = await txn.query(
      'inspection_records',
      columns: ['id', 'source_trip_id', 'stage'],
      where: 'owner_id=? AND request_key=?',
      whereArgs: [owner, key],
    );
    if (rows.isEmpty) return null;
    if (rows.single['source_trip_id'] != trip ||
        rows.single['stage'] != stage.name) {
      throw const RegistrationException('다른 기록에 사용한 저장 요청이에요.');
    }
    return _InspectionRecordStore._detail(txn, owner, rows.single['id'] as int);
  }

  Future<RecordEvidenceDraft> prepare(
    String owner,
    int trip,
    ChecklistStage stage,
  ) => db.transaction((txn) => _snapshot(txn, owner, trip, stage));
  Future<RecordEvidenceDraft> _snapshot(
    DatabaseExecutor txn,
    String owner,
    int trip,
    ChecklistStage stage,
  ) async {
    final base = await _baseSnapshot(txn, owner, trip, stage);
    return _OpenRecordStore(db).snapshot(txn, base);
  }

  Future<RecordEvidenceDraft> _baseSnapshot(
    DatabaseExecutor txn,
    String owner,
    int trip,
    ChecklistStage stage,
  ) async {
    await SqliteTripRepository._checkTrip(txn, owner, trip);
    final set = await _BundleStore(db)._get(txn, owner, trip, stage);
    if (!set.isLegacy) {
      return _BundleRecordStore(db).snapshot(txn, owner, trip, stage);
    }
    final tripRows = await txn.query(
      'trips',
      where: 'id=? AND owner_id=?',
      whereArgs: [trip, owner],
    );
    final itemRows = await txn.query(
      'packing_items',
      where: 'trip_id=?',
      whereArgs: [trip],
      orderBy: 'id',
    );
    final items = itemRows
        .map(SqliteTripRepository._itemFromRow)
        .toList(growable: false);
    final targets = items
        .where((i) => i.isTargetFor(stage))
        .toList(growable: false);
    if (targets.isEmpty) {
      throw const RegistrationException('저장할 대상이 없어요. 준비물이나 복귀 대상을 먼저 추가해주세요.');
    }
    final photoRows = await txn.query(
      'stage_photos',
      where: 'owner_id=? AND trip_id=? AND stage=?',
      whereArgs: [owner, trip, stage.name],
    );
    final photo = photoRows.isEmpty
        ? null
        : _PhotoStore._photoFromRow(photoRows.single);
    final overview = await _AnalysisStore(db)
        ._overview(txn, owner, trip, stage);
    final discoveryRows = stage == ChecklistStage.departure && photo != null
        ? await txn.query(
            'departure_discovery_batches',
            where:
                'owner_id=? AND trip_id=? AND photo_id=? AND catalog_version=?',
            whereArgs: [owner, trip, photo.id, analysisCatalogVersion],
            orderBy: 'id DESC',
            limit: 1,
          )
        : <Map<String, Object?>>[];
    final results = <int, RecordAiResult>{};
    final frozenRows = <Map<String, Object?>>[];
    for (final item in targets) {
      final mapping = overview.mappingFor(item.id);
      final result = overview.results[item.id];
      Map<String, Object?>? source;
      if (result != null) {
        if (result.source == AnalysisResultSource.comparison) {
          final rows = await txn.rawQuery(
            '''SELECT a.*,i.user_updated_at_utc_ms FROM ai_analyses a JOIN ai_analysis_items i ON i.analysis_id=a.id WHERE a.id=? AND a.owner_id=? AND a.trip_id=? AND a.stage=? AND a.photo_id=? AND a.state='succeeded' AND i.source_item_id=? AND i.type_key=? AND i.mapping_revision=?''',
            [
              result.analysisId,
              owner,
              trip,
              stage.name,
              photo?.id,
              item.id,
              mapping.kind?.key,
              mapping.revision,
            ],
          );
          if (rows.length != 1) {
            throw const FormatException('Invalid comparison source');
          }
          source = rows.single;
        } else {
          if (stage != ChecklistStage.departure) {
            throw const FormatException('Invalid discovery stage');
          }
          final rows = await txn.rawQuery(
            '''SELECT b.*,k.user_updated_at_utc_ms FROM departure_discovery_batches b JOIN departure_discovery_kinds k ON k.batch_id=b.id WHERE b.id=? AND b.owner_id=? AND b.trip_id=? AND b.photo_id=? AND b.state='applied' AND k.applied_item_id=? AND k.type_key=? AND k.applied_mapping_revision=?''',
            [
              result.analysisId,
              owner,
              trip,
              photo?.id,
              item.id,
              mapping.kind?.key,
              mapping.revision,
            ],
          );
          if (rows.length != 1) {
            throw const FormatException('Invalid discovery source');
          }
          source = rows.single;
        }
      }
      final saved = RecordAiResult(
        itemId: item.id,
        state: result != null
            ? RecordAiResultState.result
            : mapping.kind == null
            ? RecordAiResultState.unmapped
            : RecordAiResultState.unanalyzed,
        kindKey: mapping.kind?.key,
        kindLabel: mapping.kind?.label,
        mappingRevision: mapping.kind == null ? null : mapping.revision,
        source: result?.source,
        sourceLocalId: result?.analysisId,
        original: result?.original,
        reason: result?.reason,
        override: result?.override,
        userUpdatedAtUtcMs: source?['user_updated_at_utc_ms'] as int?,
        completedAtUtcMs: source?['completed_at_utc_ms'] as int?,
        model: source?['configured_model'] as String?,
        catalogVersion: source?['catalog_version'] as String?,
        promptVersion: source?['prompt_version'] as String?,
        schemaVersion: source?['schema_version'] as int?,
      );
      results[item.id] = saved;
      frozenRows.add(_resultValues(saved));
    }
    final evidence = RecordEvidence(
      format: 1,
      photoStatus: photo == null
          ? RecordPhotoStatus.none
          : RecordPhotoStatus.saved,
      photo: photo,
      comparisonState: overview.latestState?.name ?? 'not_requested',
      comparisonFailureCode: _failure(overview.latestFailureCode),
      discoveryState: stage == ChecklistStage.returning
          ? 'not_applicable'
          : discoveryRows.isEmpty
          ? 'not_requested'
          : discoveryRows.single['state'] as String,
      discoveryFailureCode: discoveryRows.isEmpty
          ? null
          : _failure(discoveryRows.single['failure_code']),
      catalogChanged: overview.catalogChanged,
      results: results,
    );
    final mappings = await txn.query(
      'packing_item_ai_types',
      where: 'owner_id=? AND trip_id=?',
      whereArgs: [owner, trip],
      orderBy: 'item_id',
    );
    return RecordEvidenceDraft(
      ownerId: owner,
      tripId: trip,
      stage: stage,
      tripName: tripRows.single['name'] as String,
      items: items,
      photo: photo,
      evidence: evidence,
      fingerprint: jsonEncode([
        tripRows,
        itemRows.map((row) => Map.of(row)..remove('is_important')).toList(),
        mappings,
        photoRows,
        _headerValues(evidence, null, evidence.photoStatus),
        frozenRows,
        overview.latestRequestId,
        discoveryRows.isEmpty
            ? null
            : [discoveryRows.single['id'], discoveryRows.single['request_id']],
      ]),
    );
  }

  static Map<String, Object?> _headerValues(
    RecordEvidence e,
    String? token,
    RecordPhotoStatus status,
  ) => {
    'evidence_format': e.format,
    'photo_status': _photoKey(status),
    'photo_token': token,
    'source_photo_id': e.photo?.id,
    'photo_source': e.photo?.source.name,
    'photo_added_at_utc_ms': e.photo?.addedAtUtcMs,
    'photo_utc_offset_minutes': e.photo?.utcOffsetMinutes,
    'mime_type': e.photo?.info.mimeType,
    'byte_length': e.photo?.info.byteLength,
    'width': e.photo?.info.width,
    'height': e.photo?.info.height,
    'comparison_state': e.comparisonState,
    'comparison_failure_code': e.comparisonFailureCode,
    'discovery_state': e.discoveryState,
    'discovery_failure_code': e.discoveryFailureCode,
    'catalog_changed': e.catalogChanged ? 1 : 0,
  };
  static Map<String, Object?> _resultValues(RecordAiResult r) => {
    'source_item_id': r.itemId,
    'result_state': r.state.name,
    'kind_key': r.kindKey,
    'kind_label': r.kindLabel,
    'mapping_revision': r.mappingRevision,
    'result_source': r.source?.name,
    'source_local_id': r.sourceLocalId,
    'original_verdict': r.original?.key,
    'original_reason': r.reason,
    'user_verdict': r.override?.key,
    'user_updated_at_utc_ms': r.userUpdatedAtUtcMs,
    'completed_at_utc_ms': r.completedAtUtcMs,
    'configured_model': r.model,
    'catalog_version': r.catalogVersion,
    'prompt_version': r.promptVersion,
    'schema_version': r.schemaVersion,
  };

  Future<InspectionRecordDetail> save(
    RecordEvidenceDraft draft,
    String key,
    String? token,
    RecordPhotoStatus? requestedStatus,
    bool Function() isCurrent,
  ) => db.transaction((txn) async {
    void guard() {
      if (!isCurrent()) throw const RecordEvidenceSessionChanged();
    }

    guard();
    final old = await _find(txn, draft.ownerId, draft.tripId, draft.stage, key);
    if (old != null) {
      guard();
      return old;
    }
    final current = await _snapshot(
      txn,
      draft.ownerId,
      draft.tripId,
      draft.stage,
    );
    if (current.fingerprint != draft.fingerprint) {
      throw const RecordEvidenceChanged();
    }
    if (current.evidence.format != 1) throw const RecordEvidenceChanged();
    final status =
        requestedStatus ??
        (current.photo == null
            ? RecordPhotoStatus.none
            : RecordPhotoStatus.saved);
    if ((current.photo == null && status != RecordPhotoStatus.none) ||
        (current.photo != null &&
            ![
              RecordPhotoStatus.saved,
              RecordPhotoStatus.omittedByUser,
              RecordPhotoStatus.omittedUnavailable,
            ].contains(status)) ||
        (status == RecordPhotoStatus.saved
            ? token == null || !_token.hasMatch(token)
            : token != null)) {
      throw const RegistrationException('기록 사진 상태를 다시 확인해주세요.');
    }
    if (token != null) {
      await _BundleRecordStore.requireAvailableTokens(txn, [token]);
    }
    final id = await _InspectionRecordStore._insertSnapshot(
      txn,
      current.ownerId,
      current.tripId,
      current.stage,
      key,
      current.tripName,
      current.items,
    );
    await txn.insert('inspection_record_evidence', {
      'record_id': id,
      ..._headerValues(current.evidence, token, status),
    });
    for (final result in current.evidence.results.values) {
      await txn.insert('inspection_record_ai_results', {
        'record_id': id,
        ..._resultValues(result),
      });
    }
    final detail = await _InspectionRecordStore._detail(
      txn,
      current.ownerId,
      id,
    );
    guard();
    return detail;
  });

  Future<Set<String>> tokens() async {
    final rows = await db.rawQuery('''SELECT r.id,e.record_id AS legacy_evidence_id,e.evidence_format,e.photo_status,e.photo_token,
      b.record_id AS bundle_evidence_id,b.attachment_format AS bundle_attachment_format,
      b.photo_count AS bundle_photo_count,b.saved_photo_count AS bundle_saved_photo_count,
      o.record_id AS open_evidence_id,o.attachment_format AS open_attachment_format,
      o.photo_count AS open_photo_count,o.saved_photo_count AS open_saved_photo_count
      FROM inspection_records r LEFT JOIN inspection_record_evidence e ON e.record_id=r.id
      LEFT JOIN inspection_record_bundle_evidence b ON b.record_id=r.id
      LEFT JOIN inspection_record_open_evidence o ON o.record_id=r.id''');
    final result = <String>{};
    for (final row in rows) {
      if (row['open_evidence_id'] != null) {
        final summary = _OpenRecordStore.summary(row);
        final photos = await db.query(
          'inspection_record_open_photos',
          columns: ['position', 'photo_status', 'photo_token'],
          where: 'record_id=?',
          whereArgs: [row['id']],
          orderBy: 'position',
        );
        if (photos.length != summary.photoCount) {
          throw const FormatException('Missing open record photo reference');
        }
        var saved = 0;
        for (final (position, p) in photos.indexed) {
          final status = _photoStatus(p['photo_status']);
          final token = p['photo_token'] as String?;
          if (p['position'] != position ||
              (status == RecordPhotoStatus.saved) != (token != null) ||
              (token != null && !_token.hasMatch(token))) {
            throw const FormatException('Invalid open record photo reference');
          }
          if (token != null) {
            result.add(token);
            saved++;
          }
        }
        if (saved != summary.savedPhotoCount) {
          throw const FormatException('Invalid open record photo count');
        }
        continue;
      }
      if (row['bundle_evidence_id'] != null) {
        final summary = _BundleRecordStore.summary(row);
        final photos = await db.query(
          'inspection_record_bundle_photos',
          columns: ['position', 'photo_status', 'photo_token'],
          where: 'record_id=?',
          whereArgs: [row['id']],
          orderBy: 'position',
        );
        if (photos.length != summary.photoCount) {
          throw const FormatException('Missing record photo reference');
        }
        var saved = 0;
        for (final (position, photo) in photos.indexed) {
          final status = _photoStatus(photo['photo_status']),
              token = photo['photo_token'] as String?;
          if (photo['position'] != position ||
              (status == RecordPhotoStatus.saved) != (token != null) ||
              (token != null && !_token.hasMatch(token))) {
            throw const FormatException('Invalid record photo reference');
          }
          if (token != null) {
            result.add(token);
            saved++;
          }
        }
        if (saved != summary.savedPhotoCount) {
          throw const FormatException('Invalid record photo reference count');
        }
        continue;
      }
      if (row['legacy_evidence_id'] == null) {
        throw const FormatException('Missing record attachment family');
      }
      _summary(row);
      final token = row['photo_token'] as String?;
      if (token != null) {
        if (!_token.hasMatch(token)) {
          throw const FormatException('Invalid record token');
        }
        result.add(token);
      }
    }
    return result;
  }

  Future<String?> delete(
    String owner,
    int id, [
    bool Function()? isCurrent,
  ]) => db.transaction((txn) async {
    if (isCurrent != null && !isCurrent()) {
      throw const RecordEvidenceSessionChanged();
    }
    SqliteTripRepository._validateOwner(owner);
    final rows = await txn.rawQuery(
      '''SELECT e.photo_token FROM inspection_records r LEFT JOIN inspection_record_evidence e ON e.record_id=r.id WHERE r.id=? AND r.owner_id=?''',
      [id, owner],
    );
    if (rows.length != 1) throw const TripAccessException();
    // Capture all relational references before the parent/cascades commit.
    // Cleanup later uses the all-UID family union; JSON never controls files.
    final bundlePhotos = await txn.query(
      'inspection_record_bundle_photos',
      columns: ['photo_token'],
      where: 'record_id=?',
      whereArgs: [id],
    );
    final raw = rows.single['photo_token'];
    final bundleTokens = bundlePhotos
        .map((r) => r['photo_token'])
        .whereType<String>()
        .where(_token.hasMatch);
    final openPhotos = await txn.query(
      'inspection_record_open_photos',
      columns: ['photo_token'],
      where: 'record_id=?',
      whereArgs: [id],
    );
    final openTokens = openPhotos
        .map((r) => r['photo_token'])
        .whereType<String>()
        .where(_token.hasMatch);
    final token = raw is String && _token.hasMatch(raw)
        ? raw
        : bundleTokens.firstOrNull ?? openTokens.firstOrNull;
    SqliteTripRepository._requireChanged(
      await txn.delete(
        'inspection_records',
        where: 'id=? AND owner_id=?',
        whereArgs: [id, owner],
      ),
    );
    if (isCurrent != null && !isCurrent()) {
      throw const RecordEvidenceSessionChanged();
    }
    return token;
  });

  static RecordEvidenceSummary _summary(Map<String, Object?> row) {
    final format = row['evidence_format'];
    final status = _photoStatus(row['photo_status']);
    if ((format != 0 && format != 1) ||
        (format == 0) != (status == RecordPhotoStatus.legacy)) {
      throw const FormatException('Unknown record evidence');
    }
    if (status == RecordPhotoStatus.saved &&
        (row['photo_token'] is! String ||
            !_token.hasMatch(row['photo_token'] as String))) {
      throw const FormatException('Invalid record token');
    }
    return RecordEvidenceSummary(format: format as int, photoStatus: status);
  }

  static Future<RecordEvidence> read(
    DatabaseExecutor txn,
    InspectionRecordSummary summary,
    List<PackingItem> items,
    String owner,
  ) async {
    final open = await txn.query(
      'inspection_record_open_evidence',
      columns: ['record_id'],
      where: 'record_id=?',
      whereArgs: [summary.id],
    );
    if (open.isNotEmpty) {
      final other = await txn.rawQuery(
        'SELECT record_id FROM inspection_record_evidence WHERE record_id=? UNION ALL SELECT record_id FROM inspection_record_bundle_evidence WHERE record_id=?',
        [summary.id, summary.id],
      );
      if (other.isNotEmpty) {
        throw const FormatException('Conflicting attachment families');
      }
      return _OpenRecordStore.read(txn, summary, items, owner);
    }
    final rows = await txn.query(
      'inspection_record_evidence',
      where: 'record_id=?',
      whereArgs: [summary.id],
    );
    if (rows.length != 1) {
      if (rows.isNotEmpty) {
        throw const FormatException('Invalid record evidence');
      }
      return _BundleRecordStore.read(txn, summary, items, owner);
    }
    final bundle = await txn.query(
      'inspection_record_bundle_evidence',
      columns: ['record_id'],
      where: 'record_id=?',
      whereArgs: [summary.id],
    );
    if (bundle.isNotEmpty) {
      throw const FormatException('Conflicting attachment families');
    }
    final row = rows.single;
    final small = _summary(row);
    final resultRows = await txn.query(
      'inspection_record_ai_results',
      where: 'record_id=?',
      whereArgs: [summary.id],
      orderBy: 'source_item_id',
    );
    if (small.format == 0) {
      if (resultRows.isNotEmpty) {
        throw const FormatException('Unexpected legacy results');
      }
      return RecordEvidence(format: 0, photoStatus: RecordPhotoStatus.legacy);
    }
    final photo = row['source_photo_id'] == null
        ? null
        : StagePhoto(
            id: row['source_photo_id'] as String,
            ownerId: owner,
            tripId: summary.sourceTripId,
            stage: summary.stage,
            source: PhotoSource.values.byName(row['photo_source'] as String),
            addedAtUtcMs: row['photo_added_at_utc_ms'] as int,
            utcOffsetMinutes: row['photo_utc_offset_minutes'] as int,
            info: PhotoImageInfo(
              mimeType: row['mime_type'] as String,
              byteLength: row['byte_length'] as int,
              width: row['width'] as int,
              height: row['height'] as int,
            ),
          );
    final targets = items
        .where((i) => i.isTargetFor(summary.stage))
        .map((i) => i.id)
        .toSet();
    final results = <int, RecordAiResult>{};
    for (final r in resultRows) {
      final id = r['source_item_id'] as int;
      if (!targets.contains(id)) {
        throw const FormatException('Invalid record result target');
      }
      final state = RecordAiResultState.values.byName(
        r['result_state'] as String,
      );
      if (state == RecordAiResultState.result && photo == null) {
        throw const FormatException('Missing result photo');
      }
      results[id] = RecordAiResult(
        itemId: id,
        state: state,
        kindKey: r['kind_key'] as String?,
        kindLabel: r['kind_label'] as String?,
        mappingRevision: r['mapping_revision'] as int?,
        source: r['result_source'] == null
            ? null
            : AnalysisResultSource.values.byName(r['result_source'] as String),
        sourceLocalId: r['source_local_id'] as int?,
        original: r['original_verdict'] == null
            ? null
            : AnalysisVerdict.fromKey(r['original_verdict'] as String),
        reason: r['original_reason'] as String?,
        override: r['user_verdict'] == null
            ? null
            : AnalysisVerdict.fromKey(r['user_verdict'] as String),
        userUpdatedAtUtcMs: r['user_updated_at_utc_ms'] as int?,
        completedAtUtcMs: r['completed_at_utc_ms'] as int?,
        model: r['configured_model'] as String?,
        catalogVersion: r['catalog_version'] as String?,
        promptVersion: r['prompt_version'] as String?,
        schemaVersion: r['schema_version'] as int?,
      );
    }
    if (results.length != targets.length) {
      throw const FormatException('Missing record results');
    }
    return RecordEvidence(
      format: small.format,
      photoStatus: small.photoStatus,
      photoToken: row['photo_token'] as String?,
      photo: photo,
      comparisonState: row['comparison_state'] as String,
      comparisonFailureCode: row['comparison_failure_code'] as String?,
      discoveryState: row['discovery_state'] as String,
      discoveryFailureCode: row['discovery_failure_code'] as String?,
      catalogChanged: row['catalog_changed'] == 1,
      results: results,
    );
  }
}
