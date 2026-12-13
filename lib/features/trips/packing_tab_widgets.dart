import 'package:flutter/material.dart';

import '../records/inspection_record.dart';
import 'journey_cover_widgets.dart';
import 'journey_route_painter.dart';
import 'journey_style.dart';
import 'travel_tab_stack.dart';
import 'trip_models.dart';

ChecklistStage packingEntryStage(
  Trip trip,
  DateTime today,
  ChecklistStage? lastStage,
) {
  final schedule = JourneySchedule(trip.plan, today);
  return switch (schedule.phase) {
    JourneyPhase.upcoming ||
    JourneyPhase.departureDay => ChecklistStage.departure,
    JourneyPhase.returnDay when schedule.daysToStart != 0 =>
      ChecklistStage.returning,
    JourneyPhase.returnDay => ChecklistStage.departure,
    JourneyPhase.unscheduled ||
    JourneyPhase.away ||
    JourneyPhase.ended => lastStage ?? ChecklistStage.departure,
  };
}

double _packingPhotoHeight(BuildContext context) {
  final viewport =
      MediaQuery.sizeOf(context).height -
      MediaQuery.viewPaddingOf(context).vertical;
  final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
  final regular = (viewport * .26).clamp(148.0, 228.0);
  if (viewport >= 740 && scale <= 1.4) return regular;
  final available = (740 - viewport).clamp(0.0, 220.0);
  final textSpace = (scale - 1.2).clamp(0.0, 1.0);
  return (regular - available * .22 - textSpace * 73).clamp(88.0, regular);
}

class PackingTabTransitionCover extends StatelessWidget {
  const PackingTabTransitionCover({super.key, required this.trip});

  final Trip trip;

  @override
  Widget build(BuildContext context) => JourneyCoverBackdrop(
    trip: trip,
    coverHeight: _packingPhotoHeight(context),
  );
}

class PackingTabHeader extends StatelessWidget {
  const PackingTabHeader({
    super.key,
    required this.trip,
    required this.today,
    required this.previousCover,
    required this.onChooseTrip,
    required this.actions,
  });

  final Trip trip;
  final DateTime today;
  final Trip? previousCover;
  final VoidCallback? onChooseTrip;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final insets = MediaQuery.viewPaddingOf(context);
    final height = _packingPhotoHeight(context);
    final details = [
      journeyDates(trip.plan),
      JourneySchedule(trip.plan, today).status,
    ].nonNulls.join(' · ');
    final reduced = MediaQuery.disableAnimationsOf(context);
    final duration = reduced
        ? Duration.zero
        : const Duration(milliseconds: 230);
    const readableShadow = [
      Shadow(color: Color(0xd3192023), blurRadius: 7, offset: Offset(0, 1)),
    ];

    return ClipRect(
      child: Stack(
        children: [
          Positioned.fill(
            child: Opacity(
              opacity: TravelCoverTransitionScope.isVisibleOf(context) ? 0 : 1,
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      JourneyCoverBackdrop(
                        key: ValueKey(trip.id),
                        trip: trip,
                        coverHeight: height,
                      ),
                      if (previousCover case final previous? when !reduced)
                        TweenAnimationBuilder<double>(
                          tween: Tween(begin: 1, end: 0),
                          duration: duration,
                          curve: Curves.easeOutCubic,
                          child: JourneyCoverBackdrop(
                            trip: previous,
                            coverHeight: height,
                          ),
                          builder: (_, opacity, child) =>
                              Opacity(opacity: opacity, child: child),
                        ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: const [
                              Color(0x8c192126),
                              Colors.transparent,
                              Color(0x9820272a),
                            ],
                            stops: [0, .52, 1],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(16, insets.top + 4, 16, 23),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          '준비물',
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            shadows: readableShadow,
                          ),
                        ),
                      ),
                    ),
                    ...actions,
                  ],
                ),
                SizedBox(height: (height - insets.top - 82).clamp(0.0, 148.0)),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Material(
                    color: const Color(0x65171e22),
                    borderRadius: BorderRadius.circular(13),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      key: const Key('packing-choose-trip'),
                      onTap: onChooseTrip,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    trip.name,
                                    style: theme.textTheme.headlineSmall
                                        ?.copyWith(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700,
                                          shadows: readableShadow,
                                        ),
                                  ),
                                  if (details.isNotEmpty)
                                    Text(
                                      details,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: Colors.white,
                                            shadows: readableShadow,
                                          ),
                                    ),
                                ],
                              ),
                            ),
                            if (onChooseTrip != null) ...[
                              const SizedBox(width: 8),
                              const Icon(
                                Icons.expand_more,
                                color: Colors.white,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 19,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(20),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class PackingStageControl extends StatelessWidget {
  const PackingStageControl({
    super.key,
    required this.stage,
    this.onChanged,
    this.pinned = false,
  });

  final ChecklistStage stage;
  final ValueChanged<ChecklistStage>? onChanged;
  final bool pinned;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainer,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Stack(
          children: [
            Positioned.fill(
              child: AnimatedAlign(
                alignment: stage == ChecklistStage.departure
                    ? AlignmentDirectional.centerStart
                    : AlignmentDirectional.centerEnd,
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 210),
                curve: Curves.easeOutCubic,
                child: FractionallySizedBox(
                  widthFactor: .5,
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: colors.primary,
                      shape: const StadiumBorder(),
                    ),
                  ),
                ),
              ),
            ),
            Row(
              children: [
                for (final option in ChecklistStage.values)
                  Expanded(
                    child: Semantics(
                      selected: option == stage,
                      child: TextButton(
                        key: Key('packing-stage-${option.name}'),
                        onPressed: onChanged == null
                            ? null
                            : () => onChanged!(option),
                        style: TextButton.styleFrom(
                          foregroundColor: option == stage
                              ? colors.onPrimary
                              : colors.onSurfaceVariant,
                          textStyle: Theme.of(context).textTheme.labelLarge
                              ?.copyWith(
                                fontWeight: option == stage
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                          minimumSize: const Size(0, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        child: Text(
                          '${stageLabel(option)} 점검',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class PackingProgress extends StatelessWidget {
  const PackingProgress({
    super.key,
    required this.stage,
    required this.completed,
    required this.total,
    this.compact = false,
  });

  final ChecklistStage stage;
  final int completed;
  final int total;
  final bool compact;

  String get cardLabel => stage == ChecklistStage.departure ? '출발 준비' : '복귀 점검';

  int _percent(double progress) {
    if (progress >= 1) return 100;
    return (progress * 100).round().clamp(0, 99);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final ratio = total == 0 ? 0.0 : (completed / total).clamp(0.0, 1.0);
    final count = total == 0 ? '점검 대상 없음' : '$completed/$total개 확인';
    final secondary = text.labelMedium?.copyWith(color: journeyCardMutedInk);
    return Semantics(
      key: Key(compact ? 'packing-progress-compact' : 'packing-progress-route'),
      label: '${stageLabel(stage)} 직접 체크 진행률',
      value: total == 0 ? count : '${_percent(ratio)}%, $count',
      child: ExcludeSemantics(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: ratio, end: ratio),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
          builder: (_, current, _) {
            final percent = total == 0 ? '—' : '${_percent(current)}%';
            if (compact) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: LayoutBuilder(
                  builder: (_, bounds) => Row(
                    children: [
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: bounds.maxWidth * .55,
                        ),
                        child: Text(
                          count,
                          style: text.labelLarge?.copyWith(
                            color: journeyCardMutedInk,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      if (total > 0)
                        Expanded(
                          child: LinearProgressIndicator(
                            value: current,
                            minHeight: 3,
                            backgroundColor: theme.colorScheme.surfaceContainer,
                            color: journeyPreparationAccent,
                          ),
                        ),
                      if (total == 0) const Spacer(),
                      const SizedBox(width: 12),
                      Text(
                        percent,
                        style: text.titleSmall?.copyWith(
                          color: journeyCardInk,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }
            return Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 9,
                        runSpacing: 3,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            cardLabel,
                            style: text.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(count, style: secondary),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      percent,
                      style: text.headlineSmall?.copyWith(
                        color: journeyCardInk,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                CustomPaint(
                  key: const Key('packing-route-paint'),
                  size: const Size(double.infinity, 55),
                  painter: JourneyRoutePainter.packing(
                    current,
                    showMarker: total > 0,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class PackingCollapsedBar extends StatelessWidget {
  const PackingCollapsedBar({
    super.key,
    required this.tripName,
    required this.actions,
    required this.onChooseTrip,
  });

  final String tripName;
  final List<Widget> actions;
  final VoidCallback? onChooseTrip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final top = MediaQuery.viewPaddingOf(context).top;
    return Material(
      color: theme.colorScheme.primary,
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, top, 8, 3),
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                key: const Key('packing-pinned-travel'),
                onTap: onChooseTrip,
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 4,
                  ),
                  child: Row(
                    children: [
                      Flexible(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '준비물',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: Colors.white70,
                              ),
                            ),
                            Text(
                              tripName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (onChooseTrip != null) ...[
                        const SizedBox(width: 6),
                        const Icon(
                          Icons.expand_more,
                          color: Colors.white,
                          size: 20,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            ...actions,
          ],
        ),
      ),
    );
  }
}
