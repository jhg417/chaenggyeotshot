import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_models.dart';
import 'package:chaenggyeotshot/features/open_items/open_models.dart';
import 'package:chaenggyeotshot/features/open_items/open_widgets.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  OpenReview review({bool duplicate = false}) => OpenReview(
    request: OpenRequest(
      id: 1,
      set: BundlePhotoSet(
        ownerId: 'u',
        tripId: 1,
        stage: ChecklistStage.departure,
        photos: const [],
      ),
      requestId: 'r',
      inputKey: 'k',
      purpose: BundlePurpose.discovery,
    ),
    response: OpenAnalysisResponse(
      purpose: BundlePurpose.discovery,
      candidates: [
        OpenCandidate(
          key: 'C1',
          name: '노트북',
          observations: {
            'P1': const AnalysisFinding(AnalysisVerdict.seen, '펼친 노트북이 보여요.'),
          },
        ),
      ],
    ),
    existingItems: duplicate
        ? [const OpenExistingItem(itemId: 8, name: '노트북')]
        : [],
  );
  testWidgets(
    'name is accepted by batch add; quantity confirmation stays outside collapsed detail',
    (t) async {
      List<OpenChoice>? saved;
      await t.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: OpenDiscoveryDialog(
              review: review(),
              onApply: (r, choices) async {
                saved = choices;
                return OpenReceipt(
                  analysisId: 1,
                  inputKey: 'x',
                  itemIds: {'C1': 9},
                );
              },
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('open-name-C1')), findsNothing);
      expect(find.byKey(const Key('open-confirm-quantity-C1')), findsOneWidget);
      expect(find.textContaining('펼친 노트북이 보여요.'), findsNothing);
      await t.tap(find.byKey(const Key('open-confirm-quantity-C1')));
      await t.pump();
      await t.tap(find.text('선택한 준비물 추가'));
      await t.pumpAndSettle();
      expect(saved!.single.name, '노트북');
      expect(saved!.single.quantity, 1);
      expect(saved!.single.quantityConfirmed, isTrue);
    },
  );
  testWidgets(
    'same-name candidate starts excluded and failure preserves edited input',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: OpenDiscoveryDialog(
              review: review(duplicate: true),
              onApply: (r, c) async => throw StateError('save failure'),
            ),
          ),
        ),
      );
      expect(
        t
            .widget<CheckboxListTile>(find.byKey(const Key('open-select-C1')))
            .value,
        isFalse,
      );
      await t.tap(find.byKey(const Key('open-expand-C1')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('open-name-C1')), '업무용 노트북');
      await t.pump();
      await t.tap(find.byKey(const Key('open-select-C1')));
      await t.pump();
      await t.tap(find.byKey(const Key('open-confirm-quantity-C1')));
      await t.pump();
      await t.ensureVisible(find.text('선택한 준비물 추가'));
      await t.tap(find.text('선택한 준비물 추가'));
      await t.pumpAndSettle();
      expect(
        find.text(
          const StorageFailure(StorageFailureCause.resultUnknown).message,
        ),
        findsOneWidget,
      );
      expect(
        t
            .widget<TextFormField>(find.byKey(const Key('open-name-C1')))
            .controller!
            .text,
        '업무용 노트북',
      );
    },
  );
  testWidgets('candidate dialog remains usable at 320px and large font', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(2),
            viewInsets: const EdgeInsets.only(bottom: 180),
          ),
          child: child!,
        ),
        home: Scaffold(
          body: OpenDiscoveryDialog(
            review: review(),
            onApply: (r, c) async =>
                OpenReceipt(analysisId: 1, inputKey: 'x', itemIds: {}),
          ),
        ),
      ),
    );
    await t.ensureVisible(find.text('선택한 준비물 추가'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
