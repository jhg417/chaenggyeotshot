import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:chaenggyeotshot/features/analysis/analysis_activity.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_activity_widgets.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Uint8List> syntheticPhoto({
  bool uniform = false,
  double split = .375,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..drawColor(Colors.black, BlendMode.src);
  if (!uniform) {
    canvas.drawRect(
      Rect.fromLTWH(384 * split, 0, 384, 192),
      Paint()..color = Colors.white,
    );
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(384, 192);
  try {
    return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
        .asUint8List();
  } finally {
    image.dispose();
    picture.dispose();
  }
}

void main() {
  const capture = Key('synthetic-preview');
  final moving = find.byKey(const Key('photo-scan-moving'));
  final still = find.byKey(const Key('photo-scan-static'));

  Future<void> mount(
    WidgetTester t,
    Uint8List photo, {
    bool active = true,
    bool reduced = false,
    BoxFit fit = BoxFit.contain,
    VoidCallback? onTap,
  }) => t.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: Scaffold(
          body: Center(
            child: GestureDetector(
              onTap: onTap,
              child: RepaintBoundary(
                key: capture,
                child: SizedBox.square(
                  dimension: 192,
                  child: PhotoScanOverlay(
                    active: active,
                    image: Image.memory(
                      photo,
                      fit: fit,
                      excludeFromSemantics: true,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Future<void> waitForPaint(WidgetTester t, Finder cue) async {
    for (var i = 0; i < 100; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await t.pump(const Duration(milliseconds: 16));
      if (cue.evaluate().isNotEmpty) return;
    }
    fail('Expected photo outlines did not finish sampling');
  }

  Future<List<Offset>> bluePixels(WidgetTester t) async {
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(capture));
    return (await t.runAsync(() async {
      final snapshot = await boundary.toImage();
      try {
        final bytes = (await snapshot.toByteData())!;
        return [
          for (var y = 0; y < snapshot.height; y++)
            for (var x = 0; x < snapshot.width; x++)
              if (bytes.getUint8(4 * (y * snapshot.width + x) + 2) >
                  bytes.getUint8(4 * (y * snapshot.width + x)) + 12)
                Offset(x.toDouble(), y.toDouble()),
        ];
      } finally {
        snapshot.dispose();
      }
    }))!;
  }

  testWidgets(
    'waiting pulses without intercepting taps and stops on cancellation or reduced motion',
    (t) async {
      final photo = (await t.runAsync(syntheticPhoto))!;
      var taps = 0;
      await mount(t, photo, active: false);
      expect(moving, findsNothing);
      await mount(t, photo, onTap: () => taps++);
      await waitForPaint(t, moving);
      expect(t.binding.transientCallbackCount, greaterThan(0));
      await t.tap(find.byKey(capture));
      expect(taps, 1);
      await mount(t, photo, reduced: true);
      await t.pumpAndSettle();
      expect(still, findsOneWidget);
      expect(moving, findsNothing);
      expect(t.binding.transientCallbackCount, 0);
      await mount(t, photo, active: false, reduced: true);
      expect(still, findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'static marks follow only the actual edge through contain, cover and photo replacement',
    (t) async {
      final first = (await t.runAsync(syntheticPhoto))!;
      await mount(t, first, reduced: true);
      await waitForPaint(t, still);
      final contained = await bluePixels(t);
      expect(contained, isNotEmpty);
      expect(
        contained.every(
          (point) =>
              (point.dx - 72).abs() <= 4 && point.dy >= 48 && point.dy < 144,
        ),
        isTrue,
      );
      // A centered cover crop moves this edge to x=48 in the square.
      await mount(t, first, reduced: true, fit: BoxFit.cover);
      final cropped = await bluePixels(t);
      expect(cropped, isNotEmpty);
      expect(cropped.every((point) => (point.dx - 48).abs() <= 5), isTrue);

      final second = (await t.runAsync(() => syntheticPhoto(split: .75)))!;
      await mount(t, second, reduced: true);
      await waitForPaint(t, still);
      final replaced = await bluePixels(t);
      expect(replaced, isNotEmpty);
      expect(replaced.every((point) => (point.dx - 144).abs() <= 4), isTrue);
      await mount(t, second, active: false);
      expect((await bluePixels(t)), isEmpty);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('flat photos have no invented features or repeating frames', (
    t,
  ) async {
    final photo = (await t.runAsync(() => syntheticPhoto(uniform: true)))!;
    await mount(t, photo);
    for (var i = 0; i < 12; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(t.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
    expect((await bluePixels(t)), isEmpty);
    expect(moving, findsNothing);
    expect(t.binding.transientCallbackCount, 0);
    expect(t.takeException(), isNull);
  });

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
          expect(
            find.text(
              AnalysisActivity(
                tripId: 1,
                stage: ChecklistStage.departure,
                step: step,
                photoIds: const ['one', 'two', 'three'],
              ).label,
            ),
            findsOneWidget,
          );
          expect(
            find.byKey(ValueKey('analysis-step-${step.name}')),
            findsNothing,
          );
          expect(find.text('기다리는 동안 직접 점검할 수 있어요.'), findsNothing);
          expect(
            find.text(switch (step) {
              AnalysisStep.preparing => '분석 취소',
              AnalysisStep.waiting => '결과 기다리기 중단',
              AnalysisStep.saving => '결과 저장 대기 중단',
            }),
            findsOneWidget,
          );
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
