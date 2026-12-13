import 'package:flutter/material.dart';

import 'journey_route_painter.dart';
import 'journey_style.dart';
import 'trip_create_form_widgets.dart';
import 'trip_models.dart';

class TripPlanFields extends StatelessWidget {
  const TripPlanFields({
    super.key,
    required this.plan,
    required this.onChanged,
    required this.enabled,
    this.destinationController,
    this.destinationFocus,
    this.destinationConfirmed = false,
    this.editing = false,
    this.creationLayout = false,
    this.confirmedCountry,
    this.destinationStatus,
  });

  final TripPlan plan;
  final ValueChanged<TripPlan Function(TripPlan)> onChanged;
  final bool enabled;
  final TextEditingController? destinationController;
  final FocusNode? destinationFocus;
  final bool destinationConfirmed;
  final bool editing;
  final bool creationLayout;
  final String? confirmedCountry;
  final Widget? destinationStatus;

  Future<void> _pick(BuildContext context) async {
    if (creationLayout) {
      FocusManager.instance.primaryFocus?.unfocus();
    } else {
      FocusScope.of(context).unfocus();
    }
    final result =
        await showModalBottomSheet<({DateTime? start, DateTime? end})>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: true,
          sheetAnimationStyle:
              creationLayout && MediaQuery.disableAnimationsOf(context)
              ? AnimationStyle.noAnimation
              : null,
          backgroundColor: journeySheetColors(Theme.of(context).colorScheme)
              .surface,
          builder: (context) {
            final theme = Theme.of(context);
            final colors = journeySheetColors(theme.colorScheme);
            return Theme(
              data: theme.copyWith(
                colorScheme: colors,
                filledButtonTheme: FilledButtonThemeData(
                  style: theme.filledButtonTheme.style?.copyWith(
                    backgroundColor: WidgetStateProperty.resolveWith(
                      (states) => states.contains(WidgetState.disabled)
                          ? null
                          : colors.primary,
                    ),
                    foregroundColor: WidgetStateProperty.resolveWith(
                      (states) => states.contains(WidgetState.disabled)
                          ? null
                          : colors.onPrimary,
                    ),
                  ),
                ),
              ),
              child: _ScheduleSheet(plan: plan),
            );
          },
        );
    if (result == null || !context.mounted) return;
    onChanged(
      (previous) => TripPlan(
        destination: previous.destination,
        weatherPlace: previous.weatherPlace,
        weatherDisconnected: previous.weatherDisconnected,
        startDate: result.start,
        endDate: result.end,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final start = plan.startDate;
    final end = plan.endDate;
    var summary = '날짜 선택';
    if (start != null && end != null) {
      final nights = plan.daysUntilEnd(start)!;
      final duration = nights == 0 ? '당일' : '$nights박 ${nights + 1}일';
      final showYear = start.year != end.year;
      summary =
          '${_date(start, year: showYear)} – ${_date(end, year: showYear)} · $duration';
    }
    final destinationField = TextFormField(
      key: const Key('trip-destination'),
      enabled: enabled,
      controller: destinationController,
      focusNode: destinationFocus,
      initialValue: destinationController == null ? plan.destination : null,
      decoration: InputDecoration(
        labelText: creationLayout ? null : '여행지 검색',
        hintText: creationLayout ? '도시 또는 국가 검색' : null,
        prefixIcon: creationLayout
            ? const Icon(Icons.search, size: 20, color: journeyCardMutedInk)
            : null,
        suffixIcon: destinationConfirmed
            ? Icon(
                editing ? Icons.check : Icons.check_circle_outline,
                color: editing || creationLayout
                    ? const Color(0xff293237)
                    : const Color(0xff689c24),
                semanticLabel: '선택한 여행지',
              )
            : null,
      ),
      textInputAction: TextInputAction.done,
      onChanged: (value) => onChanged(
        (previous) => TripPlan(
          destination: value,
          startDate: previous.startDate,
          endDate: previous.endDate,
        ),
      ),
    );
    if (creationLayout) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 14),
          TripCreationField(label: '여행지 검색', child: destinationField),
          if (!editing)
            TripFormSwap(
              child: destinationConfirmed
                  ? Padding(
                      key: const ValueKey('confirmed-city'),
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        [
                          if (confirmedCountry case final country?
                              when country.isNotEmpty)
                            country,
                          '여행지 선택 완료',
                        ].join(' · '),
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: journeyCardMutedInk),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ?destinationStatus,
          const SizedBox(height: 12),
          _CreationSchedule(
            start: start,
            end: end,
            nights: start == null ? null : plan.daysUntilEnd(start),
            editLayout: editing,
            onTap: enabled ? () => _pick(context) : null,
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        destinationField,
        ?destinationStatus,
        const SizedBox(height: 8),
        ListTile(
          key: const Key('trip-schedule'),
          enabled: enabled,
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          leading: editing ? null : const Icon(Icons.calendar_month_outlined),
          title: editing
              ? Text('일정', style: Theme.of(context).textTheme.bodySmall)
              : Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  children: [
                    const Text('여행 일정'),
                    Text(
                      summary,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
          subtitle: editing
              ? Text(
                  summary,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                )
              : null,
          trailing: Icon(
            editing ? Icons.calendar_month_outlined : Icons.chevron_right,
          ),
          onTap: enabled ? () => _pick(context) : null,
        ),
        if (editing) const Divider(height: 1),
      ],
    );
  }
}

class _CreationSchedule extends StatelessWidget {
  const _CreationSchedule({
    required this.start,
    required this.end,
    required this.nights,
    required this.onTap,
    this.editLayout = false,
  });

  final DateTime? start;
  final DateTime? end;
  final int? nights;
  final VoidCallback? onTap;
  final bool editLayout;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final paper = journeySheetColors(theme.colorScheme);
    final crossYear = start != null && end != null && start!.year != end!.year;
    final caption = text.bodySmall?.copyWith(color: journeyCardMutedInk);
    final duration = switch (nights) {
      0 => '당일 여행',
      final int count when count > 0 => '$count박 ${count + 1}일',
      final int count when count < 0 => '복귀일을 다시 선택해주세요.',
      _ when editLayout && (start != null || end != null) =>
        '출발일과 복귀일을 모두 선택해주세요.',
      _ => null,
    };
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(
              Icons.calendar_today_outlined,
              size: 17,
              color: journeyCardMutedInk,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '여행 일정',
                style: text.titleSmall?.copyWith(
                  color: journeyCardInk,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const Icon(
              Icons.chevron_right,
              size: 20,
              color: journeyCardMutedInk,
            ),
          ],
        ),
        const SizedBox(height: 10),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Row(
            crossAxisAlignment: editLayout
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
            children: [
              Expanded(child: _day(context, '출발일', start, false, crossYear)),
              if (editLayout)
                const SizedBox(width: 12)
              else if (duration == null)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Icon(Icons.east, size: 18, color: journeyCardMutedInk),
                ),
              Expanded(child: _day(context, '복귀일', end, true, crossYear)),
            ],
          ),
        ),
        if (editLayout && duration != null) ...[
          if (nights != null && nights! >= 0) ...[
            const SizedBox(height: 4),
            const ExcludeSemantics(
              child: CustomPaint(
                key: Key('trip-edit-schedule-path'),
                size: Size(double.infinity, 36),
                painter: JourneyRoutePainter.schedule(
                  progress: 0,
                  showMarker: false,
                  emphasizeEnd: false,
                ),
              ),
            ),
          ] else
            const SizedBox(height: 8),
          TripFormSwap(
            alignment: Alignment.topCenter,
            animateSize: false,
            child: Center(
              key: ValueKey(duration),
              child: Text(
                duration,
                textAlign: TextAlign.center,
                style: caption,
              ),
            ),
          ),
        ] else if (duration != null)
          TweenAnimationBuilder<double>(
            key: ValueKey((start, end)),
            tween: Tween(begin: 0, end: 1),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 420),
            builder: (_, value, captionWidget) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (nights! >= 0)
                  ExcludeSemantics(
                    child: CustomPaint(
                      key: const Key('trip-create-schedule-path'),
                      size: const Size(double.infinity, 28),
                      painter: JourneyRoutePainter.schedule(
                        progress: 0,
                        showMarker: false,
                        emphasizeEnd: false,
                        visibleFraction: const Interval(
                          .08,
                          .91,
                          curve: Curves.easeOutCubic,
                        ).transform(value),
                      ),
                    ),
                  ),
                Opacity(
                  opacity: const Interval(
                    .44,
                    1,
                    curve: Curves.easeOut,
                  ).transform(value),
                  child: captionWidget,
                ),
              ],
            ),
            child: Text(duration, textAlign: TextAlign.center, style: caption),
          ),
      ],
    );
    return Material(
      color: paper.surfaceContainer,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const Key('trip-schedule'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          child: MediaQuery.disableAnimationsOf(context)
              ? content
              : AnimatedSize(
                  alignment: Alignment.topCenter,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: content,
                ),
        ),
      ),
    );
  }

  Widget _day(
    BuildContext context,
    String label,
    DateTime? date,
    bool end,
    bool crossYear,
  ) {
    const weekdays = ['월요일', '화요일', '수요일', '목요일', '금요일', '토요일', '일요일'];
    final text = Theme.of(context).textTheme;
    final small = text.bodySmall?.copyWith(color: journeyCardMutedInk);
    final align = end ? TextAlign.end : TextAlign.start;
    final alignment = end ? Alignment.topRight : Alignment.topLeft;
    final dates = Column(
      key: ValueKey(date),
      crossAxisAlignment: end
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        if (date == null)
          Text(
            '날짜 선택',
            style: text.titleSmall?.copyWith(
              color: journeyCardInk,
              fontWeight: FontWeight.w600,
            ),
            textAlign: align,
          )
        else ...[
          if (crossYear) Text('${date.year}년', style: small, textAlign: align),
          Text(
            '${date.month.toString().padLeft(2, '0')}.${date.day.toString().padLeft(2, '0')}',
            textAlign: align,
            style: (editLayout ? text.headlineSmall : text.titleLarge)
                ?.copyWith(color: journeyCardInk, fontWeight: FontWeight.w700),
          ),
          Text(weekdays[date.weekday - 1], style: small, textAlign: align),
        ],
      ],
    );
    return Column(
      crossAxisAlignment: end
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Text(label, style: small, textAlign: align),
        TripFormSwap(alignment: alignment, animateSize: false, child: dates),
      ],
    );
  }
}

String _date(DateTime date, {bool year = false}) {
  const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${year ? '${date.year}.' : ''}$month.$day(${weekdays[date.weekday - 1]})';
}

class _ScheduleSheet extends StatefulWidget {
  const _ScheduleSheet({required this.plan});
  final TripPlan plan;

  @override
  State<_ScheduleSheet> createState() => _ScheduleSheetState();
}

class _ScheduleSheetState extends State<_ScheduleSheet> {
  late DateTime? start = widget.plan.startDate;
  late DateTime? end = widget.plan.endDate;
  bool editingStart = true;

  void select(DateTime day) => setState(() {
    if (editingStart) {
      start = day;
      if (end != null && DateUtils.dateOnly(end!).isBefore(day)) end = null;
      if (end == null) editingStart = false;
    } else {
      end = day;
    }
  });

  Widget tab(bool isStart) {
    final theme = Theme.of(context);
    final selected = editingStart == isStart;
    final date = isStart ? start : end;
    final enabled = isStart || start != null;
    return Expanded(
      child: Semantics(
        selected: selected,
        child: InkWell(
          key: Key(isStart ? 'schedule-start' : 'schedule-end'),
          onTap: enabled ? () => setState(() => editingStart = isStart) : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  width: 2,
                  color: selected
                      ? theme.colorScheme.primary
                      : theme.dividerColor,
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isStart ? '출발일' : '복귀일',
                  style: theme.textTheme.labelMedium,
                ),
                Text(
                  date == null ? '날짜 선택' : _date(date),
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: selected
                        ? theme.colorScheme.primary
                        : enabled
                        ? theme.colorScheme.onSurface
                        : theme.disabledColor,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final initial = (editingStart ? start : end ?? start) ?? DateTime.now();
    final first = editingStart || start == null
        ? DateTime(1900)
        : DateUtils.dateOnly(start!);
    final last = DateTime(2200, 12, 31);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '여행 일정',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: '닫기',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            Row(children: [tab(true), tab(false)]),
            LayoutBuilder(
              builder: (_, constraints) => SizedBox(
                // The month pager multiplies its width by the full date range.
                // Whole logical pixels avoid accumulated floating-point error.
                width: constraints.maxWidth.floorToDouble(),
                child: CalendarDatePicker(
                  key: ValueKey((editingStart, start == null)),
                  initialDate: initial,
                  firstDate: first.isAfter(initial) ? initial : first,
                  lastDate: last.isBefore(initial) ? initial : last,
                  onDateChanged: select,
                ),
              ),
            ),
            Row(
              children: [
                TextButton(
                  onPressed: start == null && end == null
                      ? null
                      : () => setState(() {
                          start = null;
                          end = null;
                          editingStart = true;
                        }),
                  child: const Text('날짜 지우기'),
                ),
                const Spacer(),
                FilledButton(
                  key: const Key('schedule-apply'),
                  onPressed: (start == null) != (end == null)
                      ? null
                      : () => Navigator.pop(context, (start: start, end: end)),
                  child: const Text('적용'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
