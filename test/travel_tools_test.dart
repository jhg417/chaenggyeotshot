import 'dart:async';

import 'package:chaenggyeotshot/features/travel_tools/checklist_share.dart';
import 'package:chaenggyeotshot/features/travel_tools/travel_weather_card.dart';
import 'package:chaenggyeotshot/features/travel_tools/travel_weather_service.dart';
import 'package:chaenggyeotshot/features/travel_tools/weather_scene.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _tokyo = WeatherPlace(
  id: 1850147,
  name: '도쿄',
  region: '도쿄도',
  country: '일본',
  countryCode: 'JP',
  latitude: 35.68,
  longitude: 139.69,
);

Map<String, Object?> _weather({int currentCode = 1}) => {
  'timezone_abbreviation': 'GMT+9',
  'current': {
    'time': '2026-11-23T08:45',
    'temperature_2m': 18.5,
    'weather_code': currentCode,
  },
  'hourly': {
    'time': ['2026-11-23T22:00', '2026-11-24T07:00', '2026-11-24T08:00'],
    'temperature_2m': [10, 12, null],
    'weather_code': [3, 2, null],
    'precipitation_probability': [5, 0, 60],
  },
  'daily': {
    'time': ['2026-11-23', '2026-11-24', '2026-11-25'],
    'temperature_2m_min': [12, 8, null],
    'temperature_2m_max': [23, 19, 21],
    'precipitation_probability_max': [5, 65, 10],
    'weather_code': [1, 61, 2],
  },
};

// Weather artwork keeps painting while the card is visible.
Future<void> _pumpWeather(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  test(
    'uses a Korean city alias without losing the localized result',
    () async {
      final service = OpenMeteoWeatherService(
        fetchJson: (uri) async {
          expect(uri.queryParameters['name'], 'Busan');
          expect(uri.queryParameters['countryCode'], 'KR');
          expect(uri.queryParameters['language'], 'ko');
          return {
            'results': [
              {
                'id': 1838524,
                'name': '부산광역시',
                'admin1': '부산광역시',
                'country': '대한민국',
                'country_code': 'KR',
                'latitude': 35.10,
                'longitude': 129.04,
              },
            ],
          };
        },
      );
      final places = await service.findPlaces(' 부산 ');
      expect(places.single.label, '부산광역시, 대한민국');
    },
  );

  test('weather requests disclose only the city or coordinates', () async {
    final uris = <Uri>[];
    final service = OpenMeteoWeatherService(
      fetchJson: (uri) async {
        uris.add(uri);
        return uri.host.startsWith('geocoding')
            ? {
                'results': [
                  {
                    'id': 1850147,
                    'name': '도쿄',
                    'country': '일본',
                    'country_code': 'JP',
                    'latitude': 35.68,
                    'longitude': 139.69,
                  },
                ],
              }
            : _weather();
      },
    );
    final place = (await service.findPlaces('도쿄, 일본')).single;
    final forecast = await service.loadWeather(place);
    expect(uris.first.queryParameters['name'], '도쿄');
    expect(uris.first.queryParameters['language'], 'ko');
    expect(uris.last.queryParameters['timezone'], 'auto');
    expect(uris.last.queryParameters['forecast_days'], '14');
    expect(
      uris.last.queryParameters['hourly'],
      'temperature_2m,weather_code,precipitation_probability',
    );
    expect(uris.last.queryParameters, isNot(contains('apikey')));
    expect(forecast.currentTemperature, 18.5);
    expect(forecast.localTime?.hour, 8);
    expect(forecast.days.last.minimum, isNull);
    expect(
      forecast.daysFor(DateTime(2026, 11, 25), DateTime(2026, 11, 26)),
      hasLength(1),
    );
    expect(
      forecast.daysFor(DateTime(2026, 12, 30), DateTime(2026, 12, 31)),
      isEmpty,
    );
  });

  test('uses destination civil date across midnight and preserves missing readings', () {
    final data = _weather();
    data['current'] = {
      'time': '2026-11-23T23:45',
      'temperature_2m': 10,
      'weather_code': 3,
    };
    final weather = TravelWeatherSnapshot.fromJson(_tokyo, data);
    expect(
      weather.initialForecastDate(DateTime(2026, 11, 22)),
      DateTime.utc(2026, 11, 23),
    );
    expect(
      weather.initialForecastDate(DateTime(2026, 11, 24)),
      DateTime.utc(2026, 11, 24),
    );
    final hours = weather.hoursFor(DateTime(2026, 11, 24));
    expect(hours.first.precipitationChance, 0);
    expect(hours.last.temperature, isNull);
    expect(hours.last.code, isNull);
  });

  test(
    'hourly timeline uses the destination clock, including across midnight',
    () {
      var utc = DateTime.utc(2026, 12, 1, 2, 40);
      final snapshot = TravelWeatherSnapshot.fromJson(_tokyo, {
        'utc_offset_seconds': -4 * 3600,
        'current': {'time': '2026-11-30T20:45', 'temperature_2m': 11},
        'hourly': {
          'time': [
            '2026-11-30T00:00',
            '2026-11-30T21:00',
            '2026-11-30T22:00',
            '2026-11-30T23:00',
            '2026-12-01T00:00',
            '2026-12-01T01:00',
          ],
          'temperature_2m': [10, 11, 12, 13, 14, 15],
        },
      }, clock: () => utc);
      final nov30 = DateTime.utc(2026, 11, 30),
          dec1 = DateTime.utc(2026, 12, 1);
      List<int> shown(DateTime day) =>
          snapshot.hoursFor(day).map((h) => h.time.hour).toList();
      expect(snapshot.localToday, nov30);
      expect(shown(nov30), [22, 23]);
      expect(shown(dec1), [0, 1]);
      expect(shown(nov30), [22, 23]);
      utc = DateTime.utc(2026, 12, 1, 4);
      expect(snapshot.localToday, dec1);
      expect(shown(dec1), [0, 1]);
      utc = DateTime.utc(2026, 12, 1, 5);
      expect(shown(dec1), [1]);
    },
  );

  testWidgets('switching dates resets the first hourly slot', (tester) async {
    var utc = DateTime.utc(2026, 11, 23, 5, 40);
    String? assistantForecast;
    final weather = TravelWeatherSnapshot.fromJson(_tokyo, {
      ..._weather(),
      'utc_offset_seconds': 9 * 3600,
      'daily': {
        'time': ['2026-11-23', '2026-11-24'],
        'temperature_2m_min': [19, 8],
        'temperature_2m_max': [30, 14],
        'precipitation_probability_max': [5, null],
        'weather_code': [0, 61],
      },
      'hourly': {
        'time': [
          '2026-11-23T00:00',
          '2026-11-23T14:00',
          '2026-11-23T15:00',
          '2026-11-24T00:00',
          '2026-11-24T01:00',
        ],
        'temperature_2m': [19, 28, 11, 9, 8],
        'weather_code': [0, 0, 3, 61, 61],
        'precipitation_probability': [5, 0, 80, 65, 90],
      },
    }, clock: () => utc);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TravelWeatherCard(
              tripHeader: const Text('여행'),
              destination: '도쿄',
              startDate: DateTime(2026, 11, 23),
              endDate: DateTime(2026, 11, 24),
              weatherService: _DemoWeather(),
              onAskForecast: (value) => assistantForecast = value,
              initialLookup: () async => (
                weather: weather,
                candidates: <WeatherPlace>[],
                failed: false,
              ),
            ),
          ),
        ),
      ),
    );
    await _pumpWeather(tester);
    Future<void> tap(String label) async {
      final target = find.text(label);
      await tester.ensureVisible(target);
      await tester.tap(target);
      await _pumpWeather(tester);
    }

    void expectCentered(String label) {
      final date = find.text(label);
      final strip = find.ancestor(of: date, matching: find.byType(PageView));
      expect(tester.getCenter(date).dx, closeTo(tester.getCenter(strip).dx, 1));
    }

    await tap('예보·추천');
    expectCentered('11.23');
    expect(find.text('지금'), findsOneWidget);
    expect(find.text('강수확률 0%'), findsNothing);
    await tap('강수확률');
    expect(find.text('0%'), findsOneWidget);
    final strip = find.byKey(const Key('weather-hour-scroll'));
    expect(
      tester.getCenter(find.text('지금')).dx,
      lessThan(tester.getCenter(strip).dx),
    );
    expect(
      tester.getCenter(find.text('15시')).dx,
      greaterThan(tester.getCenter(strip).dx),
    );
    await tap('15시');
    expect(find.text('15시 예보'), findsOneWidget);
    expect(find.text('11°'), findsOneWidget);
    expect(find.text('우산'), findsOneWidget);
    expect(find.text('겉옷'), findsOneWidget);
    expect(find.text('물병'), findsNothing);
    expect(find.text('15시 강수확률 80%'), findsOneWidget);
    await tap('이 날씨에 뭘 챙길까요?');
    expect(assistantForecast, contains('15시 · 11°C · 흐림 · 강수확률 80%'));
    expect(assistantForecast, isNot(contains('14시')));
    expect(assistantForecast, isNot(contains('최고')));

    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is WeatherSceneArtwork &&
            widget.scene == WeatherScene.cloudy &&
            widget.compact,
      ),
      findsOneWidget,
    );
    await tap('기온');
    expect(find.text('0%'), findsNothing);
    expect(find.text('15시 예보'), findsOneWidget);
    await tap('지금');
    expect(find.text('14시 예보'), findsOneWidget);
    expect(find.text('28°'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('0시'), findsNothing);
    expect(find.text('물병'), findsOneWidget);
    expect(find.text('14시 28°C'), findsOneWidget);
    expect(find.text('우산'), findsNothing);
    expect(find.text('겉옷'), findsNothing);
    await tap('이 날씨에 뭘 챙길까요?');
    final todayForecast = assistantForecast;
    expect(todayForecast, contains('11월 23일 (오늘)'));
    expect(todayForecast, contains('14시 · 28°C'));
    expect(todayForecast, isNot(contains('90%')));
    final dates = find.ancestor(
      of: find.text('11.23'),
      matching: find.byType(PageView),
    );
    await tester.ensureVisible(dates);
    await tester.drag(dates, Offset(-tester.getSize(dates).width * .18, 0));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expectCentered('11.24');
    expect(find.text('0시'), findsOneWidget);
    expect(find.text('지금'), findsNothing);
    expect(find.text('물병'), findsNothing);
    expect(find.text('우산'), findsOneWidget);
    expect(find.text('겉옷'), findsOneWidget);
    expect(find.text('0시 9°C'), findsOneWidget);
    expect(find.text('0시 강수확률 65%'), findsOneWidget);
    await tap('이 날씨에 뭘 챙길까요?');
    expect(assistantForecast, contains('현지 2026년 11월 24일'));
    expect(assistantForecast, contains('강수확률 65%'));
    expect(assistantForecast, isNot(contains('90%')));
    expect(assistantForecast, isNot(contains('14시 · 28°C')));
    expect(find.text('0시 예보'), findsOneWidget);
    expect(find.text('9°'), findsOneWidget);
    await tap('11.23');
    expectCentered('11.23');
    expect(find.text('지금'), findsOneWidget);
    expect(find.text('물병'), findsOneWidget);
    expect(find.text('우산'), findsNothing);
    await tap('이 날씨에 뭘 챙길까요?');
    expect(assistantForecast, todayForecast);
    utc = utc.add(const Duration(minutes: 20));
    await tester.pump(const Duration(minutes: 20));
    expect(find.text('지금'), findsOneWidget);
    expect(find.text('28°C'), findsNothing);
    expect(find.text('0시'), findsNothing);
  });

  testWidgets(
    'out-of-range departure stays selected until today is requested',
    (tester) async {
      String? contextSent;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: TravelWeatherCard(
                tripHeader: const Text('여행'),
                destination: '도쿄',
                startDate: DateTime(2026, 12, 22),
                endDate: DateTime(2026, 12, 25),
                weatherService: _DemoWeather(),
                onAskForecast: (value) => contextSent = value,
              ),
            ),
          ),
        ),
      );
      Future<void> tapText(String text) async {
        final button = find.text(text);
        await tester.ensureVisible(button);
        await tester.tap(button);
        await _pumpWeather(tester);
      }

      await tapText('날씨 확인');
      await tapText('예보·추천');
      expect(find.text('출발일의 시간별 예보가 아직 없어요.'), findsOneWidget);
      expect(find.text('우산'), findsNothing);
      expect(find.text('겉옷'), findsNothing);
      expect(
        tester
            .widget<TextButton>(
              find.widgetWithText(TextButton, '이 날씨에 뭘 챙길까요?'),
            )
            .onPressed,
        isNull,
      );
      expect(find.text('12.22'), findsOneWidget);
      await tapText('오늘');
      expect(find.text('11.23'), findsOneWidget);
      await tapText('이 날씨에 뭘 챙길까요?');
      expect(contextSent, contains('11월 23일 (오늘)'));
      expect(contextSent, contains('22시 · 10°C · 흐림 · 강수확률 5%'));
      expect(contextSent, isNot(contains('12월 22일')));
      await tester.ensureVisible(find.text('11.23'));
      final strip = find.ancestor(
        of: find.text('11.23'),
        matching: find.byType(PageView),
      );
      await tester.drag(strip, Offset(-tester.getSize(strip).width * .6, 0));
      await _pumpWeather(tester);
      await tapText('12.24');
      expect(find.text('이 날짜의 시간별 예보가 없어요.'), findsOneWidget);
    },
  );

  test(
    'automatic lookup leaves same-named cities for the user to distinguish',
    () async {
      final service = _DemoWeather()
        ..places = const [
          _tokyo,
          WeatherPlace(
            id: 2,
            name: '도쿄',
            region: '다른 지역',
            country: '일본',
            countryCode: 'JP',
            latitude: 1,
            longitude: 2,
          ),
        ];
      final result = await lookupTravelWeather(
        service,
        '도쿄',
        preferExact: true,
        isCurrent: () => true,
      );
      expect(result?.candidates, service.places);
      expect(result?.weather, isNull);
      expect(service.forecasts, 0);
    },
  );

  test('legacy summary only fetches a unique full city label', () async {
    final service = _DemoWeather();
    Future<TravelWeatherLookup?> lookup(String label) => lookupTravelWeather(
      service,
      label,
      requireSavedLabel: true,
      isCurrent: () => true,
    );
    expect((await lookup('도쿄, 다른 지역, 일본'))?.weather, isNull);
    service.places = const [_tokyo, _tokyo];
    expect((await lookup(_tokyo.label))?.weather, isNull);
    expect(service.forecasts, 0);
    service.places = const [_tokyo];
    expect((await lookup(_tokyo.label))?.weather?.place.id, _tokyo.id);
    expect(service.forecasts, 1);
  });

  test(
    'weather lookup stops after session changes and returns service failures',
    () async {
      final service = _DemoWeather()..fail = true;
      var current = true;
      final pending = lookupTravelWeather(
        service,
        '도쿄',
        isCurrent: () => current,
      );
      current = false;
      expect(await pending, isNull);
      expect(service.forecasts, 0);

      final failed = await lookupTravelWeather(
        service,
        '도쿄',
        isCurrent: () => true,
      );
      expect(failed?.failed, isTrue);
      expect(failed?.weather, isNull);
    },
  );

  testWidgets(
    'shows weather separately and requires an explicit candidate add',
    (tester) async {
      final service = _DemoWeather();
      final chosen = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: TravelWeatherCard(
                tripHeader: const Text('도쿄 주말여행'),
                destination: '도쿄',
                startDate: DateTime(2026, 11, 24),
                endDate: DateTime(2026, 11, 25),
                itemNames: const ['접이식 우산'],
                onAdd: (name) async => chosen.add(name),
                weatherService: service,
              ),
            ),
          ),
        ),
      );
      expect(service.searches, 0);
      expect(find.text('Open-Meteo에 여행지 이름을 보내요.'), findsOneWidget);
      await tester.tap(find.text('날씨 확인'));
      await _pumpWeather(tester);
      expect(find.text('현지 19°C · 대체로 맑음'), findsOneWidget);
      expect(find.text('최저 12°C / 최고 23°C · Open-Meteo'), findsOneWidget);
      expect(find.byKey(const ValueKey('weather-scene-sunny')), findsOneWidget);
      expect(find.text('여행 기간 예보'), findsNothing);
      await tester.tap(find.text('예보·추천'));
      await _pumpWeather(tester);
      final source = find.textContaining('Open-Meteo · 현지 11월');
      await tester.ensureVisible(source);
      await tester.tap(source);
      await _pumpWeather(tester);
      expect(find.textContaining('${_tokyo.label} · 예보 기준'), findsOneWidget);
      await tester.tap(find.text('닫기'));
      await _pumpWeather(tester);
      expect(find.text('여행 기간 예보'), findsOneWidget);
      expect(find.byTooltip('우산 추가됨'), findsNothing);
      expect(find.byTooltip('우산 추가'), findsNothing);
      expect(chosen, isEmpty);
      await tester.ensureVisible(find.byTooltip('겉옷 추가'));
      await tester.tap(find.byTooltip('겉옷 추가'));
      await _pumpWeather(tester);
      expect(chosen, ['겉옷']);
      expect(find.byTooltip('겉옷 추가'), findsNothing);
      await tester.ensureVisible(find.text('8시'));
      await tester.tap(find.text('8시'));
      await _pumpWeather(tester);
      expect(find.byTooltip('우산 추가됨'), findsOneWidget);
      expect(find.text('겉옷'), findsNothing); // Missing hourly temperature.

      await tester.ensureVisible(find.text('여행 기간 예보'));
      await tester.tap(find.text('여행 기간 예보'));
      await _pumpWeather(tester);
      expect(find.text('11월 24일 · 비'), findsOneWidget);
      expect(find.text('강수 확률 65%'), findsOneWidget);
      expect(find.text('11월 23일 · 대체로 맑음'), findsNothing);
    },
  );

  testWidgets(
    'forecast expansion and summary scrolling restore independently',
    (tester) async {
      final service = _DemoWeather();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Widget summary() => SingleChildScrollView(
        key: const PageStorageKey('travel-tab-true'),
        controller: controller,
        child: Column(
          children: [
            TravelWeatherCard(
              tripHeader: const Text('도쿄 주말여행'),
              destination: '도쿄',
              startDate: DateTime(2026, 11, 24),
              endDate: DateTime(2026, 11, 25),
              weatherService: service,
            ),
            const SizedBox(height: 1200),
          ],
        ),
      );
      final visible = ValueNotifier(true);
      addTearDown(visible.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: visible,
              builder: (_, show, _) => show ? summary() : const SizedBox(),
            ),
          ),
        ),
      );
      await tester.tap(find.text('날씨 확인'));
      await _pumpWeather(tester);
      controller.jumpTo(24);
      await tester.tap(find.text('예보·추천'));
      await _pumpWeather(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('11월 24일 · 비'), findsNothing);
      await tester.ensureVisible(find.text('여행 기간 예보'));
      await tester.tap(find.text('여행 기간 예보'));
      await _pumpWeather(tester);
      expect(find.text('11월 24일 · 비'), findsOneWidget);
      await tester.ensureVisible(find.text('접기'));
      await tester.tap(find.text('접기'));
      await _pumpWeather(tester);
      await tester.tap(find.text('예보·추천'));
      await _pumpWeather(tester);
      expect(find.text('11월 24일 · 비'), findsOneWidget);
      final offset = controller.offset;
      visible.value = false;
      await tester.pump();
      visible.value = true;
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(controller.offset, offset);
    },
  );

  testWidgets(
    'hourly graph and local dates stay aligned above floating navigation',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 680);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final vertical = ScrollController();
      addTearDown(vertical.dispose);
      const nav = Key('forecast-test-nav');
      const cover = Key('forecast-test-cover');
      final forecast = TravelWeatherSnapshot.fromJson(_tokyo, {
        'utc_offset_seconds': 9 * 3600,
        'current': {
          'time': '2026-11-23T08:00',
          'temperature_2m': 9,
          'weather_code': 61,
        },
        'hourly': {
          'time': [
            for (var i = 8; i <= 19; i++)
              '2026-11-23T$i:00'
                  .replaceFirst('T8:', 'T08:')
                  .replaceFirst('T9:', 'T09:'),
          ],
          'temperature_2m': [9, null, 11, 13, 14, 16, 17, 14, 13, 12, 11, 10],
          'weather_code': [for (var i = 0; i < 12; i++) 61],
          'precipitation_probability': [
            75,
            null,
            90,
            30,
            20,
            10,
            0,
            5,
            20,
            40,
            50,
            80,
          ],
        },
        'daily': {
          'time': ['2026-11-23', '2026-11-24', '2026-11-25'],
          'temperature_2m_min': [7, 8, null],
          'temperature_2m_max': [17, 16, null],
          'weather_code': [61, 3, null],
        },
      }, clock: () => DateTime.utc(2026, 11, 22, 23, 4));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            extendBody: true,
            bottomNavigationBar: const SizedBox(key: nav, height: 68),
            body: ListView(
              controller: vertical,
              padding: EdgeInsets.zero,
              children: [
                TravelWeatherCard(
                  tripHeader: const SizedBox.shrink(),
                  cover: const SizedBox(key: cover, height: 200),
                  destination: '도쿄',
                  startDate: DateTime(2026, 11, 23),
                  endDate: DateTime(2026, 11, 26),
                  initialLookup: () async => (
                    weather: forecast,
                    candidates: <WeatherPlace>[],
                    failed: false,
                  ),
                  weatherService: _DemoWeather(),
                  itemNames: const ['접이식 우산'],
                ),
                const SizedBox(height: 88),
              ],
            ),
          ),
        ),
      );
      await _pumpWeather(tester);
      final coverBounds = tester.getRect(find.byKey(cover));
      await tester.tap(find.text('현지 9°C · 비'));
      await _pumpWeather(tester);
      expect(tester.getRect(find.byKey(cover)), coverBounds);
      final strip = find.byKey(const Key('weather-hour-scroll'));
      await Scrollable.ensureVisible(tester.element(strip), alignment: .4);
      await _pumpWeather(tester);
      final graph = find
          .descendant(of: strip, matching: find.byType(CustomPaint))
          .last;
      expect(
        tester.getSize(graph).width,
        greaterThan(tester.getSize(strip).width),
      );
      expect(find.text('—'), findsOneWidget);
      final scrollable = find.descendant(
        of: strip,
        matching: find.byType(Scrollable),
      );
      final scroll = tester.state<ScrollableState>(scrollable);
      await tester.drag(strip, const Offset(-270, 0));
      await _pumpWeather(tester);
      final offset = scroll.position.pixels;
      expect(offset, greaterThan(0));
      expect(find.text('8시 예보'), findsNothing);
      final rain = find.text('강수확률');
      await Scrollable.ensureVisible(tester.element(rain), alignment: .3);
      await _pumpWeather(tester);
      await tester.tap(rain);
      await _pumpWeather(tester);
      expect(scroll.position.pixels, offset);
      expect(find.text('90%'), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);
      final rainGraph = find.descendant(
        of: strip,
        matching: find.byKey(const ValueKey(true)),
      );
      expect(rainGraph, paintsExactlyCountTimes(#drawRRect, 10));
      final period = find.text('여행 기간 예보');
      await Scrollable.ensureVisible(tester.element(period), alignment: .35);
      await _pumpWeather(tester);
      expect(find.text('조회 가능 · 11월 23일 ~ 11월 24일'), findsOneWidget);
      await tester.tap(period);
      await _pumpWeather(tester);
      expect(find.text('전체 여행 일정 · 11월 23일 ~ 11월 26일'), findsOneWidget);
      expect(find.textContaining('11월 25일 ·'), findsNothing);
      vertical.jumpTo(vertical.position.maxScrollExtent);
      await _pumpWeather(tester);
      final timestamp = find.text('Open-Meteo · 현지 11월 23일 08:04 확인');
      expect(timestamp.hitTestable(), findsOneWidget);
      expect(
        tester.getRect(timestamp).bottom,
        lessThan(tester.getTopLeft(find.byKey(nav)).dy),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'failed recommendation stays addable, and saved list names drive its added state',
    (tester) async {
      final items = ValueNotifier<List<String>>([]);
      addTearDown(items.dispose);
      final open = ValueNotifier(true);
      addTearDown(open.dispose);
      var attempts = 0;
      final weather = TravelWeatherSnapshot.fromJson(
        const WeatherPlace(
          id: 7,
          name: '서울',
          region: '',
          country: '대한민국',
          countryCode: 'KR',
          latitude: 37,
          longitude: 127,
        ),
        {
          'utc_offset_seconds': 9 * 3600,
          'current': {
            'time': '2026-11-23T15:00',
            'temperature_2m': 10,
            'weather_code': 3,
          },
          'hourly': {
            'time': ['2026-11-23T15:00', '2026-11-24T00:00'],
            'temperature_2m': [10, 20],
            'weather_code': [3, 1],
            'precipitation_probability': [10, 0],
          },
          'daily': {
            'time': ['2026-11-23', '2026-11-24'],
            'temperature_2m_min': [8, 18],
            'temperature_2m_max': [14, 23],
            'weather_code': [3, 1],
          },
        },
        clock: () => DateTime.utc(2026, 11, 23, 6),
      );
      final service = _DemoWeather();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ValueListenableBuilder(
                valueListenable: open,
                builder: (_, visible, _) => !visible
                    ? const SizedBox.shrink()
                    : ValueListenableBuilder(
                        valueListenable: items,
                        builder: (_, names, _) => TravelWeatherCard(
                          tripHeader: const Text('여행'),
                          destination: '서울',
                          startDate: DateTime(2026, 11, 23),
                          endDate: DateTime(2026, 11, 24),
                          weatherService: service,
                          initialLookup: () async => (
                            weather: weather,
                            candidates: <WeatherPlace>[],
                            failed: false,
                          ),
                          itemNames: names,
                          onAdd: (name) async {
                            if (++attempts == 1) {
                              throw StateError('Simulated storage failure');
                            }
                            items.value = [name];
                          },
                        ),
                      ),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await _pumpWeather(tester);
        await tester.tap(finder);
        await _pumpWeather(tester);
      }

      await _pumpWeather(tester);
      await tap(find.text('예보·추천'));
      final add = find.byTooltip('겉옷 추가');
      await tap(add);
      expect(find.textContaining('준비물을 추가하지 못했어요'), findsOneWidget);
      expect(add, findsOneWidget);
      expect(items.value, isEmpty);
      await tap(add);
      expect(items.value, ['겉옷']);
      expect(find.byTooltip('겉옷 추가됨'), findsOneWidget);
      expect(add, findsNothing);
      await tap(find.text('11.24'));
      expect(find.textContaining('추가로 추천할 준비물이 없어요'), findsOneWidget);
      open.value = false;
      await _pumpWeather(tester);
      open.value = true;
      await _pumpWeather(tester);
      await tap(find.text('예보·추천'));
      expect(find.byTooltip('겉옷 추가됨'), findsOneWidget);
      expect(attempts, 2);
    },
  );

  testWidgets('lets users choose a city and describes missing trip forecasts', (
    tester,
  ) async {
    final service = _DemoWeather()
      ..places = [
        _tokyo,
        const WeatherPlace(
          id: 2,
          name: '도쿄',
          region: '다른 지역',
          country: '일본',
          countryCode: 'JP',
          latitude: 1,
          longitude: 2,
        ),
      ];
    final summaries = <String?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TravelWeatherCard(
              tripHeader: const Text('도쿄 주말여행'),
              destination: '도쿄',
              startDate: DateTime(2026, 12, 24),
              endDate: DateTime(2026, 12, 25),
              weatherService: service,
              onWeatherSummary: summaries.add,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('날씨 확인'));
    await _pumpWeather(tester);
    expect(find.text('어느 도시인지 선택해주세요.'), findsOneWidget);
    expect(find.textContaining('이 버전에서는'), findsNothing);
    expect(summaries, isEmpty);
    await tester.tap(find.text(_tokyo.label));
    await _pumpWeather(tester);
    await tester.tap(find.text('예보·추천'));
    await _pumpWeather(tester);
    expect(find.text('여행 기간에 해당하는 예보가 아직 없어요.'), findsOneWidget);
    expect(summaries.single, contains('19°C'));
    service.fail = true;
    await tester.ensureVisible(find.byTooltip('날씨 새로고침'));
    await tester.tap(find.byTooltip('날씨 새로고침'));
    await _pumpWeather(tester);
    expect(find.textContaining('갱신하지 못했어요'), findsOneWidget);
    expect(find.textContaining('마지막 확인'), findsOneWidget);
    expect(summaries, hasLength(1));
  });

  testWidgets('uses a neutral card until a city returns a weather scene', (
    tester,
  ) async {
    final service = _DemoWeather();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TravelWeatherCard(
              tripHeader: const Text('도쿄 주말여행'),
              destination: '도쿄',
              startDate: DateTime(2026, 11, 24),
              endDate: DateTime(2026, 11, 25),
              weatherService: service,
            ),
          ),
        ),
      ),
    );
    Gradient? background() {
      final card = tester.widget<Ink>(
        find.byKey(const Key('travel-weather-surface')),
      );
      return (card.decoration! as BoxDecoration).gradient;
    }

    expect(background(), isNull);
    expect(service.searches, 0);
    await tester.tap(find.text('날씨 확인'));
    await _pumpWeather(tester);
    final sunny = background();
    expect(sunny, isNotNull);
    expect(find.byKey(const ValueKey('weather-scene-sunny')), findsOneWidget);
    await tester.tap(find.text('예보·추천'));
    await _pumpWeather(tester);

    service.currentCode = 61;
    final refresh = find.byTooltip('날씨 새로고침');
    await tester.ensureVisible(refresh);
    await tester.tap(refresh);
    await _pumpWeather(tester);
    final rainy = background();
    expect(rainy, isNotNull);
    expect(rainy, isNot(sunny));
    expect(find.byKey(const ValueKey('weather-scene-rain')), findsOneWidget);
    expect(find.text('현지 19°C · 비'), findsOneWidget);

    service.fail = true;
    await tester.ensureVisible(refresh);
    await tester.tap(refresh);
    await _pumpWeather(tester);
    expect(background(), rainy);
    expect(find.text('마지막 확인 19°C · 비'), findsOneWidget);
    service.fail = false;
    await tester.ensureVisible(find.text('다시 시도'));
    await tester.tap(find.text('다시 시도'));
    await _pumpWeather(tester);
    expect(find.text('현지 19°C · 비'), findsOneWidget);
    expect(find.text('다시 시도'), findsNothing);
  });

  testWidgets(
    'forecast expansion reverses and honors reduced motion at large text',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 620);
      addTearDown(tester.view.reset);
      final service = _DemoWeather();
      Widget screen(bool reduce) => MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(
              size: const Size(320, 620),
              disableAnimations: reduce,
              textScaler: TextScaler.linear(1.6),
            ),
            child: SingleChildScrollView(
              child: TravelWeatherCard(
                destination: '도쿄',
                startDate: DateTime(2026, 11, 22),
                endDate: DateTime(2026, 11, 25),
                weatherService: service,
                tripHeader: const Text('주말 여행'),
                onAskForecast: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(screen(false));
      await tester.tap(find.text('날씨 확인'));
      await _pumpWeather(tester);
      final toggle = find.text('예보·추천');
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.text('시간별 예보'), findsOneWidget);
      await tester.tap(find.text('접기'));
      await _pumpWeather(tester);
      expect(find.text('시간별 예보'), findsNothing);
      await tester.pumpWidget(screen(true));
      await tester.tap(toggle);
      await tester.pump();
      expect(find.text('11.23'), findsOneWidget);
      final ask = find.text('이 날씨에 뭘 챙길까요?');
      await tester.ensureVisible(ask);
      expect(ask.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('drops a weather response after switching destination', (
    tester,
  ) async {
    final pending = Completer<TravelWeatherSnapshot>();
    final service = _DemoWeather()..pending = pending;
    final summaries = <String?>[];
    Widget app(String destination) => MaterialApp(
      home: Scaffold(
        body: TravelWeatherCard(
          tripHeader: Text(destination),
          destination: destination,
          startDate: null,
          endDate: null,
          weatherService: service,
          onWeatherSummary: summaries.add,
        ),
      ),
    );
    await tester.pumpWidget(app('도쿄'));
    await tester.tap(find.text('날씨 확인'));
    await tester.pump();
    expect(find.text('날씨를 확인 중이에요.'), findsOneWidget);
    await tester.pumpWidget(app('부산'));
    pending.complete(TravelWeatherSnapshot.fromJson(_tokyo, _weather()));
    await _pumpWeather(tester);
    expect(find.text('날씨 확인'), findsOneWidget);
    expect(find.text(_tokyo.label), findsNothing);
    expect(summaries, isEmpty);
  });

  testWidgets('previews only stage items and shares memos only by choice', (
    tester,
  ) async {
    const channel = MethodChannel('chaenggyeotshot/checklist_share');
    final sent = <String>[];
    var chooserAvailable = false;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'shareText');
      if (!chooserAvailable) throw PlatformException(code: 'share_unavailable');
      sent.add(call.arguments as String);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return TextButton(
              onPressed: () => showChecklistShare(
                context,
                trip: const Trip(id: 1, name: '부산 여행'),
                stage: ChecklistStage.returning,
                items: const [
                  PackingItem(
                    id: 1,
                    tripId: 1,
                    name: '가방',
                    quantity: 2,
                    memo: '안쪽 주머니',
                    returnChecked: true,
                  ),
                  PackingItem(
                    id: 2,
                    tripId: 1,
                    name: '노트',
                    quantity: 1,
                    memo: '비공개',
                    returnTarget: false,
                  ),
                ],
              ),
              child: const Text('열기'),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('텍스트로 보내기'));
    await tester.pumpAndSettle();
    expect(find.textContaining('[완료] 가방 2개'), findsOneWidget);
    expect(find.textContaining('안쪽 주머니'), findsNothing);
    expect(find.textContaining('노트'), findsNothing);
    expect(sent, isEmpty);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('텍스트로 보내기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('메모 포함'));
    await tester.pumpAndSettle();
    expect(find.textContaining('안쪽 주머니'), findsOneWidget);
    await tester.tap(find.text('공유 화면 열기'));
    await tester.pumpAndSettle();
    expect(find.textContaining('공유 화면을 열 수 없어요'), findsOneWidget);
    expect(find.textContaining('안쪽 주머니'), findsOneWidget);
    expect(sent, isEmpty);
    chooserAvailable = true;
    await tester.tap(find.text('공유 화면 열기'));
    await tester.pumpAndSettle();
    expect(sent.single, contains('안쪽 주머니'));
    expect(sent.single, isNot(contains('비공개')));
  });
}

class _DemoWeather implements TravelWeatherService {
  int searches = 0;
  int forecasts = 0;
  bool fail = false;
  int currentCode = 1;
  List<WeatherPlace> places = const [_tokyo];
  Completer<TravelWeatherSnapshot>? pending;

  @override
  Future<List<WeatherPlace>> findPlaces(String destination) async {
    searches++;
    return places;
  }

  @override
  Future<TravelWeatherSnapshot> loadWeather(WeatherPlace place) async {
    forecasts++;
    if (fail) throw StateError('offline');
    final current = pending;
    if (current != null) return current.future;
    return TravelWeatherSnapshot.fromJson(
      place,
      _weather(currentCode: currentCode),
    );
  }
}
