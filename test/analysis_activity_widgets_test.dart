import 'package:chaenggyeotshot/features/analysis/analysis_activity_widgets.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_activity.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> mount(
    WidgetTester t, {
    required bool active,
    bool reduced = false,
    VoidCallback? onTap,
  }) => t.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: Scaffold(
          body: Center(
            child: PhotoScanOverlay(
              active: active,
              child: SizedBox(
                width: 240,
                height: 160,
                child: TextButton(onPressed: onTap, child: const Text('사진 확대')),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  testWidgets(
    'scan animates only while active and does not consume photo taps',
    (t) async {
      var taps = 0;
      await mount(t, active: false, onTap: () => taps++);
      expect(find.byKey(const Key('photo-scan-moving')), findsNothing);
      await mount(t, active: true, onTap: () => taps++);
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('photo-scan-moving')), findsOneWidget);
      expect(t.binding.transientCallbackCount, greaterThan(0));
      await t.tap(find.text('사진 확대'));
      expect(taps, 1);
      await mount(t, active: false);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('photo-scan-moving')), findsNothing);
      expect(t.binding.transientCallbackCount, 0);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('reduced motion uses a static cue and schedules no scan frames', (
    t,
  ) async {
    await mount(t, active: true, reduced: true);
    expect(find.byKey(const Key('photo-scan-moving')), findsNothing);
    expect(find.byKey(const Key('photo-scan-static')), findsOneWidget);
    await t.pumpAndSettle();
    expect(t.binding.transientCallbackCount, 0);
    await mount(t, active: false, reduced: true);
    expect(find.byKey(const Key('photo-scan-static')), findsNothing);
    expect(t.takeException(), isNull);
  });
  testWidgets('changing the system motion setting stops an active scan', (
    t,
  ) async {
    await mount(t, active: true);
    await t.pump(const Duration(milliseconds: 400));
    await mount(t, active: true, reduced: true);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('photo-scan-moving')), findsNothing);
    expect(find.byKey(const Key('photo-scan-static')), findsOneWidget);
    expect(t.binding.transientCallbackCount, 0);
  });

  testWidgets(
    'scan does not jump from bottom to top at the old repeat boundary',
    (t) async {
      await mount(t, active: true);
      await t.pump(const Duration(milliseconds: 1950));
      dynamic painter = t
          .widget<CustomPaint>(find.byKey(const Key('photo-scan-moving')))
          .painter;
      final before = painter.position as double;
      await t.pump(const Duration(milliseconds: 100));
      painter = t
          .widget<CustomPaint>(find.byKey(const Key('photo-scan-moving')))
          .painter;
      expect(((painter.position as double) - before).abs(), lessThan(.15));
      await mount(t, active: false);
      await t.pumpAndSettle();
    },
  );

  testWidgets(
    'progress labels reflect actual phases without percentages at large text size',
    (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final semantics = t.ensureSemantics();
      try {
        const labels = ['사진 준비', 'AI 분석', '결과 저장'];
        for (final step in AnalysisStep.values) {
          await t.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: AnalysisActivityStatus(
                    activity: AnalysisActivity(
                      tripId: 1,
                      stage: ChecklistStage.departure,
                      step: step,
                      photoIds: const ['one', 'two', 'three'],
                    ),
                    onCancel: () {},
                  ),
                ),
              ),
            ),
          );
          for (final item in AnalysisStep.values) {
            expect(
              t.getSemantics(
                find.byKey(ValueKey('analysis-step-${item.name}')),
              ),
              matchesSemantics(
                label: labels[item.index],
                value: item.index < step.index
                    ? '완료'
                    : item == step
                    ? '진행 중'
                    : '대기',
              ),
            );
          }
          expect(find.textContaining('%'), findsNothing);
          expect(find.byType(LinearProgressIndicator), findsNothing);
          expect(t.takeException(), isNull);
        }
        await t.pumpWidget(const SizedBox.shrink());
      } finally {
        semantics.dispose();
      }
    },
  );
}
