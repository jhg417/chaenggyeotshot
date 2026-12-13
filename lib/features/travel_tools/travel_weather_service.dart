import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

const travelWeatherEnabled = bool.fromEnvironment(
  'ENABLE_NONCOMMERCIAL_WEATHER',
  defaultValue: !kReleaseMode,
);

abstract interface class TravelWeatherService {
  Future<List<WeatherPlace>> findPlaces(String destination);
  Future<TravelWeatherSnapshot> loadWeather(WeatherPlace place);
}

typedef TravelWeatherLookup = ({
  TravelWeatherSnapshot? weather,
  List<WeatherPlace> candidates,
  bool failed,
});

Future<TravelWeatherLookup?> lookupTravelWeather(
  TravelWeatherService service,
  String destination, {
  required bool Function() isCurrent,
  WeatherPlace? place,
  bool preferExact = false,
  bool requireSavedLabel = false,
}) async {
  if (!isCurrent()) return null;
  try {
    if (place == null) {
      final candidates = await service.findPlaces(destination);
      if (!isCurrent()) return null;
      if (requireSavedLabel) {
        final matches = candidates
            .where((p) => p.label == destination)
            .toList();
        if (matches.length != 1) {
          return (weather: null, candidates: matches, failed: false);
        }
        place = matches.single;
      } else {
        place = resolveWeatherPlace(
          destination,
          candidates,
          preferExact: preferExact,
        );
      }
      if (place == null) {
        return (weather: null, candidates: candidates, failed: false);
      }
    }
    final weather = await service.loadWeather(place);
    return isCurrent()
        ? (weather: weather, candidates: const <WeatherPlace>[], failed: false)
        : null;
  } catch (_) {
    return isCurrent()
        ? (weather: null, candidates: const <WeatherPlace>[], failed: true)
        : null;
  }
}

WeatherPlace? resolveWeatherPlace(
  String destination,
  List<WeatherPlace> candidates, {
  bool preferExact = false,
}) => candidates.length == 1
    ? candidates.single
    : preferExact
    ? _exactPlace(destination, candidates)
    : null;

WeatherPlace? _exactPlace(String destination, List<WeatherPlace> places) {
  String normalise(String text) =>
      text.toLowerCase().replaceAll(RegExp(r'\s+'), '');
  // The search endpoint already applies the optional region/country qualifier.
  final city = destination.split(',').first.trim();
  final query = normalise(city);
  final alias = OpenMeteoWeatherService._koreanCityQueries[city];
  final matches = places
      .where((place) {
        if (normalise(place.name) == query) return true;
        return alias != null &&
            place.countryCode == 'KR' &&
            (OpenMeteoWeatherService._koreanCityQueries[place.name] == alias ||
                normalise(place.name) == normalise(alias));
      })
      .take(2)
      .toList();
  return matches.length == 1 ? matches.single : null;
}

class WeatherPlace {
  const WeatherPlace({
    required this.id,
    required this.name,
    required this.region,
    required this.country,
    required this.countryCode,
    required this.latitude,
    required this.longitude,
    this.featureCode = '',
  });

  final int id;
  final String name;
  final String region;
  final String country;
  final String countryCode;
  final double latitude;
  final double longitude;
  final String featureCode;
  bool get isCountry => const {
    'PCL',
    'PCLI',
    'PCLD',
    'PCLF',
    'PCLIX',
    'PCLS',
  }.contains(featureCode);

  String get label => [
    name,
    region,
    country,
  ].where((part) => part.isNotEmpty).toSet().join(', ');

  Map<String, Object> toJson() => {
    'id': id,
    'name': name,
    'admin1': region,
    'country': country,
    'country_code': countryCode,
    'latitude': latitude,
    'longitude': longitude,
    if (featureCode.isNotEmpty) 'feature_code': featureCode,
  };

  static WeatherPlace? fromJson(Object? value) {
    if (value is! Map) return null;
    final id = value['id'];
    final name = _string(value['name']);
    final latitude = _number(value['latitude']);
    final longitude = _number(value['longitude']);
    if (id is! int ||
        name.isEmpty ||
        latitude == null ||
        latitude.abs() > 90 ||
        longitude == null ||
        longitude.abs() > 180) {
      return null;
    }
    return WeatherPlace(
      id: id,
      name: name,
      region: _string(value['admin1']),
      country: _string(value['country']),
      countryCode: _string(value['country_code']),
      latitude: latitude,
      longitude: longitude,
      featureCode: _string(value['feature_code']),
    );
  }
}

class TravelForecastDay {
  const TravelForecastDay({
    required this.date,
    required this.minimum,
    required this.maximum,
    required this.precipitationChance,
    required this.code,
  });

  final DateTime date;
  final double? minimum;
  final double? maximum;
  final int? precipitationChance;
  final int? code;
}

typedef TravelForecastHour = ({
  DateTime time,
  double? temperature,
  int? code,
  int? precipitationChance,
});

class TravelWeatherSnapshot {
  TravelWeatherSnapshot.fromJson(
    this.place,
    Map<String, Object?> json, {
    DateTime Function() clock = DateTime.now,
  }) : _clock = clock,
       _receivedAt = clock().toUtc() {
    final current = json['current'];
    if (current is! Map) throw const FormatException('Current weather');
    currentTemperature = _number(current['temperature_2m']);
    currentCode = _integer(current['weather_code']);
    localTime = _localTime(current['time']);
    if (currentTemperature == null || localTime == null) {
      throw const FormatException('Current weather');
    }
    timezone = _string(json['timezone_abbreviation']);
    final offset = _integer(json['utc_offset_seconds']);
    _utcOffset = offset != null && offset.abs() <= 14 * 3600
        ? Duration(seconds: offset)
        : null;
    final hourly = json['hourly'];
    final times = hourly is Map ? hourly['time'] : null;
    hours = List.unmodifiable(<TravelForecastHour>[
      if (hourly is Map && times is List)
        for (final (index, value) in times.indexed)
          if (_localTime(value) case final time?)
            (
              time: time,
              temperature: _number(_at(hourly['temperature_2m'], index)),
              code: _integer(_at(hourly['weather_code'], index)),
              precipitationChance: _probability(
                _at(hourly['precipitation_probability'], index),
              ),
            ),
    ]);
    final daily = json['daily'];
    final dates = daily is Map ? daily['time'] : null;
    days = List.unmodifiable([
      if (daily is Map && dates is List)
        for (final (index, date) in dates.indexed)
          if (_localTime(date) case final localDate?)
            TravelForecastDay(
              date: _day(localDate),
              minimum: _number(_at(daily['temperature_2m_min'], index)),
              maximum: _number(_at(daily['temperature_2m_max'], index)),
              precipitationChance: _probability(
                _at(daily['precipitation_probability_max'], index),
              ),
              code: _integer(_at(daily['weather_code'], index)),
            ),
    ]);
  }

  final WeatherPlace place;
  late final double? currentTemperature;
  late final int? currentCode;
  late final DateTime? localTime;
  late final String timezone;
  late final List<TravelForecastDay> days;
  late final List<TravelForecastHour> hours;

  final DateTime Function() _clock;
  final DateTime _receivedAt;
  late final Duration? _utcOffset;

  DateTime? get checkedAtDestination {
    final offset = _utcOffset;
    return offset == null ? null : _receivedAt.add(offset);
  }

  DateTime get destinationNow {
    final instant = _clock().toUtc();
    final offset = _utcOffset;
    return offset == null
        ? localTime!.add(instant.difference(_receivedAt))
        : instant.add(offset);
  }

  DateTime get localToday => _day(destinationNow);

  DateTime initialForecastDate(DateTime? start) =>
      start != null && _day(start).isAfter(localToday)
      ? _day(start)
      : localToday;

  List<TravelForecastHour> hoursFor(DateTime date) {
    final now = destinationNow;
    final firstHour = _day(date) == _day(now) ? now.hour : 0;
    return hours
        .where(
          (h) =>
              _day(h.time) == _day(date) &&
              h.time.hour >= firstHour &&
              (h.temperature != null ||
                  h.code != null ||
                  h.precipitationChance != null),
        )
        .toList(growable: false);
  }

  List<TravelForecastDay> daysFor(DateTime? start, DateTime? end) {
    if (start == null || end == null) return const [];
    final first = _day(start);
    final last = _day(end);
    return days
        .where((day) => !day.date.isBefore(first) && !day.date.isAfter(last))
        .toList(growable: false);
  }

  bool coversTrip(DateTime start, DateTime end) {
    final length = _day(end).difference(_day(start)).inDays + 1;
    return daysFor(start, end).map((day) => day.date).toSet().length == length;
  }
}

class OpenMeteoWeatherService implements TravelWeatherService {
  const OpenMeteoWeatherService({this.fetchJson = _fetchJson});

  final Future<Map<String, Object?>> Function(Uri uri) fetchJson;

  // GeoNames can return a small locality for the Korean alias without the city.
  static const _koreanCityQueries = {
    '서울': 'Seoul',
    '서울특별시': 'Seoul',
    '부산': 'Busan',
    '부산광역시': 'Busan',
    '제주': 'Jeju City',
    '제주시': 'Jeju City',
    '경주': 'Gyeongju',
    '경주시': 'Gyeongju',
    '인천': 'Incheon',
    '인천광역시': 'Incheon',
    '대구': 'Daegu',
    '대구광역시': 'Daegu',
    '대전': 'Daejeon',
    '대전광역시': 'Daejeon',
  };

  @override
  Future<List<WeatherPlace>> findPlaces(String destination) async {
    final parts = destination.split(',').map((part) => part.trim()).toList();
    final city = parts.first;
    final alias = _koreanCityQueries[city];
    final qualifiers = parts.skip(1).where((part) => part.isNotEmpty).toList();
    final english =
        qualifiers.isNotEmpty &&
        qualifiers.every((part) => part.codeUnits.every((code) => code < 128));
    final json = await fetchJson(
      Uri.https('geocoding-api.open-meteo.com', '/v1/search', {
        'name': alias ?? city,
        'count': '6',
        'language': english ? 'en' : 'ko',
        if (alias != null) 'countryCode': 'KR',
      }),
    );
    final results = json['results'];
    final places = results is List
        ? results.map(WeatherPlace.fromJson).whereType<WeatherPlace>().toList()
        : const <WeatherPlace>[];
    if (qualifiers.isEmpty) return places;
    return places.where((place) {
      final labels = [
        place.region,
        place.country,
        place.countryCode,
      ].map((label) => label.toLowerCase());
      return qualifiers.every((part) => labels.contains(part.toLowerCase()));
    }).toList();
  }

  Future<String?> englishPlaceName(int id) async {
    final json = await fetchJson(
      Uri.https('geocoding-api.open-meteo.com', '/v1/get', {
        'id': '$id',
        'language': 'en',
      }),
    );
    final name = _string(json['name']);
    return json['id'] == id && name.isNotEmpty ? name : null;
  }

  @override
  Future<TravelWeatherSnapshot> loadWeather(WeatherPlace place) async {
    final json = await fetchJson(
      Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': place.latitude.toString(),
        'longitude': place.longitude.toString(),
        'timezone': 'auto',
        'forecast_days': '14',
        'temperature_unit': 'celsius',
        'current': 'temperature_2m,weather_code',
        'hourly': 'temperature_2m,weather_code,precipitation_probability',
        'daily':
            'temperature_2m_min,temperature_2m_max,'
            'precipitation_probability_max,weather_code',
      }),
    );
    return TravelWeatherSnapshot.fromJson(place, json);
  }

  static Future<Map<String, Object?>> _fetchJson(Uri uri) async {
    const timeout = Duration(seconds: 12);
    final client = HttpClient()..connectionTimeout = timeout;
    Future<Map<String, Object?>> read() async {
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        throw const HttpException('Weather unavailable');
      }
      final bytes = <int>[];
      await for (final chunk in response) {
        if (bytes.length + chunk.length > 128 * 1024) {
          throw const FormatException('Weather response too large');
        }
        bytes.addAll(chunk);
      }
      final json = jsonDecode(utf8.decode(bytes));
      if (json is! Map<String, Object?>) {
        throw const FormatException('Weather response');
      }
      return json;
    }

    try {
      return await read().timeout(timeout);
    } finally {
      client.close(force: true);
    }
  }
}

String weatherCondition(int? code) => switch (code) {
  0 => '맑음',
  1 => '대체로 맑음',
  2 => '구름 조금',
  3 => '흐림',
  45 || 48 => '안개',
  51 || 53 || 55 || 56 || 57 => '이슬비',
  61 || 63 || 65 || 66 || 67 => '비',
  71 || 73 || 75 || 77 || 85 || 86 => '눈',
  80 || 81 || 82 => '소나기',
  95 || 96 || 99 => '뇌우',
  _ => '날씨 상태 미확인',
};

String _string(Object? value) => value is String ? value.trim() : '';
double? _number(Object? value) =>
    value is num && value.isFinite ? value.toDouble() : null;
int? _integer(Object? value) => value is int ? value : null;
int? _probability(Object? value) =>
    value is int && value >= 0 && value <= 100 ? value : null;
Object? _at(Object? values, int index) =>
    values is List && index < values.length ? values[index] : null;

DateTime? _localTime(Object? value) {
  if (value is! String ||
      !RegExp(r'^\d{4}-\d{2}-\d{2}(T\d{2}:\d{2}(:\d{2})?)?$').hasMatch(value)) {
    return null;
  }
  // The API gives local calendar fields without an offset for timezone=auto.
  // UTC preserves those fields even if the device observes DST on that date.
  final time = DateTime.tryParse(
    '${value.length == 10 ? '${value}T00:00' : value}Z',
  );
  if (time == null ||
      time.toIso8601String().substring(0, value.length) != value) {
    return null;
  }
  return time;
}

DateTime _day(DateTime value) =>
    DateTime.utc(value.year, value.month, value.day);
