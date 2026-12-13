import 'dart:math' as math;

import 'package:flutter/material.dart';

enum WeatherScene {
  sunny,
  cloudy,
  rain,
  snow,
  storm;

  static WeatherScene? fromCode(int? code) => switch (code) {
    0 || 1 => sunny,
    2 || 3 || 45 || 48 => cloudy,
    51 ||
    53 ||
    55 ||
    56 ||
    57 ||
    61 ||
    63 ||
    65 ||
    66 ||
    67 ||
    80 ||
    81 ||
    82 => rain,
    71 || 73 || 75 || 77 || 85 || 86 => snow,
    95 || 96 || 99 => storm,
    _ => null,
  };

  LinearGradient get background => LinearGradient(
    begin: Alignment.bottomLeft,
    end: Alignment.topRight,
    stops: const [0, .52, 1],
    colors: switch (this) {
      sunny => const [Color(0xfff8fbff), Color(0xffeef6ff), Color(0xffcde7ff)],
      cloudy => const [Color(0xfff8fbff), Color(0xffedf2f9), Color(0xffd4e0ef)],
      rain => const [Color(0xfff6f9ff), Color(0xffe6effd), Color(0xffb9cde7)],
      snow => const [Color(0xfff8fcff), Color(0xffeaf6fe), Color(0xffcde6f6)],
      storm => const [Color(0xfff5f8fe), Color(0xffe0eafa), Color(0xffafc1df)],
    },
  );

  Duration get _cycle => switch (this) {
    sunny => const Duration(seconds: 8),
    cloudy => const Duration(seconds: 15),
    rain || storm => const Duration(milliseconds: 2300),
    snow => const Duration(seconds: 8),
  };
}

class WeatherSceneArtwork extends StatefulWidget {
  const WeatherSceneArtwork({
    required this.scene,
    this.compact = false,
    super.key,
  });

  final WeatherScene scene;
  final bool compact;

  @override
  State<WeatherSceneArtwork> createState() => _WeatherSceneArtworkState();
}

class _WeatherSceneArtworkState extends State<WeatherSceneArtwork>
    with SingleTickerProviderStateMixin {
  late final _phase = AnimationController(vsync: this);

  bool get _motionEnabled =>
      !MediaQuery.disableAnimationsOf(context) &&
      TickerMode.valuesOf(context).enabled;

  void _syncMotion() {
    if (!_motionEnabled) {
      _phase.stop();
    } else if (!_phase.isAnimating) {
      _phase.repeat(period: widget.scene._cycle);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(covariant WeatherSceneArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scene != widget.scene) {
      _phase.reset();
      _syncMotion();
    }
  }

  @override
  void dispose() {
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _WeatherPainter(
            widget.scene,
            widget.compact,
            _motionEnabled ? _phase : null,
          ),
        ),
      ),
    ),
  );
}

/// A still frame of the same symbol used for live conditions.
class WeatherForecastIcon extends StatelessWidget {
  const WeatherForecastIcon({
    required this.code,
    required this.size,
    super.key,
  });
  final int? code;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scene = WeatherScene.fromCode(code);
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: scene == null
            ? Icon(
                Icons.help_outline,
                size: size * .7,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              )
            : CustomPaint(painter: _WeatherPainter(scene, true, null)),
      ),
    );
  }
}

class _WeatherPainter extends CustomPainter {
  _WeatherPainter(this.scene, this.compact, this.animation)
    : super(repaint: animation);

  final WeatherScene scene;
  final Animation<double>? animation;
  final bool compact;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (compact) {
      // The full scene is composed for a wide card. Frame the active symbol
      // around its drawn centre when it sits beside the temperature.
      final sunny = scene == WeatherScene.sunny;
      final scale = math.min(
        size.width / (sunny ? 76 : 112),
        size.height / (sunny ? 76 : 94),
      );
      canvas.translate(size.width / 2, size.height / 2);
      canvas.scale(scale);
      canvas.translate(sunny ? -102 : -86, sunny ? -38 : -55);
    } else {
      canvas.scale(size.width / 156, size.height / 108);
    }
    final phase = animation?.value;
    if (scene == WeatherScene.sunny) {
      _sunlitClouds(canvas, phase);
    } else {
      if (scene == WeatherScene.rain || scene == WeatherScene.storm) {
        _rain(canvas, phase);
      }
      _cloudBank(canvas, scene == WeatherScene.cloudy ? phase : null);
      if (scene == WeatherScene.snow) _snow(canvas, phase);
      if (scene == WeatherScene.storm) _lightning(canvas);
    }
    canvas.restore();
  }

  void _sunlitClouds(Canvas canvas, double? phase) {
    const center = Offset(102, 38);
    final paint = Paint();
    final glow = phase == null ? 0.0 : math.sin(phase * 2 * math.pi);
    canvas.drawCircle(
      center,
      36 + 2 * glow,
      paint
        ..color = const Color(0xfffff3d9).withValues(alpha: .64 + .12 * glow),
    );
    canvas.drawCircle(
      center,
      28 + glow,
      paint..color = const Color(0xffffebbe),
    );
    canvas.drawCircle(
      center,
      20,
      paint
        ..color = compact ? const Color(0xffffbf39) : const Color(0xffffd283),
    );
    final rays = Path()
      ..moveTo(102, 8)
      ..relativeLineTo(0, 4)
      ..moveTo(102, 64)
      ..relativeLineTo(0, 4)
      ..moveTo(72, 38)
      ..relativeLineTo(4, 0)
      ..moveTo(128, 38)
      ..relativeLineTo(4, 0)
      ..moveTo(81, 17)
      ..relativeLineTo(3, 3)
      ..moveTo(120, 56)
      ..relativeLineTo(3, 3)
      ..moveTo(123, 17)
      ..relativeLineTo(-3, 3)
      ..moveTo(84, 56)
      ..relativeLineTo(-3, 3);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(glow * .12);
    canvas.translate(-center.dx, -center.dy);
    canvas.drawPath(rays, _stroke(const Color(0xffd78934), 1.6));
    canvas.restore();
    final backCloud = Path()
      ..moveTo(15, 82)
      ..cubicTo(15, 76, 21, 72, 28, 72)
      ..cubicTo(32, 63, 43, 59, 52, 65)
      ..cubicTo(56, 67, 58, 70, 60, 73)
      ..cubicTo(68, 73, 74, 76, 74, 81)
      ..cubicTo(74, 86, 69, 89, 64, 89)
      ..lineTo(25, 89)
      ..cubicTo(19, 89, 15, 86, 15, 82)
      ..close();
    final frontCloud = Path()
      ..moveTo(54, 81)
      ..cubicTo(54, 74, 60, 70, 67, 70)
      ..cubicTo(73, 58, 88, 55, 98, 63)
      ..cubicTo(101, 65, 103, 68, 104, 71)
      ..cubicTo(113, 67, 124, 71, 126, 78)
      ..cubicTo(135, 78, 142, 82, 142, 88)
      ..cubicTo(142, 94, 136, 98, 129, 98)
      ..lineTo(66, 98)
      ..cubicTo(59, 98, 54, 91, 54, 81)
      ..close();
    canvas.drawPath(backCloud, paint..color = const Color(0xb8ffffff));
    canvas.drawPath(frontCloud, paint..color = const Color(0xf5ffffff));
  }

  void _cloudBank(Canvas canvas, double? phase) {
    final backCloud = Path()
      ..moveTo(37, 51)
      ..cubicTo(37, 44, 43, 38, 50, 38)
      ..cubicTo(54, 25, 67, 20, 80, 25)
      ..cubicTo(83, 26, 87, 29, 89, 33)
      ..cubicTo(98, 30, 107, 33, 110, 41)
      ..cubicTo(118, 41, 124, 45, 124, 51)
      ..cubicTo(124, 58, 119, 62, 112, 62)
      ..lineTo(49, 62)
      ..cubicTo(42, 62, 37, 58, 37, 51)
      ..close();
    final frontCloud = Path()
      ..moveTo(58, 66)
      ..cubicTo(58, 57, 64, 51, 73, 51)
      ..cubicTo(78, 38, 95, 34, 107, 42)
      ..cubicTo(111, 45, 113, 48, 115, 53)
      ..cubicTo(126, 52, 135, 58, 135, 66)
      ..cubicTo(135, 73, 129, 78, 122, 78)
      ..lineTo(73, 78)
      ..cubicTo(64, 78, 58, 73, 58, 66)
      ..close();
    final paint = Paint();
    final drift = phase == null ? 0.0 : phase * 2 * math.pi;
    if (scene == WeatherScene.cloudy) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(85 + 7 * math.sin(drift), 76),
          width: 115,
          height: 13,
        ),
        paint..color = const Color(0x66ffffff),
      );
    }
    canvas.save();
    canvas.translate(7 * math.sin(drift), 0);
    canvas.drawPath(
      backCloud,
      paint
        ..color = compact ? const Color(0xff829fbd) : const Color(0xffa2b8d4),
    );
    canvas.restore();
    canvas.save();
    canvas.translate(-5 * math.sin(drift), 0);
    canvas.drawPath(
      frontCloud,
      paint
        ..color = compact ? const Color(0xffcedff1) : const Color(0xffedf4ff),
    );
    canvas.restore();
  }

  void _rain(Canvas canvas, double? phase) {
    _rainLayer(
      canvas,
      phase,
      const [
        Offset(66, 12),
        Offset(137, 22),
        Offset(151, 44),
        Offset(47, 63),
        Offset(151, 70),
        Offset(65, 86),
        Offset(132, 90),
      ],
      _stroke(const Color(0x577293b9), 1.8),
      top: 4,
      span: 101,
      cycles: 1,
    );
    _rainLayer(
      canvas,
      phase,
      const [Offset(77, 85), Offset(92, 92), Offset(108, 78), Offset(124, 94)],
      _stroke(
        compact ? const Color(0xff65baff) : const Color(0xd15178ac),
        compact ? 3.8 : 2.3,
      ),
      top: 68,
      span: 35,
      cycles: 3,
    );
  }

  void _rainLayer(
    Canvas canvas,
    double? phase,
    List<Offset> drops,
    Paint paint, {
    required double top,
    required double span,
    required int cycles,
  }) {
    final color = paint.color;
    const streak = Offset(-6, 12);
    for (final drop in drops) {
      if (phase == null) {
        canvas.drawLine(drop, drop + streak, paint);
        continue;
      }
      final progress = ((drop.dy - top) / span + phase * cycles) % 1;
      final y = top + span * progress;
      final start = Offset(drop.dx - (y - drop.dy) * .5, y);
      paint.color = color.withValues(alpha: color.a * _edgeFade(progress));
      canvas.drawLine(start, start + streak, paint);
    }
  }

  void _snow(Canvas canvas, double? phase) {
    const flakes = [
      (Offset(55, 85), 1.5),
      (Offset(72, 91), 3.4),
      (Offset(88, 101), 1.8),
      (Offset(103, 84), 2.7),
      (Offset(117, 96), 3.7),
      (Offset(135, 83), 1.7),
      (Offset(144, 102), 2.4),
    ];
    final paint = _stroke(const Color(0xff4779ac), 1.2);
    for (final (index, (flake, radius)) in flakes.indexed) {
      final origin = (flake.dy - 74) / 32;
      final progress = phase == null ? origin : (origin + phase) % 1;
      final sway = phase == null
          ? 0.0
          : 7 * math.sin((phase + index * .17) * 2 * math.pi);
      final center = Offset(flake.dx + sway, 74 + 32 * progress);
      paint.color =
          (compact ? const Color(0xffa6e9ff) : const Color(0xff4779ac))
              .withValues(
                alpha:
                    (radius < 2 ? .48 : .8) *
                    (phase == null ? 1 : _edgeFade(progress)),
              );
      if (radius < 2) {
        canvas.drawCircle(center, radius, paint..style = PaintingStyle.fill);
        paint.style = PaintingStyle.stroke;
      } else {
        for (var axis = 0; axis < 3; axis++) {
          final angle = axis * math.pi / 3;
          final spoke = Offset(math.cos(angle), math.sin(angle)) * radius;
          canvas.drawLine(center - spoke, center + spoke, paint);
        }
      }
    }
  }

  // Hide the end of a particle's fall before it wraps back to the top.
  double _edgeFade(double progress) =>
      math.min(1, math.min(7 * progress, 6 * (1 - progress)));

  void _lightning(Canvas canvas) {
    final bolt = Path()
      ..moveTo(100, 74)
      ..lineTo(89, 90)
      ..lineTo(99, 90)
      ..lineTo(93, 104)
      ..lineTo(111, 84)
      ..lineTo(101, 84)
      ..close();
    canvas.drawPath(bolt, Paint()..color = const Color(0xffffc874));
  }

  Paint _stroke(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round;

  @override
  bool shouldRepaint(covariant _WeatherPainter oldDelegate) =>
      oldDelegate.compact != compact ||
      oldDelegate.scene != scene ||
      oldDelegate.animation != animation;
}
