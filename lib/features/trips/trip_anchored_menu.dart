import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'journey_style.dart';

class TripAnchoredMenuRoute<T> extends PopupRoute<T> {
  TripAnchoredMenuRoute({
    required this.anchor,
    required this.menuKey,
    required this.label,
    required this.barrierLabel,
    required this.reducedMotion,
    required this.themes,
    required this.preferredWidth,
    required this.measureHeight,
    required this.builder,
    this.maxHeight = double.infinity,
    this.showOutline = false,
    this.lowerBoundary,
    super.requestFocus,
  }) : super(traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop);

  final GlobalKey anchor;
  final Key menuKey;
  final String label;
  final bool reducedMotion;
  final CapturedThemes themes;
  final double preferredWidth;
  final double maxHeight;
  final bool showOutline;
  final BuildContext? lowerBoundary;
  final double Function(BuildContext, double) measureHeight;
  final WidgetBuilder builder;
  bool cancelled = false;

  void dismiss() {
    if (cancelled) return;
    cancelled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!isActive) return;
      if (isCurrent) {
        navigator?.pop();
      } else {
        navigator?.removeRoute(this);
      }
    });
  }

  @override
  final String barrierLabel;
  @override
  bool get barrierDismissible => true;
  @override
  Color? get barrierColor => null;
  @override
  Duration get transitionDuration =>
      reducedMotion ? Duration.zero : const Duration(milliseconds: 210);
  @override
  Duration get reverseTransitionDuration =>
      reducedMotion ? Duration.zero : const Duration(milliseconds: 145);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => themes.wrap(
    LayoutBuilder(
      builder: (context, constraints) {
        final button = anchor.currentContext?.findRenderObject();
        final overlay = navigator?.overlay?.context.findRenderObject();
        if (button is! RenderBox ||
            !button.hasSize ||
            !button.attached ||
            overlay is! RenderBox) {
          return const SizedBox.shrink();
        }
        final media = MediaQuery.of(context);
        final padding = media.viewPadding;
        final boundary = lowerBoundary?.mounted == true
            ? lowerBoundary?.findRenderObject()
            : null;
        final viewportBottom =
            boundary is RenderBox && boundary.attached && boundary.hasSize
            ? boundary
                  .localToGlobal(
                    Offset(0, boundary.size.height),
                    ancestor: overlay,
                  )
                  .dy
            : constraints.maxHeight;
        final safe = Rect.fromLTRB(
          padding.left + 8,
          padding.top + 8,
          constraints.maxWidth - padding.right - 8,
          math.min(
                viewportBottom,
                constraints.maxHeight -
                    math.max(padding.bottom, media.viewInsets.bottom),
              ) -
              8,
        );
        if (safe.width <= 0 || safe.height <= 0) return const SizedBox.shrink();
        final bounds = MatrixUtils.transformRect(
          button.getTransformTo(overlay),
          Offset.zero & button.size,
        );
        final width = math.min(preferredWidth, safe.width);
        final x = (bounds.right - width).clamp(safe.left, safe.right - width);
        final below = (bounds.bottom + 4).clamp(safe.top, safe.bottom);
        final above = (bounds.top - 4).clamp(safe.top, safe.bottom);
        final roomBelow = safe.bottom - below;
        final roomAbove = above - safe.top;
        final desiredHeight = math.min(
          maxHeight,
          measureHeight(context, width),
        );
        final opensAbove = roomBelow < desiredHeight && roomAbove > roomBelow;
        final height = math.min(maxHeight, opensAbove ? roomAbove : roomBelow);
        if (height <= 0) return const SizedBox.shrink();
        final pivotX = ((bounds.center.dx - x) / width).clamp(0.0, 1.0);
        final motion = animation.drive(CurveTween(curve: Curves.easeOutCubic));
        final paper = journeySheetColors(Theme.of(context).colorScheme);
        final menu = Material(
          key: menuKey,
          color: paper.surface,
          elevation: 2,
          shadowColor: Colors.black26,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: const BorderRadius.all(Radius.circular(16)),
            side: showOutline
                ? BorderSide(color: paper.outlineVariant)
                : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: Semantics(
            scopesRoute: true,
            namesRoute: true,
            explicitChildNodes: true,
            label: label,
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: builder(context),
            ),
          ),
        );
        return Stack(
          children: [
            Positioned(
              left: x,
              width: width,
              top: opensAbove ? null : below,
              bottom: opensAbove ? constraints.maxHeight - above : null,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: height),
                child: reducedMotion
                    ? menu
                    : FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: motion.drive(
                            Tween(
                              begin: Offset(0, opensAbove ? .025 : -.025),
                              end: Offset.zero,
                            ),
                          ),
                          child: ScaleTransition(
                            alignment: Alignment(
                              pivotX * 2 - 1,
                              opensAbove ? 1 : -1,
                            ),
                            scale: motion.drive(Tween(begin: .94, end: 1)),
                            child: menu,
                          ),
                        ),
                      ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

double measureTripMenuRows(
  BuildContext context,
  Iterable<String> labels,
  TextStyle? style,
  double labelWidth,
) {
  final painter = TextPainter(
    textScaler: MediaQuery.textScalerOf(context),
    textDirection: Directionality.of(context),
  );
  var height = 0.0;
  for (final label in labels) {
    painter.text = TextSpan(text: label, style: style);
    painter.layout(maxWidth: math.max(1, labelWidth));
    height += math.max(48, painter.height + 20);
  }
  painter.dispose();
  return height;
}
