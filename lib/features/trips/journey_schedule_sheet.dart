import 'package:flutter/material.dart';

import 'journey_route_painter.dart';
import 'journey_style.dart';
import 'trip_models.dart';

class JourneyScheduleSheet extends StatelessWidget {
  const JourneyScheduleSheet({
    super.key,
    required this.trip,
    required this.schedule,
    required this.onEdit,
  });

  final Trip trip;
  final JourneySchedule schedule;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = journeySheetColors(theme.colorScheme);
    final secondaryText = theme.textTheme.bodyMedium?.copyWith(
      color: journeyCardMutedInk,
    );
    final title = theme.textTheme.headlineSmall?.copyWith(
      color: journeyCardInk,
      fontWeight: FontWeight.w700,
    );
    final (destination, code) = journeyDestination(trip.plan);
    final start = trip.plan.startDate;
    final end = trip.plan.endDate;
    final nights = schedule.nights;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(header: true, child: Text(trip.name, style: title)),
            if (start != null && end != null && nights != null) ...[
              const SizedBox(height: 2),
              Text(
                '${code.isEmpty && destination.isNotEmpty ? '$destination · ' : ''}'
                '${start.year}${start.year == end.year ? '' : '–${end.year}'}년'
                ' · ${nights == 0 ? '당일 일정' : '$nights박 ${nights + 1}일 일정'}',
                style: secondaryText,
              ),
              const SizedBox(height: 22),
              _ScheduleTimeline(start: start, end: end, schedule: schedule),
            ] else ...[
              if (code.isEmpty && destination.isNotEmpty)
                Text(destination, style: secondaryText),
              const SizedBox(height: 12),
              Text('아직 등록한 일정이 없어요.', style: secondaryText),
            ],
            if (onEdit case final edit?) ...[
              const SizedBox(height: 22),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: colors.primary,
                  foregroundColor: colors.onPrimary,
                ),
                onPressed: () {
                  Navigator.pop(context);
                  edit();
                },
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('여행 정보 수정'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ScheduleTimeline extends StatelessWidget {
  const _ScheduleTimeline({
    required this.start,
    required this.end,
    required this.schedule,
  });

  final DateTime start;
  final DateTime end;
  final JourneySchedule schedule;

  @override
  Widget build(BuildContext context) {
    final phase = schedule.phase;
    final crossYear = start.year != end.year;
    final progress = schedule.elapsedFraction;
    final showCurrent = switch (phase) {
      JourneyPhase.departureDay ||
      JourneyPhase.away ||
      JourneyPhase.returnDay => true,
      _ => false,
    };
    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _ScheduleDate(
                date: start,
                returning: false,
                crossYear: crossYear,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _ScheduleDate(
                date: end,
                returning: true,
                crossYear: crossYear,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ExcludeSemantics(
          child: TweenAnimationBuilder<double>(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            tween: Tween(begin: 0, end: 1),
            builder: (_, opacity, child) =>
                Opacity(opacity: opacity, child: child),
            child: CustomPaint(
              size: const Size(double.infinity, 36),
              painter: JourneyRoutePainter.schedule(
                progress: progress,
                showMarker: showCurrent,
                emphasizeEnd: phase == JourneyPhase.returnDay,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: schedule.status,
                style: const TextStyle(
                  color: journeyCardInk,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (phase == JourneyPhase.away)
                TextSpan(text: ' · 복귀까지 ${schedule.daysToEnd}일'),
            ],
          ),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: journeyCardMutedInk),
        ),
      ],
    );
  }
}

class _ScheduleDate extends StatelessWidget {
  const _ScheduleDate({
    required this.date,
    required this.returning,
    required this.crossYear,
  });

  final DateTime date;
  final bool returning;
  final bool crossYear;
  static const _weekdays = ['월요일', '화요일', '수요일', '목요일', '금요일', '토요일', '일요일'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final supporting = theme.textTheme.bodySmall?.copyWith(
      color: journeyCardMutedInk,
    );
    final label = returning ? '복귀일' : '출발일';
    final alignment = returning
        ? CrossAxisAlignment.end
        : CrossAxisAlignment.start;
    final textAlign = returning ? TextAlign.end : TextAlign.start;
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return Semantics(
      label: '$label ${MaterialLocalizations.of(context).formatFullDate(date)}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: alignment,
        children: [
          Text(label, style: supporting, textAlign: textAlign),
          if (crossYear)
            Text('${date.year}년', style: supporting, textAlign: textAlign),
          Text(
            '$month.$day',
            textAlign: textAlign,
            style: theme.textTheme.headlineMedium?.copyWith(
              color: journeyCardInk,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            _weekdays[date.weekday - 1],
            style: supporting,
            textAlign: textAlign,
          ),
        ],
      ),
    );
  }
}
