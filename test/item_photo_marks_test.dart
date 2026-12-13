import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_models.dart';
import 'package:chaenggyeotshot/features/open_items/open_models.dart';
import 'package:chaenggyeotshot/features/open_items/item_photo_marks.dart';
import 'package:chaenggyeotshot/features/photos/photo_evidence_box.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('markers bind to current owner, stage, photo slot and item ID', () {
    const stage = ChecklistStage.returning;
    StagePhoto photo(String id) => StagePhoto(
      id: id,
      ownerId: 'owner',
      tripId: 1,
      stage: stage,
      source: PhotoSource.gallery,
      addedAtUtcMs: 0,
      utcOffsetMinutes: 0,
      info: const PhotoImageInfo(
        mimeType: 'image/png',
        byteLength: 100,
        width: 100,
        height: 70,
      ),
    );
    final set = BundlePhotoSet(
      ownerId: 'owner',
      tripId: 1,
      stage: stage,
      setId: 'set',
      photos: [photo('a'), photo('b')],
    );
    final items = List.generate(
      7,
      (i) => PackingItem(id: i, tripId: 1, name: '가방', quantity: 1, memo: ''),
    );
    OpenResult result(
      int id, {
      String slot = 'P1',
      String photoId = 'a',
      String? context,
      bool stale = false,
      bool ambiguous = false,
      bool located = true,
      AnalysisVerdict? override,
    }) => OpenResult(
      analysisId: 1,
      itemId: id,
      subjectKey: 'T$id',
      photoContextKey: context ?? set.contextKey,
      purpose: BundlePurpose.comparison,
      comparisonName: '가방',
      original: AnalysisVerdict.seen,
      override: override,
      completedAtUtcMs: 1,
      stale: stale,
      indistinguishable: ambiguous,
      findings: [
        OpenPhotoFinding(
          slot: slot,
          photoId: photoId,
          finding: AnalysisFinding(
            AnalysisVerdict.seen,
            '근거',
            box: located ? PhotoEvidenceBox.fromJson([0, 0, 200, 300]) : null,
          ),
        ),
      ],
    );
    final overview = OpenOverview(
      set: set,
      results: {
        0: result(0, slot: 'P2', photoId: 'b'),
        1: result(1, located: false),
        2: result(2, slot: 'P2'),
        3: result(3, context: 'old'),
        4: result(4, ambiguous: true),
        5: result(5, override: AnalysisVerdict.notSeen),
      },
      staleResults: {6: result(6, stale: true)},
    );
    List<MarkedItemPhoto> select(
      String owner,
      ChecklistStage stage,
      int trip,
    ) => markedItemPhotos(
      overview: overview,
      owner: owner,
      tripId: trip,
      stage: stage,
      items: items,
      qualifiers: {0: '개인', 1: '공용'},
    );
    final albums = select('owner', stage, 1);
    expect(albums.map((a) => a.number), [1, 2]);
    expect(albums.first.marks.keys, [1]);
    expect(albums.first.marks[1]!.box, isNull);
    expect(albums.last.marks.keys, [0]);
    expect(albums.last.marks[0]!.name, '가방 · 개인');
    expect(albums.last.marks[0]!.color, isNot(albums.first.marks[1]!.color));
    expect(select('other', stage, 1), isEmpty);
    expect(select('owner', ChecklistStage.departure, 1), isEmpty);
    expect(select('owner', stage, 2), isEmpty);
  });
}
