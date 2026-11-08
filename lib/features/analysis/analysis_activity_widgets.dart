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
        const SizedBox(height: 8),
        _AnalysisStages(step: activity.step),
        const SizedBox(height: 8),
        Text(
          '기다리는 동안 직접 점검할 수 있어요.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (onCancel != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(onPressed: onCancel, child: const Text('분석 취소')),
          ),
      ],
    ),
  );
}

/// Actual request phases, without assigning artificial percentage weights.
class _AnalysisStages extends StatelessWidget {
  const _AnalysisStages({required this.step});
  final AnalysisStep step;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const labels = ['사진 준비', 'AI 분석', '결과 저장'];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final item in AnalysisStep.values)
          Semantics(
            key: ValueKey('analysis-step-${item.name}'),
            container: true,
            label: labels[item.index],
            value: item.index < step.index
                ? '완료'
                : item == step
                ? '진행 중'
                : '대기',
            child: ExcludeSemantics(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: item == step
                      ? theme.colorScheme.primaryContainer
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        item.index < step.index
                            ? Icons.check_circle_outline
                            : item == step
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        size: 18,
                        color: item.index <= step.index
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        labels[item.index],
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: item.index <= step.index
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurfaceVariant,
                          fontWeight: item == step
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A decorative waiting cue, not a measure of model progress or image location.
class PhotoScanOverlay extends StatefulWidget {
  const PhotoScanOverlay({
    super.key,
    required this.active,
    required this.child,
  });
  final bool active;
  final Widget child;
  @override
  State<PhotoScanOverlay> createState() => _PhotoScanOverlayState();
}

class _PhotoScanOverlayState extends State<PhotoScanOverlay>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );
  late final _position = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeInOutSine,
  );
  void _sync() {
    if (widget.active &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled) {
      if (!_controller.isAnimating) _controller.repeat(reverse: true);
    } else {
      _controller.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(PhotoScanOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _position.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The scan is decorative; readable state labels retain the darker theme blue.
    const color = Color(0xff7dcef4);
    final reduced = MediaQuery.disableAnimationsOf(context);
    return ClipRect(
      child: Stack(
        children: [
          widget.child,
          if (widget.active)
            Positioned.fill(
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(
                        key: const Key('photo-scan-wash'),
                        color: Colors.white.withValues(alpha: .28),
                      ),
                      if (reduced)
                        DecoratedBox(
                          key: const Key('photo-scan-static'),
                          decoration: BoxDecoration(
                            border: Border.all(color: color, width: 2),
                          ),
                        )
                      else
                        AnimatedBuilder(
                          animation: _controller,
                          builder: (_, _) => CustomPaint(
                            key: const Key('photo-scan-moving'),
                            painter: _ScanPainter(_position.value, color),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ScanPainter extends CustomPainter {
  const _ScanPainter(this.position, this.color);
  final double position;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height * position;
    final band = Rect.fromLTWH(0, y - 28, size.width, 56);
    canvas.drawRect(
      band,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: 0),
            color.withValues(alpha: .24),
            color.withValues(alpha: 0),
          ],
        ).createShader(band),
    );
    canvas.drawLine(
      Offset(0, y),
      Offset(size.width, y),
      Paint()
        ..color = color
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_ScanPainter oldDelegate) =>
      position != oldDelegate.position || color != oldDelegate.color;
}
