import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'analysis_activity.dart';

class AnalysisActivityStatus extends StatelessWidget {
  const AnalysisActivityStatus({
    super.key,
    required this.activity,
    this.onCancel,
  });
  final AnalysisActivity activity;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            activity.label,
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
        if (onCancel != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: onCancel,
              child: Text(switch (activity.step) {
                AnalysisStep.preparing => '분석 취소',
                AnalysisStep.waiting => '결과 기다리기 중단',
                AnalysisStep.saving => '결과 저장 대기 중단',
              }),
            ),
          ),
      ],
    ),
  );
}

/// Samples the same decoded preview that is visible in the checklist.
class PhotoScanOverlay extends StatelessWidget {
  const PhotoScanOverlay({
    super.key,
    required this.active,
    required this.image,
  });

  final bool active;
  final Image image;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      image,
      if (active)
        Positioned.fill(
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: _PhotoOutline(
                key: ValueKey(image.image),
                provider: image.image,
                fit: image.fit ?? BoxFit.scaleDown,
              ),
            ),
          ),
        ),
    ],
  );
}

class _PhotoOutline extends StatefulWidget {
  const _PhotoOutline({super.key, required this.provider, required this.fit});
  final ImageProvider provider;
  final BoxFit fit;
  @override
  State<_PhotoOutline> createState() => _PhotoOutlineState();
}

class _PhotoOutlineState extends State<_PhotoOutline>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 3),
  );
  ImageStream? _stream;
  late final _listener = ImageStreamListener(
    _readPreview,
    // The preview already handles image read failures and offers its own retry.
    onError: (Object error, StackTrace? trace) {},
  );
  bool _started = false;
  _Edges? _edges;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_stream == null) {
      _stream = widget.provider.resolve(createLocalImageConfiguration(context));
      _stream!.addListener(_listener);
    }
    _updateMotion();
  }

  Future<void> _readPreview(ImageInfo info, bool synchronous) async {
    if (_started) {
      info.dispose();
      return;
    }
    _started = true;
    _Edges? edges;
    try {
      edges = await _Edges.fromPreview(info.image);
    } catch (_) {
      // Graphics readback may fail independently of rendering the preview.
      return;
    } finally {
      info.dispose();
    }
    if (!mounted || edges == null || edges.marks.isEmpty) return;
    setState(() => _edges = edges);
    _updateMotion();
  }

  void _updateMotion() {
    if (_edges != null &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled) {
      if (!_pulse.isAnimating) _pulse.repeat();
    } else {
      _pulse.stop();
    }
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final edges = _edges;
    if (edges == null) return const SizedBox.shrink();
    final reduced = MediaQuery.disableAnimationsOf(context);
    return RepaintBoundary(
      child: CustomPaint(
        key: Key(reduced ? 'photo-scan-static' : 'photo-scan-moving'),
        painter: _OutlinePainter(edges, widget.fit, reduced ? null : _pulse),
      ),
    );
  }
}

typedef _EdgeMark = ({Offset center, Offset tangent});

class _Edges {
  const _Edges(this.size, this.marks);
  final Size size;
  final List<_EdgeMark> marks;

  static Future<_Edges?> fromPreview(ui.Image preview) async {
    final original = Size(preview.width.toDouble(), preview.height.toDouble());
    final scale = math.min(1.0, 96 / original.longestSide);
    final width = math.max(1, (original.width * scale).round());
    final height = math.max(1, (original.height * scale).round());
    if (width < 3 || height < 3) return null;

    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      preview,
      Offset.zero & original,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..filterQuality = FilterQuality.low,
    );
    final picture = recorder.endRecording();
    ui.Image? sample;
    try {
      sample = await picture.toImage(width, height);
      final pixels = await sample.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (pixels == null) return null;
      return _Edges(original, _findMarks(pixels, width, height));
    } finally {
      sample?.dispose();
      picture.dispose();
    }
  }

  static List<_EdgeMark> _findMarks(ByteData pixels, int width, int height) {
    final light = Uint8List(width * height);
    for (var i = 0; i < light.length; i++) {
      final byte = 4 * i;
      final red = pixels.getUint8(byte);
      final green = pixels.getUint8(byte + 1);
      final blue = pixels.getUint8(byte + 2);
      light[i] = (54 * red + 183 * green + 19 * blue) >> 8;
    }

    // A busy photo still gets at most one high-contrast point per cell.
    const cell = 7;
    final columns = (width / cell).ceil();
    final count = columns * (height / cell).ceil();
    final strongest = List<int>.filled(count, 40 * 40);
    final marks = List<_EdgeMark?>.filled(count, null);
    for (var y = 1; y < height - 1; y++) {
      for (var x = 1; x < width - 1; x++) {
        final i = y * width + x;
        final dx = light[i + 1] - light[i - 1];
        final dy = light[i + width] - light[i - width];
        final strength = dx * dx + dy * dy;
        final slot = (y ~/ cell) * columns + x ~/ cell;
        if (strength <= strongest[slot]) continue;
        strongest[slot] = strength;
        marks[slot] = (
          center: Offset((x + .5) / width, (y + .5) / height),
          tangent: Offset(-dy.toDouble(), dx.toDouble()) / math.sqrt(strength),
        );
      }
    }
    return marks.nonNulls.toList();
  }
}

class _OutlinePainter extends CustomPainter {
  _OutlinePainter(this.edges, this.fit, this.pulse) : super(repaint: pulse);
  final _Edges edges;
  final BoxFit fit;
  final Animation<double>? pulse;

  @override
  void paint(Canvas canvas, Size size) {
    final fitted = applyBoxFit(fit, edges.size, size);
    final source = Alignment.center.inscribe(
      fitted.source,
      Offset.zero & edges.size,
    );
    final target = Alignment.center.inscribe(
      fitted.destination,
      Offset.zero & size,
    );
    if (source.isEmpty || target.isEmpty) return;
    final scale = target.width / source.width;
    final length = (target.shortestSide / 60).clamp(.9, 3.4);
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.4;
    canvas.save();
    canvas.clipRect(target);
    for (var i = 0; i < edges.marks.length; i++) {
      final mark = edges.marks[i];
      final photoPoint = mark.center.scale(edges.size.width, edges.size.height);
      final center = target.topLeft + (photoPoint - source.topLeft) * scale;
      final phase = mark.center.dx * .7 + mark.center.dy * .45;
      final opacity = pulse == null
          ? .72
          : .36 + .36 * math.sin(2 * math.pi * (pulse!.value + phase));
      paint.color = const Color(0xff89d9ff).withValues(alpha: opacity);
      if (i.isEven) {
        canvas.drawCircle(center, length.clamp(.9, 1.6), paint);
      } else {
        final offset = mark.tangent * length;
        canvas.drawLine(center - offset, center + offset, paint);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OutlinePainter old) =>
      old.edges != edges || old.fit != fit || old.pulse != pulse;
}
