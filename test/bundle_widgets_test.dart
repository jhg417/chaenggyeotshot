import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/analysis/discovery_models.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_models.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_widgets.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final scaled in [false, true]) {
    testWidgets(
      'collapsed selected candidate requires quantity confirmation and rechecks after editing scaled=$scaled',
      (tester) async {
        if (scaled) {
          tester.view.physicalSize = const Size(320, 640);
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = 2;
          tester.view.viewInsets = const FakeViewPadding(bottom: 300);
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        }
        final review = BundleDiscoveryReview(
          request: BundleAnalysisRequest(
            id: 1,
            set: BundlePhotoSet(
              ownerId: 'u',
              tripId: 1,
              stage: ChecklistStage.departure,
              setId: 's',
              photos: [],
            ),
            requestId: 'r',
            inputKey: 'k',
            purpose: BundlePurpose.discovery,
            mappings: [],
            kinds: [AnalysisKind.towel],
          ),
          response: BundleAnalysisResponse({
            'P1': {
              AnalysisKind.towel: AnalysisFinding(
                AnalysisVerdict.seen,
                '수건 모양',
              ),
            },
          }),
          existingItems: [],
        );
        List<BundleDiscoveryChoice>? applied;
        var attempts = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: Scaffold(
              body: BundleDiscoveryDialog(
                review: review,
                onRefresh: () async => null,
                onApply: (r, c) async {
                  if (++attempts == 1) {
                    throw StateError('simulated lost acknowledgement');
                  }
                  applied = c;
                  return DiscoveryReceipt(
                    batchId: 1,
                    itemIds: {AnalysisKind.towel: 1},
                  );
                },
              ),
            ),
          ),
        );
        expect(find.byKey(const Key('bundle-quantity-towel')), findsNothing);
        // A required confirmation must be reachable without opening details.
        expect(
          find.byKey(const Key('bundle-confirm-quantity-towel')),
          findsOneWidget,
        );
        await tester.ensureVisible(
          find.byKey(const Key('bundle-confirm-quantity-towel')),
        );
        await tester.tap(
          find.byKey(const Key('bundle-confirm-quantity-towel')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('bundle-quantity-towel')), findsNothing);
        await tester.ensureVisible(
          find.byKey(const Key('bundle-expand-towel')),
        );
        await tester.tap(find.byKey(const Key('bundle-expand-towel')));
        await tester.pumpAndSettle();
        // Editing a confirmed quantity must require an explicit new confirmation.
        await tester.ensureVisible(
          find.byKey(const Key('bundle-quantity-towel')),
        );
        await tester.enterText(
          find.byKey(const Key('bundle-quantity-towel')),
          '3',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('bundle-apply')));
        await tester.pumpAndSettle();
        expect(applied, isNull);
        expect(find.byKey(const Key('bundle-quantity-towel')), findsOneWidget);
        await tester.ensureVisible(
          find.byKey(const Key('bundle-confirm-quantity-towel')),
        );
        await tester.tap(
          find.byKey(const Key('bundle-confirm-quantity-towel')),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('bundle-quantity-towel')),
        );
        await tester.enterText(
          find.byKey(const Key('bundle-quantity-towel')),
          '2',
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<CheckboxListTile>(
                find.byKey(const Key('bundle-confirm-quantity-towel')),
              )
              .value,
          isFalse,
        );
        await tester.ensureVisible(
          find.byKey(const Key('bundle-confirm-quantity-towel')),
        );
        await tester.tap(
          find.byKey(const Key('bundle-confirm-quantity-towel')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('bundle-apply')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<FilledButton>(find.byKey(const Key('bundle-apply')))
              .onPressed,
          isNotNull,
        );
        await tester.tap(find.byKey(const Key('bundle-apply')));
        await tester.pumpAndSettle();
        expect(applied!.single.quantity, 2);
        expect(applied!.single.quantityConfirmed, isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
