import 'package:flutter/material.dart';

import 'journey_style.dart';

class JourneyRoutePainter extends CustomPainter {
  const JourneyRoutePainter.preparation(this.progress)
    : _schedule = false,
      _packing = false,
      _record = false,
      _returnGuide = false,
      showMarker = true,
      emphasizeEnd = false,
      visibleFraction = 1;

  const JourneyRoutePainter.record(this.progress)
    : _schedule = false,
      _packing = true,
      _record = true,
      _returnGuide = false,
      showMarker = progress < 1,
      emphasizeEnd = progress == 1,
      visibleFraction = 1;

  const JourneyRoutePainter.packing(this.progress, {required this.showMarker})
    : _schedule = false,
      _packing = true,
      _record = false,
      _returnGuide = false,
      emphasizeEnd = false,
      visibleFraction = 1;

  const JourneyRoutePainter.schedule({
    required this.progress,
    required this.showMarker,
    required this.emphasizeEnd,
    this.visibleFraction = 1,
  }) : _schedule = true,
       _returnGuide = false,
       _record = false,
       _packing = false;

  const JourneyRoutePainter.returnGuide()
    : progress = 0,
      _schedule = false,
      _packing = false,
      _record = false,
      _returnGuide = true,
      showMarker = false,
      emphasizeEnd = false,
      visibleFraction = 1;

  final double progress;
  final bool _schedule;
  final bool _packing;
  final bool _record;
  final bool _returnGuide;
  final bool showMarker;
  final bool emphasizeEnd;
  final double visibleFraction;

  static const _dotColor = Color(0xff99a7a0);
  static const _endpointCenter = Color(0xfff4f7f8);

  static Path packingPath(double width) {
    final scale = width / 296;
    return Path()
      ..moveTo(14, 39)
      ..cubicTo(59 * scale, 42, 72 * scale, 12, 115 * scale, 12)
      ..cubicTo(157 * scale, 11, 177 * scale, 44, 218 * scale, 36)
      ..cubicTo(245 * scale, 30, 255 * scale, 14, width - 14, 19);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (_returnGuide) {
      _paintReturnGuide(canvas, size);
      return;
    }
    final scale = size.width / 296;
    final route = _packing
        ? packingPath(size.width)
        : (Path()
            ..moveTo(12 * scale, 24)
            ..cubicTo(62 * scale, 24, 68 * scale, 7, 110 * scale, 8)
            ..cubicTo(152 * scale, 9, 200 * scale, 31, 240 * scale, 16)
            ..quadraticBezierTo(271 * scale, 5, 282 * scale, 10));
    final metric = route.computeMetrics().first;
    final distance = metric.length * progress;
    final dots = Paint()..color = _dotColor;
    final limit = metric.length * visibleFraction;
    for (double d = (distance / 5).ceil() * 5.0; d < limit; d += 5) {
      canvas.drawCircle(metric.getTangentForOffset(d)!.position, .8, dots);
    }
    if (distance > 0 && _schedule) {
      canvas.drawPath(
        metric.extractPath(0, distance),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.35
          ..color = journeyCardInk,
      );
    } else if (distance > 0 && _record) {
      canvas.drawPath(
        metric.extractPath(0, distance),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 2
          ..color = journeyPreparationAccent,
      );
    } else if (distance > 0) {
      final travelled = metric.extractPath(0, distance);
      final trail = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..color = const Color(0x99ffb322)
        ..strokeWidth = 3.8
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.25);
      canvas.drawPath(travelled, trail);
      canvas.drawPath(
        travelled,
        trail
          ..maskFilter = null
          ..strokeWidth = 2.1
          ..color = journeyPreparationAccent,
      );
      canvas.drawPath(
        travelled,
        trail
          ..maskFilter = null
          ..strokeWidth = 1.35
          ..color = const Color(0xffffcb57),
      );
    }
    final end = metric.getTangentForOffset(metric.length)!.position;
    if (_record && emphasizeEnd) {
      _drawRecordFinish(canvas, end);
    } else if (visibleFraction == 1) {
      _drawEndpoint(
        canvas,
        end,
        emphasizeEnd || (_schedule && progress == 1)
            ? journeyCardInk
            : _dotColor,
      );
    }
    if (_schedule || (_packing && (!showMarker || progress > 0))) {
      _drawEndpoint(
        canvas,
        metric.getTangentForOffset(0)!.position,
        _packing ? _dotColor : journeyCardInk,
      );
    }
    if (!showMarker) return;
    final tip = metric.getTangentForOffset(distance)!;
    drawSuitcase(canvas, tip.position, _packing ? 1 : .84);
  }

  static void drawSuitcase(
    Canvas canvas,
    Offset center,
    double scale, {
    Color outline = const Color(0xff455661),
  }) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(scale);
    // Keep the case upright and centred on the current point of the path.
    final ink = Paint()
      ..color = outline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(-3, -10, 3, -4),
        const Radius.circular(1.5),
      ),
      ink,
    );
    final shell = RRect.fromRectAndRadius(
      const Rect.fromLTRB(-8, -6, 8, 5),
      const Radius.circular(2.8),
    );
    canvas.drawRRect(shell, Paint()..color = Colors.white);
    canvas.drawRRect(shell, ink);
    for (final x in [-4.3, 4.3]) {
      canvas.drawLine(
        Offset(x, -4),
        Offset(x, 3),
        ink..color = const Color(0xffa6b3bb),
      );
      canvas.drawCircle(Offset(x, 6.6), 1.55, Paint()..color = outline);
    }
    canvas.restore();
  }

  void _paintReturnGuide(Canvas canvas, Size size) {
    if (size.width <= 4) return;
    final width = size.width;
    final center = size.height / 2;
    final curve = Path()
      ..moveTo(2, center)
      ..cubicTo(
        width * .18,
        center,
        width * .20,
        size.height * .18,
        width * .37,
        size.height * .27,
      )
      ..cubicTo(
        width * .55,
        size.height * .36,
        width * .59,
        size.height * .79,
        width * .74,
        size.height * .71,
      )
      ..quadraticBezierTo(width * .87, size.height * .65, width - 2, center);
    final metric = curve.computeMetrics().first;
    final dot = Paint()..color = _dotColor;
    final count = (metric.length / 6).round().clamp(1, 1024);
    for (var index = 0; index <= count; index++) {
      final point = metric.getTangentForOffset(metric.length * index / count);
      if (point != null) canvas.drawCircle(point.position, 1.05, dot);
    }
  }

  void _drawEndpoint(Canvas canvas, Offset center, Color rim) {
    canvas.drawCircle(center, 3.2, Paint()..color = rim);
    canvas.drawCircle(center, 2.2, Paint()..color = _endpointCenter);
  }

  void _drawRecordFinish(Canvas canvas, Offset end) {
    canvas.drawCircle(end, 7, Paint()..color = journeyCardInk);
    canvas.drawPath(
      Path()
        ..moveTo(end.dx - 3, end.dy)
        ..lineTo(end.dx - .8, end.dy + 2.2)
        ..lineTo(end.dx + 3.3, end.dy - 2.2),
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 1.4,
    );
  }

  @override
  bool shouldRepaint(JourneyRoutePainter oldDelegate) =>
      progress != oldDelegate.progress ||
      _schedule != oldDelegate._schedule ||
      _packing != oldDelegate._packing ||
      _record != oldDelegate._record ||
      _returnGuide != oldDelegate._returnGuide ||
      showMarker != oldDelegate.showMarker ||
      emphasizeEnd != oldDelegate.emphasizeEnd ||
      visibleFraction != oldDelegate.visibleFraction;
}
