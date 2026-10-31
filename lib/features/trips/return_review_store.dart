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
      WHERE p.trip_id=? AND p.return_target=1 ORDER BY p.id''',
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
        Map<String, Object?>.from(row)
          ..remove('departure_checked')
          ..remove('return_checked'),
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
      fingerprint: jsonEncode([
        tripRows,
        metadata,
        photoRows,
        headers,
        results,
      ]),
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
