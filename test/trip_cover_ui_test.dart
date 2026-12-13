import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/travel_tools/travel_weather_service.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/trips/journey_cover_widgets.dart';
import 'package:chaenggyeotshot/features/trips/packing_tab_widgets.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:chaenggyeotshot/features/trips/trip_cover_data.dart';
import 'package:chaenggyeotshot/features/trips/trip_card_menu.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'auth_ui_test.dart' show FakeAuth;

Finder keyed(String key) => find.byKey(ValueKey(key));

Finder summaryShortcut(String label) => find.descendant(
  of: find.byKey(const PageStorageKey('travel-tab-true')),
  matching: find.text(label),
);

PackingProgress packingProgress(WidgetTester tester) =>
    tester.widget<PackingProgress>(
      find.byWidgetPredicate(
        (widget) => widget is PackingProgress && !widget.compact,
      ),
    );

void main() {
  const uid = 'cover-test';
  late SqliteTripRepository db;
  late FakeAuth auth;

  setUpAll(sqfliteFfiInit);
  setUp(() async {
    db = await SqliteTripRepository.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    auth = FakeAuth()
      ..current = const AuthUser(id: uid, email: 'cover@example.test');
  });
  tearDown(() async {
    await auth.events.close();
    await db.close();
  });

  Future<void> start(
    WidgetTester t, {
    Size size = const Size(390, 844),
    double scale = 1,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(ChaenggyeotshotApp(auth: auth, repository: db));
    await t.pumpAndSettle();
    await t.tap(keyed('travel-library'));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder finder) async {
    expect(finder.hitTestable(), findsOneWidget);
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  test('requests English using only the selected place ID', () async {
    final service = OpenMeteoWeatherService(
      fetchJson: (uri) async {
        expect(uri.path, '/v1/get');
        expect(uri.queryParameters, {'language': 'en', 'id': '2643743'});
        return {'id': 2643743, 'name': 'London'};
      },
    );
    expect(await service.englishPlaceName(2643743), 'London');
  });

  testWidgets(
    'English city on the cover preserves the entered trip title and destination',
    (t) async {
      const plan = TripPlan(destination: '런던, 잉글랜드, 영국');
      final trip = await db.createPlannedTrip(uid, '런던 주말', plan);
      await start(t);
      final card = keyed('trip-card-${trip.id}');
      expect(
        find.descendant(of: card, matching: find.text('London')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('런던 주말')),
        findsOneWidget,
      );
      expect(
        (await db.listTrips(uid)).single.plan.destination,
        plan.destination,
      );
      await tap(t, card);
      expect(
        t.getCenter(keyed('stage-return')).dy,
        greaterThan(t.getBottomLeft(find.text('런던 주말').hitTestable()).dy),
      );
      expect(
        t.getCenter(keyed('stage-return')).dy,
        closeTo(t.getCenter(keyed('stage-departure')).dy, 1),
      );
    },
  );

  testWidgets(
    'home list shortcut opens the items directly without photo services',
    (t) async {
      final trip = await db.createTrip(uid, '목록 여행');
      await db.addItem(uid, trip.id, '상비약', 1, '');
      await start(t);
      await tap(t, keyed('travel-home'));
      await tap(t, summaryShortcut('준비물'));
      expect(keyed('packing-choose-trip'), findsOneWidget);
      expect(packingProgress(t).stage, ChecklistStage.departure);
      expect(find.text('상비약').hitTestable(), findsOneWidget);
      expect(keyed('checklist-${trip.id}-packing'), findsOneWidget);
      expect(find.text('여행 표지 고르기'), findsNothing);
      expect(find.byType(BottomSheet), findsNothing);
      await tap(t, keyed('travel-home'));
      expect(summaryShortcut('준비물'), findsOneWidget);
    },
  );

  testWidgets('an empty library still opens a first trip after saving', (
    t,
  ) async {
    await start(t);
    expect(find.textContaining('아직 여행이 없어요'), findsOneWidget);
    expect(keyed('trip-carousel'), findsNothing);
    expect(keyed('continue-trip'), findsNothing);
    await tap(t, keyed('create-trip'));
    await t.enterText(find.byType(TextFormField).first, '동해 여행');
    await t.pumpAndSettle();
    await tap(t, keyed('trip-create-save'));
    final trip = (await db.listTrips(uid)).single;
    expect(trip.name, '동해 여행');
    expect(keyed('travel-dashboard'), findsOneWidget);
    expect(find.text('출발 체크리스트'), findsNothing);
    await tap(t, keyed('trip-card-${trip.id}'));
    expect(keyed('trip-cover-header-${trip.id}'), findsOneWidget);
    expect(find.text('출발 체크리스트'), findsOneWidget);
  });

  testWidgets('chosen cover follows the trip from home through both stages', (
    t,
  ) async {
    final asset = await rootBundle.load('assets/trip_covers/dusk-coast.jpg');
    final bytes = asset.buffer.asUint8List(
      asset.offsetInBytes,
      asset.lengthInBytes,
    );
    final trip = await db.createPlannedTrip(
      uid,
      '선택한 표지',
      TripPlan(
        destination: '런던, 잉글랜드, 영국',
        newCover: TripCoverData(bytes, credit: '작가와 출처'),
      ),
    );
    await start(t);
    MemoryImage checkImage(Finder parent) {
      final images = t
          .widgetList<Image>(
            find.descendant(
              of: parent,
              matching: find.byWidgetPredicate(
                (w) => w is Image && w.image is MemoryImage,
              ),
            ),
          )
          .map((image) => image.image as MemoryImage)
          .toList();
      expect(images, isNotEmpty);
      for (final image in images) {
        expect(image.bytes, orderedEquals(bytes));
      }
      return images.first;
    }

    final card = keyed('trip-card-${trip.id}');
    final header = find.byType(PackingTabHeader);
    final homeCover = checkImage(card);
    await tap(t, keyed('travel-home'));
    final summaryBackdrop = find.descendant(
      of: find.byKey(const PageStorageKey('travel-tab-true')),
      matching: find.byType(JourneyCoverBackdrop),
    );
    expect(checkImage(summaryBackdrop), homeCover);
    expect(find.byTooltip('표지 사진 출처'), findsNothing);
    await t.tap(keyed('dashboard-open-stage'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 80));
    final transition = find.byType(PackingTabTransitionCover);
    checkImage(transition);
    await t.pumpAndSettle();
    expect(checkImage(header), homeCover);
    expect(transition, findsNothing);
    final headerBounds = t.getRect(header);
    expect(packingProgress(t).stage, ChecklistStage.departure);
    await tap(t, keyed('packing-stage-returning'));
    expect(packingProgress(t).stage, ChecklistStage.returning);
    checkImage(header);
    expect(t.getRect(header), headerBounds);
    expect(find.byTooltip('표지 사진 출처'), findsNothing);
    expect(
      find.descendant(
        of: keyed('packing-choose-trip'),
        matching: find.text(trip.name),
      ),
      findsOneWidget,
    );
    await tap(t, keyed('open-records'));
    expect(find.byTooltip('표지 사진 출처'), findsNothing);
    final account = t.widget<IconButton>(keyed('account-menu'));
    expect(account.style!.backgroundColor!.resolve({}), Colors.transparent);
    expect(account.style!.foregroundColor!.resolve({}), Colors.white);
    expect((await db.listTrips(uid)).single.coverCredit, '작가와 출처');
  });

  testWidgets('one trip uses an inset portrait cover and reuses its art', (
    t,
  ) async {
    final trip = await db.createTrip(uid, '바닷가 여행');
    await start(t);
    final cover = keyed('trip-card-${trip.id}');
    expect(keyed('trip-carousel'), findsNothing);
    final bounds = t.getRect(cover);
    expect(bounds.left, closeTo(20, 2));
    expect(bounds.right, closeTo(370, 2));
    final homeImage = t.widget<Image>(
      find.descendant(of: cover, matching: find.byType(Image)),
    );
    await tap(t, cover);
    final header = keyed('trip-cover-header-${trip.id}');
    final headerImage = t.widget<Image>(
      find.descendant(of: header, matching: find.byType(Image)),
    );
    expect(headerImage.image, homeImage.image);
    expect(t.getSize(header).height, lessThan(bounds.height));
    final backdrop = find.descendant(
      of: keyed('checklist-cover-blur'),
      matching: find.byType(Image),
    );
    expect(t.widget<Image>(backdrop).image, homeImage.image);
    expect(t.getSize(backdrop).height, greaterThan(t.getSize(header).height));
  });

  testWidgets(
    'a swipe changes the visible cover and the continue destination',
    (t) async {
      final first = await db.createTrip(uid, '해변 여행');
      final second = await db.createTrip(uid, '숲길 여행');
      await db.addItem(uid, second.id, '둘째 여행 물병', 1, '');
      await start(t);
      await tap(t, keyed('travel-home'));
      await tap(t, keyed('dashboard-switch-trip'));
      await tap(t, find.widgetWithText(ListTile, first.name));
      await tap(t, keyed('travel-library'));
      final firstBounds = t.getRect(keyed('trip-card-${first.id}'));
      final viewport = t.getRect(keyed('trip-carousel'));
      expect(firstBounds.width, lessThan(viewport.width));
      expect(firstBounds.center.dx, closeTo(viewport.center.dx, 1));
      final nextBounds = t.getRect(keyed('trip-card-${second.id}'));
      expect(nextBounds.left, lessThan(viewport.right));
      expect(nextBounds.right, greaterThan(viewport.right));
      await t.fling(keyed('trip-carousel'), const Offset(-280, 0), 1100);
      await t.pumpAndSettle();
      await tap(t, keyed('travel-home'));
      expect(keyed('trip-card-${second.id}'), findsOneWidget);
      expect(keyed('summary-cover-${second.id}'), findsOneWidget);
      expect(keyed('summary-cover-${first.id}'), findsNothing);
      expect(keyed('trip-card-${first.id}'), findsNothing);
      await tap(t, keyed('travel-library'));
      final continueRow = keyed('continue-trip');
      expect(
        find.descendant(
          of: continueRow,
          matching: find.textContaining('숲길 여행', findRichText: true),
        ),
        findsOneWidget,
      );
      await tap(t, continueRow);
      expect(keyed('checklist-${second.id}-packing'), findsOneWidget);
      expect(find.text('둘째 여행 물병'), findsOneWidget);
      await tap(t, keyed('travel-library'));
      await tap(t, keyed('trip-card-${second.id}'));
      expect(keyed('trip-cover-header-${second.id}'), findsOneWidget);
    },
  );

  testWidgets('arrows and swipes wrap and resume the selected trip', (t) async {
    final trips = [
      for (var i = 1; i <= 6; i++) await db.createTrip(uid, '여행 $i'),
    ];
    await start(t);
    await tap(t, keyed('travel-home'));
    await tap(t, keyed('dashboard-switch-trip'));
    await tap(t, find.widgetWithText(ListTile, trips.first.name));
    await tap(t, keyed('travel-library'));
    void check(int index) {
      expect(find.text('${index + 1} / 6'), findsOneWidget);
      expect(
        find.descendant(
          of: keyed('continue-trip'),
          matching: find.textContaining(trips[index].name, findRichText: true),
        ),
        findsOneWidget,
      );
    }

    check(0);
    await tap(t, find.byTooltip('이전 여행 표지'));
    check(5);
    await tap(t, find.byTooltip('다음 여행 표지'));
    check(0);
    await t.fling(keyed('trip-carousel'), const Offset(280, 0), 1100);
    await t.pumpAndSettle();
    check(5);
    await t.fling(keyed('trip-carousel'), const Offset(-280, 0), 1100);
    await t.pumpAndSettle();
    check(0);
    await tap(t, keyed('continue-trip'));
    expect(keyed('checklist-${trips.first.id}-packing'), findsOneWidget);
  });

  testWidgets('edit from the library keeps save above the keyboard', (t) async {
    final trip = await db.createTrip(uid, '원래 이름');
    await start(t, size: const Size(320, 650), scale: 1.6);
    await tap(t, keyed('trip-menu-${trip.id}'));
    await tap(t, find.text('여행 정보 수정'));
    expect(find.text('여행 정보 수정'), findsOneWidget);
    final name = keyed('trip-name');
    await t.ensureVisible(name);
    await t.enterText(name, '바꾼 이름');
    t.view.viewInsets = const FakeViewPadding(bottom: 240);
    addTearDown(t.view.resetViewInsets);
    await t.pumpAndSettle();
    final save = keyed('trip-create-save');
    expect(t.getBottomLeft(save).dy, lessThanOrEqualTo(410));
    await tap(t, save);
    expect((await db.listTrips(uid)).single.name, '바꾼 이름');
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'the library menu anchors below the card button and shields the card',
    (t) async {
      final trip = await db.createTrip(uid, '메뉴 확인 여행');
      await start(t, size: const Size(320, 650), scale: 1.6);
      final trigger = keyed('trip-menu-${trip.id}');
      final anchor = t.getRect(trigger);
      final card = keyed('trip-card-${trip.id}');
      final cardRect = t.getRect(card);
      await tap(t, trigger);
      final menu = keyed('trip-card-actions');
      expect(menu, findsOneWidget);
      final barriers = t.widgetList<ModalBarrier>(find.byType(ModalBarrier));
      expect(barriers.every((barrier) => barrier.color == null), isTrue);
      final panel = t.getRect(menu);
      expect(panel.top, greaterThanOrEqualTo(anchor.bottom));
      expect(panel.right, closeTo(anchor.right, 1));
      expect(t.getRect(card), cardRect);
      expect(t.getSize(find.text('여행 삭제')).height, greaterThan(0));
      final cardOutsideMenu = cardRect.topLeft + const Offset(20, 20);
      expect(panel.contains(cardOutsideMenu), isFalse);
      await t.tapAt(cardOutsideMenu);
      await t.pumpAndSettle();
      expect(menu, findsNothing);
      expect(card, findsOneWidget);
      expect(t.getRect(card), cardRect);
      await tap(t, trigger);
      await t.tapAt(anchor.center);
      await t.pumpAndSettle();
      expect(menu, findsNothing);
      await tap(t, trigger);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(menu, findsNothing);
      await t.tapAt(anchor.center);
      await t.pump(const Duration(milliseconds: 20));
      await t.tapAt(anchor.center);
      await t.pumpAndSettle();
      expect(menu, findsNothing);
      expect((await db.listTrips(uid)).single.id, trip.id);
    },
  );

  testWidgets('share and deletion confirmation use the swiped-to travel card', (
    t,
  ) async {
    final first = await db.createTrip(uid, '첫 여행');
    final second = await db.createTrip(uid, '두 번째 여행');
    await db.addItem(uid, first.id, '우산', 1, '');
    await db.addItem(uid, second.id, '수건', 2, '');
    await start(t);
    final next = find.byTooltip('다음 여행 표지');
    await tap(t, next);
    final target = keyed('trip-card-${first.id}').hitTestable();
    expect(target, findsOneWidget);
    final trigger = find.descendant(
      of: target,
      matching: keyed('trip-menu-${first.id}'),
    );
    await tap(t, trigger);
    await tap(t, find.text('체크리스트 공유').hitTestable());
    expect(keyed('trip-card-actions'), findsNothing);
    await tap(t, find.text('복사용 링크 보내기'));
    expect(find.text('우산 · 1개'), findsOneWidget);
    expect(find.text('수건 · 2개'), findsNothing);
    await tap(t, find.text('취소'));
    await tap(t, trigger);
    await tap(t, find.text('여행 삭제'));
    expect(keyed('trip-card-actions'), findsNothing);
    expect(find.textContaining(first.name), findsWidgets);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining(first.name),
      ),
      findsOneWidget,
    );
    await tap(t, find.text('취소'));
    expect(target, findsOneWidget);
    expect(
      (await db.listTrips(uid)).map((trip) => trip.id),
      containsAll([first.id, second.id]),
    );
  });

  testWidgets(
    'menu flips above in tight space and closes on selection changes',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(400, 260);
      t.view.viewPadding = const FakeViewPadding(left: 20, bottom: 24);
      t.platformDispatcher.textScaleFactorTestValue = 2.2;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final selection = ValueNotifier(1);
      addTearDown(selection.dispose);
      const trigger = Key('last-available-anchor');
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<int>(
              valueListenable: selection,
              builder: (_, id, _) => Align(
                alignment: Alignment.bottomRight,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 28),
                  child: TripCardMenu(
                    key: trigger,
                    tripName: '시안 여행',
                    editLabel: '여행 정보 수정',
                    selectedTripId: id,
                    active: true,
                    onSelected: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tap(t, find.byKey(trigger));
      final menu = keyed('trip-card-actions');
      expect(
        t.getRect(menu).bottom,
        lessThan(t.getRect(find.byKey(trigger)).top),
      );
      t.view.physicalSize = const Size(260, 190);
      await t.pumpAndSettle();
      final panel = t.getRect(menu);
      expect(panel.left, greaterThanOrEqualTo(28));
      expect(panel.right, lessThanOrEqualTo(252));
      expect(panel.top, greaterThanOrEqualTo(8));
      selection.value = 2;
      await t.pumpAndSettle();
      expect(menu, findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('identically named trips keep the selected ID in both tabs', (
    t,
  ) async {
    final a = await db.createPlannedTrip(
      uid,
      '주말 여행',
      const TripPlan(destination: '제주'),
    );
    final b = await db.createPlannedTrip(
      uid,
      '주말 여행',
      const TripPlan(destination: '부산'),
    );
    await start(t);
    await tap(t, keyed('travel-home'));
    await tap(t, keyed('dashboard-switch-trip'));
    await tap(t, find.widgetWithText(ListTile, '부산'));
    await tap(t, keyed('travel-library'));
    expect(find.text('2 / 2'), findsOneWidget);
    await t.fling(keyed('trip-carousel'), const Offset(280, 0), 1100);
    await t.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    await tap(t, keyed('travel-home'));
    expect(keyed('trip-card-${a.id}'), findsOneWidget);
    expect(keyed('trip-card-${b.id}'), findsNothing);
  });

  testWidgets('continue opens the actual visited stage with saved counts', (
    t,
  ) async {
    final trip = await db.createTrip(uid, '주말 여행');
    final charger = await db.addItem(uid, trip.id, '충전기', 1, '');
    final towel = await db.addItem(uid, trip.id, '수건', 1, '');
    final gift = await db.addReturnItem(uid, trip.id, '선물', 1, '');
    await db.setDepartureChecked(uid, trip.id, charger.id, true);
    await db.setReturnTarget(uid, trip.id, towel.id, false);
    await db.setReturnChecked(uid, trip.id, gift.id, true);
    await start(t);
    expect(
      find.textContaining('출발 준비물 1개 남음', findRichText: true),
      findsOneWidget,
    );
    await tap(t, keyed('trip-card-${trip.id}'));
    expect(find.text('미완료 1'), findsOneWidget);
    await tap(t, keyed('stage-return'));
    expect(find.text('미완료 1'), findsOneWidget);
    expect(t.widget<Material>(keyed('item-row-${charger.id}')).color?.a, 1.0);
    expect(t.widget<Checkbox>(keyed('check-${charger.id}')).value, isFalse);
    expect(t.widget<Checkbox>(keyed('check-${gift.id}')).value, isTrue);
    expect(find.text('수건'), findsNothing);
    await tap(t, keyed('filter-incomplete'));
    expect(find.text('선물'), findsNothing);
    await tap(t, keyed('check-${charger.id}'));
    expect(find.text('미완료 0'), findsOneWidget);
    expect(keyed('check-${charger.id}'), findsNothing);
    await tap(t, keyed('trip-back'));
    expect(
      find.textContaining('복귀 준비물 확인 완료', findRichText: true),
      findsOneWidget,
    );
    await tap(t, keyed('continue-trip'));
    expect(packingProgress(t).stage, ChecklistStage.returning);
    expect(packingProgress(t).completed, 2);
    expect(packingProgress(t).total, 2);
    expect(t.widget<Checkbox>(keyed('check-${charger.id}')).value, isTrue);
    await tap(t, keyed('packing-stage-departure'));
    expect(packingProgress(t).stage, ChecklistStage.departure);
    expect(packingProgress(t).completed, 1);
    expect(packingProgress(t).total, 2);
    expect(t.widget<Checkbox>(keyed('check-${towel.id}')).value, isFalse);
    final items = await db.listItems(uid, trip.id);
    expect(
      items.firstWhere((item) => item.id == charger.id).departureChecked,
      isTrue,
    );
    expect(
      items.firstWhere((item) => item.id == towel.id).departureChecked,
      isFalse,
    );
  });

  for (final (startDay, endDay, expected, returning) in [
    (2, 4, '출발 준비 이어가기', false),
    (-2, 3, '출발 준비 이어가기', false),
    (-2, 1, '복귀 점검하기', true),
    (-2, 0, '복귀 점검하기', true),
    (-4, -2, '복귀 점검하기', true),
  ]) {
    testWidgets('dated library action routes correctly for $startDay/$endDay', (
      t,
    ) async {
      final today = DateTime.now();
      DateTime day(int offset) =>
          DateTime(today.year, today.month, today.day + offset);
      final trip = await db.createPlannedTrip(
        uid,
        '날짜 있는 여행',
        TripPlan(startDate: day(startDay), endDate: day(endDay)),
      );
      await db.addItem(uid, trip.id, '상비약', 1, '');
      await start(t);
      expect(find.text(expected), findsOneWidget);
      final detail = returning ? '복귀 준비물 1개 남음' : '출발 준비물 1개 남음';
      expect(find.textContaining(detail, findRichText: true), findsOneWidget);
      if (returning) {
        expect(
          find.textContaining('출발 미확인 1개', findRichText: true),
          findsOneWidget,
        );
      }
      await tap(t, keyed('continue-trip'));
      expect(keyed('checklist-${trip.id}-packing'), findsOneWidget);
      expect(
        packingProgress(t).stage,
        returning ? ChecklistStage.returning : ChecklistStage.departure,
      );
      expect(find.text('상비약'), findsOneWidget);
    });
  }

  testWidgets('an ended trip uses its own record after both checks are done', (
    t,
  ) async {
    final trip = await db.createPlannedTrip(
      uid,
      '끝난 여행',
      TripPlan(startDate: DateTime(2025, 1, 1), endDate: DateTime(2025, 1, 2)),
    );
    final item = await db.addItem(uid, trip.id, '여행 우산', 1, '');
    await db.setReturnChecked(uid, trip.id, item.id, true);
    await db.saveInspectionRecord(
      uid,
      trip.id,
      ChecklistStage.returning,
      'saved',
    );
    await start(t);
    expect(find.text('출발 준비 이어가기'), findsOneWidget);
    expect(find.text('여행 기록 보기'), findsNothing);
    await tap(t, keyed('continue-trip'));
    await tap(t, keyed('check-${item.id}'));
    await tap(t, keyed('travel-library'));
    expect(find.text('여행 기록 보기'), findsOneWidget);
    await tap(t, keyed('continue-trip'));
    expect(find.text('점검 기록 상세'), findsOneWidget);
    expect(find.text('여행 우산'), findsOneWidget);
  });

  testWidgets(
    'small screen with larger text can reach the last item and save',
    (t) async {
      final trip = await db.createTrip(uid, '친구들과 떠나는 긴 이름의 여행');
      for (var i = 0; i < 12; i++) {
        await db.addItem(uid, trip.id, '여행 준비물 ${i + 1}', 1, '');
      }
      await start(t, size: const Size(320, 650), scale: 2);
      await tap(t, keyed('travel-home'));
      final summary = keyed('summary-cover-${trip.id}');
      expect(
        t.getRect(summary).contains(t.getCenter(find.text(trip.name))),
        isTrue,
      );
      await t.ensureVisible(keyed('dashboard-open-stage'));
      await t.pumpAndSettle();
      expect(keyed('dashboard-open-stage').hitTestable(), findsOneWidget);
      await t.ensureVisible(keyed('trip-card-${trip.id}'));
      await t.pumpAndSettle();
      await tap(t, keyed('trip-card-${trip.id}'));
      expect(
        t.getSize(keyed('trip-cover-header-${trip.id}')).height,
        lessThan(225),
      );
      await t.scrollUntilVisible(
        find.text('여행 준비물 12'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      expect(find.text('여행 준비물 12').hitTestable(), findsOneWidget);
      await tap(t, keyed('save-record'));
      expect(find.textContaining('기록 저장'), findsWidgets);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('search filters this stage without changing its progress', (
    t,
  ) async {
    final trip = await db.createTrip(uid, '주말 여행');
    await db.addItem(uid, trip.id, '충전기', 1, ' USB-C ');
    await db.addItem(uid, trip.id, '수건', 1, '');
    await start(t, size: const Size(320, 650), scale: 2);
    await t.ensureVisible(keyed('trip-card-${trip.id}'));
    await tap(t, keyed('trip-card-${trip.id}'));
    await tap(t, keyed('detail-menu'));
    await t.pumpAndSettle();
    await tap(t, keyed('checklist-search-open'));
    final field = keyed('checklist-search');
    t.view.viewInsets = const FakeViewPadding(bottom: 220);
    addTearDown(t.view.resetViewInsets);
    await t.enterText(field, ' usb-c ');
    await t.pumpAndSettle();
    expect(find.text('수건'), findsNothing);
    expect(find.text('미완료 2'), findsOneWidget);
    await t.enterText(field, '모자');
    await t.pumpAndSettle();
    expect(find.text('검색 결과가 없어요'), findsOneWidget);
    t.view.resetViewInsets();
    await t.ensureVisible(keyed('stage-return'));
    await t.pumpAndSettle();
    await tap(t, keyed('stage-return'));
    expect(field, findsNothing);
    final towel = find.text('수건');
    await t.scrollUntilVisible(towel, 120);
    await t.pumpAndSettle();
    expect(towel.hitTestable(), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'paper handle restores short pulls and dismisses to the selected trip',
    (t) async {
      final trip = await db.createTrip(uid, '서랍 여행');
      final item = await db.addItem(uid, trip.id, '충전기', 1, '');
      await start(t);
      await tap(t, keyed('trip-card-${trip.id}'));
      await tap(t, keyed('stage-return'));
      await tap(t, keyed('filter-incomplete'));
      final grip = keyed('checklist-sheet-handle');
      await t.drag(grip, const Offset(0, 28));
      await t.pumpAndSettle();
      expect(keyed('return-progress'), findsOneWidget);
      expect(t.widget<Checkbox>(keyed('check-${item.id}')).value, isFalse);
      await t.drag(grip, const Offset(0, 150));
      await t.pumpAndSettle();
      expect(grip, findsNothing);
      expect(keyed('trip-card-${trip.id}').hitTestable(), findsOneWidget);
      await tap(t, keyed('trip-card-${trip.id}'));
      await tap(t, grip);
      expect(grip, findsNothing);
      expect(keyed('trip-card-${trip.id}').hitTestable(), findsOneWidget);
    },
  );

  testWidgets(
    'library import applies a draft without opening the create form',
    (t) async {
      final trip = await db.createTrip(uid, '이전 여행');
      final item = await db.addItem(uid, trip.id, '우산', 2, '창가');
      await start(t);
      final import = keyed('import-trip-items');
      await t.ensureVisible(import);
      await t.pumpAndSettle();
      await tap(t, import);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(keyed('trip-create-close'), findsNothing);
      expect(keyed('trip-import-picker-dialog'), findsOneWidget);
      expect(find.text(trip.name).hitTestable(), findsOneWidget);
      await tap(t, keyed('trip-import-source-${trip.id}'));
      await tap(t, keyed('trip-import-item-${item.id}'));
      await tap(t, keyed('trip-import-use-selection'));
      expect(keyed('trip-import-picker-dialog'), findsNothing);
      expect(keyed('trip-create-close'), findsNothing);
      expect((await db.listTrips(uid)).single.id, trip.id);
      await tap(t, find.widgetWithText(SnackBarAction, '새 여행 만들기'));
      expect(find.text('가져올 준비물 1개'), findsOneWidget);
      expect((await db.listTrips(uid)).single.id, trip.id);
      await t.enterText(keyed('trip-name'), '새 여행');
      await t.pumpAndSettle();
      await t.ensureVisible(keyed('trip-create-save'));
      await tap(t, keyed('trip-create-save'));
      final trips = await db.listTrips(uid);
      final created = trips.singleWhere((value) => value.id != trip.id);
      final copied = (await db.listItems(uid, created.id)).single;
      expect((copied.name, copied.quantity, copied.memo), ('우산', 2, '창가'));
      expect(copied.id, isNot(item.id));
      expect((await db.listItems(uid, trip.id)).single.id, item.id);
    },
  );

  testWidgets('a long title and unreadable cover keep both imports reachable', (
    t,
  ) async {
    const name = '친구들과 늦가을 바다를 보러 가는 아주 긴 이름의 여행';
    final trip = await db.createPlannedTrip(
      uid,
      name,
      TripPlan(newCover: TripCoverData(Uint8List.fromList([0, 1, 2]))),
    );
    await start(t, size: const Size(320, 600), scale: 1.5);
    final cover = keyed('trip-card-${trip.id}');
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await t.pumpAndSettle();
    expect(
      find.descendant(
        of: cover,
        matching: find.image(
          const AssetImage('assets/trip_covers/dusk-coast.jpg'),
        ),
      ),
      findsOneWidget,
    );
    final heading = find.descendant(of: cover, matching: find.text(name));
    expect(t.getRect(cover).contains(t.getRect(heading).center), isTrue);
    expect(find.text('등록된 출발 준비물 없음 · $name'), findsOneWidget);
    expect(
      t.getSize(keyed('trip-menu-${trip.id}')).shortestSide,
      greaterThanOrEqualTo(48),
    );
    final import = keyed('import-trip-items');
    final scrollable = find.descendant(
      of: find.byKey(const PageStorageKey('travel-tab-false')),
      matching: find.byType(Scrollable),
    );
    await t.scrollUntilVisible(import, 120, scrollable: scrollable);
    await t.pumpAndSettle();
    await tap(t, import);
    expect(keyed('trip-import-picker-dialog'), findsOneWidget);
    await tap(t, keyed('trip-import-close'));
    final copy = find.text('공유받은 목록 가져오기');
    await t.scrollUntilVisible(copy, 100, scrollable: scrollable);
    await t.pumpAndSettle();
    expect(
      t.getRect(copy).bottom,
      lessThan(t.getRect(find.byType(NavigationBar)).top),
    );
    await tap(t, copy);
    expect(find.widgetWithText(BottomSheet, '공유받은 목록 가져오기'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
