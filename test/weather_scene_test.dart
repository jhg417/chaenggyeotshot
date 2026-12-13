import 'package:chaenggyeotshot/features/travel_tools/weather_scene.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const boundary = Key('artwork-frame');

  Widget preview(
    WeatherScene scene, {
    bool reducedMotion = false,
    bool active = true,
  }) => MediaQuery(
    data: MediaQueryData(disableAnimations: reducedMotion),
    child: TickerMode(
      enabled: active,
      child: Center(
        child: RepaintBoundary(
          key: boundary,
          child: SizedBox(
            width: 156,
            height: 108,
            child: WeatherSceneArtwork(scene: scene),
          ),
        ),
      ),
    ),
  );

  Future<Uint8List> pixels(WidgetTester tester) async {
    final render = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(boundary),
    );
    return (await tester.runAsync(() async {
      final image = await render.toImage();
      try {
        return Uint8List.sublistView((await image.toByteData())!);
      } finally {
        image.dispose();
      }
    }))!;
  }

  for (final scene in [
    WeatherScene.sunny,
    WeatherScene.rain,
    WeatherScene.cloudy,
    WeatherScene.snow,
  ]) {
    testWidgets('${scene.name} artwork moves without changing its size', (
      tester,
    ) async {
      await tester.pumpWidget(preview(scene));
      await tester.pump(const Duration(milliseconds: 450));
      final first = await pixels(tester);
      await tester.pump(const Duration(milliseconds: 650));
      expect(listEquals(first, await pixels(tester)), isFalse);
      expect(tester.getSize(find.byKey(boundary)), const Size(156, 108));
    });
  }

  testWidgets('respects reduced motion and pauses when its route is inactive', (
    tester,
  ) async {
    await tester.pumpWidget(preview(WeatherScene.snow));
    await tester.pump(const Duration(milliseconds: 450));
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpWidget(preview(WeatherScene.snow, reducedMotion: true));
    final first = await pixels(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(listEquals(first, await pixels(tester)), isTrue);
    expect(tester.binding.hasScheduledFrame, isFalse);

    await tester.pumpWidget(preview(WeatherScene.snow, active: false));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(preview(WeatherScene.snow));
    expect(tester.binding.hasScheduledFrame, isTrue);
  });
}
