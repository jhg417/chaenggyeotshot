import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'travel_weather_service.dart';
import 'weather_scene.dart';

part 'weather_hourly_timeline.dart';

/// Display fields travel with the exact text that will be offered for consent.
/// The chat never has to parse a localized forecast or fetch a second forecast.
typedef TravelWeatherBrief = ({
  String text,
  String place,
  String conditions,
  String basis,
  int? code,
  List<({String name, String reason})> tips,
});

List<({String name, String reason, IconData icon, List<String> related})>
_packingTips(
  WeatherPlace place,
  TravelForecastDay? daily,
  TravelForecastHour? hour, {
  double? currentTemperature,
}) {
  // Only use daily values when there is no hourly forecast to select.
  final rain = hour == null
      ? daily?.precipitationChance
      : hour.precipitationChance;
  final low = hour == null
      ? currentTemperature ?? daily?.minimum
      : hour.temperature;
  final high = hour == null
      ? currentTemperature ?? daily?.maximum
      : hour.temperature;
  final time = currentTemperature != null
      ? '현재'
      : hour == null
      ? null
      : '${hour.time.hour}시';
  return [
    if (rain != null && rain >= 50)
      (
        name: '우산',
        reason: "${time ?? '일별'} 강수확률 $rain%",
        icon: Icons.umbrella_outlined,
        related: ['접이식 우산', '여행용 우산', '장우산', '우의', '우비'],
      ),
    if (low != null && low <= 12)
      (
        name: '겉옷',
        reason: "${time ?? '최저'} ${_temperature(low)}",
        icon: Icons.checkroom_outlined,
        related: ['재킷', '자켓', '바람막이', '코트', '가디건'],
      ),
    if (high != null && high >= 28)
      (
        name: '물병',
        reason: "${time ?? '최고'} ${_temperature(high)}",
        icon: Icons.water_drop_outlined,
        related: ['텀블러', '보틀', '물통', '보온병'],
      ),
    if (place.countryCode.isNotEmpty && place.countryCode != 'KR')
      (
        name: '여행용 어댑터',
        reason: '${place.country.isEmpty ? '목적지' : place.country} 플러그 규격 확인',
        icon: Icons.electrical_services_outlined,
        related: ['해외용 어댑터', '멀티 어댑터', '변환 플러그', '돼지코'],
      ),
  ];
}

class TravelWeatherCard extends StatefulWidget {
  const TravelWeatherCard({
    super.key,
    required this.destination,
    required this.startDate,
    required this.endDate,
    required this.tripHeader,
    this.cover,
    this.itemNames = const [],
    this.onAdd,
    this.onWeatherSummary,
    this.onAssistantWeather,
    this.onAssistantForecast,
    this.onAskForecast,
    this.weatherService,
    this.creationWeather,
    this.initialLookup,
    this.manualLookup,
    this.tripMenu,
  });

  final String destination;
  final DateTime? startDate;
  final DateTime? endDate;
  final Iterable<String> itemNames;
  final Future<void> Function(String name)? onAdd;
  final ValueChanged<String?>? onWeatherSummary;
  final ValueChanged<TravelWeatherBrief>? onAssistantWeather,
      onAssistantForecast;
  final ValueChanged<String>? onAskForecast;
  final TravelWeatherService? weatherService;
  final Future<TravelWeatherLookup?>? creationWeather;
  final Future<TravelWeatherLookup?>? Function()? initialLookup;
  final Future<TravelWeatherLookup?> Function(WeatherPlace?)? manualLookup;
  final Widget tripHeader;
  final Widget? cover;
  final Widget? tripMenu;

  @override
  State<TravelWeatherCard> createState() => _TravelWeatherCardState();
}

class _TravelWeatherCardState extends State<TravelWeatherCard> {
  TravelWeatherService get _service =>
      widget.weatherService ?? const OpenMeteoWeatherService();

  TravelWeatherSnapshot? _weather;
  List<WeatherPlace> _places = const [];
  String? _error;
  String? _adding;
  final _added = <String>{};
  bool _loading = false;
  bool _detailsExpanded = false;
  DateTime? _selectedDate;
  DateTime? _selectedHour;
  bool _showToday = false;
  bool _showRain = false;
  Timer? _hourChange;
  int _generation = 0;
  final _detailViewport = GlobalKey();

  @override
  void initState() {
    super.initState();
    _readCreationWeather();
  }

  void _readCreationWeather() {
    final request = widget.creationWeather ?? widget.initialLookup?.call();
    if (request == null) return;
    final generation = ++_generation;
    _loading = true;
    unawaited(_completeLookup(generation, () => request));
  }

  void _scheduleHourChange() {
    _hourChange?.cancel();
    final now = _weather?.destinationNow;
    if (now == null || !_detailsExpanded) return;
    final next = DateTime.utc(now.year, now.month, now.day, now.hour + 1);
    _hourChange = Timer(next.difference(now), () {
      if (!mounted) return;
      setState(() {});
      _scheduleHourChange();
    });
  }

  @override
  void dispose() {
    _hourChange?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant TravelWeatherCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.destination != widget.destination ||
        oldWidget.startDate != widget.startDate ||
        oldWidget.endDate != widget.endDate ||
        oldWidget.weatherService != widget.weatherService ||
        (oldWidget.creationWeather == null && widget.creationWeather != null)) {
      _generation++;
      _weather = null;
      _places = const [];
      _error = null;
      _adding = null;
      _added.clear();
      _loading = false;
      _detailsExpanded = false;
      _selectedDate = null;
      _selectedHour = null;
      _showToday = false;
      _showRain = false;
      _hourChange?.cancel();
      _readCreationWeather();
    } else {
      _added.removeWhere(widget.itemNames.map(_normalise).toSet().contains);
    }
  }

  bool _current(int generation) => mounted && generation == _generation;

  Future<void> _load({WeatherPlace? place}) async {
    if (_loading) return;
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    await _completeLookup(
      generation,
      () =>
          widget.manualLookup?.call(place) ??
          lookupTravelWeather(
            _service,
            widget.destination,
            place: place,
            isCurrent: () => _current(generation),
          ),
    );
  }

  Future<void> _completeLookup(
    int generation,
    Future<TravelWeatherLookup?> Function() lookup,
  ) async {
    TravelWeatherLookup? result;
    try {
      result = await lookup();
    } catch (_) {
      result = (
        weather: null,
        candidates: const <WeatherPlace>[],
        failed: true,
      );
    }
    _finishLookup(generation, result);
  }

  void _finishLookup(int generation, TravelWeatherLookup? result) {
    if (!_current(generation)) return;
    final weather = result?.weather;
    setState(() {
      _loading = false;
      if (result == null) return;
      if (result.failed) {
        _error = '날씨를 불러오지 못했어요. 연결을 확인한 뒤 다시 시도해주세요.';
        return;
      }
      _places = result.candidates;
      if (weather != null) {
        if (weather.place.id != _weather?.place.id ||
            weather.localToday != _weather?.localToday) {
          _selectedDate = null;
          _selectedHour = null;
          _showToday = false;
        }
        _weather = weather;
      } else if (_places.isEmpty) {
        _error = '도시를 찾지 못했어요. 여행지를 도시 이름으로 수정해주세요.';
      }
    });
    _scheduleHourChange();
    if (weather != null) {
      final text = _summary(weather);
      widget.onWeatherSummary?.call(text);
      widget.onAssistantWeather?.call((
        text: text,
        place: weather.place.name,
        conditions:
            '${_temperature(weather.currentTemperature)} · ${weatherCondition(weather.currentCode)}',
        basis: '현지 기준 ${_asOf(weather)}',
        code: weather.currentCode,
        tips: [
          for (final tip in _packingTips(
            weather.place,
            null,
            null,
            currentTemperature: weather.currentTemperature,
          ))
            (name: tip.name, reason: tip.reason),
        ],
      ));
    }
  }

  Future<void> _add(String name) async {
    final add = widget.onAdd;
    if (_adding != null || add == null || _added.contains(_normalise(name))) {
      return;
    }
    final generation = _generation;
    setState(() => _adding = name);
    try {
      await add(name);
      if (mounted && generation == _generation) {
        setState(() {
          if (!widget.itemNames.map(_normalise).contains(_normalise(name))) {
            _added.add(_normalise(name));
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('‘$name’을 준비물 목록에 추가했어요.'),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('준비물을 추가하지 못했어요. 다시 시도해주세요.')),
        );
      }
    } finally {
      if (_current(generation)) setState(() => _adding = null);
    }
  }

  String _summary(TravelWeatherSnapshot weather) {
    final tripDays = weather.daysFor(widget.startDate, widget.endDate);
    return '${weather.place.label} 현재 ${weatherCondition(weather.currentCode)} '
        '${_temperature(weather.currentTemperature)} '
        '(현지 기준 ${_asOf(weather)})'
        '${tripDays.isEmpty ? '' : '\n여행 기간 조회 가능 예보:\n${tripDays.map(_dailySummary).join('\n')}'}';
  }

  @override
  Widget build(BuildContext context) {
    final searching = _places.length > 1;
    final showDetails =
        _detailsExpanded || (_error != null && _weather == null) || searching;
    final navInset = MediaQuery.paddingOf(context).bottom;
    final scroll =
        widget.cover != null &&
            navInset > MediaQuery.viewPaddingOf(context).bottom
        ? Scrollable.maybeOf(context, axis: Axis.vertical)?.position
        : null;
    final visibleBottom = MediaQuery.sizeOf(context).height - navInset;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TripWeatherOverview(
          cover: widget.cover,
          header: widget.tripHeader,
          menu: widget.tripMenu,
          weather: _weather,
          loading: _loading,
          failed: _error != null,
          searching: searching,
          expanded: showDetails,
          hasDestination: widget.destination.trim().isNotEmpty,
          enabled: widget.weatherService != null || travelWeatherEnabled,
          onLoad: _load,
          onToggle: (_error != null && _weather == null) || searching
              ? null
              : () {
                  setState(() => _detailsExpanded = !_detailsExpanded);
                  _scheduleHourChange();
                },
        ),
        TweenAnimationBuilder<double>(
          tween: Tween(end: showDetails ? 1.0 : 0.0),
          duration: _motionDuration(context),
          curve: Curves.easeInOutCubic,
          child: widget.cover == null
              ? Material(
                  color: Theme.of(context).colorScheme.surface,
                  child: _details(context),
                )
              : Padding(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
                  child: Theme(
                    data: _coverForecastTheme,
                    child: Builder(builder: _details),
                  ),
                ),
          builder: (_, fraction, child) => fraction == 0
              ? const SizedBox.shrink()
              : ClipRect(
                  key: _detailViewport,
                  clipper: scroll == null
                      ? null
                      : _ForecastViewportClip(
                          viewport: _detailViewport,
                          visibleBottom: visibleBottom,
                          scroll: scroll,
                        ),
                  child: Align(
                    alignment: Alignment.topCenter,
                    heightFactor: fraction,
                    child: ExcludeSemantics(
                      excluding: !showDetails,
                      child: IgnorePointer(
                        ignoring: !showDetails,
                        child: child,
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _details(BuildContext context) {
    final theme = Theme.of(context);
    final weather = _weather;
    final start = widget.startDate;
    final end = widget.endDate;
    final day = weather == null
        ? null
        : _showToday
        ? weather.localToday
        : _selectedDate ?? weather.initialForecastDate(start);
    final upcoming =
        day != null && weather != null && !day.isBefore(weather.localToday);
    final hours = upcoming
        ? weather.hoursFor(day)
        : const <TravelForecastHour>[];
    final daily = upcoming
        ? weather.daysFor(day, day).where(_hasDailyForecast).firstOrNull
        : null;
    final hourIndex = math.max(
      0,
      hours.indexWhere((hour) => hour.time == _selectedHour),
    );
    final hour = hours.isEmpty ? null : hours[hourIndex];
    final hasForecast =
        hours.isNotEmpty ||
        daily?.minimum != null ||
        daily?.maximum != null ||
        daily?.code != null ||
        daily?.precipitationChance != null;
    return Card.outlined(
      color: widget.cover == null ? null : const Color(0xd92a3032),
      margin: widget.cover == null ? null : EdgeInsets.zero,
      shape: widget.cover == null
          ? null
          : RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: const BorderSide(color: Color(0x38ffffff)),
            ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (weather == null)
              Row(
                children: [
                  ExcludeSemantics(
                    child: Icon(
                      Icons.cloud_outlined,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text('여행지 날씨', style: theme.textTheme.titleMedium),
                    ),
                  ),
                ],
              ),
            if (weather == null) const SizedBox(height: 12),
            if (widget.destination.trim().isEmpty)
              const Text('여행지를 추가하면 현지 날씨를 볼 수 있어요.')
            else if (widget.weatherService == null && !travelWeatherEnabled)
              const Text('이 버전에서는 날씨 연결을 사용할 수 없어요.')
            else ...[
              if (_places.length > 1) ...[
                const Text('어느 도시인지 선택해주세요.'),
                for (final place in _places)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const ExcludeSemantics(
                      child: Icon(Icons.place_outlined),
                    ),
                    title: Text(place.label),
                    trailing: const ExcludeSemantics(
                      child: Icon(Icons.chevron_right),
                    ),
                    onTap: _loading ? null : () => _load(place: place),
                  ),
              ],
              if (weather != null) ...[
                _hourlyForecast(
                  context,
                  weather,
                  day!,
                  daily,
                  hours,
                  hourIndex,
                ),
                ..._recommendations(context, weather.place, daily, hour),
                if (widget.onAskForecast != null ||
                    widget.onAssistantForecast != null)
                  TextButton.icon(
                    onPressed: !hasForecast
                        ? null
                        : () {
                            final text = [
                              '${weather.place.label} · 현지 ${day.year}년 ${_dateLabel(day)}${day == weather.localToday ? ' (오늘)' : ''} · ${hour == null ? '일별 예보' : '${hour.time.hour}시 예보'}',
                              '예보 기준 ${_asOf(weather)}',
                              if (hour == null && daily != null)
                                _dailySummary(daily),
                              if (hour != null)
                                '${hour.time.hour}시 · ${_temperature(hour.temperature)} · ${weatherCondition(hour.code)} · 강수확률 ${_chance(hour.precipitationChance)}',
                            ].join('\n');
                            widget.onAskForecast?.call(text);
                            widget.onAssistantForecast?.call((
                              text: text,
                              place: weather.place.name,
                              conditions: hour != null
                                  ? '${_temperature(hour.temperature)} · ${weatherCondition(hour.code)}'
                                  : '${_temperature(daily?.minimum)} / ${_temperature(daily?.maximum)} · ${weatherCondition(daily?.code)}',
                              basis:
                                  '현지 ${_dateLabel(day)} ${hour == null ? '일별' : '${hour.time.hour}시'} 예보',
                              code: hour == null ? daily?.code : hour.code,
                              tips: [
                                for (final tip in _packingTips(
                                  weather.place,
                                  daily,
                                  hour,
                                ))
                                  (name: tip.name, reason: tip.reason),
                              ],
                            ));
                          },
                    icon: const Icon(Icons.chat_bubble_outline, size: 18),
                    label: const Text('이 날씨에 뭘 챙길까요?'),
                  ),
                _periodForecast(context, weather, start, end),
                if (!_loading &&
                    _error == null &&
                    weather.destinationNow.difference(weather.localTime!) >=
                        const Duration(hours: 2))
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('마지막으로 받은 예보예요. 새로고침해 최신 날씨를 확인하세요.'),
                  ),
              ],
              if (_error case final error?)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    weather == null ? error : '갱신하지 못했어요. 마지막으로 받은 예보를 표시해요.',
                    style: TextStyle(
                      color: theme.colorScheme.brightness == Brightness.dark
                          ? theme.colorScheme.onSurface
                          : theme.colorScheme.error,
                    ),
                  ),
                ),
              Row(
                children: [
                  if (weather != null || _places.isNotEmpty)
                    Expanded(
                      child: TextButton(
                        style: TextButton.styleFrom(
                          alignment: Alignment.centerLeft,
                          foregroundColor: theme.colorScheme.onSurfaceVariant,
                        ),
                        onPressed: () => _showSource(context, weather),
                        child: Text(
                          weather == null
                              ? 'Open-Meteo'
                              : 'Open-Meteo · ${_localUpdate(weather)}',
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ),
                  if (weather == null || _error != null)
                    Flexible(
                      child: TextButton(
                        onPressed: _loading || _adding != null
                            ? null
                            : () => _load(place: weather?.place),
                        child: Text(_error != null ? '다시 시도' : '날씨 확인'),
                      ),
                    )
                  else
                    IconButton(
                      tooltip: '날씨 새로고침',
                      onPressed: _loading || _adding != null
                          ? null
                          : () => _load(place: weather.place),
                      color: theme.colorScheme.onSurfaceVariant,
                      icon: const Icon(Icons.refresh, size: 20),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _periodForecast(
    BuildContext context,
    TravelWeatherSnapshot weather,
    DateTime? start,
    DateTime? end,
  ) {
    if (start == null || end == null) {
      return const Text('여행 날짜를 추가하면 기간 예보와 비교할 수 있어요.');
    }
    final first = DateUtils.dateOnly(start);
    final last = DateUtils.dateOnly(end);
    final today = weather.localToday;
    final days = weather
        .daysFor(start, end)
        .where((day) => !day.date.isBefore(today) && _hasDailyForecast(day))
        .toList();
    String range(DateTime first, DateTime last) =>
        DateUtils.isSameDay(first, last)
        ? _dateLabel(first)
        : '${_dateLabel(first)} ~ ${_dateLabel(last)}';
    final ended = DateTime.utc(last.year, last.month, last.day).isBefore(today);
    final remainingStart = DateTime.utc(first.year, first.month, first.day);
    final upcomingStart = remainingStart.isBefore(today)
        ? today
        : remainingStart;
    final total =
        DateTime.utc(
          last.year,
          last.month,
          last.day,
        ).difference(upcomingStart).inDays +
        1;
    final distinctDates = days.map((day) => day.date).toSet().length;
    final partial = distinctDates < total;
    final hasGaps =
        days.isNotEmpty &&
        distinctDates < days.last.date.difference(days.first.date).inDays + 1;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: ExpansionTile(
        key: PageStorageKey((
          'travel-period-forecast',
          widget.key,
          weather.place.id,
          start,
          end,
        )),
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 6),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        title: const Text('여행 기간 예보'),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Text(
            days.isEmpty
                ? (ended
                      ? '종료된 여행 · ${range(first, last)}'
                      : '여행 기간에 해당하는 예보가 아직 없어요.')
                : '조회 가능 · ${range(days.first.date, days.last.date)}${hasGaps ? ' · 일부 날짜 제외' : ''}',
          ),
        ),
        shape: const Border(),
        collapsedShape: const Border(),
        children: [
          if (ended) const Text('지난 여행의 날씨는 현재 예보에 포함되지 않아요.'),
          if (days.isEmpty || partial || remainingStart.isBefore(today))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                '전체 여행 일정 · ${range(first, last)}',
                style: theme.textTheme.bodySmall,
              ),
            ),
          for (final day in days) _ForecastRow(day: day),
          if (partial && !ended)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text('남은 일정의 예보는 제공되는 대로 갱신돼요.'),
            ),
        ],
      ),
    );
  }

  Widget _hourlyForecast(
    BuildContext context,
    TravelWeatherSnapshot weather,
    DateTime day,
    TravelForecastDay? daily,
    List<TravelForecastHour> hours,
    int hourIndex,
  ) {
    final theme = Theme.of(context);
    final today = weather.localToday;
    final start = widget.startDate;
    final end = widget.endDate;
    final first = start == null
        ? today
        : DateTime.utc(start.year, start.month, start.day);
    final last = end == null
        ? (weather.days.lastOrNull?.date ?? today)
        : DateTime.utc(end.year, end.month, end.day);
    final lastTravelDay = last.isBefore(first) ? first : last;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            children: [
              Text(weather.place.name, style: theme.textTheme.titleMedium),
              Text(_dateLabel(day), style: theme.textTheme.bodyMedium),
            ],
          ),
          if (daily != null || hours.isNotEmpty)
            AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 150),
              layoutBuilder: (current, previous) => Stack(
                children: [
                  for (final old in previous)
                    Positioned.fill(
                      child: ExcludeSemantics(child: IgnorePointer(child: old)),
                    ),
                  ?current,
                ],
              ),
              child: _SelectedDaySummary(
                key: ValueKey((
                  day,
                  hours.isEmpty ? null : hours[hourIndex].time,
                )),
                daily: daily,
                hour: hours.isEmpty ? null : hours[hourIndex],
              ),
            ),
          LayoutBuilder(
            builder: (context, constraints) {
              final minWidth = MediaQuery.textScalerOf(context)
                  .scale(64)
                  .clamp(48.0, double.infinity);
              final columns = (constraints.maxWidth / minWidth).floor().clamp(
                1,
                5,
              );
              return _ForecastDates(
                key: ValueKey((
                  weather.place.id,
                  first,
                  lastTravelDay,
                  today,
                  columns,
                )),
                first: first,
                last: lastTravelDay,
                today: today,
                selected: day,
                columns: columns,
                onSelect: (date) => setState(() {
                  _selectedDate = date;
                  _selectedHour = null;
                  _showToday = date == today;
                }),
              );
            },
          ),
          const Divider(height: 16),
          OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            overflowAlignment: OverflowBarAlignment.end,
            children: [
              Text('시간별 예보', style: theme.textTheme.titleMedium),
              if (hours.isNotEmpty)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final rain in [false, true])
                      Semantics(
                        selected: _showRain == rain,
                        child: TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: _showRain == rain
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurfaceVariant,
                            backgroundColor: _showRain == rain
                                ? theme.colorScheme.primary.withValues(
                                    alpha: .12,
                                  )
                                : null,
                            textStyle: TextStyle(
                              fontWeight: _showRain == rain
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                          onPressed: () => setState(() => _showRain = rain),
                          child: Text(rain ? '강수확률' : '기온'),
                        ),
                      ),
                  ],
                ),
            ],
          ),
          if (hours.isEmpty)
            Text(
              day.isBefore(today)
                  ? '지난 날짜의 시간별 예보가 없어요.'
                  : day == first && first.isAfter(today)
                  ? '출발일의 시간별 예보가 아직 없어요.'
                  : '이 날짜의 시간별 예보가 없어요.',
            )
          else
            _HourlyTimeline(
              key: ValueKey((weather.place.id, hours.first.time)),
              hours: hours,
              now: weather.destinationNow,
              showRain: _showRain,
              selectedIndex: hourIndex,
              onSelect: (index) =>
                  setState(() => _selectedHour = hours[index].time),
            ),
        ],
      ),
    );
  }

  List<Widget> _recommendations(
    BuildContext context,
    WeatherPlace place,
    TravelForecastDay? daily,
    TravelForecastHour? hour,
  ) {
    final names = [...widget.itemNames, ..._added].map(_normalise).toList();
    final candidates = _packingTips(place, daily, hour);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return [
      const Divider(height: 20),
      Text('챙길 준비물', style: theme.textTheme.titleMedium),
      if (candidates.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            hour == null && daily == null
                ? '예보가 제공되면 챙길 준비물을 확인할 수 있어요.'
                : '선택한 예보에서 추가로 추천할 준비물이 없어요.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      for (final candidate in candidates)
        Builder(
          builder: (context) {
            final included = [
              candidate.name,
              ...candidate.related,
            ].any((name) => names.contains(_normalise(name)));
            return ListTile(
              contentPadding: EdgeInsets.zero,
              minLeadingWidth: 22,
              horizontalTitleGap: 10,
              minTileHeight: 56,
              leading: Icon(
                candidate.icon,
                size: 20,
                color: colors.onSurfaceVariant,
              ),
              title: Text(candidate.name, style: theme.textTheme.titleSmall),
              subtitle: Text(
                candidate.reason,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              trailing: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 150),
                child: included
                    ? SizedBox.square(
                        key: ValueKey((candidate.name, true)),
                        dimension: 48,
                        child: Tooltip(
                          message: '${candidate.name} 추가됨',
                          child: Semantics(
                            label: '${candidate.name} 준비물 목록에 추가됨',
                            child: Icon(
                              Icons.check_circle_outline,
                              size: 20,
                              color: colors.primary,
                            ),
                          ),
                        ),
                      )
                    : widget.onAdd == null
                    ? const SizedBox.shrink()
                    : IconButton(
                        key: ValueKey((candidate.name, false)),
                        tooltip: '${candidate.name} 추가',
                        constraints: const BoxConstraints.tightFor(
                          width: 48,
                          height: 48,
                        ),
                        onPressed: _loading || _adding != null
                            ? null
                            : () => _add(candidate.name),
                        icon: _adding == candidate.name
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.add, size: 20),
                      ),
              ),
            );
          },
        ),
    ];
  }
}

// The home scroll view extends behind the floating navigation. Clip only the
// detailed forecast at that boundary while preserving the cover and layout.
class _ForecastViewportClip extends CustomClipper<Rect> {
  _ForecastViewportClip({
    required this.viewport,
    required this.visibleBottom,
    required ScrollPosition scroll,
  }) : super(reclip: scroll);

  final GlobalKey viewport;
  final double visibleBottom;

  @override
  Rect getClip(Size size) {
    final renderObject = viewport.currentContext?.findRenderObject();
    final top = renderObject is RenderBox && renderObject.hasSize
        ? renderObject.localToGlobal(Offset.zero).dy
        : 0.0;
    return Rect.fromLTWH(
      0,
      0,
      size.width,
      (visibleBottom - top).clamp(0.0, size.height),
    );
  }

  @override
  bool shouldReclip(_ForecastViewportClip oldClipper) =>
      viewport != oldClipper.viewport ||
      visibleBottom != oldClipper.visibleBottom;
}

class _ForecastDates extends StatelessWidget {
  const _ForecastDates({
    super.key,
    required this.first,
    required this.last,
    required this.today,
    required this.selected,
    required this.columns,
    required this.onSelect,
  });
  final DateTime first, last, today, selected;
  final int columns;
  final ValueChanged<DateTime> onSelect;

  bool get _todayBefore => today.isBefore(first);
  bool get _todayAfter => today.isAfter(last);
  int get _days => last.difference(first).inDays + 1;
  int get _selectedIndex => selected == today && _todayAfter
      ? _days
      : math.max(0, selected.difference(first).inDays + (_todayBefore ? 1 : 0));
  DateTime _dateAt(int index) {
    if ((_todayBefore && index == 0) || (_todayAfter && index == _days)) {
      return today;
    }
    return first.add(Duration(days: index - (_todayBefore ? 1 : 0)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
    final count = _days + (_todayBefore || _todayAfter ? 1 : 0);
    return SizedBox(
      width: double.infinity,
      height: math.max(60.0, MediaQuery.textScalerOf(context).scale(52)),
      child: _ForecastPager(
        columns: columns,
        count: count,
        selectedIndex: _selectedIndex,
        onSelect: (index) => onSelect(_dateAt(index)),
        cell: (context, index, center) {
          final date = _dateAt(index);
          final isSelected = date == selected;
          final isToday = date == today;
          final weekday = weekdays[date.weekday - 1];
          return Semantics(
            button: true,
            selected: isSelected,
            label:
                '${date.year}년 ${_dateLabel(date)} $weekday요일${isToday ? ', 오늘' : ''}',
            child: InkWell(
              onTap: center,
              borderRadius: BorderRadius.circular(9),
              child: AnimatedContainer(
                duration: _motionDuration(context),
                margin: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  color: isSelected
                      ? colors.primary.withValues(alpha: .10)
                      : null,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: ExcludeSemantics(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        isToday ? '오늘' : weekday,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: isToday
                              ? colors.primary
                              : colors.onSurfaceVariant,
                          fontWeight: isToday ? FontWeight.w700 : null,
                        ),
                      ),
                      Text(
                        '${date.month}.${date.day}',
                        maxLines: 1,
                        softWrap: false,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: isSelected
                              ? FontWeight.bold
                              : FontWeight.normal,
                          color: isSelected ? colors.primary : colors.onSurface,
                        ),
                      ),
                      const SizedBox(height: 5),
                      SizedBox(
                        width: 26,
                        height: 3,
                        child: ColoredBox(
                          color: isSelected
                              ? colors.primary
                              : Colors.transparent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ForecastPager extends StatefulWidget {
  const _ForecastPager({
    required this.columns,
    required this.count,
    required this.selectedIndex,
    required this.onSelect,
    required this.cell,
  });
  final int columns, count, selectedIndex;
  final ValueChanged<int> onSelect;
  final Widget Function(BuildContext, int, VoidCallback) cell;
  @override
  State<_ForecastPager> createState() => _ForecastPagerState();
}

class _ForecastPagerState extends State<_ForecastPager> {
  late final _scroll = PageController(
    initialPage: widget.selectedIndex,
    viewportFraction: 1 / widget.columns,
    keepPage: false,
  );

  @override
  void didUpdateWidget(covariant _ForecastPager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex &&
        _scroll.hasClients &&
        (_scroll.page ?? -1).round() != widget.selectedIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) _moveTo(widget.selectedIndex);
      });
    }
  }

  void _moveTo(int index) {
    final duration = _motionDuration(context);
    if (duration == Duration.zero) {
      _scroll.jumpToPage(index);
    } else {
      unawaited(
        _scroll.animateToPage(
          index,
          duration: duration,
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollEndNotification>(
        onNotification: (event) {
          if ((event.depth, event.metrics) case (
            0,
            PageMetrics(page: final page?),
          )) {
            final index = page.round().clamp(0, widget.count - 1);
            if (index != widget.selectedIndex) widget.onSelect(index);
          }
          return false;
        },
        child: PageView.builder(
          controller: _scroll,
          itemCount: widget.count,
          itemBuilder: (context, index) =>
              widget.cell(context, index, () => _moveTo(index)),
        ),
      );
}

class _SelectedDaySummary extends StatelessWidget {
  const _SelectedDaySummary({
    super.key,
    required this.daily,
    required this.hour,
  });
  final TravelForecastDay? daily;
  final TravelForecastHour? hour;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final temp = hour == null ? daily?.maximum : hour!.temperature;
    final code = hour == null ? daily?.code : hour!.code;
    final label = hour == null ? '최고 기온' : '${hour!.time.hour}시 예보';
    final caption = [
      if (code != null) weatherCondition(code),
      if (daily?.minimum case final low?) '최저 ${_temperature(low)}',
      if (hour != null && daily?.maximum != null)
        '최고 ${_temperature(daily?.maximum)}',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (hour != null || temp != null) ...[
                  Text(label, style: theme.textTheme.labelMedium),
                  Text(
                    temp == null ? '—' : '${temp.round()}°',
                    style: theme.textTheme.displayMedium,
                  ),
                ],
                if (caption.isNotEmpty)
                  Text(caption, style: theme.textTheme.bodyMedium),
              ],
            ),
          ),
          if (WeatherScene.fromCode(code) case final scene?)
            SizedBox.square(
              dimension: 60,
              child: WeatherSceneArtwork(scene: scene, compact: true),
            )
          else if (code != null || hour != null)
            WeatherForecastIcon(code: code, size: 60),
        ],
      ),
    );
  }
}

class _TripWeatherOverview extends StatelessWidget {
  const _TripWeatherOverview({
    required this.cover,
    required this.header,
    required this.menu,
    required this.weather,
    required this.loading,
    required this.failed,
    required this.searching,
    required this.expanded,
    required this.hasDestination,
    required this.enabled,
    required this.onLoad,
    required this.onToggle,
  });

  final Widget header;
  final Widget? cover;
  final Widget? menu;
  final TravelWeatherSnapshot? weather;
  final bool loading;
  final bool failed;
  final bool searching;
  final bool expanded;
  final bool hasDestination;
  final bool enabled;
  final VoidCallback onLoad;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final weather = this.weather;
    final canSearch = enabled && hasDestination;
    final scene = canSearch
        ? WeatherScene.fromCode(weather?.currentCode)
        : null;
    return Material(
      color: cover != null
          ? Colors.transparent
          : canSearch
          ? colors.surfaceContainer
          : colors.surface,
      shape: cover != null
          ? const RoundedRectangleBorder()
          : RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
              side: BorderSide(color: colors.outlineVariant),
            ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ?cover,

          Ink(
            key: const Key('travel-weather-surface'),
            decoration: BoxDecoration(
              gradient: cover == null ? scene?.background : null,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact =
                    constraints.maxWidth < 305 ||
                    MediaQuery.textScalerOf(context).scale(16) > 22;
                final width = (constraints.maxWidth * .44).clamp(96.0, 156.0);
                return Stack(
                  children: [
                    if (scene != null && cover == null)
                      PositionedDirectional(
                        top: 20,
                        end: 6,
                        width: width,
                        height: width * 108 / 156,
                        child: Opacity(
                          opacity: compact ? .36 : 1,
                          child: WeatherSceneArtwork(
                            key: ValueKey('weather-scene-${scene.name}'),
                            scene: scene,
                          ),
                        ),
                      ),
                    InkWell(
                      excludeFromSemantics: true,
                      onTap: cover != null && weather != null && !loading
                          ? onToggle
                          : null,
                      child: cover != null
                          ? Theme(
                              data: ThemeData.dark(useMaterial3: true),
                              child: Builder(
                                builder: (inner) => DefaultTextStyle(
                                  style: Theme.of(inner).textTheme.bodyMedium!,
                                  child: _content(inner, canSearch, 0, scene),
                                ),
                              ),
                            )
                          : _content(
                              context,
                              canSearch,
                              cover == null && scene != null && !compact
                                  ? width
                                  : 0,
                              cover != null ? scene : null,
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _content(
    BuildContext context,
    bool canSearch,
    double sceneWidth,
    WeatherScene? inlineScene,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final weather = this.weather;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: header),
            Padding(
              padding: const EdgeInsetsDirectional.only(top: 2, end: 6),
              child: ConstrainedBox(
                constraints: sceneWidth == 0
                    ? const BoxConstraints()
                    : BoxConstraints(
                        minWidth: sceneWidth - 14,
                        minHeight: 18 + sceneWidth * 108 / 156,
                      ),
                child: Align(
                  alignment: AlignmentDirectional.topEnd,
                  widthFactor: 1,
                  child: menu,
                ),
              ),
            ),
          ],
        ),
        if (canSearch && (loading || weather != null || !failed && !searching))
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (cover == null)
                  Divider(color: colors.onSurface.withValues(alpha: .12)),
                if (loading)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Semantics(
                      liveRegion: true,
                      child: const Text('날씨를 확인 중이에요.'),
                    ),
                  )
                else if (weather != null)
                  _OverviewConditions(
                    scene: inlineScene,
                    weather: weather,
                    stale:
                        failed ||
                        weather.destinationNow.difference(weather.localTime!) >=
                            const Duration(hours: 2),
                    expanded: expanded,
                    onToggle: onToggle,
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: OverflowBar(
                      alignment: MainAxisAlignment.spaceBetween,
                      overflowAlignment: OverflowBarAlignment.start,
                      children: [
                        Text(
                          'Open-Meteo에 여행지 이름을 보내요.',
                          style: theme.textTheme.bodySmall,
                        ),
                        TextButton(
                          onPressed: onLoad,
                          child: const Text('날씨 확인'),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          )
        else if (!hasDestination && cover != null)
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Text('여행지를 추가하면 현지 날씨를 볼 수 있어요.'),
          )
        else if (hasDestination && !enabled)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              '이 버전에서는 날씨를 확인할 수 없어요.',
              style: theme.textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}

class _OverviewConditions extends StatelessWidget {
  const _OverviewConditions({
    required this.weather,
    this.scene,
    required this.stale,
    required this.expanded,
    required this.onToggle,
  });

  final TravelWeatherSnapshot weather;
  final WeatherScene? scene;
  final bool stale;
  final bool expanded;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (scene case final icon?) {
      return Center(
        child: TextButton(
          onPressed: onToggle,
          style: TextButton.styleFrom(foregroundColor: Colors.white),
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            children: [
              SizedBox(
                width: 28,
                height: 24,
                child: WeatherSceneArtwork(
                  key: ValueKey('weather-scene-${icon.name}'),
                  scene: icon,
                  compact: true,
                ),
              ),
              Text(
                '${stale ? '마지막 확인' : '현지'} ${_temperature(weather.currentTemperature)} · ${weatherCondition(weather.currentCode)}',
              ),
              Icon(
                expanded ? Icons.expand_less : Icons.expand_more,
                semanticLabel: expanded ? '접기' : '예보·추천',
              ),
            ],
          ),
        ),
      );
    }
    final today = weather
        .daysFor(weather.localTime, weather.localTime)
        .firstOrNull;
    final range = [
      if (today?.minimum case final value?) '최저 ${_temperature(value)}',
      if (today?.maximum case final value?) '최고 ${_temperature(value)}',
    ].join(' / ');
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        overflowAlignment: OverflowBarAlignment.start,
        spacing: 4,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (scene case final icon?) ...[
                      SizedBox(
                        width: 32,
                        height: 26,
                        child: WeatherSceneArtwork(
                          key: ValueKey('weather-scene-${icon.name}'),
                          scene: icon,
                          compact: true,
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        '${stale ? '마지막 확인' : '현지'} ${_temperature(weather.currentTemperature)} · ${weatherCondition(weather.currentCode)}',
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                  ],
                ),
                if (range.isNotEmpty || !expanded)
                  Padding(
                    padding: EdgeInsetsDirectional.only(
                      start: scene == null ? 0 : 38,
                    ),
                    child: Text(
                      [
                        if (range.isNotEmpty) range,
                        if (!expanded) 'Open-Meteo',
                      ].join(' · '),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
          if (onToggle != null)
            TextButton.icon(
              onPressed: onToggle,
              iconAlignment: IconAlignment.end,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              icon: AnimatedRotation(
                turns: expanded ? .5 : 0,
                duration: _motionDuration(context),
                curve: Curves.easeInOutCubic,
                child: const Icon(Icons.expand_more),
              ),
              label: Text(expanded ? '접기' : '예보·추천'),
            ),
        ],
      ),
    );
  }
}

class _ForecastRow extends StatelessWidget {
  const _ForecastRow({required this.day});

  final TravelForecastDay day;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              WeatherForecastIcon(code: day.code, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_dateLabel(day.date)} · ${weatherCondition(day.code)}',
                      style: theme.textTheme.titleSmall,
                    ),
                    Wrap(
                      spacing: 12,
                      runSpacing: 2,
                      children: [
                        Text(
                          '최저 ${_temperature(day.minimum)} / 최고 ${_temperature(day.maximum)}',
                        ),
                        if (day.precipitationChance case final chance?)
                          Text(
                            '강수 확률 $chance%',
                            style: TextStyle(color: theme.colorScheme.primary),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// Scoped to the expanded forecast on a photographic cover.
final _coverForecastTheme = ThemeData(
  useMaterial3: true,
  colorScheme: const ColorScheme.dark(
    surface: Color(0xff2a3032),
    onSurface: Color(0xfff6f8f9),
    onSurfaceVariant: Color(0xffc8d0d3),
    primary: Color(0xffacd9f6),
    secondaryContainer: Color(0xff465055),
    onSecondaryContainer: Colors.white,
    outlineVariant: Color(0xff586164),
  ),
);

void _showSource(
  BuildContext context,
  TravelWeatherSnapshot? weather,
) => showDialog<void>(
  context: context,
  useRootNavigator: false,
  builder: (context) => AlertDialog(
    title: const Text('날씨 자료 출처'),
    content: SingleChildScrollView(
      child: SelectableText(
        '${weather == null ? '' : '${weather.place.label} · 예보 기준 ${_asOf(weather)}\n\n'}'
        '날씨 및 도시 검색: Open-Meteo (https://open-meteo.com/)\n'
        '도시 원자료: GeoNames (https://www.geonames.org/)\n'
        '원자료 라이선스: CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/)\n'
        '챙겼샷에서 한국어로 표시하며, 선택한 시각의 예보로 준비물을 추천해요. 시간별 예보가 없으면 일별 예보를 사용해요.',
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('닫기'),
      ),
    ],
  ),
);

String _normalise(String value) =>
    value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
Duration _motionDuration(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : const Duration(milliseconds: 240);
String _chance(int? value) => value == null ? '—' : '$value%';
String _temperature(double? value) =>
    value == null ? '—' : '${value.round()}°C';
String _dateLabel(DateTime date) => '${date.month}월 ${date.day}일';
String _localUpdate(TravelWeatherSnapshot weather) {
  final updated = weather.checkedAtDestination;
  return updated == null
      ? '현지 ${_asOf(weather)}'
      : '현지 ${_localStamp(updated)} 확인';
}

String _asOf(TravelWeatherSnapshot weather) => _localStamp(weather.localTime!);
String _localStamp(DateTime time) {
  final clock =
      '${time.hour.toString().padLeft(2, '0')}:'
      '${time.minute.toString().padLeft(2, '0')}';
  return '${_dateLabel(time)} $clock';
}

bool _hasDailyForecast(TravelForecastDay day) =>
    day.minimum != null ||
    day.maximum != null ||
    day.precipitationChance != null ||
    day.code != null;

String _dailySummary(TravelForecastDay day) => [
  _dateLabel(day.date),
  weatherCondition(day.code),
  '최저 ${_temperature(day.minimum)} / 최고 ${_temperature(day.maximum)}',
  if (day.precipitationChance case final chance?) '강수 확률 $chance%',
].join(' · ');
