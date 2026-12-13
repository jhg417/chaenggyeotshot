part of 'trip_repository.dart';

class _ReturnReviewStore {
  _ReturnReviewStore(this.db);
  final Database db;

  Future<ReturnCheckReview> prepare(String ownerId, int tripId) =>
      db.transaction((txn) => _snapshot(txn, ownerId, tripId));

  Future<ReturnCheckReview> _snapshot(
    DatabaseExecutor txn,
    String ownerId,
    int tripId,
  ) async {
    await SqliteTripRepository._checkTrip(txn, ownerId, tripId);
    final tripRows = await txn.query(
      'trips',
      where: 'id=? AND owner_id=?',
      whereArgs: [tripId, ownerId],
    );
    final rows = await txn.rawQuery(
      '''SELECT p.*, m.type_key, m.mapping_revision
      FROM packing_items p LEFT JOIN packing_item_ai_types m
      ON m.item_id=p.id AND m.trip_id=p.trip_id AND m.owner_id=?
      WHERE p.trip_id=? ORDER BY p.id''',
      [ownerId, tripId],
    );
    final photoRows = await txn.query(
      'stage_photos',
      where: 'owner_id=? AND trip_id=? AND stage=?',
      whereArgs: [ownerId, tripId, ChecklistStage.returning.name],
    );
    final headers = await txn.query(
      'ai_analyses',
      where: 'owner_id=? AND trip_id=? AND stage=?',
      whereArgs: [ownerId, tripId, ChecklistStage.returning.name],
      orderBy: 'id',
    );
    final results = await txn.rawQuery(
      '''SELECT i.* FROM ai_analysis_items i
      JOIN ai_analyses a ON a.id=i.analysis_id
      WHERE a.owner_id=? AND a.trip_id=? AND a.stage=?
      ORDER BY i.analysis_id,i.source_item_id''',
      [ownerId, tripId, ChecklistStage.returning.name],
    );
    final metadata = [
      for (final row in rows)
        if (row['return_target'] == 1)
          Map<String, Object?>.from(row)
            ..remove('departure_checked')
            ..remove('is_important')
            ..remove('return_checked'),
    ];
    final bundle = await _BundleStore(db)
        ._overview(txn, ownerId, tripId, ChecklistStage.returning);
    final open = await _OpenStore(db)
        ._overview(txn, ownerId, tripId, ChecklistStage.returning);
    final openRows = <Object?>[
      await txn.query(
        'open_item_profiles',
        where: 'owner_id=? AND trip_id=?',
        whereArgs: [ownerId, tripId],
        orderBy: 'item_id',
      ),
      await txn.query(
        'open_analysis_runs',
        where: 'owner_id=? AND trip_id=? AND stage=?',
        whereArgs: [ownerId, tripId, ChecklistStage.returning.name],
        orderBy: 'id',
      ),
    ];
    final openResults = await txn.rawQuery(
      'SELECT i.* FROM open_analysis_item_results i JOIN open_analysis_runs a ON a.id=i.analysis_id WHERE a.owner_id=? AND a.trip_id=? AND a.stage=? ORDER BY i.analysis_id,i.source_item_id',
      [ownerId, tripId, ChecklistStage.returning.name],
    );
    final setRows = await txn.query(
      'photo_sets',
      where: 'owner_id=? AND trip_id=? AND stage=? AND is_current=1',
      whereArgs: [ownerId, tripId, ChecklistStage.returning.name],
    );
    final bundleRows = <Object?>[setRows];
    if (!bundle.set.isLegacy) {
      bundleRows.add(
        await txn.query(
          'photo_set_members',
          where: 'set_id=?',
          whereArgs: [bundle.set.setId],
          orderBy: 'position',
        ),
      );
      bundleRows.add(
        await txn.query(
          'bundle_analyses',
          where: 'owner_id=? AND trip_id=? AND stage=? AND set_id=?',
          whereArgs: [
            ownerId,
            tripId,
            ChecklistStage.returning.name,
            bundle.set.setId,
          ],
          orderBy: 'id',
        ),
      );
      for (final table in ['bundle_photo_findings', 'bundle_analysis_items']) {
        bundleRows.add(
          await txn.rawQuery(
            'SELECT i.* FROM $table i JOIN bundle_analyses a ON a.id=i.analysis_id WHERE a.owner_id=? AND a.trip_id=? AND a.stage=? AND a.set_id=? ORDER BY i.analysis_id,${table == 'bundle_photo_findings' ? 'i.slot,i.type_key' : 'i.source_item_id'}',
            [ownerId, tripId, ChecklistStage.returning.name, bundle.set.setId],
          ),
        );
      }
    }
    final context = [
      tripRows,
      metadata,
      photoRows,
      headers,
      results,
      bundleRows,
      openRows,
    ];
    return ReturnCheckReview(
      ownerId: ownerId,
      tripId: tripId,
      items: rows
          .map(SqliteTripRepository._itemFromRow)
          .toList(growable: false),
      photo: photoRows.isEmpty
          ? null
          : _PhotoStore._photoFromRow(photoRows.single),
      analysis: await _AnalysisStore(db)
          ._overview(txn, ownerId, tripId, ChecklistStage.returning),
      fingerprint: jsonEncode([...context, openResults]),
      contextFingerprint: jsonEncode([
        ...context,
        [
          for (final row in openResults)
            Map<String, Object?>.of(row)
              ..remove('user_verdict')
              ..remove('user_updated_at_utc_ms'),
        ],
      ]),
      openVerdictStamps: Map.unmodifiable({
        for (final row in openResults)
          (row['analysis_id'] as int, row['source_item_id'] as int): (
            verdict: row['user_verdict'] as String?,
            updatedAt: row['user_updated_at_utc_ms'] as int?,
          ),
      }),
      bundleAnalysis: bundle.set.isLegacy ? null : bundle,
      openAnalysis: open,
    );
  }

  Future<List<PackingItem>> apply(
    ReturnCheckReview review,
    Map<int, bool> choices,
    bool Function() isCurrent,
  ) {
    // Freeze caller input before waiting for SQLite's transaction queue.
    final selected = Map<int, bool>.unmodifiable(choices);
    return db.transaction((txn) async {
      void guard() {
        if (!isCurrent()) throw const ReturnReviewStaleException();
      }

      guard();
      final current = await _snapshot(txn, review.ownerId, review.tripId);
      final ids = current.items.map((item) => item.id).toSet();
      if (current.fingerprint != review.fingerprint ||
          selected.length != ids.length ||
          !selected.keys.every(ids.contains) ||
          review.items.length != ids.length ||
          !review.items.every((item) => ids.contains(item.id))) {
        throw const ReturnReviewStaleException();
      }
      for (final item in review.items) {
        final desired = selected[item.id]!;
        if (desired == item.returnChecked) continue;
        final changed = await txn.update(
          'packing_items',
          {'return_checked': desired ? 1 : 0},
          where: 'id=? AND trip_id=? AND return_target=1 AND return_checked IN (?,?)',
          whereArgs: [
            item.id,
            review.tripId,
            item.returnChecked ? 1 : 0,
            desired ? 1 : 0,
          ],
        );
        if (changed != 1) throw const ReturnReviewStaleException();
      }
      final saved = await txn.query(
        'packing_items',
        where: 'trip_id=?',
        whereArgs: [review.tripId],
        orderBy: 'id',
      );
      guard();
      return saved
          .map(SqliteTripRepository._itemFromRow)
          .toList(growable: false);
    });
  }
}
