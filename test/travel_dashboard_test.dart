import 'dart:async';

import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/travel_assistant/travel_assistant_gateway.dart';
import 'package:chaenggyeotshot/features/travel_assistant/travel_chat_store.dart';
import 'package:chaenggyeotshot/features/travel_tools/travel_weather_service.dart';
import 'package:chaenggyeotshot/features/trips/journey_route_painter.dart';
import 'package:chaenggyeotshot/features/trips/travel_dashboard.dart';
import 'package:chaenggyeotshot/features/trips/travel_tab_stack.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_create_dialog.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/features/trips/trip_workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'auth_ui_test.dart' show FakeAuth;

void main() {
  testWidgets(
    'new-trip form gates save and presents the itinerary before the cover',
    (tester) async {
      sqfliteFfiInit();
      final repository = await SqliteTripRepository.open(
        factory: databaseFactoryFfiNoIsolate,
        databasePath: inMemoryDatabasePath,
      );
      addTearDown(repository.close);
      final auth = FakeAuth()
        ..current = const AuthUser(
          id: 'create-form',
          email: 'form@example.test',
        );
      addTearDown(auth.events.close);
      await tester.pumpWidget(
        ChaenggyeotshotApp(auth: auth, repository: repository),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('create-trip')));
      await tester.pumpAndSettle();
      final save = find.byKey(const Key('trip-create-save'));
      final name = find.byKey(const Key('trip-name'));
      final schedule = find.byKey(const Key('trip-schedule'));
      expect(find.text('새 여행 만들기'), findsOneWidget);
      expect(
        ModalRoute.of(tester.element(name))!.transitionDuration,
        const Duration(milliseconds: 320),
      );
      expect(find.text('취소'), findsNothing);
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      expect(find.text('출발일'), findsOneWidget);
      expect(find.text('복귀일'), findsOneWidget);
      expect(
        find
            .descendant(of: schedule, matching: find.byType(CustomPaint))
            .evaluate()
            .any((element) => (element.widget as CustomPaint).painter != null),
        isFalse,
      );
      expect(
        tester.getTopLeft(find.byKey(const Key('trip-schedule'))).dy,
        lessThan(
          tester.getTopLeft(find.byKey(const Key('choose-trip-cover'))).dy,
        ),
      );
      await tester.enterText(name, '서울 주말 여행');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
      await tester.tap(schedule);
      await tester.pumpAndSettle();
      CalendarDatePicker calendar() =>
          tester.widget<CalendarDatePicker>(find.byType(CalendarDatePicker));
      calendar().onDateChanged(DateTime(2027, 1, 11));
      await tester.pumpAndSettle();
      calendar().onDateChanged(DateTime(2027, 1, 14));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('schedule-apply')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 130));
      final path = find.byKey(const Key('trip-create-schedule-path'));
      expect(path, findsOneWidget);
      JourneyRoutePainter painter() =>
          tester.widget<CustomPaint>(path).painter! as JourneyRoutePainter;
      expect(painter().visibleFraction, inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(painter().visibleFraction, 1);
      expect(find.text('3박 4일'), findsOneWidget);
      final input = find.descendant(
        of: name,
        matching: find.byType(EditableText),
      );
      expect(tester.widget<EditableText>(input).focusNode.hasFocus, isFalse);
      await tester.tap(find.byKey(const Key('trip-create-close')));
      await tester.pumpAndSettle();
      expect(await repository.listTrips('create-form'), isEmpty);
    },
  );

  testWidgets('ended trip opens the latest record belonging to that trip', (
    tester,
  ) async {
    sqfliteFfiInit();
    final repository = await SqliteTripRepository.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    addTearDown(repository.close);
    const owner = 'record-preview';
    final other = await repository.createTrip(owner, '다른 여행');
    final ended = await repository.createPlannedTrip(
      owner,
      '지난 여행',
      TripPlan(
        startDate: DateTime(2025, 8, 20),
        endDate: DateTime(2025, 8, 22),
      ),
    );
    await repository.addItem(owner, ended.id, '충전기', 1, '');
    await repository.saveInspectionRecord(
      owner,
      ended.id,
      ChecklistStage.departure,
      'departure',
    );
    await repository.saveInspectionRecord(
      owner,
      ended.id,
      ChecklistStage.returning,
      'return',
    );
    await repository.addItem(owner, other.id, '우산', 1, '');
    await repository.saveInspectionRecord(
      owner,
      other.id,
      ChecklistStage.departure,
      'other',
    );
    final auth = FakeAuth()
      ..current = const AuthUser(id: owner, email: 'preview@example.test');
    addTearDown(auth.events.close);
    await tester.pumpWidget(
      ChaenggyeotshotApp(auth: auth, repository: repository),
    );
    await tester.pumpAndSettle();
    final action = find.text('마지막 점검 기록');
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.text('점검 기록 상세'), findsOneWidget);
    expect(find.text('복귀 점검 항목'), findsOneWidget);
    expect(find.text('우산'), findsNothing);
  });

  testWidgets('tab fade can be interrupted and respects reduced motion', (
    t,
  ) async {
    const pages = [Text('요약'), Text('여행'), Text('기록'), Text('도우미')];
    Future<void> show(int index, {bool reduced = false}) => t.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: TravelTabStack(index: index, pages: pages),
        ),
      ),
    );
    double opacity(String label) => t
        .widget<Opacity>(
          find
              .ancestor(of: find.text(label), matching: find.byType(Opacity))
              .first,
        )
        .opacity;
    await show(0);
    await show(1);
    await t.pump(const Duration(milliseconds: 60));
    final midway = opacity('여행');
    expect(midway, inExclusiveRange(0, 1));
    await show(3);
    expect(opacity('여행'), closeTo(midway, .001));
    await t.pumpAndSettle();
    expect(find.text('여행'), findsNothing);
    expect(find.text('도우미'), findsOneWidget);
    await show(2, reduced: true);
    expect(find.text('도우미'), findsNothing);
    expect(opacity('기록'), 1);
  });

  for (final chooseCity in [true, false]) {
    testWidgets(
      chooseCity
          ? 'distinguishes same-named cities inside the creation form'
          : 'lets the user save the typed destination when lookup fails',
      (tester) async {
        sqfliteFfiInit();
        final repository = await SqliteTripRepository.open(
          factory: databaseFactoryFfiNoIsolate,
          databasePath: inMemoryDatabasePath,
        );
        final controller = TripController(
          ownerId: 'planner',
          repository: repository,
        );
        addTearDown(repository.close);
        addTearDown(controller.dispose);
        final weather = _CreationWeather();
        WeatherPlace? confirmed;
        await tester.pumpWidget(
          AppShell(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showDialog<Trip>(
                    context: context,
                    builder: (_) => TripCreateDialog(
                      controller: controller,
                      onResumeStorage: () async {},
                      weatherService: weather,
                      onDestinationConfirmed: (place) => confirmed = place,
                    ),
                  ),
                  child: const Text('새 여행'),
                ),
              ),
            ),
          ),
        );
        Future<void> tap(Finder finder) async {
          await tester.ensureVisible(finder);
          await tester.tap(finder);
          await tester.pump();
        }

        await tap(find.text('새 여행'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(const Key('trip-name')), '주말 여행');
        final field = find.byKey(const Key('trip-destination'));
        final oldQuery = Completer<List<WeatherPlace>>();
        weather.pending['서울'] = oldQuery;
        await tester.enterText(field, '부');
        await tester.pump(const Duration(milliseconds: 120));
        await tester.enterText(field, '서울');
        expect(weather.destinations, isEmpty);
        await tester.pump(const Duration(milliseconds: 350));
        await tester.enterText(field, '부산');
        await tester.pump(const Duration(milliseconds: 350));
        final save = find.byKey(const Key('trip-create-save'));
        const overseas = WeatherPlace(
          id: 3,
          name: '부산',
          region: '다른 주',
          country: '미국',
          countryCode: 'US',
          latitude: 39,
          longitude: -103,
        );
        if (chooseCity) {
          weather.candidates.complete(const [_busan, overseas]);
        } else {
          weather.candidates.completeError(StateError('offline'));
        }
        await tester.pumpAndSettle();
        oldQuery.complete(const [_similarCity]);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('destination-option-2')), findsNothing);
        expect(await repository.listTrips('planner'), isEmpty);
        expect(weather.forecasts, isEmpty);
        if (chooseCity) {
          final input = tester.getRect(field);
          final list = tester.getRect(
            find.byKey(const Key('destination-results')),
          );
          expect(list.left, input.left);
          expect(list.right, input.right);
          expect(list.top - input.bottom, closeTo(4, 1));
          await tap(find.byKey(const Key('destination-option-3')));
          await tester.pumpAndSettle();
          await tap(find.byTooltip('닫기'));
          await tester.pumpAndSettle();
          expect(
            tester.widget<TextFormField>(field).controller!.text,
            overseas.label,
          );
          expect(find.byKey(const Key('destination-option-1')), findsNothing);
        } else {
          expect(find.text('여행지를 검색하지 못했어요.'), findsOneWidget);
          await tap(find.text('날씨 연결 없이 입력한 이름 사용'));
        }
        await tap(save);
        await tester.pumpAndSettle();
        expect(
          (await repository.listTrips('planner')).single.plan.destination,
          chooseCity ? overseas.label : '부산',
        );
        expect(confirmed, chooseCity ? overseas : isNull);
        expect(weather.destinations, ['서울', '부산']);
      },
    );
  }

  test(
    'countdown follows civil dates, including arrival and departure days',
    () {
      final plan = TripPlan(
        startDate: DateTime(2027, 1, 2),
        endDate: DateTime(2027, 1, 4),
      );
      expect(travelCountdown(plan, DateTime(2026, 12, 19, 23, 58)), 'D-14');
      expect(travelCountdown(plan, DateTime(2027, 1, 2)), 'D-DAY');
      expect(travelCountdown(plan, DateTime(2027, 1, 4)), '여행 중');
      expect(travelCountdown(plan, DateTime(2027, 1, 5)), '여행 종료');
      expect(travelCountdown(const TripPlan(), DateTime(2027)), isNull);
    },
  );

  testWidgets(
    'assistant without a trip offers creation without a fake forecast',
    (tester) async {
      sqfliteFfiInit();
      final repository = await SqliteTripRepository.open(
        factory: databaseFactoryFfiNoIsolate,
        databasePath: inMemoryDatabasePath,
      );
      final auth = FakeAuth()
        ..current = const AuthUser(id: 'first', email: 'first@example.test');
      addTearDown(() async {
        await auth.events.close();
        await repository.close();
      });
      await tester.pumpWidget(
        ChaenggyeotshotApp(auth: auth, repository: repository),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('travel-chat')));
      await tester.pumpAndSettle();
      expect(find.text('어떤 여행을 준비하고 있나요?'), findsOneWidget);
      expect(find.text('여행 만들기'), findsOneWidget);
      expect(find.text('추천 준비물'), findsNothing);
      expect(find.byKey(const Key('travel-assistant-ask')), findsNothing);
    },
  );

  testWidgets(
    'chat tab shows only the selected trip and works with AI offline',
    (tester) async {
      sqfliteFfiInit();
      final repository = await SqliteTripRepository.open(
        factory: databaseFactoryFfiNoIsolate,
        databasePath: inMemoryDatabasePath,
      );
      final auth = FakeAuth()
        ..current = const AuthUser(id: 'user', email: 'chat@example.test');
      addTearDown(() async {
        await auth.events.close();
        await repository.close();
      });
      final first = await repository.createTrip('user', '바다 여행');
      final second = await repository.createTrip('user', '산 여행');
      for (final trip in [first, second]) {
        await repository.saveChat(
          'user',
          trip.id,
          TravelChatTurn(
            id: 'turn-${trip.id}',
            question: '${trip.name}에 뭘 챙길까?',
            advice: TravelAssistantAdvice('${trip.name} 답변', const []),
          ),
          () => true,
        );
      }
      await tester.pumpWidget(
        ChaenggyeotshotApp(auth: auth, repository: repository),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('travel-chat')));
      await tester.pumpAndSettle();
      // Android consumes the bottom system padding as the keyboard starts.
      // Only the assistant viewport and the tab clip should follow it.
      final ratio = tester.view.devicePixelRatio;
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      tester.view.viewPadding = FakeViewPadding(bottom: 24 * ratio);
      tester.view.padding = tester.view.viewPadding;
      await tester.pumpAndSettle();
      final pages = tester.widget<TravelTabStack>(find.byType(TravelTabStack));
      final pane = find.byKey(const ValueKey('assistant-content'));
      final restored = tester.getRect(pane);
      final screen =
          tester.view.physicalSize.height / tester.view.devicePixelRatio;
      addTearDown(tester.view.resetViewInsets);
      for (final inset in [
        8.0,
        128.0,
        253.0,
        140.0,
        45.0,
        6.0,
        0.0,
        210.0,
        0.0,
      ]) {
        tester.view.padding = FakeViewPadding(
          bottom: (24 - inset).clamp(0.0, 24.0) * ratio,
        );
        tester.view.viewInsets = FakeViewPadding(
          bottom: inset * tester.view.devicePixelRatio,
        );
        // The first frame for each OS inset must already be anchored. A
        // pumpAndSettle here would hide a delayed or double keyboard gap.
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.widget(find.byType(TravelTabStack)), same(pages));
        final rect = tester.getRect(pane);
        expect(rect.top, closeTo(restored.top, .1));
        expect(
          rect.bottom,
          closeTo((screen - inset).clamp(0.0, restored.bottom), .1),
        );
      }
      for (final trip in [first, second]) {
        await tester.tap(find.byKey(const Key('choose-chat-trip')));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ListTile, trip.name));
        await tester.pumpAndSettle();
        expect(find.text('${trip.name} 답변'), findsOneWidget);
        expect(
          find.text('${trip.id == first.id ? second.name : first.name} 답변'),
          findsNothing,
        );
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('travel-dashboard')), findsOneWidget);
    },
  );

  testWidgets(
    'starts on preparation and keeps the trip library and records reachable',
    (tester) async {
      sqfliteFfiInit();
      final repository = await SqliteTripRepository.open(
        factory: databaseFactoryFfiNoIsolate,
        databasePath: inMemoryDatabasePath,
      );
      final auth = FakeAuth()
        ..current = const AuthUser(
          id: 'planner',
          email: 'planner@example.test',
        );
      addTearDown(() async {
        await auth.events.close();
        await repository.close();
      });
      await repository.createTrip('planner', '서울 여행');
      await tester.pumpWidget(
        ChaenggyeotshotApp(auth: auth, repository: repository),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        0,
      );
      expect(find.byKey(const Key('travel-dashboard')), findsOneWidget);
      expect(find.text('서울 여행'), findsWidgets);
      await tester.tap(find.byKey(const Key('travel-library')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('library-title')), findsOneWidget);
      await tester.tap(find.byKey(const Key('open-records')));
      await tester.pumpAndSettle();
      expect(find.text('아직 남겨둔 점검 기록이 없어요.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('history-filter-returning')));
      await tester.pumpAndSettle();
      final navBounds = tester.getRect(find.byType(NavigationBar));
      await tester.tap(find.byKey(const Key('travel-library')));
      await tester.pumpAndSettle();
      final trip = (await repository.listTrips('planner')).single;
      await repository.addItem('planner', trip.id, '여권', 1, '');
      final saved = await repository.saveInspectionRecord(
        'planner',
        trip.id,
        ChecklistStage.returning,
        'saved-while-away',
      );
      await tester.tap(find.byKey(const Key('travel-chat')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 45));
      await tester.tap(find.byKey(const Key('open-records')));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(NavigationBar)), navBounds);
      final returning = find.descendant(
        of: find.byKey(const Key('history-filter-returning')),
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.selected == true,
        ),
      );
      expect(returning, findsOneWidget);
      expect(find.byKey(Key('record-${saved.summary.id}')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('travel-dashboard')), findsOneWidget);
    },
  );

  testWidgets(
    'confirms the city before saving and loads weather without blocking the checklist',
    (tester) async {
      sqfliteFfiInit();
      final repository = await SqliteTripRepository.open(
        factory: databaseFactoryFfiNoIsolate,
        databasePath: inMemoryDatabasePath,
      );
      final auth = FakeAuth()
        ..current = const AuthUser(
          id: 'planner',
          email: 'planner@example.test',
        );
      addTearDown(() async {
        await auth.events.close();
        await repository.close();
      });
      final weather = _CreationWeather();
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pumpWidget(
        AppShell(
          home: TripWorkspace(
            user: auth.current!,
            auth: auth,
            repository: repository,
            weatherService: weather,
          ),
        ),
      );
      await tester.pumpAndSettle();

      Finder key(String name) => find.byKey(Key(name));
      Future<void> tap(Finder element) async {
        await tester.ensureVisible(element);
        await tester.pumpAndSettle();
        expect(element.hitTestable(), findsOneWidget);
        await tester.tap(element);
        await tester.pumpAndSettle();
      }

      await tap(key('create-trip'));
      expect(find.textContaining('Open-Meteo에 도시 이름을'), findsNothing);
      await tester.enterText(key('trip-name'), '겨울 여행');
      await tester.enterText(key('trip-destination'), '부산');
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('여행지 검색 중…'), findsOneWidget);
      weather.candidates.complete(const [_similarCity, _busan]);
      await tester.pumpAndSettle();
      await tap(key('destination-option-1'));
      await tap(find.byTooltip('닫기'));
      expect(find.text('여행지 검색'), findsOneWidget);
      await tap(key('trip-schedule'));
      final today = find
          .descendant(
            of: find.byType(CalendarDatePicker),
            matching: find.text('${DateTime.now().day}'),
          )
          .hitTestable();
      await tap(today);
      expect(
        tester.widget<FilledButton>(key('schedule-apply')).onPressed,
        isNull,
      );
      expect(await repository.listTrips('planner'), isEmpty);
      expect(weather.destinations, ['부산']);
      expect(weather.forecasts, isEmpty);
      await tap(today);
      await tap(key('schedule-apply'));
      expect(find.textContaining('당일'), findsOneWidget);
      expect(
        ModalRoute.of(tester.element(key('trip-name')))!.transitionDuration,
        Duration.zero,
      );
      expect(
        (tester.widget<CustomPaint>(key('trip-create-schedule-path')).painter!
                as JourneyRoutePainter)
            .visibleFraction,
        1,
      );
      await tap(key('trip-schedule'));
      await tap(find.text('날짜 지우기'));
      await tap(find.byTooltip('닫기'));
      expect(find.textContaining('당일'), findsOneWidget);
      expect(await repository.listTrips('planner'), isEmpty);
      await tap(key('trip-create-save'));
      final trip = (await repository.listTrips('planner')).single;
      expect(trip.plan.destination, _busan.label);
      expect(trip.plan.hasDates, isTrue);
      expect(trip.plan.startDateKey, trip.plan.endDateKey);
      expect(key('trip-back'), findsNothing);
      expect(key('travel-dashboard'), findsOneWidget);
      expect(weather.destinations, ['부산']);
      expect(weather.forecasts.map((p) => p.id), [_busan.id]);
      expect(find.text('오늘 출발 · 오늘 복귀'), findsOneWidget);
      expect(find.text('현지 21°C · 맑음'), findsOneWidget);
      final coverBounds = tester.getRect(key('summary-cover-${trip.id}'));
      final summary = find.byKey(const PageStorageKey('travel-tab-true'));
      final viewport = tester.getRect(summary);
      final packingShortcut = find.descendant(
        of: summary,
        matching: find.text('준비물'),
      );
      expect(coverBounds.topLeft, viewport.topLeft);
      expect(coverBounds.width, viewport.width);
      expect(find.text('점검 대상 없음').hitTestable(), findsOneWidget);
      expect(
        tester.getRect(key('travel-weather-surface')).bottom,
        lessThanOrEqualTo(viewport.bottom),
      );
      expect(
        tester.getBottomLeft(key('dashboard-schedule')).dy,
        lessThanOrEqualTo(tester.getTopLeft(key('travel-weather-surface')).dy),
      );
      expect(
        tester.getBottomLeft(key('travel-weather-surface')).dy,
        lessThanOrEqualTo(tester.getTopLeft(packingShortcut).dy),
      );
      expect(
        tester.getBottomLeft(packingShortcut).dy,
        lessThanOrEqualTo(tester.getTopLeft(key('dashboard-open-stage')).dy),
      );
      final capsule = key('travel-tab-capsule');
      expect(
        tester.getRect(capsule).contains(tester.getCenter(key('travel-home'))),
        isTrue,
      );
      final coverBottom = tester
          .getBottomLeft(key('summary-cover-${trip.id}'))
          .dy;
      expect(
        tester.getTopLeft(find.text('오늘 출발 · 오늘 복귀')).dy,
        greaterThan(coverBottom),
      );
      expect(
        tester.getTopLeft(find.text('현지 21°C · 맑음')).dy,
        greaterThan(tester.getBottomLeft(find.text('오늘 출발 · 오늘 복귀')).dy),
      );
      expect(find.text('어느 도시인지 선택해주세요.'), findsNothing);
      await tap(find.text('현지 21°C · 맑음'));
      final coatRow = find.widgetWithText(ListTile, '겉옷');
      expect(
        find.descendant(of: coatRow, matching: find.text('최저 3°C')),
        findsOneWidget,
      );
      Future<void> clearFromTabBar(Finder target) async {
        await Scrollable.ensureVisible(tester.element(target), alignment: .45);
        await tester.pump();
      }

      await clearFromTabBar(find.text('이 날씨에 뭘 챙길까요?'));
      await tap(find.text('이 날씨에 뭘 챙길까요?'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.getRect(capsule).contains(tester.getCenter(key('travel-chat'))),
        isTrue,
      );
      final navigation = tester.widget<NavigationBar>(
        find.byType(NavigationBar),
      );
      expect(
        navigation.destinations[navigation.selectedIndex].key,
        const Key('travel-chat'),
      );
      expect(find.text('${_busan.name} · 선택한 예보'), findsOneWidget);
      expect(find.textContaining('일별 예보'), findsOneWidget);
      expect(find.textContaining('3°C / '), findsOneWidget);
      expect(find.text('최저 3°C'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await clearFromTabBar(find.byTooltip('겉옷 추가'));
      await tap(find.byTooltip('겉옷 추가'));
      final packed = (await repository.listItems('planner', trip.id)).single;
      expect(
        (
          packed.name,
          packed.quantity,
          packed.departureChecked,
          packed.returnChecked,
        ),
        ('겉옷', 1, false, false),
      );
      expect(find.byTooltip('겉옷 추가'), findsNothing);
      await tap(key('travel-library'));
      await tap(key('travel-home'));
      expect(find.text('현지 21°C · 맑음'), findsOneWidget);
      expect(weather.forecasts, hasLength(1));

      // A new workspace has no in-memory forecast or selected city.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        AppShell(
          home: TripWorkspace(
            user: auth.current!,
            auth: auth,
            repository: repository,
            weatherService: weather,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('현지 21°C · 맑음'), findsOneWidget);
      expect(weather.forecasts.map((p) => p.id), [_busan.id, _busan.id]);
      expect(weather.destinations, ['부산']);
      await tap(key('dashboard-edit-plan'));
      await tester.enterText(key('trip-destination'), '경주');
      await tester.pump();
      await tap(find.text('날씨 연결 없이 입력한 이름 사용'));
      await tap(key('trip-create-save'));
      expect(
        (await repository.listTrips('planner')).single.plan.destination,
        '경주',
      );
      expect(find.text('경주'), findsOneWidget);
      expect(find.text('현지 21°C · 맑음'), findsNothing);
      expect(
        (await repository.listTrips('planner')).single.plan.weatherDisconnected,
        isTrue,
      );
      expect(weather.forecasts, hasLength(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'category folding, search and combined filters preserve both stage checks',
    (tester) async {
      sqfliteFfiInit();
      final repository = await SqliteTripRepository.open(
        factory: databaseFactoryFfiNoIsolate,
        databasePath: inMemoryDatabasePath,
      );
      const uid = 'planner';
      final auth = FakeAuth()
        ..current = const AuthUser(id: uid, email: 'planner@example.test');
      addTearDown(() async {
        await auth.events.close();
        await repository.close();
      });
      final trip = await repository.createTrip(uid, '서울 여행');
      final charger = await repository.addCategorizedItem(
        uid,
        trip.id,
        '충전기',
        1,
        'USB-C',
        PackingCategory.electronics,
        returnOnly: false,
      );
      await repository.addCategorizedItem(
        uid,
        trip.id,
        '외투',
        1,
        '',
        PackingCategory.clothing,
        returnOnly: false,
      );
      await repository.setDepartureChecked(uid, trip.id, charger.id, true);
      await tester.pumpWidget(
        ChaenggyeotshotApp(auth: auth, repository: repository),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        expect(target.hitTestable(), findsOneWidget);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap(find.byKey(Key('trip-card-${trip.id}')));
      await tap(find.byKey(const Key('category-electronics')));
      expect(find.text('충전기'), findsNothing);
      expect(find.text('미완료 1'), findsOneWidget);
      await tap(find.byKey(const Key('detail-menu')));
      await tap(find.byKey(const Key('checklist-search-open')));
      await tester.enterText(
        find.byKey(const Key('checklist-search')),
        'usb-c',
      );
      await tester.pumpAndSettle();
      expect(find.text('충전기'), findsOneWidget);
      expect(find.text('외투'), findsNothing);
      await tap(find.byTooltip('검색 닫기'));
      Finder byKey(String name) => find.byKey(Key(name));
      final electronics = byKey('filter-category-electronics');
      await tap(byKey('checklist-category-menu'));
      await tap(electronics);
      // A selected category stays readable even if its group was collapsed.
      expect(find.text('충전기'), findsOneWidget);
      expect(find.text('외투'), findsNothing);
      await tap(byKey('filter-incomplete'));
      expect(find.text('전자기기 0'), findsOneWidget);
      expect(find.text('전자기기에 미완료 준비물이 없어요.'), findsOneWidget);
      expect(find.text('미완료 1'), findsOneWidget);
      await tap(byKey('checklist-category-menu'));
      await tap(byKey('filter-category-all'));
      expect(find.text('외투'), findsOneWidget);
      expect(find.text('충전기'), findsNothing);
      await tap(byKey('checklist-category-menu'));
      await tap(byKey('filter-category-clothing'));
      await tap(byKey('filter-incomplete'));
      expect(find.text('외투'), findsOneWidget);
      expect(find.text('충전기'), findsNothing);
      await tap(byKey('stage-return'));
      await tap(byKey('filter-incomplete'));
      await tap(byKey('checklist-category-menu'));
      await tap(electronics);
      expect(find.text('전자기기 1'), findsOneWidget);
      expect(find.text('충전기'), findsOneWidget);
      final stored = (await repository.listItems(uid, trip.id)).first;
      expect((stored.departureChecked, stored.returnChecked), (true, false));
    },
  );

  testWidgets('editing an item immediately reclassifies the filtered list', (
    tester,
  ) async {
    sqfliteFfiInit();
    final repository = await SqliteTripRepository.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    const uid = 'planner';
    final auth = FakeAuth()
      ..current = const AuthUser(id: uid, email: 'planner@example.test');
    addTearDown(() async {
      await auth.events.close();
      await repository.close();
    });
    final trip = await repository.createTrip(uid, '분류 수정 여행');
    for (final name in ['충전기', '외투']) {
      await repository.addCategorizedItem(
        uid,
        trip.id,
        name,
        1,
        '',
        PackingCategory.clothing,
        returnOnly: false,
      );
    }
    final charger = (await repository.listItems(
      uid,
      trip.id,
    )).singleWhere((item) => item.name == '충전기');
    await repository.setReturnChecked(uid, trip.id, charger.id, true);
    await tester.pumpWidget(
      ChaenggyeotshotApp(auth: auth, repository: repository),
    );
    await tester.pumpAndSettle();
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    Finder key(String name) => find.byKey(Key(name));
    await tap(key('trip-card-${trip.id}'));
    await tap(key('filter-incomplete'));
    await tap(key('checklist-category-menu'));
    await tap(key('filter-category-clothing'));
    for (final action in ['취소', '저장']) {
      await tap(key('item-menu-${charger.id}'));
      await tap(find.text('수정'));
      await tap(key('item-category'));
      await tap(find.text('전자기기').last);
      await tap(
        key(action == '취소' ? 'packing-item-close' : 'packing-item-save'),
      );
      if (action == '취소') {
        expect(find.text('의류 2'), findsOneWidget);
        expect(find.text('충전기'), findsOneWidget);
        expect(key('filter-category-electronics'), findsNothing);
        await tap(key('checklist-category-menu'));
        await tap(key('filter-category-clothing'));
      }
    }
    expect(find.text('의류 1'), findsOneWidget);
    expect(find.text('충전기'), findsNothing);
    expect(find.text('외투'), findsOneWidget);
    await tap(key('checklist-category-menu'));
    await tap(key('filter-category-electronics'));
    expect(find.text('충전기'), findsOneWidget);
    expect(find.text('외투'), findsNothing);
    final saved = (await repository.listItems(
      uid,
      trip.id,
    )).singleWhere((item) => item.id == charger.id);
    expect(saved.category, PackingCategory.electronics);
    expect((saved.departureChecked, saved.returnChecked), (false, true));
    await tap(key('stage-return'));
    await tap(key('filter-incomplete'));
    await tap(key('checklist-category-menu'));
    await tap(key('filter-category-electronics'));
    expect(find.text('전자기기 0'), findsOneWidget);
    await tap(key('filter-incomplete'));
    expect(find.text('전자기기 1'), findsOneWidget);
  });
}

const _busan = WeatherPlace(
  id: 1,
  name: '부산광역시',
  region: '부산광역시',
  country: '대한민국',
  countryCode: 'KR',
  latitude: 35,
  longitude: 129,
);

const _similarCity = WeatherPlace(
  id: 2,
  name: '부산리',
  region: '다른 지역',
  country: '대한민국',
  countryCode: 'KR',
  latitude: 37,
  longitude: 128,
);

class _CreationWeather implements TravelWeatherService {
  final destinations = <String>[];
  final forecasts = <WeatherPlace>[];
  final candidates = Completer<List<WeatherPlace>>();
  final pending = <String, Completer<List<WeatherPlace>>>{};

  @override
  Future<List<WeatherPlace>> findPlaces(String destination) {
    destinations.add(destination);
    return (pending[destination] ?? candidates).future;
  }

  @override
  Future<TravelWeatherSnapshot> loadWeather(WeatherPlace place) async {
    forecasts.add(place);
    final date = DateTime.now().toIso8601String().substring(0, 10);
    return TravelWeatherSnapshot.fromJson(place, {
      'current': {
        'time': '${date}T08:45',
        'temperature_2m': 21,
        'weather_code': 0,
      },
      'daily': {
        'time': [date],
        'temperature_2m_min': [3],
      },
    });
  }
}
