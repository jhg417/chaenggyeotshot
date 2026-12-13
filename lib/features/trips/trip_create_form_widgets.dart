import 'package:flutter/material.dart';

import 'journey_style.dart';

TripFormDialogRoute<T> tripFormDialogRoute<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  String? barrierLabel,
}) {
  final captured = InheritedTheme.capture(
    from: context,
    to: Navigator.of(context).context,
  );
  final reducedMotion = MediaQuery.disableAnimationsOf(context);
  return TripFormDialogRoute<T>(
    barrierDismissible: barrierLabel != null,
    barrierLabel: barrierLabel,
    traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
    barrierColor: DialogTheme.of(context).barrierColor ?? Colors.black54,
    transitionDuration: reducedMotion
        ? Duration.zero
        : const Duration(milliseconds: 320),
    pageBuilder: (context, _, _) =>
        captured.wrap(SafeArea(child: Builder(builder: builder))),
    transitionBuilder: (_, animation, _, child) {
      if (reducedMotion) return child;
      final motion = animation.drive(CurveTween(curve: Curves.easeOutCubic));
      return FadeTransition(
        opacity: animation.drive(
          CurveTween(curve: const Interval(0, .72, curve: Curves.easeOut)),
        ),
        child: SlideTransition(
          position: motion.drive(
            Tween(begin: const Offset(0, .025), end: Offset.zero),
          ),
          child: ScaleTransition(
            scale: motion.drive(Tween(begin: .96, end: 1)),
            child: child,
          ),
        ),
      );
    },
  );
}

class TripFormDialogRoute<T> extends RawDialogRoute<T> {
  TripFormDialogRoute({
    required super.pageBuilder,
    required super.barrierColor,
    required super.barrierDismissible,
    required super.barrierLabel,
    required super.transitionDuration,
    required super.transitionBuilder,
    required super.traversalEdgeBehavior,
  });

  final _activeSheet = ValueNotifier<TripFormSheetRoute<dynamic>?>(null);

  Future<R?> openSheet<R>(TripFormSheetRoute<R> sheet) async {
    final result = navigator!.push(sheet);
    _activeSheet.value = sheet;
    try {
      final selection = await result;
      await sheet.completed;
      return selection;
    } finally {
      if (navigator != null) _activeSheet.value = null;
    }
  }

  @override
  Widget buildModalBarrier() => ValueListenableBuilder(
    valueListenable: _activeSheet,
    child: super.buildModalBarrier(),
    builder: (_, sheet, base) {
      if (sheet == null || offstage) return base!;
      final color = barrierColor ?? Colors.transparent;
      return AnimatedBuilder(
        animation: sheet.animation!,
        builder: (_, _) => ModalBarrier(
          dismissible: false,
          color: color.withValues(alpha: sheet.dimOver(color.a)),
        ),
      );
    },
  );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return ValueListenableBuilder(
      valueListenable: _activeSheet,
      child: super.buildTransitions(
        context,
        animation,
        secondaryAnimation,
        child,
      ),
      builder: (_, sheet, form) => AnimatedBuilder(
        animation: sheet?.animation ?? kAlwaysDismissedAnimation,
        child: form,
        builder: (_, form) {
          final visibility = sheet?.formVisibility ?? 1.0;
          final hidden = visibility == 0;
          return Offstage(
            offstage: hidden,
            child: ExcludeFocus(
              excluding: hidden,
              child: ExcludeSemantics(
                excluding: hidden,
                child: IgnorePointer(
                  ignoring: sheet != null,
                  child: Opacity(
                    opacity: visibility,
                    child: Transform.translate(
                      offset: Offset(0, 12 * (1 - visibility)),
                      child: Transform.scale(
                        scale: .97 + .03 * visibility,
                        child: form,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    _activeSheet.dispose();
    super.dispose();
  }
}

class TripFormSheetRoute<T> extends ModalBottomSheetRoute<T> {
  TripFormSheetRoute({
    required super.builder,
    required super.capturedThemes,
    required super.backgroundColor,
    required super.barrierLabel,
    this.dim = .10,
    this.canDismiss,
    super.isDismissible,
    required bool fromCreateForm,
    required bool reducedMotion,
  }) : super(
         isScrollControlled: true,
         useSafeArea: true,
         showDragHandle: true,
         enableDrag: false,
         elevation: 0,
         constraints: const BoxConstraints(maxWidth: 440),
         shape: const RoundedRectangleBorder(
           borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
         ),
         clipBehavior: Clip.antiAlias,
         modalBarrierColor: fromCreateForm
             ? Colors.transparent
             : Colors.black.withValues(alpha: dim),
         sheetAnimationStyle: reducedMotion
             ? AnimationStyle.noAnimation
             : const AnimationStyle(
                 duration: Duration(milliseconds: 380),
                 reverseDuration: Duration(milliseconds: 270),
               ),
       );

  final double dim;
  final bool Function()? canDismiss;
  bool _opened = false;
  ({double progress, double visibility})? _returnFrom;

  @override
  TickerFuture didPush() {
    animation!.addStatusListener(_trackOpen);
    return super.didPush();
  }

  void _trackOpen(AnimationStatus status) {
    if (status == AnimationStatus.completed) _opened = true;
  }

  double get formVisibility {
    final progress = animation!.value;
    if (_returnFrom case final start?) {
      if (start.progress == 0) return 1;
      final remaining = (progress / start.progress).clamp(0.0, 1.0);
      if (start.visibility > 0) {
        return start.visibility + (1 - start.visibility) * (1 - remaining);
      }
      return 1 -
          const Interval(0, .45, curve: Curves.easeOut).transform(remaining);
    }
    if (_opened) return 0;
    return 1 -
        const Interval(0, .36, curve: Curves.easeOut).transform(progress);
  }

  // During the handoff the form owns the only painted barrier. A handle drag
  // lightens it with the sheet and keeps the form parked until the route pops.
  double dimOver(double formDim) {
    final progress = animation!.value;
    final dimmedSheet = _opened ? dim * progress : dim;
    return dimmedSheet + (formDim - dimmedSheet) * formVisibility;
  }

  @override
  bool didPop(T? result) {
    if (result == null && canDismiss?.call() == false) {
      // The Material drag handle calls Navigator.pop directly.
      controller?.forward();
      return false;
    }
    _returnFrom = (progress: animation!.value, visibility: formVisibility);
    return super.didPop(result);
  }

  @override
  void dispose() {
    animation?.removeStatusListener(_trackOpen);
    super.dispose();
  }
}

class TripImportSheetMotion extends StatelessWidget {
  const TripImportSheetMotion({
    super.key,
    required this.reviewing,
    required this.child,
  });

  final bool reviewing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    const duration = Duration(milliseconds: 280);
    return ClipRect(
      child: AnimatedSize(
        alignment: Alignment.bottomCenter,
        duration: duration,
        curve: Curves.easeInOutCubic,
        child: AnimatedSwitcher(
          duration: duration,
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeIn,
          transitionBuilder: (child, animation) {
            final direction = child.key == const ValueKey(true) ? 1 : -1;
            return FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: animation.drive(
                  Tween(begin: Offset(.07 * direction, 0), end: Offset.zero),
                ),
                child: child,
              ),
            );
          },
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.topCenter,
            clipBehavior: Clip.none,
            children: [
              for (final outgoing in previous)
                Positioned(
                  left: 0,
                  top: 0,
                  right: 0,
                  child: ExcludeFocus(
                    child: ExcludeSemantics(
                      child: IgnorePointer(child: outgoing),
                    ),
                  ),
                ),
              ?current,
            ],
          ),
          child: KeyedSubtree(key: ValueKey(reviewing), child: child),
        ),
      ),
    );
  }
}

TextStyle? tripFormTitleStyle(BuildContext context) =>
    Theme.of(context).textTheme.headlineSmall
        ?.copyWith(color: journeyCardInk, fontWeight: FontWeight.w700);

class TripCreationField extends StatefulWidget {
  const TripCreationField({
    super.key,
    required this.label,
    required this.child,
    this.isRequired = false,
    this.showLabel = true,
    this.focusedBorderSide,
  });

  final String label;
  final Widget child;
  final bool isRequired;
  final bool showLabel;
  final BorderSide? focusedBorderSide;

  @override
  State<TripCreationField> createState() => _TripCreationFieldState();
}

class _TripCreationFieldState extends State<TripCreationField> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final paper = journeySheetColors(theme.colorScheme);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide.none,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showLabel)
          ExcludeSemantics(
            child: Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  widget.label,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: journeyCardInk,
                  ),
                ),
                if (widget.isRequired)
                  Text(
                    '필수',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: journeyCardMutedInk,
                    ),
                  ),
              ],
            ),
          ),
        if (widget.showLabel) const SizedBox(height: 6),
        Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (focused) => setState(() => _focused = focused),
          child: TweenAnimationBuilder<Color?>(
            tween: ColorTween(
              end: _focused
                  ? Color.lerp(paper.surfaceContainer, paper.surface, .5)
                  : paper.surfaceContainer,
            ),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 170),
            curve: Curves.easeOut,
            child: widget.child,
            builder: (_, fill, child) => Theme(
              data: theme.copyWith(
                colorScheme: paper,
                inputDecorationTheme: theme.inputDecorationTheme.copyWith(
                  filled: true,
                  fillColor: fill,
                  border: border,
                  enabledBorder: border,
                  focusedBorder: border.copyWith(
                    borderSide:
                        widget.focusedBorderSide ??
                        BorderSide(color: paper.primary, width: 1.25),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
                  hintStyle: theme.textTheme.bodyMedium?.copyWith(
                    color: journeyCardMutedInk,
                  ),
                ),
                textSelectionTheme: TextSelectionThemeData(
                  cursorColor: paper.primary,
                  selectionColor: paper.secondaryContainer,
                  selectionHandleColor: paper.primary,
                ),
              ),
              child: Semantics(
                label: widget.isRequired ? '${widget.label}, 필수' : widget.label,
                child: child!,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class TripCreationOption extends StatelessWidget {
  const TripCreationOption({
    super.key,
    required this.leading,
    required this.title,
    required this.subtitle,
    this.onTap,
    this.showArrow = true,
  });

  final Widget leading;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final bool showArrow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      minTileHeight: 52,
      visualDensity: VisualDensity.compact,
      horizontalTitleGap: 12,
      leading: IconTheme.merge(
        data: const IconThemeData(color: journeyCardInk, size: 22),
        child: leading,
      ),
      title: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(color: journeyCardInk),
      ),
      subtitle: Text(
        subtitle,
        style: theme.textTheme.bodySmall?.copyWith(color: journeyCardMutedInk),
      ),
      trailing: showArrow
          ? const Icon(
              Icons.chevron_right,
              size: 20,
              color: journeyCardMutedInk,
            )
          : null,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      onTap: onTap,
    );
  }
}

// Keeps outgoing content visible only for the transition. The current
// child alone determines size, focus and semantics.
class TripFormSwap extends StatelessWidget {
  const TripFormSwap({
    super.key,
    required this.child,
    this.alignment = Alignment.topLeft,
    this.animateSize = true,
  });

  final Widget child;
  final Alignment alignment;
  final bool animateSize;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final swap = AnimatedSwitcher(
      duration: const Duration(milliseconds: 190),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: animation.drive(
            Tween(begin: const Offset(0, .08), end: Offset.zero),
          ),
          child: child,
        ),
      ),
      layoutBuilder: (current, previous) => Stack(
        alignment: alignment,
        clipBehavior: Clip.hardEdge,
        children: [
          for (final outgoing in previous)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: ExcludeFocus(
                child: ExcludeSemantics(child: IgnorePointer(child: outgoing)),
              ),
            ),
          ?current,
        ],
      ),
      child: child,
    );
    if (!animateSize) return swap;
    return AnimatedSize(
      duration: const Duration(milliseconds: 210),
      alignment: alignment,
      curve: Curves.easeOutCubic,
      child: swap,
    );
  }
}
