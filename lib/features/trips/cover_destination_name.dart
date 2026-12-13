import 'package:flutter/material.dart';

import '../travel_tools/travel_weather_service.dart';
import 'trip_country_labels.dart';
import 'trip_models.dart';

// Common labels also work on older trips that predate saved place IDs.
const _coverNames = {
  '런던': 'London',
  '서울': 'Seoul',
  '서울특별시': 'Seoul',
  '부산': 'Busan',
  '부산광역시': 'Busan',
  '인천': 'Incheon',
  '인천광역시': 'Incheon',
  '제주': 'Jeju',
  '제주시': 'Jeju City',
  '경주': 'Gyeongju',
  '경주시': 'Gyeongju',
  '대구': 'Daegu',
  '대구광역시': 'Daegu',
  '대전': 'Daejeon',
  '대전광역시': 'Daejeon',
  '도쿄': 'Tokyo',
  '오사카': 'Osaka',
  '교토': 'Kyoto',
  '파리': 'Paris',
  '베를린': 'Berlin',
  '뉴욕': 'New York',
  '로마': 'Rome',
  '방콕': 'Bangkok',
};
final _englishCountries = {
  for (final entry in countryCodesByLabel.entries)
    if (RegExp('[A-Za-z]').hasMatch(entry.key)) entry.value: entry.key,
};
final _latinName = RegExp(
  r"^[\p{Script=Latin}\p{M}\p{N}\p{P}\p{Zs}]+$",
  unicode: true,
);

class CoverDestinationName extends StatefulWidget {
  CoverDestinationName({super.key, required Trip trip, this.fontSize = 52})
    : plan = trip.plan,
      tripName = trip.name,
      color = Colors.white,
      maxLines = 1;

  const CoverDestinationName.forPicker({
    super.key,
    required this.plan,
    required this.color,
  }) : tripName = '',
       fontSize = 32,
       maxLines = 2;

  final TripPlan plan;
  final String tripName;
  final double fontSize;
  final Color color;
  final int maxLines;

  @override
  State<CoverDestinationName> createState() => _CoverDestinationNameState();
}

class _CoverDestinationNameState extends State<CoverDestinationName> {
  // Only public gazetteer IDs and successful English labels are cached.
  static final _resolved = <int, String>{};
  Future<String?>? _lookup;
  String _fallback = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(CoverDestinationName oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.plan != widget.plan) _load();
  }

  void _load() {
    final plan = widget.plan;
    final place = plan.weatherPlace;
    final local = place?.name ?? plan.destination.split(',').first.trim();
    final code = place?.isCountry == true
        ? place!.countryCode
        : place == null
        ? countryCodesByLabel[local]
        : null;
    final name =
        _englishCountries[code] ?? _coverNames[local] ?? _resolved[place?.id];
    _fallback = name ?? local;
    _lookup = null;
    if (name == null && place != null && travelWeatherEnabled) {
      _lookup = _englishName(place.id);
    }
  }

  Future<String?> _englishName(int id) async {
    try {
      final name = await const OpenMeteoWeatherService().englishPlaceName(id);
      if (name != null && _latinName.hasMatch(name)) {
        _resolved[id] = name;
        return name;
      }
    } on Exception {
      // Keep the saved label when geocoding is unavailable.
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
    key: ValueKey(widget.plan.weatherPlace?.id),
    future: _lookup,
    builder: (context, snapshot) {
      final label = snapshot.data ?? _fallback;
      if (label.isEmpty || label == widget.tripName.trim()) {
        return const SizedBox.shrink();
      }
      return Text(
        label,
        maxLines: widget.maxLines,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontFamily: 'serif',
          fontStyle: FontStyle.italic,
          fontSize: widget.fontSize,
          height: 1.15,
          color: widget.color,
        ),
      );
    },
  );
}
