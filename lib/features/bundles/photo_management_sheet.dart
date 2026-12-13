import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Only the handle can move the sheet. Its contents keep their own scroll.
class PhotoManagementSheetRoute extends ModalBottomSheetRoute<bool> {
  PhotoManagementSheetRoute({
    required super.builder,
    required super.capturedThemes,
    required super.backgroundColor,
    required bool reduceMotion,
    required super.barrierLabel,
  }) : super(
         isScrollControlled: true,
         useSafeArea: true,
         enableDrag: false,
         showDragHandle: false,
         isDismissible: false,
         constraints: const BoxConstraints(maxWidth: 540),
         shape: const RoundedRectangleBorder(
           borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
         ),
         clipBehavior: Clip.antiAlias,
         elevation: 0,
         modalBarrierColor: Colors.black.withValues(alpha: .10),
         sheetAnimationStyle: reduceMotion
             ? AnimationStyle.noAnimation
             : const AnimationStyle(
                 curve: Curves.decelerate,
                 reverseCurve: Curves.decelerate,
                 duration: Duration(milliseconds: 380),
                 reverseDuration: Duration(milliseconds: 270),
               ),
       );

  AnimationController get motion => controller!;
}

class PhotoManagementSheet extends StatefulWidget {
  const PhotoManagementSheet({
    super.key,
    required this.route,
    required this.canDismiss,
    required this.child,
  });
  final PhotoManagementSheetRoute route;
  final bool Function() canDismiss;
  final Widget child;
  @override
  State<PhotoManagementSheet> createState() => _PhotoManagementSheetState();
}

class _PhotoManagementSheetState extends State<PhotoManagementSheet> {
  double _distance = 0;

  void _settle({bool released = false}) {
    if (!widget.route.isCurrent) return;
    if (released &&
        _distance >= math.min(88, context.size!.height * .18) &&
        widget.canDismiss()) {
      Navigator.of(context).pop();
    } else {
      widget.route.motion.forward();
    }
    _distance = 0;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final handle = GestureDetector(
      key: const Key('photo-management-handle'),
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (widget.canDismiss()) Navigator.maybePop(context);
      },
      onVerticalDragStart: (_) => _distance = 0,
      onVerticalDragUpdate: (details) {
        if (!widget.canDismiss() || !widget.route.isCurrent) return;
        final height = context.size!.height;
        _distance = (_distance + details.delta.dy).clamp(0, height);
        // Invert the sheet's decelerate curve so it follows the finger.
        final fraction = _distance / height;
        widget.route.motion.value =
            (1 -
                    (MediaQuery.disableAnimationsOf(context)
                        ? fraction
                        : math.sqrt(fraction)))
                .clamp(.01, 1);
      },
      onVerticalDragEnd: (_) => _settle(released: true),
      onVerticalDragCancel: _settle,
      child: SizedBox(
        height: 44,
        width: double.infinity,
        child: Center(
          child: Container(
            width: 38,
            height: 4,
            decoration: BoxDecoration(
              color: colors.onSurfaceVariant.withValues(alpha: .60),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(button: true, label: '사진 관리 닫기', child: handle),
        Flexible(child: widget.child),
      ],
    );
  }
}
