import 'package:flutter/material.dart';

import 'trip_country_labels.dart';
import 'trip_models.dart';

const journeyCardInk = Color(0xff222b29);
const journeyCardMutedInk = Color(0xff58635f);
const journeyPreparationAccent = Color(0xffcc830e);

ColorScheme journeySheetColors(ColorScheme base) => base.copyWith(
  surface: Colors.white,
  primary: const Color(0xff303b41),
  onPrimary: Colors.white,
  onSurface: const Color(0xff252b2e),
  onSurfaceVariant: const Color(0xff5b656b),
  surfaceContainer: const Color(0xffeff1ef),
  primaryContainer: const Color(0xffedf0ee),
  secondaryContainer: const Color(0xffe6eae9),
  outlineVariant: const Color(0xffe0e4e2),
);

String _cityLabel(String name, String code) {
  if (code != 'KR') return name;
  for (final suffix in ['특별자치시', '특별시', '광역시']) {
    if (name.length > suffix.length && name.endsWith(suffix)) {
      return name.substring(0, name.length - suffix.length);
    }
  }
  return name;
}

(String, String) journeyDestination(TripPlan plan) {
  final place = plan.weatherPlace;
  if (place != null) {
    final code = place.countryCode.toUpperCase();
    final title = [
      if (!place.isCountry) place.country,
      place.isCountry ? place.name : _cityLabel(place.name, code),
    ].where((part) => part.trim().isNotEmpty).toSet().join(' ');
    return (title, code);
  }
  final destination = plan.destination.trim();
  final parts = destination.split(',').map((part) => part.trim()).toList();
  final code = countryCodesByLabel[parts.last];
  if (code == null || parts.length < 2 || parts.first.isEmpty) {
    return (destination, '');
  }
  return ({parts.last, _cityLabel(parts.first, code)}.join(' '), code);
}

String? journeyDates(TripPlan plan) {
  final start = plan.startDate;
  final end = plan.endDate;
  if (start == null || end == null) return null;
  String day(DateTime date) =>
      '${date.month.toString().padLeft(2, '0')}.${date.day.toString().padLeft(2, '0')}';
  if (DateUtils.isSameDay(start, end)) return day(start);
  if (start.year != end.year) {
    return '${start.year}.${day(start)} – ${end.year}.${day(end)}';
  }
  return '${day(start)} – ${day(end)}';
}

enum JourneyPhase {
  unscheduled,
  upcoming,
  departureDay,
  away,
  returnDay,
  ended,
}

class JourneySchedule {
  JourneySchedule(TripPlan plan, DateTime today)
    : daysToStart = plan.daysUntilStart(today),
      daysToEnd = plan.daysUntilEnd(today);

  final int? daysToStart;
  final int? daysToEnd;

  JourneyPhase get phase => switch ((daysToStart, daysToEnd)) {
    (null, _) || (_, null) => JourneyPhase.unscheduled,
    (final int start, _) when start > 0 => JourneyPhase.upcoming,
    (_, final int end) when end < 0 => JourneyPhase.ended,
    (_, 0) => JourneyPhase.returnDay,
    (0, _) => JourneyPhase.departureDay,
    _ => JourneyPhase.away,
  };

  String? get status => switch (phase) {
    JourneyPhase.unscheduled => null,
    JourneyPhase.upcoming => '출발까지 D-$daysToStart',
    JourneyPhase.departureDay => '오늘 출발',
    JourneyPhase.away => '여행 ${1 - daysToStart!}일 차',
    JourneyPhase.returnDay => daysToStart == 0 ? '오늘 출발 · 오늘 복귀' : '오늘 복귀',
    JourneyPhase.ended => '여행 종료',
  };

  int? get nights {
    final start = daysToStart;
    final end = daysToEnd;
    return start == null || end == null || end < start ? null : end - start;
  }

  double get elapsedFraction {
    final duration = nights;
    if (duration == null) return 0;
    if (duration == 0) return phase == JourneyPhase.ended ? 1 : 0;
    return (-daysToStart! / duration).clamp(0.0, 1.0);
  }
}

class JourneyCountryFlag extends StatelessWidget {
  const JourneyCountryFlag({
    super.key,
    required this.code,
    this.width = 42,
    this.height = 29,
  });
  final String code;
  final double width, height;
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: Center(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: Image.asset(
            'assets/country_flags/${code.toLowerCase()}.png',
            fit: BoxFit.contain,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}
