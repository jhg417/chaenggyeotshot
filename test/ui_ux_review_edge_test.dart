import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_models.dart';
import 'package:chaenggyeotshot/features/open_items/open_models.dart';
import 'package:chaenggyeotshot/features/trips/item_review_labels.dart';
import 'package:chaenggyeotshot/features/trips/return_review_dialog.dart';
import 'package:chaenggyeotshot/features/trips/return_review_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

PackingItem _item(int id, {String memo = '', bool target = true}) =>
    PackingItem(
      id: id,
      tripId: 1,
      name: '충전기',
      quantity: id,
      memo: memo,
      returnTarget: target,
    );

void main() {
  for (final (count, scale) in [(0, 1.6), (31, 1.3), (51, 1.6), (105, 1.6)]) {
    testWidgets('return review reaches the last action with $count targets', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final review = ReturnCheckReview(
        ownerId: 'u',
        tripId: 1,
        items: [
          _item(1, target: false),
          for (var i = 2; i <= count + 1; i++)
            PackingItem(
              id: i,
              tripId: 1,
              name: '여행지에서 다시 가져와야 하는 긴 이름의 준비물 $i',
              quantity: i,
              memo: '',
              category:
                  PackingCategory.values[i % PackingCategory.values.length],
            ),
        ],
        photo: null,
        fingerprint: 'synthetic',
        analysis: AnalysisOverview(photoId: null, mappings: [], results: {}),
      );
      Map<int, bool>? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReturnReviewDialog(
              tripName: '긴 이름의 가상 여행',
              review: review,
              onApply: (_, choices) async {
                saved = choices;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final save = find.byKey(const Key('return-review-save'));
      expect(find.byKey(const Key('return-review-select-1')), findsNothing);
      expect(find.text('사진 없이 직접 점검 중'), findsOneWidget);
      expect(find.text('사진 · 미분석 또는 지원 외'), findsNothing);
      if (count == 0) {
        expect(find.text('점검 대상 없음'), findsOneWidget);
        expect(find.text('100%'), findsNothing);
        expect(tester.widget<FilledButton>(save).onPressed, isNull);
      } else {
        final last = find.byKey(Key('return-review-select-${count + 1}'));
        await tester.ensureVisible(last);
        await tester.pumpAndSettle();
        await tester.tap(last);
        await tester.pumpAndSettle();
        await tester.ensureVisible(save);
        await tester.pumpAndSettle();
        expect(save.hitTestable(), findsOneWidget);
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(saved?.length, count);
        expect(saved?[count + 1], isTrue);
        expect(saved?.containsKey(1), isFalse);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('manual review keeps a stale photo result and the item memo', (
    tester,
  ) async {
    final set = BundlePhotoSet(
      ownerId: 'u',
      tripId: 1,
      stage: ChecklistStage.returning,
      photos: const [],
    );
    final review = ReturnCheckReview(
      ownerId: 'u',
      tripId: 1,
      items: [
        const PackingItem(
          id: 1,
          tripId: 1,
          name: '충전기',
          quantity: 2,
          memo: '검은 파우치',
          isImportant: true,
        ),
        _item(2),
      ],
      photo: null,
      fingerprint: 'synthetic',
      analysis: AnalysisOverview(photoId: null, mappings: [], results: {}),
      openAnalysis: OpenOverview(
        set: set,
        staleResults: {
          1: OpenResult(
            analysisId: 5,
            itemId: 1,
            subjectKey: 'T1',
            photoContextKey: 'old-set',
            purpose: BundlePurpose.comparison,
            comparisonName: '충전기',
            original: AnalysisVerdict.seen,
            override: AnalysisVerdict.uncertain,
            completedAtUtcMs: 10,
            stale: true,
          ),
        },
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReturnReviewDialog(
            review: review,
            onApply: (_, _) async {},
            onViewEvidence: (_, _, _, _) async => null,
          ),
        ),
      ),
    );
    final stale = find.byKey(const Key('return-review-select-1'));
    final untouched = find.byKey(const Key('return-review-select-2'));
    expect(tester.widget<CheckboxListTile>(stale).value, isFalse);
    expect(tester.widget<CheckboxListTile>(untouched).subtitle, isNull);
    expect(find.textContaining('사진 · 재분석 필요'), findsOneWidget);
    expect(find.textContaining('검은 파우치'), findsOneWidget);
    expect(find.byIcon(Icons.star_rounded), findsOneWidget);
    expect(find.byKey(const Key('return-review-evidence-1')), findsOneWidget);
    expect(find.byKey(const Key('return-review-evidence-2')), findsNothing);
    expect(find.byType(ExpansionTile), findsNothing);
    expect(tester.widget<CheckboxListTile>(stale).value, isFalse);
  });

  test(
    'memo and generated qualifier collisions number the whole name group',
    () {
      final items = [_item(1, memo: '항목 2'), _item(2), _item(3, memo: '항목 1')];
      expect(duplicateItemQualifiers(items), {1: '항목 1', 2: '항목 2', 3: '항목 3'});
      expect(items.map((item) => item.memo), ['항목 2', '', '항목 1']);
    },
  );

  test('numbering collision only changes its duplicate name group', () {
    final items = [
      _item(1, memo: '항목 2'),
      _item(2),
      const PackingItem(id: 3, tripId: 1, name: '수건', quantity: 1, memo: '흰색'),
      const PackingItem(id: 4, tripId: 1, name: '수건', quantity: 1, memo: '파랑'),
    ];
    expect(duplicateItemQualifiers(items), {
      1: '항목 1',
      2: '항목 2',
      3: '흰색',
      4: '파랑',
    });
  });

  for (final (description, bundle, valid, stale, count) in [
    ('legacy single with empty free overview', false, <int>[], <int>[], 3),
    ('legacy bundle with empty free overview', true, <int>[], <int>[], 2),
    ('free stale blocks single fallback', false, [1], [2], 2),
    ('free stale blocks bundle fallback', true, [1], [2], 1),
    ('valid outside latest subset remains counted', true, [1, 3], [2], 2),
  ]) {
    testWidgets('return valid verdict scope $description', (tester) async {
      final set = BundlePhotoSet(
        ownerId: 'u',
        tripId: 1,
        stage: ChecklistStage.returning,
        photos: const [],
      );
      OpenResult free(int id, {bool stale = false}) => OpenResult(
        analysisId: 5,
        itemId: id,
        subjectKey: 'T$id',
        photoContextKey: set.contextKey,
        purpose: BundlePurpose.comparison,
        comparisonName: '충전기',
        original: AnalysisVerdict.seen,
        completedAtUtcMs: 10,
        stale: stale,
      );
      final review = ReturnCheckReview(
        ownerId: 'u',
        tripId: 1,
        items: [_item(1), _item(2), _item(3), _item(4, target: false)],
        photo: null,
        fingerprint: 'synthetic',
        analysis: AnalysisOverview(
          photoId: 'single',
          mappings: const [],
          results: {
            for (var id = 1; id <= 4; id++)
              id: AnalysisItemResult(
                analysisId: 1,
                itemId: id,
                photoId: 'single',
                kind: AnalysisKind.charger,
                revision: 0,
                original: AnalysisVerdict.seen,
                reason: '단일 근거',
                completedAtUtcMs: 10,
                model: 'synthetic',
              ),
          },
        ),
        bundleAnalysis: bundle
            ? BundleAnalysisOverview(
                set: set,
                mappings: const [],
                results: {
                  for (final id in [1, 2, 4])
                    id: BundleItemResult(
                      analysisId: 2,
                      itemId: id,
                      setId: 'bundle',
                      purpose: BundlePurpose.comparison,
                      kind: AnalysisKind.charger,
                      revision: 0,
                      original: AnalysisVerdict.seen,
                      completedAtUtcMs: 10,
                      model: 'synthetic',
                      catalogVersion: 'synthetic',
                      promptVersion: 'synthetic',
                      findings: const [],
                    ),
                },
              )
            : null,
        openAnalysis: OpenOverview(
          set: set,
          results: {for (final id in valid) id: free(id)},
          staleResults: {for (final id in stale) id: free(id, stale: true)},
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReturnReviewDialog(review: review, onApply: (_, _) async {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('유효 사진 판정 $count개 · 직접 체크 대상 전체 3개'), findsOneWidget);
      if (stale.isNotEmpty) {
        expect(find.text('사진 · 재분석 필요'), findsOneWidget);
      }
      if (bundle && valid.length == 1 && stale.isNotEmpty) {
        expect(find.text('사진 · 미분석 또는 지원 외'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
