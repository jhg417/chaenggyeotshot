import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'journey_route_painter.dart';
import 'journey_style.dart';
import 'trip_cover_widgets.dart';
import 'trip_models.dart';

class JourneyPreparationCard extends StatelessWidget {
  const JourneyPreparationCard({
    super.key,
    required this.cardLabel,
    required this.semanticLabel,
    required this.total,
    required this.completed,
    this.actionKey,
    this.onTap,
    this.compact = false,
  });

  final String cardLabel;
  final String semanticLabel;
  final int total;
  final int completed;
  final Key? actionKey;
  final VoidCallback? onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final ratio = total == 0 ? 0.0 : (completed / total).clamp(0.0, 1.0);
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(15),
        side: const BorderSide(color: Color(0x18000000)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        button: onTap != null,
        label: semanticLabel,
        value: total == 0
            ? '점검 대상 없음'
            : '${(ratio * 100).round()}%, $completed/$total 완료',
        child: InkWell(
          key: actionKey,
          onTap: onTap,
          child: ExcludeSemantics(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                compact ? 8 : 12,
                16,
                compact ? 4 : 8,
              ),
              child: Column(
                children: [
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: ratio, end: ratio),
                    duration: reducedMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 430),
                    curve: Curves.easeOutCubic,
                    builder: (context, progress, _) => Column(
                      children: [
                        OverflowBar(
                          alignment: MainAxisAlignment.spaceBetween,
                          overflowAlignment: OverflowBarAlignment.start,
                          children: [
                            Wrap(
                              spacing: 7,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  cardLabel,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    color: journeyCardInk,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  total == 0
                                      ? '점검 대상 없음'
                                      : '$completed/$total개',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: journeyCardMutedInk,
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  total == 0
                                      ? '—'
                                      : '${(progress * 100).round()}%',
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    color: journeyCardInk,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (!compact)
                                  const Icon(
                                    Icons.chevron_right,
                                    color: Color(0xff69716e),
                                    size: 17,
                                  ),
                              ],
                            ),
                          ],
                        ),
                        CustomPaint(
                          size: Size(double.infinity, compact ? 26 : 36),
                          painter: JourneyRoutePainter.preparation(progress),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class JourneyCoverBackdrop extends StatelessWidget {
  const JourneyCoverBackdrop({
    super.key,
    required this.trip,
    required this.coverHeight,
  });

  final Trip trip;
  final double coverHeight;

  static final _detailBlur = ui.ImageFilter.blur(
    sigmaX: 10,
    sigmaY: 10,
    tileMode: TileMode.clamp,
  );
  static final _colorBlur = ui.ImageFilter.blur(
    sigmaX: 48,
    sigmaY: 48,
    tileMode: TileMode.clamp,
  );

  @override
  Widget build(BuildContext context) {
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    // Align the shader clips to physical pixels so the mask cannot leave a
    // partially covered row at the bottom of an otherwise transparent layer.
    final photoHeight = (coverHeight * 1.225 * pixelRatio).round() / pixelRatio;
    final edge = photoHeight - coverHeight;
    final fadeEnd = photoHeight - edge * .10;
    const washScale = 2.65;
    const washAlignment = Alignment(0, -.15);
    final washAnchor = photoHeight * (1 + washAlignment.y) / 2;
    final washHeight =
        ((washAnchor + (photoHeight - washAnchor) * washScale) * pixelRatio)
            .round() /
        pixelRatio;
    final shadeEnd = coverHeight * 2.45;
    Widget photo() => TripCoverArtwork.forTrip(trip, onJourneySummary: true);

    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Color(0xff262b2e)),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: washHeight,
            child: _mask(
              height: washHeight,
              colors: const [Colors.white, Colors.white70, Colors.transparent],
              stops: const [0, .72, 1],
              child: ImageFiltered(
                imageFilter: _colorBlur,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // Extend the same crop in both axes. This layer only
                    // contributes diffuse color as the aligned photo fades.
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      height: photoHeight,
                      child: Transform.scale(
                        scale: washScale,
                        alignment: washAlignment,
                        child: photo(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: photoHeight,
            child: _mask(
              height: photoHeight,
              colors: const [
                Colors.white,
                Colors.white,
                Color(0xbfffffff),
                Colors.transparent,
              ],
              stops: [
                0,
                coverHeight / photoHeight,
                (coverHeight + edge * .35) / photoHeight,
                fadeEnd / photoHeight,
              ],
              child: Stack(
                fit: StackFit.expand,
                children: [
                  photo(),
                  _mask(
                    height: photoHeight,
                    colors: const [
                      Colors.transparent,
                      Color(0x0fffffff),
                      Color(0x73ffffff),
                      Color(0xe6ffffff),
                      Colors.white,
                    ],
                    stops: [
                      coverHeight * .83 / photoHeight,
                      coverHeight * .94 / photoHeight,
                      (coverHeight + edge * .08) / photoHeight,
                      (coverHeight + edge * .32) / photoHeight,
                      (coverHeight + edge * .45) / photoHeight,
                    ],
                    child: ImageFiltered(
                      imageFilter: _detailBlur,
                      child: photo(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          CustomPaint(painter: _JourneyCoverShade(coverHeight, shadeEnd)),
        ],
      ),
    );
  }

  Widget _mask({
    required double height,
    required List<Color> colors,
    required List<double> stops,
    required Widget child,
  }) => ClipRect(
    // A blur can paint outside the shader's rectangle. Keep that spill
    // inside the mask so none of it can make a horizontal edge.
    child: ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (_) =>
          ui.Gradient.linear(Offset.zero, Offset(0, height), colors, stops),
      child: child,
    ),
  );
}

class _JourneyCoverShade extends CustomPainter {
  const _JourneyCoverShade(this.coverHeight, this.end);

  final double coverHeight;
  final double end;

  @override
  void paint(Canvas canvas, Size size) {
    final shader = ui.Gradient.linear(
      Offset.zero,
      Offset(0, end),
      const [
        Color(0x001c2225),
        Color(0x081c2225),
        Color(0x381c2225),
        Color(0x961b2023),
        Color(0xa61b2023),
        Color(0x50262b2e),
      ],
      [
        .82 * coverHeight / end,
        .94 * coverHeight / end,
        1.03 * coverHeight / end,
        1.35 * coverHeight / end,
        1.75 * coverHeight / end,
        1,
      ],
    );
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_JourneyCoverShade oldDelegate) =>
      oldDelegate.coverHeight != coverHeight || oldDelegate.end != end;
}
