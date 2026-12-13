import 'package:chaenggyeotshot/features/travel_tools/travel_weather_service.dart';
import 'package:chaenggyeotshot/features/trips/journey_home.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('legacy destination labels resolve offline without guessing a country from a city', () {
    expect(journeyDestination(const TripPlan(destination: '서울특별시, 대한민국')), (
      '대한민국 서울',
      'KR',
    ));
    expect(
      journeyDestination(const TripPlan(destination: 'Osaka, Osaka, Japan')),
      ('Japan Osaka', 'JP'),
    );
    expect(journeyDestination(const TripPlan(destination: 'Paris')), (
      'Paris',
      '',
    ));
  });
  testWidgets(
    'home uses saved country and departure checks, and opens each shortcut independently',
    (tester) async {
      const plan = TripPlan(
        destination: '부산',
        weatherPlace: WeatherPlace(
          id: 1,
          name: '부산',
          region: '',
          country: '대한민국',
          countryCode: 'KR',
          latitude: 35,
          longitude: 129,
        ),
      );
      final visits = <ChecklistStage>[];
      final listVisits = <ChecklistStage>[];
      var records = 0;
      Future<void> render(
        int count, [
        ChecklistStage stage = ChecklistStage.departure,
      ]) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: JourneyHome(
                trip: Trip(
                  id: 1,
                  name: '바다 여행',
                  plan: plan,
                  itemCount: 5,
                  departureItemCount: 4,
                  completedCount: count,
                  returnCompletedCount: 3,
                ),
                menu: null,
                initialStage: stage,
                today: DateTime(2026, 12, 3),
                dates: null,
                onOpen: visits.add,
                onOpenList: listVisits.add,
                onRecords: () => records++,
                onSchedule: null,
              ),
            ),
          ),
        ),
      );
      await render(1);
      await tester.pumpAndSettle();
      expect(find.text('대한민국 부산'), findsOneWidget);
      expect(
        find.image(const AssetImage('assets/country_flags/kr.png')),
        findsOneWidget,
      );
      expect(find.text('25%'), findsOneWidget);
      expect(find.text('바다 여행'), findsOneWidget);
      expect(find.byIcon(Icons.checklist_rounded), findsOneWidget);
      await tester.ensureVisible(find.text('준비물'));
      await tester.tap(find.text('준비물'));
      await tester.tap(find.text('기록'));
      expect(records, 1);
      await tester.ensureVisible(find.text('출발 준비'));
      await tester.tap(find.text('출발 준비'));
      expect(visits, [ChecklistStage.departure]);
      await render(1, ChecklistStage.returning);
      await tester.pumpAndSettle();
      for (final label in ['복귀', '준비물', '일정']) {
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }
      expect(visits, [ChecklistStage.departure, ChecklistStage.returning]);
      expect(listVisits, [ChecklistStage.departure, ChecklistStage.returning]);
      expect(find.text('아직 등록한 일정이 없어요.'), findsOneWidget);
      Navigator.of(tester.element(find.text('아직 등록한 일정이 없어요.'))).pop();
      await tester.pumpAndSettle();
      await render(4);
      await tester.pumpAndSettle();
      expect(find.text('100%'), findsOneWidget);
      expect(find.text('출발 준비'), findsOneWidget);
      await tester.ensureVisible(find.text('준비물'));
      await tester.tap(find.text('준비물'));
      expect(listVisits.last, ChecklistStage.returning);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('calendar status routes to the real stage across a leap day', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final visits = <ChecklistStage>[];
    var latestRecords = 0;
    final plan = TripPlan(
      startDate: DateTime.utc(2028, 2, 27),
      endDate: DateTime(2028, 3, 2),
    );
    final cases = [
      (
        DateTime(2028, 2, 24, 23, 59),
        '출발까지 D-3',
        '아직 챙기지 않은 준비물 2개',
        '출발 준비',
        ChecklistStage.departure,
      ),
      (
        DateTime(2028, 2, 27),
        '오늘 출발',
        '아직 챙기지 않은 준비물 2개',
        '출발 준비',
        ChecklistStage.departure,
      ),
      (
        DateTime(2028, 2, 29),
        '여행 3일 차',
        '복귀까지 2일',
        '출발 준비',
        ChecklistStage.departure,
      ),
      (
        DateTime(2028, 3, 1),
        '여행 4일 차',
        '내일 복귀',
        '복귀 준비',
        ChecklistStage.returning,
      ),
      (
        DateTime(2028, 3, 2, 23, 59),
        '오늘 복귀',
        '복귀 미확인 4개',
        '복귀 준비',
        ChecklistStage.returning,
      ),
      (
        DateTime(2028, 3, 3),
        '여행 종료',
        '마지막 점검 기록',
        '최종 복귀 점검',
        ChecklistStage.returning,
      ),
    ];
    Future<void> render(
      DateTime now, {
      bool empty = false,
      TripPlan? schedule,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: JourneyHome(
                trip: Trip(
                  id: 1,
                  name: '긴 이름의 순천 여행',
                  plan: schedule ?? plan,
                  departureItemCount: empty ? 0 : 4,
                  completedCount: empty ? 0 : 2,
                  returnItemCount: empty ? 0 : 5,
                  returnCompletedCount: empty ? 0 : 1,
                ),
                today: now,
                menu: null,
                dates: '02.27 – 03.02',
                initialStage: ChecklistStage.departure,
                onOpen: visits.add,
                onOpenList: visits.add,
                onSchedule: null,
                onLatestRecord: () => latestRecords++,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final (today, status, detail, title, stage) in cases) {
      await render(today);
      expect(find.text(status), findsOneWidget);
      expect(find.text(detail), findsOneWidget);
      expect(
        find.text(stage == ChecklistStage.departure ? '50%' : '20%'),
        findsOneWidget,
      );
      final entry = find.text(title);
      await tester.ensureVisible(entry);
      await tester.tap(entry);
      expect(visits.last, stage);
      expect(tester.takeException(), isNull);
    }
    expect(find.text('출발 미확인 2개 · 복귀 미확인 4개'), findsOneWidget);
    await tester.ensureVisible(find.text('마지막 점검 기록'));
    await tester.tap(find.text('마지막 점검 기록'));
    expect(latestRecords, 1);
    await render(DateTime(2028, 3, 2), empty: true);
    expect(find.text('점검 대상 없음'), findsOneWidget);
    expect(find.text('복귀 점검 대상이 없어요'), findsOneWidget);
    expect(find.text('0%'), findsNothing);
    await render(
      DateTime(2028, 3, 2),
      schedule: TripPlan(
        startDate: DateTime(2028, 3, 2),
        endDate: DateTime.utc(2028, 3, 2),
      ),
    );
    expect(find.text('오늘 출발 · 오늘 복귀'), findsOneWidget);
  });
}
