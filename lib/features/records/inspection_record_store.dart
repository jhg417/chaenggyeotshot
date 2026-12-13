part of '../trips/trip_repository.dart';

class _InspectionRecordStore {
  _InspectionRecordStore(this.db);
  final Database db;
  static Future<void> create(DatabaseExecutor db) async {
    await db.execute('''CREATE TABLE inspection_records (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      owner_id TEXT NOT NULL CHECK(length(trim(owner_id)) > 0),
      source_trip_id INTEGER NOT NULL CHECK(source_trip_id > 0),
      trip_name TEXT NOT NULL CHECK(length(trim(trip_name)) > 0),
      stage TEXT NOT NULL CHECK(stage IN ('departure','returning')),
      saved_at_utc_ms INTEGER NOT NULL,
      saved_offset_minutes INTEGER NOT NULL CHECK(saved_offset_minutes BETWEEN -840 AND 840),
      snapshot_format INTEGER NOT NULL DEFAULT 1 CHECK(snapshot_format=1),
      total_item_count INTEGER NOT NULL CHECK(total_item_count >= 0),
      target_count INTEGER NOT NULL CHECK(target_count > 0 AND target_count <= total_item_count),
      completed_count INTEGER NOT NULL CHECK(completed_count >= 0 AND completed_count <= target_count),
      request_key TEXT NOT NULL CHECK(length(trim(request_key)) > 0),
      UNIQUE(owner_id,request_key))''');
    await db.execute('''CREATE TABLE inspection_record_items (
      record_id INTEGER NOT NULL REFERENCES inspection_records(id) ON DELETE CASCADE,
      position INTEGER NOT NULL CHECK(position >= 0),
      source_item_id INTEGER NOT NULL CHECK(source_item_id > 0),
      name TEXT NOT NULL CHECK(length(trim(name)) > 0),
      quantity INTEGER NOT NULL CHECK(typeof(quantity)='integer' AND quantity > 0),
      memo TEXT NOT NULL,
      departure_checked INTEGER NOT NULL CHECK(departure_checked IN (0,1)),
      return_checked INTEGER NOT NULL CHECK(return_checked IN (0,1)),
      return_target INTEGER NOT NULL CHECK(return_target IN (0,1)),
      is_return_only INTEGER NOT NULL CHECK(is_return_only IN (0,1)),
      PRIMARY KEY(record_id,position), UNIQUE(record_id,source_item_id))''');
    await db.execute(
      'CREATE INDEX records_by_owner ON inspection_records(owner_id,saved_at_utc_ms DESC,id DESC)',
    );
    await db.execute(
      'CREATE INDEX records_by_trip ON inspection_records(owner_id,source_trip_id,saved_at_utc_ms DESC,id DESC)',
    );
  }

  static const _select = '''SELECT r.*, e.record_id AS legacy_evidence_id,e.evidence_format,e.photo_status,e.photo_token,
      b.record_id AS bundle_evidence_id,b.attachment_format AS bundle_attachment_format,
      b.photo_count AS bundle_photo_count,b.saved_photo_count AS bundle_saved_photo_count,
      o.record_id AS open_evidence_id,o.attachment_format AS open_attachment_format,
      o.photo_count AS open_photo_count,o.saved_photo_count AS open_saved_photo_count,
      EXISTS(SELECT 1 FROM trips t WHERE t.id=r.source_trip_id AND t.owner_id=r.owner_id) AS source_trip_exists
      FROM inspection_records r LEFT JOIN inspection_record_evidence e ON e.record_id=r.id
      LEFT JOIN inspection_record_bundle_evidence b ON b.record_id=r.id
      LEFT JOIN inspection_record_open_evidence o ON o.record_id=r.id''';

  Future<InspectionRecordDetail> save(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    String requestKey,
  ) async {
    SqliteTripRepository._validateOwner(ownerId);
    return db.transaction((txn) async {
      final existing = await _RecordEvidenceStore._find(
        txn,
        ownerId,
        tripId,
        stage,
        requestKey,
      );
      if (existing != null) return existing;
      await SqliteTripRepository._checkTrip(txn, ownerId, tripId);
      final trips = await txn.query(
        'trips',
        where: 'id=? AND owner_id=?',
        whereArgs: [tripId, ownerId],
      );
      final rows = await txn.query(
        'packing_items',
        where: 'trip_id=?',
        whereArgs: [tripId],
        orderBy: 'id',
      );
      final items = rows
          .map(SqliteTripRepository._itemFromRow)
          .toList(growable: false);
      final id = await _insertSnapshot(
        txn,
        ownerId,
        tripId,
        stage,
        requestKey,
        trips.single['name'] as String,
        items,
      );
      await txn.insert('inspection_record_evidence', {
        'record_id': id,
        'evidence_format': 0,
        'photo_status': 'legacy',
      });
      return _detail(txn, ownerId, id);
    });
  }

  static Future<int> _insertSnapshot(
    DatabaseExecutor txn,
    String ownerId,
    int tripId,
    ChecklistStage stage,
    String requestKey,
    String tripName,
    List<PackingItem> items,
  ) async {
    final targets = items
        .where((item) => item.isTargetFor(stage))
        .toList(growable: false);
    if (targets.isEmpty) {
      throw const RegistrationException('저장할 대상이 없어요. 준비물이나 복귀 대상을 먼저 추가해주세요.');
    }
    final now = DateTime.now();
    final id = await txn.insert('inspection_records', {
      'owner_id': ownerId,
      'source_trip_id': tripId,
      'trip_name': tripName,
      'stage': stage.name,
      'saved_at_utc_ms': now.millisecondsSinceEpoch,
      'saved_offset_minutes': now.timeZoneOffset.inMinutes,
      'total_item_count': items.length,
      'target_count': targets.length,
      'completed_count': targets
          .where((item) => item.isCheckedFor(stage))
          .length,
      'request_key': requestKey,
    });
    final batch = txn.batch();
    for (final (position, item) in items.indexed) {
      batch.insert('inspection_record_items', {
        'record_id': id,
        'position': position,
        'source_item_id': item.id,
        'name': item.name,
        'quantity': item.quantity,
        'memo': item.memo,
        'departure_checked': item.departureChecked ? 1 : 0,
        'return_checked': item.returnChecked ? 1 : 0,
        'return_target': item.returnTarget ? 1 : 0,
        'is_return_only': item.isReturnOnly ? 1 : 0,
      });
    }
    await batch.commit(noResult: true);
    return id;
  }

  Future<RecordPage> list(
    String ownerId, {
    int? tripId,
    ChecklistStage? stage,
    RecordCursor? cursor,
    int limit = 30,
  }) async {
    SqliteTripRepository._validateOwner(ownerId);
    if (limit < 1 || limit > 100) {
      throw const RegistrationException('기록 조회 범위가 올바르지 않아요.');
    }
    final where = <String>['r.owner_id=?'];
    final args = <Object?>[ownerId];
    if (tripId != null) {
      where.add('r.source_trip_id=?');
      args.add(tripId);
    }
    if (stage != null) {
      where.add('r.stage=?');
      args.add(stage.name);
    }
    if (cursor != null) {
      where.add(
        '(r.saved_at_utc_ms < ? OR (r.saved_at_utc_ms = ? AND r.id < ?))',
      );
      args.addAll([cursor.savedAtUtcMs, cursor.savedAtUtcMs, cursor.id]);
    }
    final rows = await db.rawQuery(
      '$_select WHERE ${where.join(' AND ')} ORDER BY r.saved_at_utc_ms DESC,r.id DESC LIMIT ?',
      [...args, limit + 1],
    );
    final records = rows.take(limit).map(_summary).toList(growable: false);
    return RecordPage(
      records: records,
      nextCursor: rows.length > limit
          ? RecordCursor(records.last.savedAtUtcMs, records.last.id)
          : null,
    );
  }

  Future<InspectionRecordDetail> get(String ownerId, int id) async {
    SqliteTripRepository._validateOwner(ownerId);
    return db.transaction((txn) => _detail(txn, ownerId, id));
  }

  static Future<InspectionRecordDetail> _detail(
    DatabaseExecutor txn,
    String ownerId,
    int id,
  ) async {
    final headers = await txn.rawQuery(
      '$_select WHERE r.id=? AND r.owner_id=?',
      [id, ownerId],
    );
    if (headers.length != 1) throw const TripAccessException();
    final summary = _summary(headers.single);
    final rows = await txn.query(
      'inspection_record_items',
      where: 'record_id=?',
      whereArgs: [id],
      orderBy: 'position',
    );
    final items = <PackingItem>[];
    for (final (position, row) in rows.indexed) {
      if (row['position'] != position) {
        throw const FormatException('Invalid record order');
      }
      items.add(
        SqliteTripRepository._itemFromRow({
          ...row,
          'id': row['source_item_id'],
          'trip_id': summary.sourceTripId,
          // Importance is not recorded in the supported historical formats.
          'is_important': 0,
          'category': PackingCategory.unclassified.name,
        }),
      );
    }
    final targets = items
        .where((item) => item.isTargetFor(summary.stage))
        .toList(growable: false);
    if (items.length != summary.totalItemCount ||
        targets.length != summary.targetCount ||
        targets.where((item) => item.isCheckedFor(summary.stage)).length !=
            summary.completedCount) {
      throw const FormatException('Invalid record counts');
    }
    try {
      final evidence = await _RecordEvidenceStore.read(
        txn,
        summary,
        items,
        ownerId,
      );
      return InspectionRecordDetail(
        summary: summary,
        items: items,
        evidence: evidence,
      );
    } on Object {
      // Attachment corruption must not hide the independent check snapshot.
      return InspectionRecordDetail(
        summary: summary,
        items: items,
        evidenceError: true,
      );
    }
  }

  static InspectionRecordSummary _summary(Map<String, Object?> row) {
    if (row['snapshot_format'] != 1) {
      throw const FormatException('Unknown snapshot format');
    }
    final total = row['total_item_count'] as int,
        target = row['target_count'] as int,
        done = row['completed_count'] as int;
    if (target < 1 || target > total || done < 0 || done > target) {
      throw const FormatException('Invalid record counts');
    }
    RecordEvidenceSummary? evidenceSummary;
    var evidenceError = false;
    try {
      if (row['open_evidence_id'] != null) {
        evidenceSummary = _OpenRecordStore.summary(row);
      } else if (row['bundle_evidence_id'] != null) {
        evidenceSummary = _BundleRecordStore.summary(row);
      } else {
        if (row['legacy_evidence_id'] == null) {
          throw const FormatException('Missing attachment family');
        }
        evidenceSummary = _RecordEvidenceStore._summary(row);
      }
    } on Object {
      evidenceError = true;
    }
    return InspectionRecordSummary(
      evidenceSummary: evidenceSummary,
      evidenceError: evidenceError,
      id: row['id'] as int,
      sourceTripId: row['source_trip_id'] as int,
      tripName: row['trip_name'] as String,
      stage: ChecklistStage.values.byName(row['stage'] as String),
      savedAtUtcMs: row['saved_at_utc_ms'] as int,
      savedOffsetMinutes: row['saved_offset_minutes'] as int,
      totalItemCount: total,
      targetCount: target,
      completedCount: done,
      sourceTripExists: row['source_trip_exists'] == 1,
    );
  }

  Future<void> delete(String ownerId, int id) async {
    await _RecordEvidenceStore(db).delete(ownerId, id);
  }
}
