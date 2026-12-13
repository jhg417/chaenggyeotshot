import 'package:flutter/material.dart';

import 'journey_cover_widgets.dart';
import 'journey_schedule_sheet.dart';
import 'journey_style.dart';
import 'travel_tab_stack.dart';
export 'journey_style.dart' show journeyDestination;
import 'trip_models.dart';

class JourneyHome extends StatefulWidget {
  const JourneyHome({
    super.key,
    required this.trip,
    required this.menu,
    this.accountMenu,
    this.buildOverview,
    this.onChooseTrip,
    required this.initialStage,
    required this.today,
    required this.dates,
    required this.onOpen,
    required this.onOpenList,
    this.onOpenCover,
    this.onRecords,
    this.onLatestRecord,
    required this.onSchedule,
  });

  final Trip trip;
  final Widget? menu;
  final Widget? accountMenu;
  final Widget Function(Widget cover)? buildOverview;
  final VoidCallback? onChooseTrip;
  final ChecklistStage initialStage;
  final DateTime today;
  final String? dates;
  final ValueChanged<ChecklistStage>? onOpen;
  final ValueChanged<ChecklistStage>? onOpenList;
  final ValueChanged<ChecklistStage>? onOpenCover;
  final VoidCallback? onRecords;
  final VoidCallback? onLatestRecord;
  final VoidCallback? onSchedule;

  @override
  State<JourneyHome> createState() => _JourneyHomeState();
}

class _JourneyHomeState extends State<JourneyHome> {
  final _coverContent = GlobalKey();
  final _coverTitle = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final JourneyHome(
      :trip,
      :today,
      :dates,
      :initialStage,
      :onOpen,
      :onOpenList,
      :onRecords,
      :onLatestRecord,
      :onSchedule,
      :onChooseTrip,
      :menu,
      :accountMenu,
      :buildOverview,
    ) = widget;
    final (title, code) = journeyDestination(trip.plan);
    final schedule = JourneySchedule(trip.plan, today);
    final daysToEnd = schedule.daysToEnd;
    final phase = schedule.phase;
    final status = schedule.status;
    final departureRemaining = trip.departureItemCount - trip.completedCount;
    final returnRemaining = trip.returnItemCount - trip.returnCompletedCount;
    final returnPriority =
        phase == JourneyPhase.returnDay ||
        (phase == JourneyPhase.away && daysToEnd == 1);
    final finalReview = phase == JourneyPhase.ended;
    final returnCard =
        (returnPriority || finalReview) &&
        (trip.returnItemCount > 0 || trip.departureItemCount == 0);
    final cardStage = returnCard
        ? ChecklistStage.returning
        : ChecklistStage.departure;
    final total = returnCard ? trip.returnItemCount : trip.departureItemCount;
    final completed = returnCard
        ? trip.returnCompletedCount
        : trip.completedCount;
    final cardLabel = returnCard
        ? (finalReview ? '최종 복귀 점검' : '복귀 준비')
        : (finalReview ? '최종 출발 점검' : '출발 준비');
    final activeShortcut = switch (phase) {
      JourneyPhase.upcoming || JourneyPhase.departureDay => 0,
      JourneyPhase.returnDay => 2,
      JourneyPhase.away when returnPriority => 2,
      _ => null,
    };
    final listStage = switch (phase) {
      JourneyPhase.upcoming ||
      JourneyPhase.departureDay => ChecklistStage.departure,
      JourneyPhase.returnDay || JourneyPhase.ended => ChecklistStage.returning,
      _
          when returnPriority ||
              (trip.departureItemCount > 0 && departureRemaining == 0) =>
        ChecklistStage.returning,
      _ => initialStage,
    };
    VoidCallback? open(ChecklistStage stage) =>
        onOpen == null ? null : () => onOpen(stage);
    final theme = Theme.of(context);
    const white = Colors.white;
    final large = MediaQuery.textScalerOf(context).scale(16) > 24;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final motion = reducedMotion
        ? Duration.zero
        : const Duration(milliseconds: 210);
    final (String, String, IconData, VoidCallback?)? support = switch (phase) {
      JourneyPhase.unscheduled => null,
      JourneyPhase.upcoming || JourneyPhase.departureDay => (
        departureRemaining > 0
            ? '아직 챙기지 않은 준비물 $departureRemaining개'
            : trip.departureItemCount == 0
            ? '등록된 출발 준비물이 없어요'
            : '출발 준비물 확인 완료',
        phase == JourneyPhase.departureDay
            ? '출발 전 가방을 한 번 더 확인해요.'
            : '출발 전에 필요한 짐을 미리 확인해요.',
        Icons.checklist_rounded,
        open(ChecklistStage.departure),
      ),
      JourneyPhase.away when returnCard => (
        '내일 복귀',
        departureRemaining > 0
            ? '출발 미확인 $departureRemaining개 · 출발 목록 보기'
            : '복귀 전 짐을 한곳에 모아두세요.',
        Icons.event_available_outlined,
        departureRemaining > 0
            ? open(ChecklistStage.departure)
            : open(ChecklistStage.returning),
      ),
      JourneyPhase.away => (
        '복귀까지 $daysToEnd일',
        trip.returnItemCount == 0
            ? '복귀 점검 대상이 없어요'
            : '복귀 대상 ${trip.returnItemCount}개 · 챙길 짐 미리 보기',
        Icons.luggage_outlined,
        open(ChecklistStage.returning),
      ),
      JourneyPhase.returnDay => (
        returnRemaining > 0
            ? '복귀 미확인 $returnRemaining개'
            : trip.returnItemCount == 0
            ? '복귀 점검 대상이 없어요'
            : '복귀 물품 확인 완료',
        departureRemaining > 0
            ? '숙소를 나서기 전에 확인해요. 출발 미확인 $departureRemaining개'
            : '숙소를 나서기 전에 확인해요.',
        Icons.keyboard_return_rounded,
        open(ChecklistStage.returning),
      ),
      JourneyPhase.ended => (
        '마지막 점검 기록',
        [
          if (departureRemaining > 0) '출발 미확인 $departureRemaining개',
          if (returnRemaining > 0) '복귀 미확인 $returnRemaining개',
          if (departureRemaining == 0 && returnRemaining == 0)
            if (trip.departureItemCount + trip.returnItemCount > 0)
              '등록한 점검 물품을 모두 확인했어요'
            else
              '등록된 점검 물품이 없어요',
        ].join(' · '),
        Icons.history,
        onLatestRecord ?? onRecords,
      ),
    };
    void showSchedule() {
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        scrollControlDisabledMaxHeightRatio: large ? .82 : 9 / 16,
        sheetAnimationStyle: reducedMotion ? AnimationStyle.noAnimation : null,
        builder: (_) => JourneyScheduleSheet(
          trip: trip,
          schedule: schedule,
          onEdit: onSchedule,
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final screen = MediaQuery.sizeOf(context);
        final insets = MediaQuery.viewPaddingOf(context);
        // Keep room for navigation, shortcuts, progress and current weather.
        final available = screen.height - insets.vertical - (large ? 620 : 470);
        final topControls = insets.top + 64;
        final coverHeight = (constraints.maxWidth * .79).clamp(
          topControls,
          available.clamp(topControls, 420.0),
        );
        final cover = Column(
          key: _coverContent,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              key: ValueKey('summary-cover-${trip.id}'),
              children: [
                Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    key: Key('trip-card-${trip.id}'),
                    onTap: widget.onOpenCover == null
                        ? open(initialStage)
                        : () => widget.onOpenCover!(initialStage),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ConstrainedBox(
                          constraints: BoxConstraints(minHeight: coverHeight),
                          child: Align(
                            alignment: Alignment.topCenter,
                            child: Padding(
                              padding: EdgeInsets.fromLTRB(
                                12 + insets.left,
                                MediaQuery.paddingOf(context).top + 8,
                                8 + insets.right,
                                0,
                              ),
                              child: Row(
                                children: [
                                  if (onChooseTrip != null ||
                                      accountMenu != null)
                                    Expanded(
                                      child: Align(
                                        alignment: Alignment.centerLeft,
                                        child: TextButton.icon(
                                          key: const Key(
                                            'dashboard-switch-trip',
                                          ),
                                          onPressed: onChooseTrip,
                                          style: TextButton.styleFrom(
                                            foregroundColor: white,
                                            backgroundColor: const Color(
                                              0x990e1820,
                                            ),
                                            minimumSize: const Size(48, 48),
                                            shape: const StadiumBorder(),
                                          ),
                                          label: const Text('내 여행'),
                                          icon: const Icon(
                                            Icons.expand_more,
                                            size: 20,
                                          ),
                                          iconAlignment: IconAlignment.end,
                                        ),
                                      ),
                                    ),
                                  if (onChooseTrip == null &&
                                      accountMenu == null)
                                    const Spacer(),
                                  if (onSchedule != null ||
                                      menu != null ||
                                      accountMenu != null)
                                    Material(
                                      color: const Color(0x990e1820),
                                      shape: const StadiumBorder(),
                                      clipBehavior: Clip.antiAlias,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (onSchedule != null)
                                            IconButton(
                                              key: const Key(
                                                'dashboard-edit-plan',
                                              ),
                                              tooltip: '여행 정보 수정',
                                              onPressed: onSchedule,
                                              color: white,
                                              style: IconButton.styleFrom(
                                                minimumSize: const Size.square(
                                                  48,
                                                ),
                                              ),
                                              icon: const Icon(
                                                Icons.edit_outlined,
                                                shadows: [
                                                  Shadow(
                                                    color: Colors.black87,
                                                    blurRadius: 4,
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ?menu,
                                          ?accountMenu,
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: _JourneyContentTransition(
                            key: _coverTitle,
                            duration: motion,
                            child: Column(
                              key: ValueKey(trip.id),
                              children: [
                                if (RegExp(r'^[A-Z]{2}$').hasMatch(code)) ...[
                                  JourneyCountryFlag(code: code),
                                  const SizedBox(height: 5),
                                ],
                                Text(
                                  trip.name,
                                  textAlign: TextAlign.center,
                                  style:
                                      (large
                                              ? theme.textTheme.titleLarge
                                              : theme.textTheme.headlineMedium)
                                          ?.copyWith(
                                            color: white,
                                            shadows: _photoTextShadows,
                                            height: 1.14,
                                            letterSpacing: -.7,
                                            fontWeight: FontWeight.w700,
                                          ),
                                ),
                                if (title.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      title,
                                      textAlign: TextAlign.center,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: Colors.white70,
                                            shadows: _photoTextShadows,
                                          ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            Center(
              child: TextButton(
                key: const Key('dashboard-schedule'),
                onPressed: showSchedule,
                style: TextButton.styleFrom(
                  foregroundColor: white,
                  minimumSize: const Size(48, 48),
                  textStyle: theme.textTheme.bodyMedium,
                ),
                child: _JourneyContentTransition(
                  duration: motion,
                  child: Wrap(
                    key: ValueKey((trip.id, dates, status)),
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 7,
                    children: [
                      Text(
                        dates ?? '일정 보기',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: Colors.white70,
                          shadows: _photoTextShadows,
                        ),
                      ),
                      if (status != null) ...[
                        const ExcludeSemantics(child: Text('·')),
                        Text(
                          status,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: white,
                            fontWeight: FontWeight.w700,
                            shadows: _photoTextShadows,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
        final shortcuts = Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (index, (label, icon, action))
                  in <(String, IconData, VoidCallback?)>[
                    (
                      '준비물',
                      Icons.checklist_rounded,
                      onOpenList == null ? null : () => onOpenList(listStage),
                    ),
                    ('일정', Icons.calendar_today_outlined, showSchedule),
                    (
                      '복귀',
                      Icons.keyboard_return_rounded,
                      open(ChecklistStage.returning),
                    ),
                    ('기록', Icons.receipt_long_outlined, onRecords),
                  ].indexed)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: _JourneyShortcut(
                      label: label,
                      icon: icon,
                      action: action,
                      emphasized: index == activeShortcut,
                    ),
                  ),
                ),
            ],
          ),
        );
        final preparation = Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              JourneyPreparationCard(
                key: ValueKey(trip.id),
                actionKey: const Key('dashboard-open-stage'),
                cardLabel: cardLabel,
                semanticLabel: returnCard ? '복귀 준비율' : '출발 준비율',
                total: total,
                completed: completed,
                onTap: open(cardStage),
              ),
              _JourneyContentTransition(
                duration: motion,
                child: support == null
                    ? const SizedBox.shrink()
                    : _JourneySupport(
                        key: ValueKey((trip.id, phase)),
                        title: support.$1,
                        detail: support.$2,
                        icon: support.$3,
                        action: support.$4,
                      ),
              ),
            ],
          ),
        );
        return ClipRect(
          child: DefaultTextStyle(
            style: theme.textTheme.bodyMedium!.copyWith(color: white),
            child: Stack(
              children: [
                Positioned.fill(
                  child: Opacity(
                    opacity: TravelCoverTransitionScope.isVisibleOf(context)
                        ? 0
                        : 1,
                    child: IgnorePointer(
                      child: ExcludeSemantics(
                        child: AnimatedSwitcher(
                          duration: motion,
                          switchInCurve: Curves.easeOut,
                          transitionBuilder: (child, animation) =>
                              AnimatedBuilder(
                                animation: animation,
                                child: child,
                                builder: (_, child) => Opacity(
                                  opacity:
                                      animation.status ==
                                          AnimationStatus.reverse
                                      ? 1
                                      : animation.value,
                                  child: child,
                                ),
                              ),
                          layoutBuilder: (current, previous) => Stack(
                            fit: StackFit.expand,
                            children: [...previous, ?current],
                          ),
                          child: JourneyCoverBackdrop(
                            key: ValueKey(trip.id),
                            trip: trip,
                            coverHeight: coverHeight,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                ConstrainedBox(
                  constraints: BoxConstraints(minHeight: screen.height),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      buildOverview?.call(cover) ?? cover,
                      shortcuts,
                      preparation,
                      SizedBox(height: MediaQuery.paddingOf(context).bottom),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

const _photoTextShadows = [
  Shadow(color: Color(0xb8182020), blurRadius: 5, offset: Offset(0, 1)),
];

class _JourneyContentTransition extends StatelessWidget {
  const _JourneyContentTransition({
    super.key,
    required this.duration,
    required this.child,
  });
  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: duration,
    switchInCurve: Curves.easeOut,
    layoutBuilder: (current, previous) => Stack(
      alignment: Alignment.topCenter,
      children: [
        for (final outgoing in previous)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: ExcludeFocus(child: ExcludeSemantics(child: outgoing)),
            ),
          ),
        ?current,
      ],
    ),
    child: child,
  );
}

class _JourneyShortcut extends StatelessWidget {
  const _JourneyShortcut({
    required this.label,
    required this.icon,
    required this.action,
    required this.emphasized,
  });
  final String label;
  final IconData icon;
  final VoidCallback? action;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final foreground = emphasized ? const Color(0xff28332e) : Colors.white;
    return Semantics(
      button: true,
      enabled: action != null,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: action,
          borderRadius: BorderRadius.circular(16),
          splashColor: Colors.white24,
          highlightColor: Colors.white12,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Column(
              children: [
                AnimatedContainer(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: emphasized
                        ? const Color(0xffe2e9e3)
                        : Colors.white.withValues(alpha: .19),
                  ),
                  child: Icon(icon, color: foreground, size: 21),
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: Colors.white,
                    shadows: _photoTextShadows,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _JourneySupport extends StatelessWidget {
  const _JourneySupport({
    super.key,
    required this.title,
    required this.detail,
    required this.icon,
    required this.action,
  });
  final String title;
  final String detail;
  final IconData icon;
  final VoidCallback? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shape = BorderRadius.circular(12);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: const Color(0x32151d1d),
        borderRadius: shape,
        child: InkWell(
          onTap: action,
          borderRadius: shape,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              children: [
                Icon(icon, size: 18, color: Colors.white70),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: Colors.white,
                          shadows: _photoTextShadows,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        detail,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: Colors.white70,
                          shadows: _photoTextShadows,
                        ),
                      ),
                    ],
                  ),
                ),
                if (action != null)
                  const Icon(
                    Icons.chevron_right,
                    size: 16,
                    color: Colors.white70,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
