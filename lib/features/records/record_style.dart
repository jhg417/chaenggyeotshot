import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../trips/journey_style.dart';
import '../trips/trip_models.dart';

const recordCharcoal = Color(0xff22282c);

ColorScheme recordColors(BuildContext context) =>
    journeySheetColors(Theme.of(context).colorScheme);

IconData recordStageIcon(ChecklistStage stage) =>
    stage == ChecklistStage.departure
    ? Icons.flight_takeoff_rounded
    : Icons.flight_land_rounded;

AppBar recordAppBar(
  BuildContext context,
  String title, {
  List<Widget>? actions,
}) {
  final scaled = MediaQuery.textScalerOf(context).scale(19);
  final wraps = title.length > 12 && scaled > 26;
  return AppBar(
    title: Text(
      title,
      style: const TextStyle(color: Colors.white, fontSize: 19, height: 1.12),
      maxLines: wraps ? 2 : 1,
      overflow: TextOverflow.ellipsis,
    ),
    actions: actions,
    toolbarHeight: wraps ? scaled * 2.24 + 10 : kToolbarHeight,
    backgroundColor: recordCharcoal,
    foregroundColor: Colors.white,
    surfaceTintColor: Colors.transparent,
    systemOverlayStyle: SystemUiOverlayStyle.light,
  );
}

Route<T> recordRoute<T>(BuildContext context, WidgetBuilder builder) {
  final reduced = MediaQuery.disableAnimationsOf(context);
  return PageRouteBuilder<T>(
    transitionDuration: Duration(milliseconds: reduced ? 0 : 240),
    reverseTransitionDuration: Duration(milliseconds: reduced ? 0 : 190),
    pageBuilder: (context, _, _) => builder(context),
    transitionsBuilder: (_, animation, _, child) {
      final motion = animation.drive(CurveTween(curve: Curves.easeOutCubic));
      return FadeTransition(
        opacity: motion,
        child: SlideTransition(
          position: motion.drive(
            Tween(begin: const Offset(0, .035), end: Offset.zero),
          ),
          child: child,
        ),
      );
    },
  );
}

class RecordProgressLine extends StatelessWidget {
  const RecordProgressLine({super.key, required this.value});
  final double value;

  @override
  Widget build(BuildContext context) => LinearProgressIndicator(
    value: value,
    minHeight: 3,
    color: journeyPreparationAccent,
    backgroundColor: recordColors(context).outlineVariant,
    borderRadius: BorderRadius.circular(2),
  );
}

class RecordFilterButton extends StatelessWidget {
  const RecordFilterButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
  });
  final String label;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = recordColors(context);
    return Semantics(
      selected: selected,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: selected ? colors.onPrimary : colors.onSurface,
          backgroundColor: selected ? colors.primary : colors.surfaceContainer,
          minimumSize: const Size(48, 44),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          animationDuration: Duration(
            milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 170,
          ),
        ),
        child: Text(label),
      ),
    );
  }
}
