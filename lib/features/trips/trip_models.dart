import 'dart:convert';

import '../travel_tools/travel_weather_service.dart';
import 'trip_cover_data.dart';

enum ChecklistStage { departure, returning }

class TripPlan {
  const TripPlan({
    this.destination = '',
    this.weatherPlace,
    this.weatherDisconnected = false,
    this.startDate,
    this.endDate,
    this.newCover,
    this.removeCover = false,
  }) : assert(!removeCover || newCover == null);

  // Editing without either cover instruction preserves the saved image.
  final bool removeCover;
  final TripCoverData? newCover;

  final String destination;
  final WeatherPlace? weatherPlace;
  final bool weatherDisconnected;
  // Null predates saved city identity. An empty string records an explicit opt-out.
  String? get weatherSelection => weatherDisconnected
      ? ''
      : weatherPlace == null
      ? null
      : jsonEncode(weatherPlace!.toJson());
  // Date-only values. Values from pickers and SQLite may use different zones.
  final DateTime? startDate;
  final DateTime? endDate;

  bool get hasDates => startDate != null && endDate != null;
  bool get isEmpty =>
      destination.trim().isEmpty && startDate == null && endDate == null;
  bool get isValid {
    final start = startDate, end = endDate;
    if (start == null || end == null) return start == null && end == null;
    return start.year > 0 &&
        end.year <= 9999 &&
        !_day(start).isAfter(_day(end));
  }

  String? get startDateKey => _dateKey(startDate);
  String? get endDateKey => _dateKey(endDate);

  int? daysUntilStart(DateTime today) => _daysFrom(today, startDate);
  int? daysUntilEnd(DateTime today) => _daysFrom(today, endDate);

  static DateTime _day(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day);

  static int? _daysFrom(DateTime today, DateTime? date) =>
      date == null ? null : _day(date).difference(_day(today)).inDays;

  static String? _dateKey(DateTime? date) =>
      date == null ? null : _day(date).toIso8601String().split('T').first;

  @override
  bool operator ==(Object other) =>
      other is TripPlan &&
      destination.trim() == other.destination.trim() &&
      weatherSelection == other.weatherSelection &&
      startDateKey == other.startDateKey &&
      endDateKey == other.endDateKey;

  @override
  int get hashCode => Object.hash(
    destination.trim(),
    weatherSelection,
    startDateKey,
    endDateKey,
  );
}

/// Keep the list order and original names. Show an ID only if dates
/// cannot distinguish the trips (including missing dates).
Map<int, String> tripChoiceDetails(Iterable<Trip> trips) {
  final groups = <String, List<Trip>>{};
  for (final trip in trips) {
    (groups[trip.name.trim().toLowerCase()] ??= []).add(trip);
  }
  final details = <int, String>{};
  for (final group in groups.values) {
    if (group.length < 2) continue;
    final periods = <(String?, String?), int>{};
    for (final trip in group) {
      final period = (trip.plan.startDateKey, trip.plan.endDateKey);
      periods[period] = (periods[period] ?? 0) + 1;
    }
    for (final trip in group) {
      final start = trip.plan.startDateKey;
      final end = trip.plan.endDateKey;
      details[trip.id] = [
        if (start != null && end != null)
          start == end ? start : '$start – $end'
        else if (start != null)
          '출발 $start'
        else if (end != null)
          '복귀 $end',
        if (start == null || end == null || periods[(start, end)]! > 1)
          '여행 #${trip.id}',
      ].join(' · ');
    }
  }
  return details;
}

class Trip {
  const Trip({
    required this.id,
    required this.name,
    this.itemCount = 0,
    this.completedCount = 0,
    int? departureItemCount,
    int? returnItemCount,
    this.returnCompletedCount = 0,
    this.plan = const TripPlan(),
    this.coverCredit,
  }) : departureItemCount = departureItemCount ?? itemCount,
       returnItemCount = returnItemCount ?? itemCount;
  final int id;
  final String name;
  final int itemCount;
  final int completedCount;
  final int departureItemCount;
  final int returnItemCount;
  final int returnCompletedCount;
  final TripPlan plan;
  // Null uses the bundled artwork. A gallery cover has an empty attribution.
  final String? coverCredit;
}

enum PackingCategory {
  unclassified('미분류'),
  documents('서류'),
  clothing('의류'),
  toiletries('세면용품'),
  electronics('전자기기'),
  other('기타');

  const PackingCategory(this.label);
  final String label;
}

class PackingItem {
  const PackingItem({
    required this.id,
    required this.tripId,
    required this.name,
    required this.quantity,
    required this.memo,
    this.departureChecked = false,
    this.returnChecked = false,
    this.returnTarget = true,
    this.isReturnOnly = false,
    this.isImportant = false,
    this.category = PackingCategory.unclassified,
  });
  final int id;
  final int tripId;
  final String name;
  final int quantity;
  final String memo;
  final bool departureChecked;
  final bool returnChecked;
  final bool returnTarget;
  final bool isReturnOnly;
  final bool isImportant;
  final PackingCategory category;
  bool isTargetFor(ChecklistStage stage) =>
      stage == ChecklistStage.departure ? !isReturnOnly : returnTarget;
  bool isCheckedFor(ChecklistStage stage) =>
      stage == ChecklistStage.departure ? departureChecked : returnChecked;
}
