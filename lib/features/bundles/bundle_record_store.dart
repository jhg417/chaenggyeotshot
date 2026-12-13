part of '../trips/trip_repository.dart';

class _BundleRecordStore {
  _BundleRecordStore(this.db);
  final Database db;

  Future<RecordEvidenceDraft> snapshot(
    DatabaseExecutor txn,
    String owner,
    int trip,
    ChecklistStage stage,
  ) async {
    final bundles = _BundleStore(db);
    final overview = await bundles._overview(txn, owner, trip, stage);
    final set = overview.set;
    if (set.isLegacy) throw const RecordEvidenceChanged();
    final trips = await txn.query(
      'trips',
      where: 'id=? AND owner_id=?',
      whereArgs: [trip, owner],
    );
    final rows = await txn.query(
      'packing_items',
      where: 'trip_id=?',
      whereArgs: [trip],
      orderBy: 'id',
    );
    final items = rows
        .map(SqliteTripRepository._itemFromRow)
        .toList(growable: false);
    final targets = items
        .where((i) => i.isTargetFor(stage))
        .toList(growable: false);
    if (targets.isEmpty) {
      throw const RegistrationException('저장할 대상이 없어요. 준비물이나 복귀 대상을 먼저 추가해주세요.');
    }
    final results = <int, RecordAiResult>{};
    for (final item in targets) {
      final mapping = overview.mappings.firstWhere(
        (m) => m.itemId == item.id,
        orElse: () => AnalysisMapping(item.id, null, 0),
      );
      final result = overview.results[item.id];
      results[item.id] = RecordAiResult(
        itemId: item.id,
        state: result != null
            ? RecordAiResultState.result
            : mapping.kind == null
            ? RecordAiResultState.unmapped
            : RecordAiResultState.unanalyzed,
        kindKey: mapping.kind?.key,
        kindLabel: mapping.kind?.label,
        mappingRevision: mapping.kind == null ? null : mapping.revision,
        source: result == null
            ? null
            : AnalysisResultSource.values.byName(result.purpose.name),
        sourceLocalId: result?.analysisId,
        original: result?.original,
        override: result?.override,
        userUpdatedAtUtcMs: result?.userUpdatedAtUtcMs,
        completedAtUtcMs: result?.completedAtUtcMs,
        model: result?.model,
        catalogVersion: result?.catalogVersion,
        promptVersion: result?.promptVersion,
        schemaVersion: result == null ? null : 2,
        bundle: result == null
            ? null
            : RecordBundleItemEvidence(
                aggregationVersion: result.aggregationVersion,
                findings: [
                  for (final f in result.findings)
                    RecordPhotoFinding(
                      slot: f.slot,
                      photoId: f.photoId,
                      kindKey: f.kind.key,
                      verdict: f.finding.verdict,
                      reason: f.finding.reason,
                    ),
                ],
              ),
      );
    }
    final comparisons = await bundles._headers(
      txn,
      set,
      BundlePurpose.comparison,
    );
    final discoveries = await bundles._headers(
      txn,
      set,
      BundlePurpose.discovery,
    );
    final headers = await txn.query(
      'bundle_analyses',
      where: 'owner_id=? AND trip_id=? AND set_id=?',
      whereArgs: [owner, trip, set.setId],
      orderBy: 'id',
    );
    final findings = await txn.rawQuery(
      'SELECT f.* FROM bundle_photo_findings f JOIN bundle_analyses a ON a.id=f.analysis_id WHERE a.owner_id=? AND a.trip_id=? AND a.set_id=? ORDER BY f.analysis_id,f.slot,f.type_key',
      [owner, trip, set.setId],
    );
    final mapped = await txn.rawQuery(
      'SELECT i.* FROM bundle_analysis_items i JOIN bundle_analyses a ON a.id=i.analysis_id WHERE a.owner_id=? AND a.trip_id=? AND a.set_id=? ORDER BY i.analysis_id,i.source_item_id',
      [owner, trip, set.setId],
    );
    final evidence = RecordEvidence(
      format: 2,
      photoStatus: set.photos.isEmpty
          ? RecordPhotoStatus.none
          : RecordPhotoStatus.saved,
      comparisonState: comparisons.isEmpty
          ? 'not_requested'
          : comparisons.first['state'] as String,
      comparisonFailureCode: comparisons.isEmpty
          ? null
          : _RecordEvidenceStore._failure(comparisons.first['failure_code']),
      discoveryState: stage != ChecklistStage.departure
          ? 'not_applicable'
          : discoveries.isEmpty
          ? 'not_requested'
          : discoveries.first['apply_payload_key'] != null
          ? 'applied'
          : discoveries.first['state'] as String,
      discoveryFailureCode: discoveries.isEmpty
          ? null
          : _RecordEvidenceStore._failure(discoveries.first['failure_code']),
      bundle: RecordBundleAttachment(
        setId: set.setId!,
        confirmedAtUtcMs: set.confirmedAtUtcMs!,
        utcOffsetMinutes: set.utcOffsetMinutes!,
        photos: [
          for (final photo in set.photos)
            RecordBundlePhoto(photo: photo, status: RecordPhotoStatus.saved),
        ],
      ),
      results: results,
    );
    return RecordEvidenceDraft(
      ownerId: owner,
      tripId: trip,
      stage: stage,
      tripName: trips.single['name'] as String,
      items: items,
      photo: null,
      evidence: evidence,
      fingerprint: jsonEncode([
        trips,
        rows.map((row) => Map.of(row)..remove('is_important')).toList(),
        _BundleStore._setJson(set),
        headers,
        findings,
        mapped,
      ]),
    );
  }

  static String _raw(RecordAiResult result) => jsonEncode({
    'version': 1,
    'sourceAnalysisId': result.sourceLocalId,
    'purpose': result.source!.name,
    'photos': [
      for (final f in result.bundle!.findings)
        {
          'slot': f.slot,
          'photoId': f.photoId,
          'kind': f.kindKey,
          'verdict': f.verdict.key,
          'reason': f.reason,
        },
    ],
  });

  static Future<void> requireAvailableTokens(
    DatabaseExecutor txn,
    Iterable<String> tokens,
  ) async {
    for (final token in tokens) {
      if (!_RecordEvidenceStore._token.hasMatch(token)) {
        throw const RegistrationException('기록 사진 식별자가 올바르지 않아요.');
      }
      final used = await txn.rawQuery(
        'SELECT photo_token FROM inspection_record_evidence WHERE photo_token=? UNION ALL SELECT photo_token FROM inspection_record_bundle_photos WHERE photo_token=? UNION ALL SELECT photo_token FROM inspection_record_open_photos WHERE photo_token=?',
        [token, token, token],
      );
      if (used.isNotEmpty) {
        throw const RegistrationException('이미 다른 기록에 보관한 사진이에요. 다시 저장해주세요.');
      }
    }
  }

  Future<InspectionRecordDetail> save(
    RecordEvidenceDraft draft,
    String key,
    Map<int, String> requestedTokens,
    Set<int> requestedOmissions,
    bool Function() isCurrent,
  ) {
    final tokens = Map<int, String>.unmodifiable(requestedTokens);
    final omitted = Set<int>.unmodifiable(requestedOmissions);
    if (draft.evidence.format == 3) {
      return _OpenRecordStore(db).save(draft, key, tokens, omitted, isCurrent);
    }
    return db.transaction((txn) async {
      void guard() {
        if (!isCurrent()) throw const RecordEvidenceSessionChanged();
      }

      guard();
      final receipt = await _RecordEvidenceStore._find(
        txn,
        draft.ownerId,
        draft.tripId,
        draft.stage,
        key,
      );
      if (receipt != null) {
        guard();
        return receipt;
      }
      final current = await _RecordEvidenceStore(db)
          ._snapshot(txn, draft.ownerId, draft.tripId, draft.stage);
      if (current.fingerprint != draft.fingerprint ||
          current.evidence.format != 2) {
        throw const RecordEvidenceChanged();
      }
      final evidence = current.evidence, bundle = evidence.bundle!;
      final positions = Set<int>.from(Iterable.generate(bundle.photos.length));
      if (!omitted.every(positions.contains) ||
          tokens.keys.any(
            (p) => !positions.contains(p) || omitted.contains(p),
          ) ||
          tokens.length != positions.length - omitted.length ||
          tokens.values.toSet().length != tokens.length) {
        throw const RegistrationException('기록 사진 보관 상태를 다시 확인해주세요.');
      }
      await requireAvailableTokens(txn, tokens.values);
      final id = await _InspectionRecordStore._insertSnapshot(
        txn,
        current.ownerId,
        current.tripId,
        current.stage,
        key,
        current.tripName,
        current.items,
      );
      await txn.insert('inspection_record_bundle_evidence', {
        'record_id': id,
        'attachment_format': 2,
        'source_set_id': bundle.setId,
        'photo_count': bundle.photos.length,
        'saved_photo_count': tokens.length,
        'set_confirmed_at_utc_ms': bundle.confirmedAtUtcMs,
        'set_utc_offset_minutes': bundle.utcOffsetMinutes,
        'comparison_state': evidence.comparisonState,
        'comparison_failure_code': evidence.comparisonFailureCode,
        'discovery_state': evidence.discoveryState,
        'discovery_failure_code': evidence.discoveryFailureCode,
      });
      for (final (position, p) in bundle.photos.indexed) {
        final photo = p.photo;
        await txn.insert('inspection_record_bundle_photos', {
          'record_id': id,
          'position': position,
          'slot': 'P${position + 1}',
          'source_photo_id': photo.id,
          'photo_source': photo.source.name,
          'photo_added_at_utc_ms': photo.addedAtUtcMs,
          'photo_utc_offset_minutes': photo.utcOffsetMinutes,
          'mime_type': photo.info.mimeType,
          'byte_length': photo.info.byteLength,
          'width': photo.info.width,
          'height': photo.info.height,
          'photo_status': omitted.contains(position)
              ? 'omitted_by_user'
              : 'saved',
          'photo_token': tokens[position],
        });
      }
      for (final result in evidence.results.values) {
        final raw = result.bundle == null ? null : _raw(result);
        if (raw != null && utf8.encode(raw).length > 8192) {
          throw const FormatException('Record findings too large');
        }
        await txn.insert('inspection_record_bundle_items', {
          'record_id': id,
          'source_item_id': result.itemId,
          'result_state': result.state.name,
          'kind_key': result.kindKey,
          'kind_label': result.kindLabel,
          'mapping_revision': result.mappingRevision,
          'source_analysis_id': result.sourceLocalId,
          'source_purpose': result.source?.name,
          'original_verdict': result.original?.key,
          'user_verdict': result.override?.key,
          'user_updated_at_utc_ms': result.userUpdatedAtUtcMs,
          'completed_at_utc_ms': result.completedAtUtcMs,
          'configured_model': result.model,
          'catalog_version': result.catalogVersion,
          'prompt_version': result.promptVersion,
          'schema_version': result.schemaVersion,
          'aggregation_version': result.bundle?.aggregationVersion,
          'photo_findings_json': raw,
        });
      }
      final detail = await _InspectionRecordStore._detail(
        txn,
        current.ownerId,
        id,
      );
      if (detail.evidenceError) {
        throw const FormatException('Invalid bundle record evidence');
      }
      guard();
      return detail;
    });
  }

  static RecordEvidenceSummary summary(Map<String, Object?> row) {
    if (row['bundle_attachment_format'] != 2 ||
        row['legacy_evidence_id'] != null ||
        row['bundle_evidence_id'] == null) {
      throw const FormatException('Invalid attachment family');
    }
    final count = row['bundle_photo_count'] as int,
        saved = row['bundle_saved_photo_count'] as int;
    if (count < 0 || count > 3 || saved < 0 || saved > count) {
      throw const FormatException('Invalid bundle counts');
    }
    return RecordEvidenceSummary(
      format: 2,
      photoStatus: count == 0
          ? RecordPhotoStatus.none
          : saved > 0
          ? RecordPhotoStatus.saved
          : RecordPhotoStatus.omittedByUser,
      photoCount: count,
      savedPhotoCount: saved,
    );
  }

  static Future<RecordEvidence> read(
    DatabaseExecutor txn,
    InspectionRecordSummary summary,
    List<PackingItem> items,
    String owner,
  ) async {
    final headers = await txn.query(
      'inspection_record_bundle_evidence',
      where: 'record_id=?',
      whereArgs: [summary.id],
    );
    if (headers.length != 1) {
      throw const FormatException('Missing bundle attachment');
    }
    final header = headers.single;
    final count = header['photo_count'] as int,
        saved = header['saved_photo_count'] as int;
    if (header['attachment_format'] != 2 ||
        count < 0 ||
        count > 3 ||
        saved < 0 ||
        saved > count ||
        !_RecordEvidenceStore._token.hasMatch(
          header['source_set_id'] as String,
        )) {
      throw const FormatException('Invalid bundle attachment');
    }
    final photoRows = await txn.query(
      'inspection_record_bundle_photos',
      where: 'record_id=?',
      whereArgs: [summary.id],
      orderBy: 'position',
    );
    if (photoRows.length != count) {
      throw const FormatException('Missing archive photos');
    }
    final photos = <RecordBundlePhoto>[];
    for (final (position, row) in photoRows.indexed) {
      if (row['position'] != position || row['slot'] != 'P${position + 1}') {
        throw const FormatException('Invalid archive photo order');
      }
      final token = row['photo_token'] as String?;
      final status = _RecordEvidenceStore._photoStatus(row['photo_status']);
      if ((status == RecordPhotoStatus.saved) != (token != null) ||
          (token != null && !_RecordEvidenceStore._token.hasMatch(token)) ||
          !_RecordEvidenceStore._token.hasMatch(
            row['source_photo_id'] as String,
          )) {
        throw const FormatException('Invalid archive photo token');
      }
      photos.add(
        RecordBundlePhoto(
          status: status,
          token: token,
          photo: StagePhoto(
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
          ),
        ),
      );
    }
    if (photos.where((p) => p.status == RecordPhotoStatus.saved).length !=
        saved) {
      throw const FormatException('Invalid saved photo count');
    }
    final targets = items
        .where((i) => i.isTargetFor(summary.stage))
        .map((i) => i.id)
        .toSet();
    final resultRows = await txn.query(
      'inspection_record_bundle_items',
      where: 'record_id=?',
      whereArgs: [summary.id],
      orderBy: 'source_item_id',
    );
    final results = <int, RecordAiResult>{};
    for (final row in resultRows) {
      final id = row['source_item_id'] as int;
      if (!targets.contains(id)) {
        throw const FormatException('Unknown archive target');
      }
      final state = RecordAiResultState.values.byName(
        row['result_state'] as String,
      );
      final kind = row['kind_key'] as String?,
          label = row['kind_label'] as String?,
          revision = row['mapping_revision'] as int?;
      if (state == RecordAiResultState.unmapped
          ? (kind != null || label != null || revision != null)
          : (kind == null ||
                kind.trim().isEmpty ||
                label == null ||
                label.trim().isEmpty ||
                revision == null ||
                revision < 1)) {
        throw const FormatException('Invalid historic kind');
      }
      RecordBundleItemEvidence? bundle;
      AnalysisResultSource? source;
      AnalysisVerdict? original, override;
      if (state == RecordAiResultState.result) {
        if (count == 0 ||
            row['source_analysis_id'] is! int ||
            (row['source_analysis_id'] as int) < 1 ||
            row['schema_version'] != 2 ||
            row['aggregation_version'] != bundleAggregationVersion ||
            [
              row['configured_model'],
              row['catalog_version'],
              row['prompt_version'],
            ].any((s) => s is! String || s.trim().isEmpty) ||
            row['completed_at_utc_ms'] is! int) {
          throw const FormatException('Invalid archive source');
        }
        source = AnalysisResultSource.values.byName(
          row['source_purpose'] as String,
        );
        original = AnalysisVerdict.fromKey(row['original_verdict'] as String);
        override = row['user_verdict'] == null
            ? null
            : AnalysisVerdict.fromKey(row['user_verdict'] as String);
        if ((override == null) != (row['user_updated_at_utc_ms'] == null)) {
          throw const FormatException('Invalid archive override');
        }
        final text = row['photo_findings_json'] as String;
        if (utf8.encode(text).length > 8192) {
          throw const FormatException('Archive findings too large');
        }
        final raw = jsonDecode(text);
        if (raw is! Map<String, dynamic> ||
            raw.length != 4 ||
            raw['version'] is! int ||
            raw['version'] != 1 ||
            raw['sourceAnalysisId'] != row['source_analysis_id'] ||
            raw['purpose'] != source.name ||
            raw['photos'] is! List ||
            (raw['photos'] as List).length != count) {
          throw const FormatException('Invalid archive findings source');
        }
        final findings = <RecordPhotoFinding>[];
        for (final (position, value) in (raw['photos'] as List).indexed) {
          if (value is! Map<String, dynamic> ||
              value.length != 5 ||
              value['slot'] != 'P${position + 1}' ||
              value['photoId'] != photos[position].photo.id ||
              value['kind'] != kind ||
              value['reason'] is! String ||
              (value['reason'] as String).trim().isEmpty ||
              (value['reason'] as String).runes.length > 120) {
            throw const FormatException('Invalid archive photo finding');
          }
          findings.add(
            RecordPhotoFinding(
              slot: value['slot'] as String,
              photoId: value['photoId'] as String,
              kindKey: kind!,
              verdict: AnalysisVerdict.fromKey(value['verdict'] as String),
              reason: value['reason'] as String,
            ),
          );
        }
        final values = findings.map((f) => f.verdict).toSet();
        final aggregate = values.contains(AnalysisVerdict.seen)
            ? AnalysisVerdict.seen
            : values.contains(AnalysisVerdict.uncertain)
            ? AnalysisVerdict.uncertain
            : AnalysisVerdict.notSeen;
        if (aggregate != original) {
          throw const FormatException('Invalid stored original aggregate');
        }
        bundle = RecordBundleItemEvidence(
          aggregationVersion: row['aggregation_version'] as String,
          findings: findings,
        );
      } else if ([
        'source_analysis_id',
        'source_purpose',
        'original_verdict',
        'user_verdict',
        'user_updated_at_utc_ms',
        'completed_at_utc_ms',
        'configured_model',
        'catalog_version',
        'prompt_version',
        'schema_version',
        'aggregation_version',
        'photo_findings_json',
      ].any((key) => row[key] != null)) {
        throw const FormatException('Unexpected unanalyzed evidence');
      }
      results[id] = RecordAiResult(
        itemId: id,
        state: state,
        kindKey: kind,
        kindLabel: label,
        mappingRevision: revision,
        source: source,
        sourceLocalId: row['source_analysis_id'] as int?,
        original: original,
        override: override,
        userUpdatedAtUtcMs: row['user_updated_at_utc_ms'] as int?,
        completedAtUtcMs: row['completed_at_utc_ms'] as int?,
        model: row['configured_model'] as String?,
        catalogVersion: row['catalog_version'] as String?,
        promptVersion: row['prompt_version'] as String?,
        schemaVersion: row['schema_version'] as int?,
        bundle: bundle,
      );
    }
    if (results.length != targets.length) {
      throw const FormatException('Missing archive item findings');
    }
    return RecordEvidence(
      format: 2,
      photoStatus: count == 0
          ? RecordPhotoStatus.none
          : saved > 0
          ? RecordPhotoStatus.saved
          : RecordPhotoStatus.omittedByUser,
      comparisonState: header['comparison_state'] as String,
      comparisonFailureCode: _RecordEvidenceStore._failure(
        header['comparison_failure_code'],
      ),
      discoveryState: header['discovery_state'] as String,
      discoveryFailureCode: _RecordEvidenceStore._failure(
        header['discovery_failure_code'],
      ),
      results: results,
      bundle: RecordBundleAttachment(
        setId: header['source_set_id'] as String,
        confirmedAtUtcMs: header['set_confirmed_at_utc_ms'] as int,
        utcOffsetMinutes: header['set_utc_offset_minutes'] as int,
        photos: photos,
      ),
    );
  }

  static Future<void> create(DatabaseExecutor db) async {
    await db.execute(
      '''CREATE TABLE inspection_record_bundle_evidence (
      record_id INTEGER PRIMARY KEY REFERENCES inspection_records(id) ON DELETE CASCADE,
      attachment_format INTEGER NOT NULL CHECK(attachment_format=2),
      source_set_id TEXT NOT NULL CHECK(length(source_set_id)=48 AND source_set_id NOT GLOB '*[^0-9a-f]*'),
      photo_count INTEGER NOT NULL CHECK(photo_count BETWEEN 0 AND 3),
      saved_photo_count INTEGER NOT NULL CHECK(saved_photo_count BETWEEN 0 AND photo_count),
      set_confirmed_at_utc_ms INTEGER NOT NULL,set_utc_offset_minutes INTEGER NOT NULL CHECK(set_utc_offset_minutes BETWEEN -840 AND 840),
      comparison_state TEXT NOT NULL CHECK(comparison_state IN ('not_requested','pending','succeeded','failed','cancelled','interrupted','discarded')),
      comparison_failure_code TEXT CHECK(comparison_failure_code IS NULL OR length(comparison_failure_code)<=64),
      discovery_state TEXT NOT NULL CHECK(discovery_state IN ('not_applicable','not_requested','pending','succeeded','applied','failed','cancelled','interrupted','discarded')),
      discovery_failure_code TEXT CHECK(discovery_failure_code IS NULL OR length(discovery_failure_code)<=64))''',
    );
    await db.execute(
      '''CREATE TABLE inspection_record_bundle_photos (
      record_id INTEGER NOT NULL REFERENCES inspection_record_bundle_evidence(record_id) ON DELETE CASCADE,
      position INTEGER NOT NULL CHECK(position BETWEEN 0 AND 2),slot TEXT NOT NULL CHECK(slot IN ('P1','P2','P3')),
      source_photo_id TEXT NOT NULL CHECK(length(source_photo_id)=48 AND source_photo_id NOT GLOB '*[^0-9a-f]*'),
      photo_source TEXT NOT NULL CHECK(photo_source IN ('camera','gallery')),
      photo_added_at_utc_ms INTEGER NOT NULL,photo_utc_offset_minutes INTEGER NOT NULL CHECK(photo_utc_offset_minutes BETWEEN -840 AND 840),
      mime_type TEXT NOT NULL CHECK(mime_type IN ('image/jpeg','image/png','image/webp')),
      byte_length INTEGER NOT NULL CHECK(byte_length>0 AND byte_length<=20971520),width INTEGER NOT NULL CHECK(width>0),height INTEGER NOT NULL CHECK(height>0 AND width*height<=50000000),
      photo_status TEXT NOT NULL CHECK(photo_status IN ('saved','omitted_by_user','omitted_unavailable')),
      photo_token TEXT UNIQUE CHECK(photo_token IS NULL OR (length(photo_token)=48 AND photo_token NOT GLOB '*[^0-9a-f]*')),
      CHECK((photo_status='saved' AND photo_token IS NOT NULL) OR (photo_status<>'saved' AND photo_token IS NULL)),
      CHECK(slot='P'||(position+1)),PRIMARY KEY(record_id,position),UNIQUE(record_id,source_photo_id))''',
    );
    await db.execute(
      '''CREATE TABLE inspection_record_bundle_items (
      record_id INTEGER NOT NULL REFERENCES inspection_record_bundle_evidence(record_id) ON DELETE CASCADE,
      source_item_id INTEGER NOT NULL CHECK(source_item_id>0),
      result_state TEXT NOT NULL CHECK(result_state IN ('result','unmapped','unanalyzed')),
      kind_key TEXT,kind_label TEXT,mapping_revision INTEGER,
      source_analysis_id INTEGER CHECK(source_analysis_id IS NULL OR source_analysis_id>0),
      source_purpose TEXT CHECK(source_purpose IS NULL OR source_purpose IN ('comparison','discovery')),
      original_verdict TEXT CHECK(original_verdict IS NULL OR original_verdict IN ('seen','not_seen','uncertain')),
      user_verdict TEXT CHECK(user_verdict IS NULL OR user_verdict IN ('seen','not_seen','uncertain')),user_updated_at_utc_ms INTEGER,
      completed_at_utc_ms INTEGER,configured_model TEXT,catalog_version TEXT,prompt_version TEXT,
      schema_version INTEGER CHECK(schema_version IS NULL OR schema_version=2),aggregation_version TEXT,
      photo_findings_json TEXT CHECK(photo_findings_json IS NULL OR length(CAST(photo_findings_json AS BLOB))<=8192),
      PRIMARY KEY(record_id,source_item_id),
      FOREIGN KEY(record_id,source_item_id) REFERENCES inspection_record_items(record_id,source_item_id) ON DELETE CASCADE,
      CHECK((result_state='unmapped' AND kind_key IS NULL AND kind_label IS NULL AND mapping_revision IS NULL) OR (result_state<>'unmapped' AND kind_key IS NOT NULL AND kind_label IS NOT NULL AND mapping_revision>0)),
      CHECK((user_verdict IS NULL AND user_updated_at_utc_ms IS NULL) OR (user_verdict IS NOT NULL AND user_updated_at_utc_ms IS NOT NULL)),
      CHECK((result_state='result' AND source_analysis_id IS NOT NULL AND source_purpose IS NOT NULL AND original_verdict IS NOT NULL AND completed_at_utc_ms IS NOT NULL AND configured_model IS NOT NULL AND catalog_version IS NOT NULL AND prompt_version IS NOT NULL AND schema_version=2 AND aggregation_version='any_seen_v1' AND photo_findings_json IS NOT NULL) OR
        (result_state<>'result' AND source_analysis_id IS NULL AND source_purpose IS NULL AND original_verdict IS NULL AND user_verdict IS NULL AND user_updated_at_utc_ms IS NULL AND completed_at_utc_ms IS NULL AND configured_model IS NULL AND catalog_version IS NULL AND prompt_version IS NULL AND schema_version IS NULL AND aggregation_version IS NULL AND photo_findings_json IS NULL)))''',
    );
  }
}
