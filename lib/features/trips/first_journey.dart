import 'package:flutter/material.dart';

import '../auth/auth_brand_header.dart';
import 'journey_route_painter.dart';

class FirstJourney extends StatelessWidget {
  const FirstJourney({super.key, required this.onCreate});

  final VoidCallback? onCreate;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 17;
    final compact = size.height < 740 || size.width < 360 || largeText;
    final colors = Theme.of(context).colorScheme;
    final inset = compact ? 20.0 : 24.0;
    final motion = !MediaQuery.disableAnimationsOf(context);
    return ColoredBox(
      color: authInk,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Section(
            padding: EdgeInsets.fromLTRB(
              inset,
              compact ? 10 : 30,
              inset,
              compact ? 14 : 28,
            ),
            children: [
              const Text(
                '여행 요약',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(height: compact ? 5 : 8),
              Semantics(
                header: true,
                child: Text(
                  'First journey.',
                  style: TextStyle(
                    fontFamily: 'serif',
                    fontStyle: FontStyle.italic,
                    fontSize: compact ? 40 : 48,
                    height: 1.12,
                    letterSpacing: -1.4,
                    color: const Color(0xfff8f5ea),
                  ),
                ),
              ),
              SizedBox(height: compact ? 5 : 8),
              Text(
                '첫 여행을 시작해 볼까요?',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: compact ? 19 : 21,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.45,
                ),
              ),
              SizedBox(height: compact ? 8 : 26),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: motion ? 0 : 1, end: 1),
                duration: motion
                    ? const Duration(milliseconds: 240)
                    : Duration.zero,
                curve: Curves.easeOut,
                builder: (_, value, child) =>
                    Opacity(opacity: value, child: child),
                child: const CustomPaint(
                  painter: _FirstRoute(),
                  size: Size(double.infinity, 58),
                ),
              ),
              const SizedBox(height: 5),
              const DefaultTextStyle(
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.white70,
                  fontWeight: FontWeight.w500,
                ),
                child: Row(
                  children: [
                    Expanded(child: Text('여행의 시작')),
                    Expanded(child: Text('나만의 목적지', textAlign: TextAlign.end)),
                  ],
                ),
              ),
            ],
          ),
          DecoratedBox(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            ),
            child: _Section(
              padding: EdgeInsets.fromLTRB(inset, compact ? 16 : 28, inset, 24),
              children: [
                const Text(
                  '어디로 떠나시나요?',
                  style: TextStyle(
                    color: authInk,
                    fontSize: 23,
                    height: 1.3,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -.65,
                  ),
                ),
                const SizedBox(height: 7),
                _Phrases(
                  const ['여행지를 정하고,', '필요한', '준비물을', '하나씩 챙겨보세요.'],
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.5,
                    color: colors.onSurfaceVariant,
                    letterSpacing: -.25,
                  ),
                ),
                SizedBox(height: compact ? 14 : 20),
                FilledButton.icon(
                  key: const Key('create-trip'),
                  onPressed: onCreate,
                  icon: const Icon(Icons.add, size: 22),
                  label: const Text('첫 여행 만들기'),
                  style: FilledButton.styleFrom(
                    backgroundColor: authInk,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 54),
                    textStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                SizedBox(height: compact ? 26 : 34),
                const Text(
                  '챙겼샷과 함께하는 여행',
                  style: TextStyle(
                    color: authInk,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -.3,
                  ),
                ),
                const SizedBox(height: 4),
                for (final (icon, label) in const [
                  (Icons.checklist_rounded, ['필요한 준비물을', '정리해요.']),
                  (Icons.photo_camera_outlined, ['사진으로 챙긴', '물건을 점검해요.']),
                  (Icons.flight_land_rounded, ['돌아오는 날', '한 번 더 확인해요.']),
                ]) ...[
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: colors.surfaceContainer,
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Icon(icon, color: authInk, size: 20),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: _Phrases(
                          label,
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.4,
                            color: colors.onSurface,
                            letterSpacing: -.25,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// Wrap at phrase boundaries instead of orphaning a syllable at larger scales.
class _Phrases extends StatelessWidget {
  const _Phrases(this.parts, {required this.style});
  final List<String> parts;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Semantics(
    label: parts.join(' '),
    excludeSemantics: true,
    child: Wrap(
      spacing: MediaQuery.textScalerOf(context).scale(style.fontSize!) * .25,
      children: [for (final part in parts) Text(part, style: style)],
    ),
  );
}

class _Section extends StatelessWidget {
  const _Section({required this.padding, required this.children});
  final EdgeInsets padding;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 580),
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ),
  );
}

// A starting point, never an estimate of packing progress.
class _FirstRoute extends CustomPainter {
  const _FirstRoute();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 28) return;
    final route = JourneyRoutePainter.packingPath(size.width)
        .computeMetrics()
        .first;
    final dots = Paint()..color = Colors.white60;
    for (double d = 20; d < route.length - 12; d += 6) {
      canvas.drawCircle(route.getTangentForOffset(d)!.position, 1, dots);
    }
    JourneyRoutePainter.drawSuitcase(
      canvas,
      route.getTangentForOffset(0)!.position,
      1.4,
      outline: const Color(0xffd5dce0),
    );
    final end = route.getTangentForOffset(route.length)!.position;
    final gold = Paint()..color = const Color(0xffe7b45c);
    canvas.drawCircle(end, 3, gold);
    canvas.drawCircle(
      end,
      7,
      gold
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_FirstRoute oldDelegate) => false;
}
