import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chaenggyeotshot/features/trips/city_cover_service.dart';
import 'package:chaenggyeotshot/features/trips/city_landmarks.dart';
import 'package:chaenggyeotshot/features/trips/journey_route_painter.dart';
import 'package:chaenggyeotshot/features/trips/trip_cover_data.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_create_dialog.dart';
import 'package:chaenggyeotshot/features/trips/trip_cover_picker.dart';
import 'package:chaenggyeotshot/features/trips/trip_create_form_widgets.dart';
import 'package:chaenggyeotshot/features/trips/trip_import_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_import_picker.dart';
import 'package:chaenggyeotshot/features/trips/trip_plan_fields.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/features/travel_tools/travel_weather_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGOIqlgAAAKiAXPX/2NkAAAAAElFTkSuQmCC',
);

class _Covers extends CityCoverService {
  final first = Completer<List<CityCoverChoice>>();
  final ids = <int>[];
  TripCoverData? gallery;
  @override
  Future<List<CityCoverChoice>> find(WeatherPlace place) async {
    final id = place.id;
    ids.add(id);
    return id == 1
        ? first.future
        : List.generate(
            5,
            (i) => CityCoverChoice(
              'city $i',
              'credit $i',
              Uri.https('example.test', '/$i'),
            ),
          );
  }

  @override
  Future<TripCoverData> load(CityCoverChoice choice) async =>
      TripCoverData(pixel, credit: choice.credit, landmarkName: choice.title);
  @override
  Future<TripCoverData?> pickGallery() async => gallery;
}

class _CitySearch implements TravelWeatherService {
  @override
  Future<List<WeatherPlace>> findPlaces(String destination) async => [place(2)];
  @override
  Future<TravelWeatherSnapshot> loadWeather(WeatherPlace place) =>
      throw UnimplementedError();
}

class _PartialCovers extends CityCoverService {
  int requests = 0;
  final loads = <String>[];

  @override
  Future<List<CityCoverChoice>> find(WeatherPlace place) async {
    requests++;
    if (place.id == 3) return [];
    return [
      CityCoverChoice('정상 사진', 'source 1', Uri.https('example.test', '/1')),
      CityCoverChoice('다른 사진', 'source 2', Uri.https('example.test', '/2')),
    ];
  }

  @override
  Future<TripCoverData> load(CityCoverChoice choice) async {
    loads.add(choice.title);
    if (requests == 1 && choice.title == '다른 사진') throw StateError('offline');
    return TripCoverData(
      pixel,
      credit: choice.credit,
      landmarkName: choice.title,
    );
  }
}

WeatherPlace place(int id) => WeatherPlace(
  id: id,
  name: '동명',
  region: '$id',
  country: '한국',
  countryCode: 'KR',
  latitude: 0,
  longitude: 0,
);
void main() {
  setUpAll(sqfliteFfiInit);

  testWidgets(
    'cover sheet hides the create form and preserves its full draft',
    (t) async {
      final db = await SqliteTripRepository.open(
        factory: databaseFactoryFfiNoIsolate,
        databasePath: inMemoryDatabasePath,
      );
      final controller = TripController(ownerId: 'alice', repository: db);
      addTearDown(db.close);
      addTearDown(controller.dispose);
      final prior = await db.createTrip('alice', '이전 여행');
      final item = await db.addItem('alice', prior.id, '수건', 1, '');
      await controller.load();
      final import = TripImportSelection(
        source: TripImportSource(trip: prior, items: [item]),
        selectedItems: [item],
      );
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  tripFormDialogRoute<Trip>(
                    context,
                    builder: (_) => TripCreateDialog(
                      controller: controller,
                      onResumeStorage: () async {},
                      initialImportSelection: import,
                      coverService: _Covers(),
                      weatherService: _CitySearch(),
                    ),
                  ),
                ),
                child: const Text('여행 열기'),
              ),
            ),
          ),
        ),
      );
      Finder keyed(String key) => find.byKey(Key(key));
      Future<void> tap(Finder finder) async {
        await t.ensureVisible(finder);
        await t.tap(finder);
        await t.pumpAndSettle();
      }

      await tap(find.text('여행 열기'));
      await t.enterText(keyed('trip-name'), '도시 주말 여행');
      await tap(keyed('trip-schedule'));
      final day = find.descendant(
        of: find.byType(CalendarDatePicker),
        matching: find.text('${DateTime.now().day}'),
      );
      await tap(day);
      await tap(day);
      await tap(keyed('schedule-apply'));
      await t.enterText(keyed('trip-destination'), '동명');
      await t.pump(const Duration(milliseconds: 360));
      await t.pumpAndSettle();
      await tap(keyed('destination-option-2'));
      expect(find.text('여행 표지 고르기'), findsOneWidget);
      expect(keyed('trip-name'), findsNothing);
      expect(
        find.byKey(const Key('trip-name'), skipOffstage: false),
        findsOneWidget,
      );
      await tap(find.byTooltip('닫기'));
      expect(
        t.widget<TextFormField>(keyed('trip-name')).controller?.text,
        '도시 주말 여행',
      );
      expect(
        t.widget<TextFormField>(keyed('trip-destination')).controller?.text,
        place(2).label,
      );
      expect(find.textContaining('당일'), findsOneWidget);
      expect(find.text('가져올 준비물 1개'), findsOneWidget);

      await tap(keyed('choose-trip-cover'));
      await tap(keyed('cover-select-1'));
      await tap(keyed('cover-apply'));
      expect(find.text('선택한 사진 변경하기'), findsOneWidget);
      expect(
        find.descendant(
          of: keyed('choose-trip-cover'),
          matching: find.byType(Image),
        ),
        findsNothing,
      );
      expect(find.text('가져올 준비물 1개'), findsOneWidget);
      expect((await db.listTrips('alice')).single.id, prior.id);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'partial retry reuses the loaded photo and keeps the draft selection',
    (t) async {
      final service = _PartialCovers();
      var location = place(2);
      late StateSetter redraw;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (_, setState) {
                redraw = setState;
                return TripCoverPicker(
                  place: location,
                  service: service,
                  selected: null,
                  enabled: true,
                  onChanged: (_) {},
                  onPicking: (_) {},
                );
              },
            ),
          ),
        ),
      );
      Future<void> tap(Finder finder) async {
        await t.ensureVisible(finder);
        await t.tap(finder);
        await t.pumpAndSettle();
      }

      final open = find.byKey(const Key('choose-trip-cover'));
      final apply = find.byKey(const Key('cover-apply'));
      await tap(open);
      expect(find.text('일부 사진을 불러오지 못했어요.'), findsOneWidget);
      await tap(find.byKey(const Key('cover-select-0')));
      await tap(find.text('다시 시도'));
      expect(service.loads, ['정상 사진', '다른 사진', '다른 사진']);
      expect(t.widget<FilledButton>(apply).onPressed, isNotNull);
      expect(find.text('다른 사진'), findsOneWidget);
      await tap(find.byTooltip('닫기'));
      redraw(() => location = place(3));
      await t.pumpAndSettle();
      await tap(open);
      expect(find.text('이 여행지의 표지 사진이 아직 없어요.'), findsOneWidget);
      expect(find.text('다시 시도'), findsNothing);
      expect(find.text('내 사진 넣기'), findsOneWidget);
      expect(find.text('기본 표지 사용'), findsOneWidget);
    },
  );
  testWidgets(
    'creation cover keeps the import row alignment after a photo is chosen',
    (tester) async {
      TripCoverData? photo;
      final service = _Covers();
      final cover = find.byKey(const Key('choose-trip-cover'));
      final import = find.byKey(const Key('import-row'));
      final firstIcon = find.byIcon(Icons.add_photo_alternate_outlined);
      final secondIcon = find.byIcon(Icons.playlist_add);
      Finder arrow(Finder row) =>
          find.descendant(of: row, matching: find.byIcon(Icons.chevron_right));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return Column(
                  children: [
                    TripCoverPicker(
                      creationLayout: true,
                      place: null,
                      service: service,
                      selected: photo,
                      enabled: true,
                      onChanged: (value) => setState(() => photo = value),
                      onPicking: (_) {},
                    ),
                    TripCreationOption(
                      key: const Key('import-row'),
                      leading: const SizedBox(
                        width: 36,
                        child: Icon(Icons.playlist_add),
                      ),
                      title: '이전 여행에서 가져오기',
                      subtitle: '기존 준비물 목록 재사용',
                      onTap: () {},
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final originalHeight = tester.getSize(cover).height;
      expect(originalHeight, tester.getSize(import).height);
      expect(tester.getCenter(firstIcon).dx, tester.getCenter(secondIcon).dx);
      expect(
        tester.getTopLeft(find.text('표지 고르기')).dx,
        tester.getTopLeft(find.text('이전 여행에서 가져오기')).dx,
      );
      expect(
        tester.getCenter(arrow(cover)).dx,
        tester.getCenter(arrow(import)).dx,
      );

      final asset = await rootBundle.load('assets/trip_covers/dusk-coast.jpg');
      final selected = TripCoverData(
        asset.buffer.asUint8List(asset.offsetInBytes, asset.lengthInBytes),
      );
      final importTop = tester.getTopLeft(import);
      service.gallery = selected;
      await tester.tap(cover);
      await tester.pumpAndSettle();
      await tester.tap(find.text('내 사진 넣기').hitTestable());
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await precacheImage(MemoryImage(selected.bytes), tester.element(cover));
      });
      await tester.pumpAndSettle();
      expect(photo, same(selected));
      expect(find.text('선택한 사진 변경하기'), findsOneWidget);
      expect(firstIcon, findsOneWidget);
      expect(
        find.descendant(of: cover, matching: find.byType(Image)),
        findsNothing,
      );
      expect(tester.getSize(cover).height, originalHeight);
      expect(tester.getTopLeft(import), importTop);
      expect(
        tester.getCenter(arrow(cover)).dx,
        tester.getCenter(arrow(import)).dx,
      );

      await tester.tap(cover);
      await tester.pumpAndSettle();
      await tester.tap(find.text('기본 표지 사용'));
      await tester.pumpAndSettle();
      expect(photo, isNull);
      expect(tester.getSize(cover).height, originalHeight);

      expect(tester.takeException(), isNull);
    },
  );

  test('country identity survives reopening and only national lookups use the whole country', () async {
    final raw = {
      'name': '프랑스',
      'country': '프랑스',
      'country_code': 'FR',
      'id': 3017382,
      'latitude': 46.0,
      'longitude': 2.0,
    };
    final country = WeatherPlace.fromJson({...raw, 'feature_code': 'PCLI'})!;
    expect(WeatherPlace.fromJson(country.toJson())!.isCountry, isTrue);
    final legacy = WeatherPlace.fromJson(raw)!;
    expect(legacy.toJson(), isNot(contains('feature_code')));
    final queries = <String>[];
    final service = CityCoverService(
      fetchBytes: (uri, _) async {
        expect(uri.host, 'query.wikidata.org');
        final query = uri.queryParameters['query']!;
        queries.add(query);
        final identity = query.startsWith('SELECT ?country WHERE');
        return Uint8List.fromList(
          utf8.encode(
            jsonEncode({
              'results': {
                'bindings': identity
                    ? [
                        {
                          'country': {
                            'value': 'http://www.wikidata.org/entity/Q142',
                          },
                        },
                      ]
                    : [],
              },
            }),
          ),
        );
      },
    );
    await service.find(country);
    expect(queries, hasLength(3));
    expect(queries.first, contains('wdt:P297 "FR"; wdt:P1566 "3017382"'));
    expect(
      queries
          .skip(1)
          .every(
            (q) =>
                q.contains('wdt:P17 wd:Q142') && !q.contains('geof:distance'),
          ),
      isTrue,
    );
    queries.clear();
    await service.find(legacy);
    expect(queries.first, startsWith('SELECT ?country WHERE'));
    expect(queries, hasLength(3));
    queries.clear();
    await service.find(
      WeatherPlace.fromJson({...raw, 'id': 123, 'feature_code': 'PPL'})!,
    );
    expect(queries, isNotEmpty);
    expect(queries.every((q) => q.contains('geof:distance')), isTrue);
  });
  test(
    'caption links outrank prose; incidental and repeated links do not qualify',
    () {
      final links = cityLandmarkArticles("""
| sister_city = [[Paris]]
| caption1 = [[Local Bridge|Bridge]] and [[Local Palace]]
| caption2 = [[File:Flag.jpg]] <!-- [[Hidden]] -->
The city has [[Local Bridge]] and [[National Park]].<ref>[[Other City]]</ref>
""");
      expect(links.keys.map((url) => url.pathSegments.last), [
        'Local_Bridge',
        'Local_Palace',
        'National_Park',
      ]);
      expect(links.values, [true, true, false]);
    },
  );
  test(
    'distinct types are offered before repeats without losing reserve images',
    () {
      final bridge = (name: 'A', file: 'a.jpg', group: 'bridge');
      final second = (name: 'B', file: 'b.jpg', group: 'bridge');
      final park = (name: 'C', file: 'c.jpg', group: 'nature');
      expect(
        distinctLandmarks([
          bridge,
          second,
          bridge,
          park,
          (name: 'D', file: 'c.jpg', group: 'culture'),
        ]),
        [bridge, park, second],
      );
    },
  );
  test(
    'current and historical Commons thumbnail hosts supply attributed choices',
    () {
      Map<String, dynamic> page(String host, String file) => {
        'title': 'File:$file',
        'imageinfo': [
          {
            'thumburl': 'https://$host/example.jpg',
            'descriptionurl':
                'https://commons.wikimedia.org/wiki/File:Coast.jpg',
            'extmetadata': {
              'LicenseShortName': {'value': 'CC BY 2.0'},
              'LicenseUrl': {
                'value': 'https://creativecommons.org/licenses/by/2.0',
              },
              'Artist': {'value': 'Example'},
            },
          },
        ],
      };
      final choices = CityCoverService.parsePages(
        [
          page('upload.wikimedia.org', 'Second.jpg'),
          page('thumb.wikimedia.org', 'Map.jpg'),
          page('thumb.wikimedia.org', 'First.jpg'),
          page('other.example', 'Third.jpg'),
        ],
        {'First.jpg': '광안대교', 'Second.jpg': '해동용궁사', 'Third.jpg': '후보'},
      );
      expect(choices.map((c) => c.title), ['광안대교', '해동용궁사']);
      expect(choices.map((c) => c.thumbnail.host), [
        'thumb.wikimedia.org',
        'upload.wikimedia.org',
      ]);
      expect(choices.first.credit, contains('Example'));
    },
  );
  test('offline cover survives reopening, belongs to one account, rolls back with trip', () async {
    final dir = await Directory.systemTemp.createTemp('trip-cover-');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/isolated.db';
    Future<SqliteTripRepository> open() => SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: path,
    );
    var repo = await open();
    final cover = TripCoverData(pixel, credit: 'source');
    final trip = await repo.createPlannedTrip(
      'alice',
      '여행',
      TripPlan(newCover: cover),
    );
    expect(trip.coverCredit, 'source');
    await repo.close();
    repo = await open();
    addTearDown(repo.close);
    expect(
      (await repo.readCover('alice', trip.id))?.bytes,
      orderedEquals(pixel),
    );
    expect((await repo.listTrips('alice')).single.coverCredit, 'source');
    expect(await repo.readCover('bob', trip.id), isNull);
    await expectLater(
      repo.createPlannedTrip(
        'alice',
        '실패',
        TripPlan(newCover: TripCoverData(Uint8List(0))),
      ),
      throwsA(isA<RegistrationException>()),
    );
    expect(await repo.listTrips('alice'), hasLength(1));
    await repo.deleteTrip('alice', trip.id);
    expect(await repo.readCover('alice', trip.id), isNull);
  });
  testWidgets(
    'edit a trip without a city, choose a landmark, then cancel or save a gallery replacement',
    (t) async {
      final db = await SqliteTripRepository.open(
        factory: databaseFactoryFfiNoIsolate,
        databasePath: inMemoryDatabasePath,
      );
      final controller = TripController(ownerId: 'alice', repository: db);
      addTearDown(db.close);
      addTearDown(controller.dispose);
      final start = DateTime(2026, 12, 12);
      final end = DateTime(2026, 12, 15);
      final trip = await db.createPlannedTrip(
        'alice',
        '주말 여행',
        TripPlan(startDate: start, endDate: end),
      );
      final item = await db.addItem('alice', trip.id, '우산', 1, '');
      await db.setDepartureChecked('alice', trip.id, item.id, true);
      await db.saveInspectionRecord(
        'alice',
        trip.id,
        ChecklistStage.departure,
        'cover-edit-before',
      );
      await controller.load();
      final service = _Covers();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<Trip>(
                  context: context,
                  builder: (_) => TripCreateDialog(
                    editTrip: controller.trips.single,
                    controller: controller,
                    weatherService: _CitySearch(),
                    coverService: service,
                    onResumeStorage: () async {},
                  ),
                ),
                child: const Text('수정 열기'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(Finder finder) async {
        await t.ensureVisible(finder);
        await t.tap(finder);
        await t.pumpAndSettle();
      }

      final open = find.byKey(const Key('choose-trip-cover'));
      final save = find.byKey(const Key('trip-create-save'));
      void checkDestination() {
        expect(
          t
              .widget<Text>(
                find.byKey(const Key('trip-edit-destination-caption')),
              )
              .data,
          place(2).name,
        );
        expect(
          t
              .widget<TextFormField>(find.byKey(const Key('trip-destination')))
              .controller
              ?.text,
          place(2).label,
        );
        expect(
          t
              .widget<TextFormField>(find.byKey(const Key('trip-name')))
              .controller
              ?.text,
          trip.name,
        );
        expect(find.text('3박 4일'), findsOneWidget);
      }

      await tap(find.text('수정 열기'));
      expect(t.widget<FilledButton>(save).onPressed, isNull);
      await tap(open);
      await tap(find.text('여행지 선택하고 관광지 사진 보기'));
      await t.enterText(find.byKey(const Key('trip-destination')), '동명');
      await t.pump(const Duration(milliseconds: 360));
      await t.pumpAndSettle();
      await tap(find.byKey(const Key('destination-option-2')));
      expect(find.byKey(const Key('cover-tile-2')), findsOneWidget);
      await tap(find.byKey(const Key('cover-select-1')));
      await tap(find.text('선택한 표지 사용'));
      checkDestination();
      expect(find.text('city 1'), findsNothing);
      expect(await db.readCover('alice', trip.id), isNull);
      await tap(save);
      expect((await db.readCover('alice', trip.id))!.credit, 'credit 1');
      for (final commit in [false, true]) {
        await tap(find.text('수정 열기'));
        await tap(open);
        expect(find.text('현재 표지'), findsOneWidget);
        service.gallery = TripCoverData(pixel, landmarkName: '앨범 사진');
        await tap(find.text('내 사진 넣기'));
        checkDestination();
        expect(find.text('앨범 사진'), findsNothing);
        await tap(commit ? save : find.byTooltip('취소'));
        if (!commit) {
          expect(find.text('변경사항을 버릴까요?'), findsOneWidget);
          await tap(find.text('계속 수정'));
          expect(t.widget<FilledButton>(save).onPressed, isNotNull);
          await tap(find.byTooltip('취소'));
          await tap(find.text('나가기'));
        }
        expect(
          (await db.readCover('alice', trip.id))!.credit,
          commit ? '' : 'credit 1',
        );
      }
      expect((await db.listTrips('alice')).single.id, trip.id);
      final kept = (await db.listItems('alice', trip.id)).single;
      expect(
        (kept.id, kept.departureChecked, kept.returnChecked),
        (item.id, true, false),
      );
      await expectLater(
        db.updatePlannedTrip(
          'alice',
          trip.id,
          '실패',
          TripPlan(newCover: TripCoverData(Uint8List(0))),
        ),
        throwsA(isA<RegistrationException>()),
      );
      await expectLater(
        db.updatePlannedTrip(
          'bob',
          trip.id,
          '다른 계정',
          const TripPlan(removeCover: true),
        ),
        throwsA(isA<TripAccessException>()),
      );
      expect(
        (await db.readCover('alice', trip.id))!.bytes,
        orderedEquals(pixel),
      );
      expect((await db.listTrips('alice')).single.name, '주말 여행');
      await tap(find.text('수정 열기'));
      await tap(open);
      await tap(find.text('기본 표지 사용'));
      checkDestination();
      await tap(save);
      expect(await db.readCover('alice', trip.id), isNull);
      final stored = (await db.listTrips('alice')).single;
      expect(
        stored.plan,
        TripPlan(
          destination: place(2).label,
          weatherPlace: place(2),
          startDate: start,
          endDate: end,
        ),
      );
      expect(
        (await db.listInspectionRecords('alice', tripId: trip.id)).records,
        hasLength(1),
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('editing only saves actual changes and keeps inputs on failure', (
    t,
  ) async {
    final db = await SqliteTripRepository.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    final controller = TripController(ownerId: 'alice', repository: db);
    addTearDown(db.close);
    addTearDown(controller.dispose);
    final initial = await db.createPlannedTrip(
      'alice',
      '런던 여행',
      TripPlan(
        destination: place(2).label,
        weatherPlace: place(2),
        startDate: DateTime(2026, 12, 30),
        endDate: DateTime(2027, 1, 2),
      ),
    );
    final item = await db.addItem('alice', initial.id, '우산', 2, '기내');
    await db.setDepartureChecked('alice', initial.id, item.id, true);
    await db.saveInspectionRecord(
      'alice',
      initial.id,
      ChecklistStage.departure,
      'before-edit',
    );
    await controller.load();
    var saves = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => TripCreateDialog(
                    editTrip: controller.trips.single,
                    controller: controller,
                    weatherService: _CitySearch(),
                    coverService: _Covers(),
                    onResumeStorage: () async {},
                    onEditSave: (name, plan) async {
                      saves++;
                      if (saves == 1) {
                        throw const RegistrationException('저장 실패 예시');
                      }
                      return controller.renameTrip(
                        initial.id,
                        name,
                        plan: plan,
                      );
                    },
                  ),
                ),
              ),
              child: const Text('수정 열기'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('수정 열기'));
    await t.pumpAndSettle();
    final save = find.byKey(const Key('trip-create-save'));
    final name = find.byKey(const Key('trip-name'));
    final destination = find.byKey(const Key('trip-destination'));
    bool enabled() => t.widget<FilledButton>(save).onPressed != null;
    expect(enabled(), isFalse);
    expect(find.text('3박 4일'), findsOneWidget);
    expect(find.text('2026년'), findsOneWidget);
    expect(find.text('2027년'), findsOneWidget);
    Future<void> changeDeparture(DateTime date) async {
      await t.tap(find.byKey(const Key('trip-schedule')));
      await t.pumpAndSettle();
      t
          .widget<CalendarDatePicker>(find.byType(CalendarDatePicker))
          .onDateChanged(date);
      await t.pumpAndSettle();
      await t.tap(find.text('적용'));
      await t.pumpAndSettle();
    }

    await changeDeparture(DateTime(2026, 12, 31));
    expect(enabled(), isTrue);
    expect(find.text('2박 3일'), findsOneWidget);
    await changeDeparture(initial.plan.startDate!);
    expect(enabled(), isFalse);
    await t.enterText(name, '다른 이름');
    await t.pumpAndSettle();
    expect(enabled(), isTrue);
    await t.enterText(name, '런던 여행');
    await t.pumpAndSettle();
    expect(enabled(), isFalse);
    await t.enterText(destination, '다른 도시');
    await t.pump(const Duration(milliseconds: 360));
    await t.enterText(destination, initial.plan.destination);
    await t.pumpAndSettle();
    expect(enabled(), isFalse);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Icon && widget.semanticLabel == '선택한 여행지',
      ),
      findsOneWidget,
    );
    await t.enterText(name, '수정한 런던 여행');
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('변경사항을 버릴까요?'), findsOneWidget);
    await t.tap(find.text('계속 수정'));
    await t.pumpAndSettle();
    await t.tap(save);
    await t.pumpAndSettle();
    expect(find.text('저장 실패 예시'), findsOneWidget);
    expect(t.widget<TextFormField>(name).controller!.text, '수정한 런던 여행');
    expect((await db.listTrips('alice')).single.name, initial.name);
    await t.tap(save);
    await t.pumpAndSettle();
    final saved = (await db.listTrips('alice')).single;
    expect(
      (saved.id, saved.name, saved.plan),
      (initial.id, '수정한 런던 여행', initial.plan),
    );
    final kept = (await db.listItems('alice', saved.id)).single;
    expect(
      (kept.quantity, kept.memo, kept.departureChecked, kept.returnChecked),
      (2, '기내', true, false),
    );
    expect(
      (await db.listInspectionRecords('alice', tripId: saved.id)).records,
      hasLength(1),
    );
    expect(saves, 2);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'edit schedule draws the full-width route below valid dates including cross-year and same-day',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 610);
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final day = DateTime(2026, 12, 10);
      for (final (start, end, text) in <(DateTime?, DateTime?, String?)>[
        (null, null, null),
        (day, null, '출발일과 복귀일을 모두 선택해주세요.'),
        (null, day, '출발일과 복귀일을 모두 선택해주세요.'),
        (day, day, '당일 여행'),
        (day, DateTime(2026, 12, 9), '복귀일을 다시 선택해주세요.'),
        (DateTime(2026, 12, 31), DateTime(2027, 1, 2), '2박 3일'),
        (day, day.add(const Duration(days: 95)), '95박 96일'),
      ]) {
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TripPlanFields(
                plan: TripPlan(startDate: start, endDate: end),
                editing: true,
                creationLayout: true,
                enabled: true,
                onChanged: (_) {},
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(find.text('출발일'), findsOneWidget);
        expect(find.text('복귀일'), findsOneWidget);
        if (text != null) expect(find.text(text), findsOneWidget);
        if (start == null && end == null) {
          expect(find.text('날짜 선택'), findsNWidgets(2));
        }
        final path = find.byKey(const Key('trip-edit-schedule-path'));
        if (start != null && end != null && !end.isBefore(start)) {
          final dates = find.byKey(const Key('trip-schedule'));
          expect(
            t.getSize(path).width,
            closeTo(t.getSize(dates).width - 28, .01),
          );
          expect(t.getSize(path).height, 36);
          final painter =
              t.widget<CustomPaint>(path).painter! as JourneyRoutePainter;
          expect(
            (painter.progress, painter.showMarker, painter.visibleFraction),
            (0, false, 1),
          );
          expect(
            t.getTopLeft(path).dy,
            greaterThan(t.getBottomLeft(find.text('출발일')).dy),
          );
          expect(
            t.getBottomLeft(path).dy,
            lessThanOrEqualTo(t.getTopLeft(find.text(text!)).dy),
          );
          if (start.year != end.year) {
            expect(find.text('${start.year}년'), findsOneWidget);
            expect(find.text('${end.year}년'), findsOneWidget);
          }
        } else {
          expect(path, findsNothing);
        }
        expect(t.takeException(), isNull);
      }
      t.view.devicePixelRatio = 3;
      t.view.physicalSize = const Size(1280, 2856);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('trip-edit-schedule-path')));
      await t.pumpAndSettle();
      expect(find.byType(CalendarDatePicker), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'closing while photos load keeps the cover and small-screen controls remain reachable',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 480);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final service = _Covers();
      final existing = TripCoverData(pixel);
      var changes = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TripCoverPicker(
              place: place(1),
              service: service,
              selected: existing,
              enabled: true,
              onChanged: (_) => changes++,
              onPicking: (_) {},
            ),
          ),
        ),
      );
      final open = find.byKey(const Key('choose-trip-cover'));
      await tester.tap(open);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('표지 사진 불러오는 중…'), findsOneWidget);
      final current = find.byKey(const Key('cover-tile-0'));
      final skeleton = find.byKey(const Key('cover-skeleton-1'));
      expect(tester.getSize(current), tester.getSize(skeleton));
      expect(tester.getTopLeft(current).dy, tester.getTopLeft(skeleton).dy);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('cover-apply')))
            .onPressed,
        isNull,
      );
      await tester.tap(find.byTooltip('닫기'));
      await tester.pumpAndSettle();
      service.first.completeError(StateError('offline'));
      await tester.pumpAndSettle();
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(find.text('여행지 사진을 불러오지 못했어요.'), findsOneWidget);
      expect(find.text('다시 시도'), findsOneWidget);
      await tester.ensureVisible(find.text('내 사진 넣기'));
      await tester.tap(find.text('내 사진 넣기'));
      await tester.pumpAndSettle();
      expect(changes, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'same-name city switch drops late photos, previews one of three, gallery cancel preserves choice',
    (tester) async {
      final service = _Covers();
      var city = place(1);
      TripCoverData? selected;
      late StateSetter update;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, set) {
                update = set;
                return SingleChildScrollView(
                  child: TripCoverPicker(
                    place: city,
                    service: service,
                    selected: selected,
                    enabled: true,
                    onPicking: (_) {},
                    onChanged: (value) => set(() => selected = value),
                  ),
                );
              },
            ),
          ),
        ),
      );
      update(() => city = place(2));
      await tester.pumpAndSettle();
      service.first.complete([]);
      await tester.pumpAndSettle();
      expect(service.ids, [1, 2]);
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      final open = find.byKey(const Key('choose-trip-cover'));
      expect(find.byType(PageView), findsNothing);
      await tap(open);
      final first = find.byKey(const Key('cover-tile-0'));
      final second = find.byKey(const Key('cover-tile-1'));
      final last = find.byKey(const Key('cover-tile-2'));
      expect(tester.getSize(first), tester.getSize(second));
      expect(tester.getTopLeft(first).dy, tester.getTopLeft(second).dy);
      expect(tester.getTopLeft(last).dx, tester.getTopLeft(first).dx);
      expect(
        tester.getTopLeft(last).dy,
        greaterThan(tester.getTopLeft(first).dy),
      );
      final apply = find.byKey(const Key('cover-apply'));
      expect(tester.widget<FilledButton>(apply).onPressed, isNull);
      final firstPosition = tester.getRect(first);
      await tester.tap(find.byKey(const Key('cover-select-0')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('cover-select-1')));
      await tester.pumpAndSettle();
      expect(tester.getRect(first), firstPosition);
      final preview = find.byKey(const Key('cover-preview-1'));
      await tester.ensureVisible(preview);
      final beforePreview = tester.getRect(first);
      await tester.tap(preview);
      await tester.pumpAndSettle();
      expect(find.text('사진 미리보기'), findsOneWidget);
      expect(find.text('사진 출처'), findsOneWidget);
      final back = find.byTooltip('표지 목록으로');
      expect(
        tester.getRect(back).right,
        lessThan(tester.getTopLeft(find.text('사진 미리보기')).dx),
      );
      expect(tester.getSize(back).width, greaterThanOrEqualTo(48));
      expect(find.byTooltip('닫기'), findsNothing);
      await tap(back);
      expect(tester.getRect(first), beforePreview);
      expect(tester.widget<FilledButton>(apply).onPressed, isNotNull);
      await tester.tap(preview);
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('사진 미리보기'), findsNothing);
      expect(tester.getRect(first), beforePreview);
      expect(tester.widget<FilledButton>(apply).onPressed, isNotNull);
      expect(selected, isNull);
      await tap(apply);
      expect(selected?.credit, 'credit 1');
      expect(find.text('city 1'), findsOneWidget);
      expect(find.byType(PageView), findsNothing);
      await tap(open);
      expect(find.text('현재 표지'), findsOneWidget);
      await tap(find.byKey(const Key('cover-select-2')));
      await tap(find.byTooltip('닫기'));
      expect(selected?.credit, 'credit 1');
      await tap(open);
      await tap(find.text('내 사진 넣기'));
      expect(find.text('여행 표지 고르기'), findsOneWidget);
      expect(selected?.credit, 'credit 1');
      await tap(find.byKey(const Key('cover-select-2')));
      await tap(find.text('내 사진 넣기'));
      expect(tester.widget<FilledButton>(apply).onPressed, isNotNull);
      service.gallery = TripCoverData(pixel);
      await tap(find.text('내 사진 넣기'));
      expect(selected, same(service.gallery));
      await tap(open);
      expect(find.byKey(const Key('cover-tile-3')), findsOneWidget);
      await tap(find.byKey(const Key('cover-preview-0')));
      expect(find.text('사진 출처'), findsNothing);
      await tap(find.byTooltip('표지 목록으로'));
      await tap(find.text('기본 표지 사용'));
      expect(selected, isNull);
    },
  );
}
