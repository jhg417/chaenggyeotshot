part of '../trips/trip_repository.dart';

/// Independent format3 archives. Source IDs are provenance, never live FKs.
class _OpenRecordStore {
  _OpenRecordStore(this.db);
  final Database db;

  static Future<void> create(DatabaseExecutor db) async {
    await db.execute('''CREATE TABLE inspection_record_open_evidence (
      record_id INTEGER PRIMARY KEY REFERENCES inspection_records(id) ON DELETE CASCADE,
      attachment_format INTEGER NOT NULL CHECK(attachment_format=3),
      source_set_id TEXT NOT NULL,
      photo_context_key TEXT NOT NULL,
      photo_count INTEGER NOT NULL CHECK(photo_count BETWEEN 0 AND 3),
      saved_photo_count INTEGER NOT NULL CHECK(saved_photo_count BETWEEN 0 AND photo_count),
      set_confirmed_at_utc_ms INTEGER NOT NULL,
      set_utc_offset_minutes INTEGER NOT NULL CHECK(set_utc_offset_minutes BETWEEN -840 AND 840),
      comparison_state TEXT NOT NULL, comparison_failure_code TEXT,
      discovery_state TEXT NOT NULL, discovery_failure_code TEXT)''');
    await db.execute('''CREATE TABLE inspection_record_open_photos (
      record_id INTEGER NOT NULL REFERENCES inspection_record_open_evidence(record_id) ON DELETE CASCADE,
      position INTEGER NOT NULL CHECK(position BETWEEN 0 AND 2),
      slot TEXT NOT NULL CHECK(slot='P'||(position+1)),
      source_photo_id TEXT NOT NULL CHECK(length(source_photo_id)=48 AND source_photo_id NOT GLOB '*[^0-9a-f]*'),
      photo_source TEXT NOT NULL CHECK(photo_source IN ('camera','gallery')),
      photo_added_at_utc_ms INTEGER NOT NULL,
      photo_utc_offset_minutes INTEGER NOT NULL CHECK(photo_utc_offset_minutes BETWEEN -840 AND 840),
      mime_type TEXT NOT NULL CHECK(mime_type IN ('image/jpeg','image/png','image/webp')),
      byte_length INTEGER NOT NULL CHECK(byte_length>0 AND byte_length<=20971520),
      width INTEGER NOT NULL CHECK(width>0), height INTEGER NOT NULL CHECK(height>0 AND width*height<=50000000),
      photo_status TEXT NOT NULL CHECK(photo_status IN ('saved','omitted_by_user','omitted_unavailable')),
      photo_token TEXT UNIQUE CHECK(photo_token IS NULL OR (length(photo_token)=48 AND photo_token NOT GLOB '*[^0-9a-f]*')),
      CHECK((photo_status='saved')=(photo_token IS NOT NULL)),
      PRIMARY KEY(record_id,position),UNIQUE(record_id,source_photo_id))''');
    await db.execute(
      '''CREATE TABLE inspection_record_open_items (
      record_id INTEGER NOT NULL REFERENCES inspection_record_open_evidence(record_id) ON DELETE CASCADE,
      source_item_id INTEGER NOT NULL CHECK(source_item_id>0),
      result_state TEXT NOT NULL CHECK(result_state IN ('result','unmapped','unanalyzed','stale')),
      result_origin TEXT NOT NULL CHECK(result_origin IN ('legacySingle','legacyBundle','openDiscovery','openComparison','unanalyzed')),
      snapshot_json TEXT NOT NULL CHECK(length(CAST(snapshot_json AS BLOB))<=32768),
      PRIMARY KEY(record_id,source_item_id),
      FOREIGN KEY(record_id,source_item_id) REFERENCES inspection_record_items(record_id,source_item_id) ON DELETE CASCADE)''',
    );
  }

  Future<RecordEvidenceDraft> snapshot(
    DatabaseExecutor txn,
    RecordEvidenceDraft base,
  ) async {
    final open = await _OpenStore(db)
        ._overview(txn, base.ownerId, base.tripId, base.stage);
    if (open.profiles.isEmpty &&
        open.results.isEmpty &&
        open.staleResults.isEmpty &&
        open.latestState == null &&
        open.discoveryState == null) {
      return base;
    }
    final profiles = {for (final p in open.profiles) p.itemId: p};
    final results = <int, RecordAiResult>{};
    for (final item in base.targets) {
      final result = open.results[item.id] ?? open.staleResults[item.id];
      final profile = profiles[item.id];
      final old = base.evidence.results[item.id]!;
      if (result != null) {
        final subjects = await txn.rawQuery(
          'SELECT s.comparison_name FROM open_analysis_subjects s JOIN open_analysis_runs r ON r.id=s.analysis_id WHERE s.analysis_id=? AND s.subject_key=? AND r.owner_id=? AND r.trip_id=? AND r.stage=?',
          [
            result.analysisId,
            result.subjectKey,
            base.ownerId,
            base.tripId,
            base.stage.name,
          ],
        );
        if (subjects.length != 1) {
          throw const FormatException('Missing record source subject');
        }
        results[item.id] = RecordAiResult(
          itemId: item.id,
          state: result.stale
              ? RecordAiResultState.stale
              : RecordAiResultState.result,
          origin: result.purpose == BundlePurpose.discovery
              ? RecordResultOrigin.openDiscovery
              : RecordResultOrigin.openComparison,
          comparisonName: result.comparisonName,
          originalName: subjects.single['comparison_name'] as String,
          comparisonHint: result.hint,
          subjectKey: result.subjectKey,
          photoContextKey: result.photoContextKey,
          mappingRevision: result.profileRevision,
          contextRevision: result.contextRevision,
          indistinguishable: result.indistinguishable,
          source: AnalysisResultSource.values.byName(result.purpose.name),
          sourceLocalId: result.analysisId,
          original: result.original,
          override: result.override,
          userUpdatedAtUtcMs: result.userUpdatedAtUtcMs,
          completedAtUtcMs: result.completedAtUtcMs,
          model: result.model,
          promptVersion: result.promptVersion,
          schemaVersion: 3,
          bundle: RecordBundleItemEvidence(
            aggregationVersion: result.aggregationVersion,
            findings: [
              for (final f in result.findings)
                RecordPhotoFinding(
                  slot: f.slot,
                  photoId: f.photoId,
                  kindKey: result.subjectKey,
                  verdict: f.finding.verdict,
                  reason: f.finding.reason,
                ),
            ],
          ),
        );
      } else {
        results[item.id] = _fromJson({
          ..._json(old),
          'origin': old.state == RecordAiResultState.result
              ? (old.bundle == null ? 'legacySingle' : 'legacyBundle')
              : 'unanalyzed',
          'comparisonName': old.state == RecordAiResultState.result
              ? null
              : profile?.comparisonName,
          'comparisonHint': old.state == RecordAiResultState.result
              ? null
              : profile?.hint,
        });
      }
    }
    final previous = base.evidence;
    final discoveryHeaders = open.discoveryRequestId == null
        ? <Map<String, Object?>>[]
        : await txn.query(
            'open_analysis_runs',
            columns: ['failure_code'],
            where: 'owner_id=? AND trip_id=? AND stage=? AND request_id=? AND purpose=?',
            whereArgs: [
              base.ownerId,
              base.tripId,
              base.stage.name,
              open.discoveryRequestId,
              'discovery',
            ],
          );
    final photos = base.photos;
    final attachment =
        previous.bundle ??
        RecordBundleAttachment(
          setId: base.photo?.id ?? '0' * 48,
          confirmedAtUtcMs: base.photo?.addedAtUtcMs ?? 0,
          utcOffsetMinutes: base.photo?.utcOffsetMinutes ?? 0,
          photos: [
            for (final p in photos)
              RecordBundlePhoto(photo: p, status: RecordPhotoStatus.saved),
          ],
        );
    final evidence = RecordEvidence(
      format: 3,
      photoStatus: previous.photoStatus,
      comparisonState: open.latestState?.name ?? previous.comparisonState,
      comparisonFailureCode: open.latestState == null
          ? previous.comparisonFailureCode
          : open.latestFailureCode,
      discoveryState: open.discoveryState?.name ?? previous.discoveryState,
      discoveryFailureCode: open.discoveryState == null
          ? previous.discoveryFailureCode
          : discoveryHeaders.singleOrNull?['failure_code'] as String?,
      results: results,
      bundle: attachment,
    );
    return RecordEvidenceDraft(
      ownerId: base.ownerId,
      tripId: base.tripId,
      stage: base.stage,
      tripName: base.tripName,
      items: base.items,
      photo: null,
      evidence: evidence,
      fingerprint: jsonEncode([
        base.fingerprint,
        open.set.contextKey,
        [
          for (final p in open.profiles)
            [
              p.itemId,
              p.comparisonName,
              p.hint,
              p.revision,
              p.departureContextRevision,
              p.returnContextRevision,
            ],
        ],
        open.latestRequestId,
        open.discoveryRequestId,
        evidence.comparisonState,
        evidence.discoveryState,
        evidence.comparisonFailureCode,
        evidence.discoveryFailureCode,
        [for (final r in results.values) _json(r)],
      ]),
    );
  }

  static Map<String, Object?> _json(RecordAiResult r) => {
    ..._RecordEvidenceStore._resultValues(r),
    'origin': r.origin?.name,
    'comparisonName': r.comparisonName,
    'originalName': r.originalName,
    'comparisonHint': r.comparisonHint,
    'subjectKey': r.subjectKey,
    'photoContextKey': r.photoContextKey,
    'contextRevision': r.contextRevision,
    'indistinguishable': r.indistinguishable,
    'aggregationVersion': r.bundle?.aggregationVersion,
    'findings': r.bundle == null
        ? null
        : [
            for (final f in r.bundle!.findings)
              {
                'slot': f.slot,
                'photoId': f.photoId,
                'key': f.kindKey,
                'verdict': f.verdict.key,
                'reason': f.reason,
              },
          ],
  };

  static RecordAiResult _fromJson(Map<String, Object?> r) {
    final rawFindings = r['findings'];
    final findings = <RecordPhotoFinding>[];
    if (rawFindings != null) {
      if (rawFindings is! List || rawFindings.length > 3) {
        throw const FormatException('Invalid archive observations');
      }
      final slots = <String>{};
      for (final value in rawFindings) {
        if (value is! Map ||
            value.length != 5 ||
            value['slot'] is! String ||
            !RegExp(r'^P[1-3]$').hasMatch(value['slot'] as String) ||
            !slots.add(value['slot'] as String) ||
            value['photoId'] is! String ||
            !_RecordEvidenceStore._token.hasMatch(value['photoId'] as String) ||
            value['key'] is! String ||
            value['reason'] is! String ||
            (value['reason'] as String).trim().isEmpty ||
            (value['reason'] as String).runes.length > 120) {
          throw const FormatException('Invalid archive observation');
        }
        findings.add(
          RecordPhotoFinding(
            slot: value['slot'] as String,
            photoId: value['photoId'] as String,
            kindKey: value['key'] as String,
            verdict: AnalysisVerdict.fromKey(value['verdict'] as String),
            reason: value['reason'] as String,
          ),
        );
      }
    }
    final state = RecordAiResultState.values.byName(
      r['result_state'] as String,
    );
    final origin = r['origin'] == null
        ? null
        : RecordResultOrigin.values.byName(r['origin'] as String);
    final analyzed =
        state == RecordAiResultState.result ||
        state == RecordAiResultState.stale;
    if (analyzed &&
        (r['original_verdict'] == null ||
            r['source_local_id'] is! int ||
            r['result_source'] == null ||
            r['configured_model'] is! String ||
            r['completed_at_utc_ms'] is! int ||
            r['schema_version'] is! int)) {
      throw const FormatException('Invalid archive source');
    }
    if ((r['user_verdict'] == null) != (r['user_updated_at_utc_ms'] == null)) {
      throw const FormatException('Invalid archive override');
    }
    return RecordAiResult(
      itemId: r['source_item_id'] as int,
      state: state,
      origin: origin,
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
      comparisonName: r['comparisonName'] as String?,
      originalName: r['originalName'] as String?,
      comparisonHint: r['comparisonHint'] as String?,
      subjectKey: r['subjectKey'] as String?,
      photoContextKey: r['photoContextKey'] as String?,
      contextRevision: r['contextRevision'] as int?,
      indistinguishable: r['indistinguishable'] as bool? ?? false,
      bundle: rawFindings == null
          ? null
          : RecordBundleItemEvidence(
              aggregationVersion: r['aggregationVersion'] as String,
              findings: findings,
            ),
    );
  }

  static void _validateResult(
    RecordAiResult r,
    List<RecordBundlePhoto> photos,
  ) {
    final analyzed =
        r.state == RecordAiResultState.result ||
        r.state == RecordAiResultState.stale;
    if (!analyzed) {
      if (r.origin != RecordResultOrigin.unanalyzed ||
          r.original != null ||
          r.override != null ||
          r.sourceLocalId != null ||
          r.source != null ||
          r.bundle != null ||
          r.schemaVersion != null) {
        throw const FormatException('Invalid unanalyzed archive');
      }
      return;
    }
    if (r.sourceLocalId == null ||
        r.sourceLocalId! < 1 ||
        r.original == null ||
        r.model == null ||
        r.model!.trim().isEmpty ||
        r.promptVersion == null ||
        r.promptVersion!.trim().isEmpty ||
        r.completedAtUtcMs == null ||
        r.mappingRevision == null ||
        r.mappingRevision! < 1) {
      throw const FormatException('Invalid archived analysis');
    }
    final open =
        r.origin == RecordResultOrigin.openDiscovery ||
        r.origin == RecordResultOrigin.openComparison;
    if (open) {
      final discovery = r.origin == RecordResultOrigin.openDiscovery;
      if (r.schemaVersion != 3 ||
          r.bundle == null ||
          r.bundle!.findings.isEmpty ||
          r.bundle!.aggregationVersion != openAggregationVersion ||
          r.source?.name != (discovery ? 'discovery' : 'comparison') ||
          r.subjectKey == null ||
          !RegExp(
            discovery ? r'^C(?:[1-9]|1[0-9]|20)$' : r'^T(?:[1-9]|1[0-9]|20)$',
          ).hasMatch(r.subjectKey!) ||
          r.contextRevision == null ||
          r.contextRevision! < 1 ||
          r.photoContextKey == null ||
          r.photoContextKey!.isEmpty ||
          r.comparisonName == null ||
          r.comparisonName!.trim().isEmpty ||
          r.comparisonName!.runes.length > 80 ||
          r.originalName == null ||
          r.originalName!.trim().isEmpty ||
          r.originalName!.runes.length > 80 ||
          r.comparisonHint == null ||
          r.comparisonHint!.runes.length > 160 ||
          r.bundle!.findings.any((f) => f.kindKey != r.subjectKey) ||
          (discovery &&
              r.bundle!.findings.any(
                (f) => f.verdict == AnalysisVerdict.notSeen,
              ))) {
        throw const FormatException('Invalid archived open source');
      }
    } else if (r.origin == RecordResultOrigin.legacySingle) {
      if (r.schemaVersion != 1 ||
          r.bundle != null ||
          r.reason == null ||
          r.reason!.trim().isEmpty ||
          r.reason!.runes.length > 120) {
        throw const FormatException('Invalid archived single source');
      }
    } else if (r.origin == RecordResultOrigin.legacyBundle) {
      if (r.schemaVersion != 2 ||
          r.bundle == null ||
          r.bundle!.aggregationVersion != bundleAggregationVersion ||
          r.bundle!.findings.any((f) => f.kindKey != r.kindKey)) {
        throw const FormatException('Invalid archived bundle source');
      }
    } else {
      throw const FormatException('Missing archived source family');
    }
    if (!open &&
        (r.kindKey == null ||
            r.kindLabel == null ||
            r.catalogVersion == null)) {
      throw const FormatException('Missing historic catalog');
    }
    if (r.state == RecordAiResultState.result) {
      if (photos.isEmpty) {
        throw const FormatException('Missing current archive photo');
      }
      final findings = r.bundle?.findings;
      if (findings != null) {
        final bySlot = {
          for (final (position, p) in photos.indexed)
            'P${position + 1}': p.photo.id,
        };
        if (findings.any((f) => bySlot[f.slot] != f.photoId) ||
            (r.origin != RecordResultOrigin.openDiscovery &&
                findings.length != photos.length)) {
          throw const FormatException(
            'Invalid current archive photo correspondence',
          );
        }
      }
    }
  }

  Future<InspectionRecordDetail> save(
    RecordEvidenceDraft draft,
    String key,
    Map<int, String> tokens,
    Set<int> omitted,
    bool Function() isCurrent,
  ) => db.transaction((txn) async {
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
        current.evidence.format != 3) {
      throw const RecordEvidenceChanged();
    }
    final e = current.evidence, attachment = current.evidence.bundle!;
    final positions = Set<int>.from(
      Iterable.generate(attachment.photos.length),
    );
    if (!omitted.every(positions.contains) ||
        tokens.keys.any((p) => !positions.contains(p) || omitted.contains(p)) ||
        tokens.length != positions.length - omitted.length ||
        tokens.values.toSet().length != tokens.length) {
      throw const RegistrationException('기록 사진 보관 상태를 다시 확인해주세요.');
    }
    await _BundleRecordStore.requireAvailableTokens(txn, tokens.values);
    final id = await _InspectionRecordStore._insertSnapshot(
      txn,
      current.ownerId,
      current.tripId,
      current.stage,
      key,
      current.tripName,
      current.items,
    );
    await txn.insert('inspection_record_open_evidence', {
      'record_id': id,
      'attachment_format': 3,
      'source_set_id': attachment.setId,
      'photo_context_key': jsonEncode([
        for (final p in attachment.photos) p.photo.id,
      ]),
      'photo_count': attachment.photos.length,
      'saved_photo_count': tokens.length,
      'set_confirmed_at_utc_ms': attachment.confirmedAtUtcMs,
      'set_utc_offset_minutes': attachment.utcOffsetMinutes,
      'comparison_state': e.comparisonState,
      'comparison_failure_code': e.comparisonFailureCode,
      'discovery_state': e.discoveryState,
      'discovery_failure_code': e.discoveryFailureCode,
    });
    for (final (position, p) in attachment.photos.indexed) {
      final photo = p.photo;
      await txn.insert('inspection_record_open_photos', {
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
    for (final r in e.results.values) {
      final payload = jsonEncode(_json(r));
      if (utf8.encode(payload).length > 32768) {
        throw const FormatException('Archive too large');
      }
      await txn.insert('inspection_record_open_items', {
        'record_id': id,
        'source_item_id': r.itemId,
        'result_state': r.state.name,
        'result_origin': r.origin!.name,
        'snapshot_json': payload,
      });
    }
    final detail = await _InspectionRecordStore._detail(
      txn,
      current.ownerId,
      id,
    );
    if (detail.evidenceError) {
      throw const FormatException('Invalid format3 archive');
    }
    guard();
    return detail;
  });

  static RecordEvidenceSummary summary(Map<String, Object?> row) {
    if (row['open_attachment_format'] != 3 ||
        row['open_evidence_id'] == null ||
        row['legacy_evidence_id'] != null ||
        row['bundle_evidence_id'] != null) {
      throw const FormatException('Invalid attachment family');
    }
    final count = row['open_photo_count'] as int,
        saved = row['open_saved_photo_count'] as int;
    if (count < 0 || count > 3 || saved < 0 || saved > count) {
      throw const FormatException('Invalid archive photo count');
    }
    return RecordEvidenceSummary(
      format: 3,
      photoCount: count,
      savedPhotoCount: saved,
      photoStatus: count == 0
          ? RecordPhotoStatus.none
          : saved > 0
          ? RecordPhotoStatus.saved
          : RecordPhotoStatus.omittedByUser,
    );
  }

  static Future<RecordEvidence> read(
    DatabaseExecutor txn,
    InspectionRecordSummary summary,
    List<PackingItem> items,
    String owner,
  ) async {
    final headers = await txn.query(
      'inspection_record_open_evidence',
      where: 'record_id=?',
      whereArgs: [summary.id],
    );
    if (headers.length != 1) {
      throw const FormatException('Missing open attachment');
    }
    final h = headers.single;
    if (h['attachment_format'] != 3) {
      throw const FormatException('Unknown open format');
    }
    final rows = await txn.query(
      'inspection_record_open_photos',
      where: 'record_id=?',
      whereArgs: [summary.id],
      orderBy: 'position',
    );
    if (rows.length != h['photo_count']) {
      throw const FormatException('Missing archive photos');
    }
    final photos = <RecordBundlePhoto>[];
    for (final (position, row) in rows.indexed) {
      final token = row['photo_token'] as String?;
      final status = _RecordEvidenceStore._photoStatus(row['photo_status']);
      if (row['position'] != position ||
          row['slot'] != 'P${position + 1}' ||
          (status == RecordPhotoStatus.saved) != (token != null) ||
          (token != null && !_RecordEvidenceStore._token.hasMatch(token))) {
        throw const FormatException('Invalid archive photo reference');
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
            h['saved_photo_count'] ||
        jsonEncode([for (final p in photos) p.photo.id]) !=
            h['photo_context_key']) {
      throw const FormatException('Invalid archive photo counts');
    }
    final targets = items
        .where((i) => i.isTargetFor(summary.stage))
        .map((i) => i.id)
        .toSet();
    final resultRows = await txn.query(
      'inspection_record_open_items',
      where: 'record_id=?',
      whereArgs: [summary.id],
    );
    final results = <int, RecordAiResult>{};
    for (final row in resultRows) {
      final text = row['snapshot_json'] as String;
      if (utf8.encode(text).length > 32768) {
        throw const FormatException('Archive too large');
      }
      final result = _fromJson(
        Map<String, Object?>.from(jsonDecode(text) as Map),
      );
      _validateResult(result, photos);
      if (!targets.contains(result.itemId) ||
          result.itemId != row['source_item_id'] ||
          result.state.name != row['result_state'] ||
          result.origin?.name != row['result_origin']) {
        throw const FormatException('Invalid archived target');
      }
      results[result.itemId] = result;
    }
    if (results.length != targets.length) {
      throw const FormatException('Missing archived targets');
    }
    return RecordEvidence(
      format: 3,
      photoStatus: photos.isEmpty
          ? RecordPhotoStatus.none
          : photos.any((p) => p.status == RecordPhotoStatus.saved)
          ? RecordPhotoStatus.saved
          : RecordPhotoStatus.omittedByUser,
      comparisonState: h['comparison_state'] as String,
      comparisonFailureCode: h['comparison_failure_code'] as String?,
      discoveryState: h['discovery_state'] as String,
      discoveryFailureCode: h['discovery_failure_code'] as String?,
      results: results,
      bundle: RecordBundleAttachment(
        setId: h['source_set_id'] as String,
        confirmedAtUtcMs: h['set_confirmed_at_utc_ms'] as int,
        utcOffsetMinutes: h['set_utc_offset_minutes'] as int,
        photos: photos,
      ),
    );
  }
}
