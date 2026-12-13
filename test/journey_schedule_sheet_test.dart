import 'package:chaenggyeotshot/features/trips/journey_home.dart';
import 'package:chaenggyeotshot/features/trips/journey_style.dart'
    show JourneyCountryFlag, JourneySchedule, journeyDates, journeySheetColors;
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final plan = TripPlan(
    destination: 'London, United Kingdom',
    startDate: DateTime.utc(2026, 11, 29),
    endDate: DateTime(2026, 12, 18),
  );
  final cases = [
    (DateTime(2026, 11, 26, 23, 59), '출발까지 D-3'),
    (DateTime(2026, 11, 29), '오늘 출발'),
    (DateTime(2026, 12, 3), '여행 5일 차 · 복귀까지 15일'),
    (DateTime(2026, 12, 18, 23, 59), '오늘 복귀'),
    (DateTime(2026, 12, 19), '여행 종료'),
  ];
  testWidgets(
    'schedule keeps the charcoal edit action and omits the country flag',
    (tester) async {
      await _open(tester, plan, DateTime(2026, 12, 3), onEdit: () {});
      final sheet = find.byType(BottomSheet);
      expect(
        find.descendant(of: sheet, matching: find.byType(JourneyCountryFlag)),
        findsNothing,
      );

      final edit = find.ancestor(
        of: find.text('여행 정보 수정'),
        matching: find.byWidgetPredicate((widget) => widget is FilledButton),
      );
      final colors = journeySheetColors(
        Theme.of(tester.element(edit)).colorScheme,
      );
      final style = tester.widget<FilledButton>(edit).style!;
      expect(style.backgroundColor?.resolve({}), colors.primary);
      expect(style.foregroundColor?.resolve({}), colors.onPrimary);
    },
  );
  for (final (today, status) in cases) {
    testWidgets('shows calendar status $status', (tester) async {
      await _open(tester, plan, today);
      final sheet = find.byType(BottomSheet);
      Finder inside(String text) =>
          find.descendant(of: sheet, matching: find.text(text));
      expect(inside('런던 여행'), findsOneWidget);
      expect(inside('2026년 · 19박 20일 일정'), findsOneWidget);
      expect(inside('출발일'), findsOneWidget);
      expect(inside('복귀일'), findsOneWidget);
      expect(inside('11.29'), findsOneWidget);
      expect(inside('12.18'), findsOneWidget);
      expect(inside('일요일'), findsOneWidget);
      expect(inside('금요일'), findsOneWidget);
      expect(inside(status), findsOneWidget);
      expect(inside('0%'), findsNothing);
    });
  }

  test('calendar position uses the full range across leap day', () {
    final dates = TripPlan(
      startDate: DateTime.utc(2028, 2, 28, 22),
      endDate: DateTime(2028, 3, 2, 1),
    );
    final progress = JourneySchedule(dates, DateTime(2028, 2, 29, 23, 59));
    expect(progress.nights, 3);
    expect(progress.elapsedFraction, closeTo(1 / 3, .0001));
    expect(progress.status, '여행 2일 차');
    expect(JourneySchedule(dates, DateTime(2028, 3, 2)).elapsedFraction, 1);
  });

  testWidgets(
    'tapping the dates opens the same sheet and the handle closes it',
    (tester) async {
      await _open(tester, plan, DateTime(2026, 12, 3), tapDates: true);
      final sheet = find.byType(BottomSheet);
      expect(find.text('2026년 · 19박 20일 일정'), findsOneWidget);
      final top = tester.getTopLeft(sheet);
      final centerX = tester.getCenter(sheet).dx;
      await tester.dragFrom(Offset(centerX, top.dy + 16), const Offset(0, 300));
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(find.byKey(const Key('dashboard-schedule')), findsOneWidget);
    },
  );

  testWidgets('same-day and missing dates keep the edit path available', (
    tester,
  ) async {
    final today = DateTime(2026, 12, 3);
    var edits = 0;
    await _open(
      tester,
      TripPlan(startDate: today, endDate: today),
      today,
      onEdit: () => edits++,
    );
    expect(find.text('2026년 · 당일 일정'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('오늘 출발 · 오늘 복귀'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('여행 정보 수정'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(edits, 1);
    await _open(tester, const TripPlan(), today, onEdit: () => edits++);
    expect(find.text('아직 등록한 일정이 없어요.'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(edits, 1);
  });

  testWidgets('cross-year dates fit a small screen with large text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 600);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _open(
      tester,
      TripPlan(
        startDate: DateTime.utc(2026, 12, 30),
        endDate: DateTime(2027, 1, 2),
      ),
      DateTime(2027, 1, 1, 23, 59),
      name: '친구들과 함께 한 해를 마무리하고 새해를 시작하는 겨울 여행',
      onEdit: () {},
    );
    final sheet = find.byType(BottomSheet);
    expect(find.text('2026–2027년 · 3박 4일 일정'), findsOneWidget);
    expect(find.text('2026년'), findsOneWidget);
    expect(find.text('2027년'), findsOneWidget);
    expect(find.text('여행 3일 차 · 복귀까지 1일'), findsOneWidget);
    await tester.ensureVisible(find.text('여행 정보 수정'));
    expect(find.text('여행 정보 수정').hitTestable(), findsOneWidget);
    await tester.tapAt(const Offset(160, 40));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _open(
  WidgetTester tester,
  TripPlan plan,
  DateTime today, {
  String name = '런던 여행',
  VoidCallback? onEdit,
  bool tapDates = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('ko'),
      supportedLocales: const [Locale('ko')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(
        body: SingleChildScrollView(
          child: JourneyHome(
            trip: Trip(id: 1, name: name, plan: plan, itemCount: 6),
            menu: null,
            initialStage: ChecklistStage.departure,
            today: today,
            dates: tapDates ? journeyDates(plan) : null,
            onOpen: null,
            onOpenList: null,
            onSchedule: onEdit,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final entry = tapDates
      ? find.byKey(const Key('dashboard-schedule'))
      : find.text('일정');
  await tester.ensureVisible(entry);
  await tester.tap(entry);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}
