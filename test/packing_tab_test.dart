import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/trips/checklist_widgets.dart';
import 'package:chaenggyeotshot/features/trips/journey_route_painter.dart';
import 'package:chaenggyeotshot/features/trips/packing_item_menu.dart';
import 'package:chaenggyeotshot/features/trips/packing_tab_widgets.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'auth_ui_test.dart' show FakeAuth;
import 'support/delegating_repository.dart';

class _ItemReads extends DelegatingRepository {
  _ItemReads(super.inner);
  int reads = 0;
  bool failReads = false;

  @override
  Future<List<PackingItem>> listItems(String owner, int tripId) {
    reads++;
    if (failReads) return Future.error(StateError('fixture read failure'));
    return super.listItems(owner, tripId);
  }
}

class _ItemDelete extends DelegatingRepository {
  _ItemDelete(super.inner);
  bool fail = true;

  @override
  Future<void> deleteItem(String ownerId, int tripId, int itemId) {
    if (fail) return Future.error(StateError('test delete failure'));
    return super.deleteItem(ownerId, tripId, itemId);
  }
}

void main() {
  setUpAll(sqfliteFfiInit);
  late SqliteTripRepository db;
  late FakeAuth auth;
  const owner = 'packing-user';
  setUp(() async {
    db = await SqliteTripRepository.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    auth = FakeAuth()
      ..current = const AuthUser(id: owner, email: 'packing@example.test');
  });
  tearDown(() async {
    await auth.events.close();
    await db.close();
  });

  Finder keyed(String value) => find.byKey(Key(value));

  Future<void> press(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> start(
    WidgetTester tester, {
    bool compact = false,
    TripRepository? repository,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = compact
        ? const Size(320, 640)
        : const Size(390, 844);
    addTearDown(tester.view.reset);
    if (compact) {
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    }
    await tester.pumpWidget(
      ChaenggyeotshotApp(auth: auth, repository: repository ?? db),
    );
    await tester.pumpAndSettle();
  }

  PackingProgress card(WidgetTester tester) =>
      tester.widget<PackingProgress>(find.byType(PackingProgress).first);

  test('default stage uses calendar rules and the previous stage during or after the trip', () {
    final trip = Trip(
      id: 1,
      name: '여행',
      plan: TripPlan(
        startDate: DateTime(2026, 12, 8),
        endDate: DateTime(2026, 12, 10),
      ),
    );
    ChecklistStage stage(int day, ChecklistStage last) =>
        packingEntryStage(trip, DateTime(2026, 12, day), last);
    const departure = ChecklistStage.departure;
    const returning = ChecklistStage.returning;
    expect(stage(7, returning), departure);
    expect(stage(8, returning), departure);
    expect(stage(9, returning), returning);
    expect(stage(10, departure), returning);
    expect(stage(11, departure), departure);
  });

  testWidgets(
    'packing tab edits and saves the shared SQLite list, filters by direct checks and switches trips',
    (tester) async {
      final first = await db.createTrip(owner, '런던 여행');
      await db.createTrip(owner, '뉴욕 여행');
      final towel = await db.addCategorizedItem(
        owner,
        first.id,
        '수건',
        2,
        '숙소용',
        PackingCategory.toiletries,
        returnOnly: false,
      );
      await db.addCategorizedItem(
        owner,
        first.id,
        '충전기',
        1,
        '',
        PackingCategory.electronics,
        returnOnly: false,
      );
      await start(tester);
      await press(tester, keyed('travel-packing'));
      await press(tester, keyed('packing-choose-trip'));
      await press(tester, find.text('런던 여행').last);
      expect(card(tester).total, 2);
      final filterY = tester.getCenter(keyed('packing-filter-all')).dy;
      expect(tester.getCenter(keyed('checklist-category-menu')).dy, filterY);
      expect(tester.getCenter(keyed('checklist-search-open')).dy, filterY);
      expect(keyed('check-${towel.id}').hitTestable(), findsOneWidget);
      await press(tester, keyed('check-${towel.id}'));
      expect(card(tester).completed, 1);
      await press(tester, keyed('packing-filter-unchecked'));
      expect(find.text('수건'), findsNothing);
      await press(tester, keyed('packing-filter-completed'));
      expect(find.text('수건'), findsOneWidget);
      expect(find.text('충전기'), findsNothing);
      expect(card(tester).total, 2);
      await press(tester, keyed('checklist-category-menu'));
      final all = keyed('filter-category-all');
      final electronics = keyed('filter-category-electronics');
      expect(
        find.descendant(of: all, matching: find.text('1')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: electronics, matching: find.text('0')),
        findsOneWidget,
      );
      await press(tester, keyed('filter-category-electronics'));
      expect(find.byTooltip('카테고리 선택 · 전자기기'), findsOneWidget);
      expect(find.bySemanticsLabel('전자기기 카테고리 해제'), findsOneWidget);
      expect(keyed('packing-category-clear'), findsOneWidget);
      expect(find.text('완료한 준비물이 없어요.'), findsOneWidget);
      await press(tester, keyed('packing-filter-unchecked'));
      expect(find.text('충전기'), findsOneWidget);
      await press(tester, keyed('checklist-search-open'));
      expect(find.text('출발 점검'), findsOneWidget);
      expect(find.text('준비물 1개'), findsOneWidget);
      await tester.enterText(keyed('checklist-search'), '없는 항목');
      await tester.pumpAndSettle();
      expect(find.text('검색 결과가 없어요'), findsOneWidget);
      await press(tester, keyed('packing-category-clear'));
      expect(keyed('packing-category-clear'), findsNothing);
      expect(find.byTooltip('점검 상태 필터 해제'), findsOneWidget);
      expect(find.text('없는 항목'), findsOneWidget);
      expect(find.text('검색 결과가 없어요'), findsOneWidget);
      await press(tester, keyed('packing-search-back'));
      expect(find.byTooltip('카테고리 선택'), findsOneWidget);
      expect(
        tester
            .widget<ChecklistFilterChip>(keyed('packing-filter-unchecked'))
            .selected,
        true,
      );
      await press(tester, keyed('packing-stage-returning'));
      expect(tester.widget<Checkbox>(keyed('check-${towel.id}')).value, false);
      expect(card(tester).completed, 0);
      await press(tester, keyed('packing-stage-departure'));
      await press(tester, keyed('item-menu-${towel.id}'));
      await press(tester, find.text('수정'));
      await tester.enterText(keyed('item-name'), '큰 수건');
      await press(tester, find.byKey(const Key('packing-item-save')));
      expect(find.text('큰 수건'), findsOneWidget);
      await press(tester, keyed('add-item'));
      await tester.enterText(keyed('item-name'), '모자');
      await press(tester, find.byKey(const Key('packing-item-save')));
      expect(card(tester).total, 3);
      await press(tester, keyed('save-record'));
      expect(find.text('출발 기록 저장'), findsOneWidget);
      await press(tester, find.widgetWithText(FilledButton, '이 상태로 저장'));
      expect(
        (await db.listInspectionRecords(owner, tripId: first.id)).records,
        hasLength(1),
      );
      await press(tester, keyed('packing-choose-trip'));
      await press(tester, find.text('뉴욕 여행').last);
      expect(find.text('큰 수건'), findsNothing);
      expect(card(tester).total, 0);
      expect(find.text('점검 대상 없음'), findsOneWidget);
      final stored = (await db.listItems(owner, first.id)).first;
      expect(stored.departureChecked, true);
      expect(stored.returnChecked, false);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'packing search keeps compact results above the keyboard and restores the departure list',
    (tester) async {
      final trip = await db.createTrip(owner, '아주 긴 여행 이름을 가진 런던 주말 여행');
      final item = await db.addCategorizedItem(
        owner,
        trip.id,
        '충전기',
        1,
        'USB-C 숙소용',
        PackingCategory.electronics,
        returnOnly: false,
      );
      await db.addItem(owner, trip.id, '수건', 1, '숙소용');
      final repository = _ItemReads(db);
      await start(tester, compact: true, repository: repository);
      await press(tester, keyed('travel-packing'));
      final reads = repository.reads;
      final field = keyed('checklist-search');
      final row = keyed('check-${item.id}');
      final searchButton = keyed('checklist-search-open');
      await tester.ensureVisible(searchButton);
      await tester.pumpAndSettle();
      final list = tester.widget<CustomScrollView>(
        keyed('checklist-${trip.id}-packing'),
      );
      final offsetBeforeSearch = list.controller!.offset;
      await press(tester, searchButton);
      tester.view.viewInsets = const FakeViewPadding(bottom: 306);
      await tester.pumpAndSettle();
      expect(find.text('전체 준비물 2개'), findsOneWidget);
      expect(keyed('packing-progress-route'), findsNothing);
      expect(keyed('packing-stage-departure'), findsNothing);
      expect(keyed('add-item'), findsNothing);
      expect(keyed('travel-home'), findsNothing);
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, true);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '충전',
          selection: TextSelection.collapsed(offset: 2),
          composing: TextRange(start: 1, end: 2),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(field).controller!.value.composing,
        const TextRange(start: 1, end: 2),
      );
      await tester.enterText(field, ' 숙소용 ');
      await tester.pumpAndSettle();
      expect(find.text('검색 결과 2개'), findsOneWidget);
      await tester.enterText(field, ' usb-C ');
      await tester.pumpAndSettle();
      expect(find.text('검색 결과 1개'), findsOneWidget);
      expect(row.hitTestable(), findsOneWidget);
      expect(tester.getBottomLeft(row).dy, lessThan(334));
      expect(repository.reads, reads);
      await press(tester, row);
      expect(tester.widget<Checkbox>(row).value, true);
      await press(tester, row);
      expect(tester.widget<Checkbox>(row).value, false);
      await tester.enterText(field, List.filled(80, '없는 항목').join());
      await tester.pumpAndSettle();
      expect(find.text('검색 결과가 없어요').hitTestable(), findsOneWidget);
      await press(tester, keyed('packing-search-clear'));
      expect(find.text('전체 준비물 2개'), findsOneWidget);
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, true);
      await tester.enterText(field, '충전기');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(field, findsOneWidget);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(find.text('충전기'), findsWidgets);
      expect(field, findsOneWidget);
      await press(tester, keyed('item-menu-${item.id}'));
      await press(tester, find.text('수정'));
      await tester.enterText(keyed('item-name'), '충전기 어댑터');
      await press(tester, find.byKey(const Key('packing-item-save')));
      expect(find.text('충전기 어댑터'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      expect(list.controller!.offset, offsetBeforeSearch);
      expect(keyed('packing-stage-departure'), findsOneWidget);
      expect(keyed('travel-packing'), findsOneWidget);
      expect(await db.listItems(owner, trip.id), hasLength(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'packing item menu hides unavailable photo files and opens the matching photo',
    (tester) async {
      final trip = await db.createTrip(owner, '런던 여행');
      final item = await db.addItem(owner, trip.id, '충전기', 1, '');
      final actions = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: PackingItemMenu(
                item: item,
                stage: ChecklistStage.departure,
                subject: item.name,
                active: true,
                onEvidence: () => actions.add('evidence'),
                onProfile: () => actions.add('profile'),
                onEdit: () => actions.add('edit'),
                markedPhotos: [
                  (
                    photoId: 'missing',
                    number: 1,
                    exists: () async => false,
                    open: () => actions.add('wrong file'),
                  ),
                  (
                    photoId: 'present',
                    number: 2,
                    exists: () async => true,
                    open: () => actions.add('present'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final anchor = find.byTooltip('충전기 물품 메뉴');
      await press(tester, anchor);
      expect(find.text('사진 1 · 물건 표시 보기'), findsNothing);
      expect(find.text('사진 근거 보기'), findsOneWidget);
      expect(find.text('사진 대조 정보'), findsOneWidget);
      await press(tester, find.text('사진 2 · 물건 표시 보기'));
      expect(actions, ['present']);
      expect(keyed('packing-item-actions-${item.id}'), findsNothing);
      await press(tester, anchor);
      await press(tester, find.text('사진 근거 보기'));
      expect(actions, ['present', 'evidence']);
    },
  );

  testWidgets(
    'packing item menu shields the list and fits between the status bar and keyboard',
    (tester) async {
      final trip = await db.createTrip(owner, '런던 여행');
      final item = await db.addItem(owner, trip.id, '충전 케이블과 긴 이름', 1, 'USB-C');
      await start(tester, compact: true);
      await press(tester, keyed('travel-packing'));
      await press(tester, keyed('packing-stage-returning'));
      await press(tester, keyed('checklist-search-open'));
      tester.view.viewInsets = const FakeViewPadding(bottom: 306);
      await tester.enterText(keyed('checklist-search'), 'USB-C');
      await tester.pumpAndSettle();
      final menu = keyed('packing-item-actions-${item.id}');
      final button = keyed('item-menu-${item.id}');
      await press(tester, button);
      final bounds = tester.getRect(menu);
      expect(bounds.bottom, lessThan(tester.getTopLeft(button).dy));
      expect(bounds.left, greaterThanOrEqualTo(8));
      expect(bounds.right, lessThanOrEqualTo(312));
      expect(find.text('사진 근거 보기'), findsNothing);
      expect(find.textContaining('물건 표시 보기'), findsNothing);
      expect(
        tester.widget<TextField>(keyed('checklist-search')).focusNode!.hasFocus,
        true,
      );
      await tester.tapAt(tester.getCenter(keyed('check-${item.id}')));
      await tester.pumpAndSettle();
      expect(menu, findsNothing);
      expect((await db.listItems(owner, trip.id)).single.returnChecked, false);
      await press(tester, button);
      await press(tester, find.text('중요 물품 지정'));
      expect(keyed('important-${item.id}'), findsOneWidget);
      expect(find.text('USB-C'), findsWidgets);
      await press(tester, button);
      await press(tester, find.text('중요 물품 해제'));
      final stored = (await db.listItems(owner, trip.id)).single;
      expect(stored.isImportant, false);
      expect(stored.returnChecked, false);
      expect(stored.departureChecked, false);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'packing delete keeps the row through cancel and storage failure and preserves saved records',
    (tester) async {
      final trip = await db.createTrip(owner, '런던 여행');
      final item = await db.addItem(owner, trip.id, '시험용 수건', 1, '');
      await db.addItem(owner, trip.id, '모자', 1, '');
      final record = await db.saveInspectionRecord(
        owner,
        trip.id,
        ChecklistStage.departure,
        'menu-test',
      );
      final repository = _ItemDelete(db);
      await start(tester, repository: repository);
      await press(tester, keyed('travel-packing'));
      final menu = keyed('item-menu-${item.id}');
      Future<void> openConfirm() async {
        await press(tester, menu);
        await press(tester, find.text('삭제'));
        expect(find.text('준비물 삭제'), findsOneWidget);
        expect(find.textContaining('시험용 수건’'), findsOneWidget);
      }

      await openConfirm();
      await press(tester, find.text('취소'));
      expect(find.text('시험용 수건'), findsOneWidget);
      expect(card(tester).total, 2);
      await openConfirm();
      await press(tester, find.text('삭제'));
      expect(find.text('삭제하지 못했어요. 다시 시도해주세요.'), findsOneWidget);
      expect(find.text('시험용 수건'), findsOneWidget);
      expect(card(tester).total, 2);
      repository.fail = false;
      await press(tester, find.text('삭제'));
      await tester.pump(const Duration(milliseconds: 420));
      await tester.pumpAndSettle();
      expect(find.text('시험용 수건'), findsNothing);
      expect(card(tester).total, 1);
      final saved = await db.getInspectionRecord(owner, record.summary.id);
      expect(saved.items.map((item) => item.name), contains('시험용 수건'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'category menu respects safe bounds, shields rows and anchors to both header states',
    (tester) async {
      final trip = await db.createTrip(owner, '런던 여행');
      for (final (index, category) in PackingCategory.values.indexed) {
        for (var i = 0; i < 4; i++) {
          final item = await db.addCategorizedItem(
            owner,
            trip.id,
            '${category.label}용 짐 $i',
            10,
            '',
            category,
            returnOnly: false,
          );
          if (index == 0 && i == 0) {
            await db.setReturnTarget(owner, trip.id, item.id, false);
          }
        }
      }
      await start(tester);
      await press(tester, keyed('travel-packing'));
      final anchor = keyed('checklist-category-menu');
      final menu = keyed('packing-category-actions');
      final checkbox = tester.getCenter(
        find.byType(Checkbox).hitTestable().first,
      );
      await press(tester, anchor);
      final bounds = tester.getRect(menu);
      expect(bounds.left, greaterThanOrEqualTo(8));
      expect(bounds.right, lessThanOrEqualTo(382));
      expect(bounds.bottom, lessThanOrEqualTo(836));
      expect(bounds.height, lessThanOrEqualTo(324));
      expect(
        find.descendant(
          of: keyed('filter-category-all'),
          matching: find.text('24'),
        ),
        findsOneWidget,
      );
      final clothes = keyed('filter-category-clothing');
      expect(tester.getSize(clothes).height, greaterThanOrEqualTo(48));
      expect(
        tester
            .getTopLeft(find.descendant(of: clothes, matching: find.text('의류')))
            .dx,
        tester
            .getTopLeft(
              find.descendant(
                of: keyed('filter-category-all'),
                matching: find.text('모든 품목'),
              ),
            )
            .dx,
      );
      expect(
        tester
            .getTopRight(find.descendant(of: clothes, matching: find.text('4')))
            .dx,
        tester
            .getTopRight(
              find.descendant(
                of: keyed('filter-category-all'),
                matching: find.text('24'),
              ),
            )
            .dx,
      );
      expect(bounds.contains(checkbox), false);
      await tester.tapAt(checkbox);
      await tester.pumpAndSettle();
      expect(menu, findsNothing);
      expect(
        (await db.listItems(
          owner,
          trip.id,
        )).every((item) => !item.departureChecked),
        true,
      );

      tester.view.physicalSize = const Size(320, 640);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      final list = keyed('checklist-${trip.id}-packing');
      final scroll = tester.state<ScrollableState>(
        find.descendant(of: list, matching: find.byType(Scrollable)).first,
      );
      scroll.position.jumpTo(550);
      await tester.pumpAndSettle();
      expect(keyed('packing-pinned-travel').hitTestable(), findsOneWidget);
      expect(anchor.hitTestable(), findsOneWidget);
      await tester.tap(anchor);
      await tester.pumpAndSettle();
      final compactBounds = tester.getRect(menu);
      expect(compactBounds.left, greaterThanOrEqualTo(8));
      expect(compactBounds.right, lessThanOrEqualTo(312));
      expect(compactBounds.bottom, lessThanOrEqualTo(632));
      expect(
        tester.getTopLeft(menu).dy,
        greaterThan(tester.getBottomLeft(anchor).dy),
      );
      final pinnedOffset = scroll.position.pixels;
      final menuScroll = tester.state<ScrollableState>(
        find.descendant(of: menu, matching: find.byType(Scrollable)),
      );
      expect(menuScroll.position.maxScrollExtent, greaterThan(0));
      await tester.drag(menu, const Offset(0, -150));
      await tester.pumpAndSettle();
      expect(keyed('filter-category-other').hitTestable(), findsOneWidget);
      expect(scroll.position.pixels, pinnedOffset);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(menu, findsNothing);
      expect(anchor.hitTestable(), findsOneWidget);

      await tester.tap(anchor);
      await tester.pumpAndSettle();
      await press(tester, clothes);
      expect(find.byTooltip('카테고리 선택 · 의류'), findsOneWidget);
      await press(tester, keyed('packing-stage-returning'));
      expect(keyed('packing-category-clear'), findsNothing);
      await press(tester, anchor);
      expect(
        find.descendant(
          of: keyed('filter-category-all'),
          matching: find.text('23'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a failed first checklist read can be retried without showing an empty list',
    (tester) async {
      final trip = await db.createTrip(owner, '런던 여행');
      await db.addItem(owner, trip.id, '수건', 1, '');
      final repository = _ItemReads(db);
      await start(tester, repository: repository);
      repository.failReads = true;
      await press(tester, keyed('travel-packing'));
      expect(find.textContaining('준비물 목록을 확인하지 못했어요'), findsOneWidget);
      expect(find.text('무엇을 챙겨갈까요?'), findsNothing);
      repository.failReads = false;
      await press(tester, find.text('다시 시도'));
      expect(find.text('수건'), findsOneWidget);
    },
  );

  testWidgets(
    'returning to the packing tab retains its list, stage, filter and scroll offset',
    (tester) async {
      final trip = await db.createTrip(owner, '런던 여행');
      for (var i = 0; i < 26; i++) {
        await db.addItem(owner, trip.id, '여행 준비물 $i', 1, '');
      }
      final repository = _ItemReads(db);
      await start(tester, repository: repository);
      await press(tester, keyed('travel-packing'));
      await press(tester, keyed('packing-stage-returning'));
      await press(tester, keyed('packing-filter-unchecked'));
      final list = keyed('checklist-${trip.id}-packing');
      final scroll = tester.state<ScrollableState>(
        find.descendant(of: list, matching: find.byType(Scrollable)).first,
      );
      scroll.position.jumpTo(480);
      await tester.pumpAndSettle();
      final offset = scroll.position.pixels;
      final loadedReads = repository.reads;
      expect(loadedReads, greaterThan(0));
      await tester.tap(keyed('checklist-search-open'));
      await tester.pumpAndSettle();
      expect(find.text('복귀 점검'), findsOneWidget);
      await tester.enterText(keyed('checklist-search'), '여행 준비물 25');
      await tester.pumpAndSettle();
      expect(find.text('검색 결과 1개'), findsOneWidget);
      expect(
        find.descendant(
          of: keyed('packing-search-results'),
          matching: find.text('여행 준비물 25'),
        ),
        findsOneWidget,
      );
      await press(tester, keyed('packing-search-back'));
      expect(scroll.position.pixels, offset);
      expect(repository.reads, loadedReads);
      await press(tester, keyed('travel-home'));
      await press(tester, keyed('travel-packing'));
      expect(repository.reads, loadedReads);
      expect(scroll.position.pixels, offset);
      expect(keyed('packing-pinned-travel').hitTestable(), findsOneWidget);
      expect(keyed('packing-progress-compact').hitTestable(), findsOneWidget);
      expect(
        tester
            .widgetList<PackingStageControl>(find.byType(PackingStageControl))
            .singleWhere((control) => control.pinned)
            .stage,
        ChecklistStage.returning,
      );
      final filter = tester.widget<ChecklistFilterChip>(
        keyed('packing-filter-unchecked'),
      );
      expect(filter.selected, true);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.tap(keyed('packing-filter-all'));
      await tester.pumpAndSettle();
      final first = find.text('여행 준비물 0');
      expect(first.hitTestable(), findsOneWidget);
      expect(
        tester.getTopLeft(first).dy,
        greaterThan(tester.getBottomLeft(keyed('packing-filter-all')).dy),
      );
      scroll.position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(keyed('packing-route-paint').hitTestable(), findsOneWidget);
      expect(keyed('packing-pinned-travel').hitTestable(), findsNothing);
    },
  );

  testWidgets('packing paints the same route size from zero to 120 items', (
    tester,
  ) async {
    for (final total in [0, 1, 6, 30, 50, 100, 120]) {
      for (final fraction in [0, .25, .5, .75, 1]) {
        final completed = (total * fraction).round();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: PackingProgress(
                stage: ChecklistStage.departure,
                completed: completed,
                total: total,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final paint = tester.widget<CustomPaint>(keyed('packing-route-paint'));
        final painter = paint.painter! as JourneyRoutePainter;
        expect(paint.size, const Size(double.infinity, 55));
        expect(painter.showMarker, total > 0);
        expect(painter.progress, total == 0 ? 0 : completed / total);
        if (total == 0) {
          expect(find.text('점검 대상 없음'), findsOneWidget);
          expect(find.text('100%'), findsNothing);
        } else {
          final count = find.text('$completed/$total개 확인');
          expect(count, findsOneWidget);
          expect(
            tester.getBottomLeft(count).dy,
            lessThan(tester.getTopLeft(keyed('packing-route-paint')).dy),
          );
          expect(find.text('준비 시작'), findsNothing);
          expect(find.text('준비 완료'), findsNothing);
        }
      }
    }
  });

  testWidgets('six packing items can reach the fixed header as a whole list', (
    tester,
  ) async {
    final trip = await db.createTrip(owner, '런던 여행');
    for (var index = 0; index < 6; index++) {
      await db.addItem(owner, trip.id, '짐 ${index + 1}', 1, '');
    }
    await start(tester);
    tester.view.physicalSize = const Size(426, 952);
    tester.view.viewPadding = const FakeViewPadding(top: 36, bottom: 24);
    await tester.pumpAndSettle();
    await press(tester, keyed('travel-packing'));
    final scroll = find.descendant(
      of: keyed('checklist-${trip.id}-packing'),
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(scroll.first).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(keyed('packing-pinned-travel').hitTestable(), findsOneWidget);
    expect(find.text('짐 1').hitTestable(), findsOneWidget);
    expect(find.text('짐 6').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('packing reserves 100 percent for the end of the route', (
    tester,
  ) async {
    double progress() {
      final paint = tester.widget<CustomPaint>(keyed('packing-route-paint'));
      return (paint.painter! as JourneyRoutePainter).progress;
    }

    Future<void> render(int completed) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PackingProgress(
              stage: ChecklistStage.departure,
              completed: completed,
              total: 200,
            ),
          ),
        ),
      );
    }

    await render(199);
    expect(progress(), .995);
    expect(find.text('99%'), findsOneWidget);
    await render(200);
    await tester.pump(const Duration(milliseconds: 100));
    expect(progress(), inExclusiveRange(.995, 1));
    expect(find.text('100%'), findsNothing);
    await tester.pumpAndSettle();
    expect(progress(), 1);
    expect(find.text('100%'), findsOneWidget);
    await render(60);
    await tester.pump(const Duration(milliseconds: 70));
    final beforeRetarget = progress();
    expect(beforeRetarget, inExclusiveRange(.3, 1));
    await render(140);
    expect(progress(), closeTo(beforeRetarget, .001));
    await tester.pumpAndSettle();
    expect(progress(), .7);
  });

  testWidgets(
    'an edit from the existing checklist refreshes the retained packing list',
    (tester) async {
      final trip = await db.createTrip(owner, '런던 여행');
      final item = await db.addItem(owner, trip.id, '수건', 1, '');
      await start(tester);
      await press(tester, keyed('travel-packing'));
      expect(find.text('수건'), findsOneWidget);
      await press(tester, keyed('travel-home'));
      await press(tester, find.text('런던 여행'));
      await press(tester, keyed('item-menu-${item.id}'));
      await press(tester, find.text('수정'));
      await tester.enterText(keyed('item-name'), '큰 수건');
      await press(tester, find.byKey(const Key('packing-item-save')));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await press(tester, keyed('travel-packing'));
      expect(find.text('큰 수건'), findsOneWidget);
      expect(find.text('수건'), findsNothing);
      expect(card(tester).total, 1);
    },
  );

  testWidgets(
    'summary and packing never paint both pages during interrupted transitions',
    (tester) async {
      await db.createTrip(owner, '런던 여행');
      await start(tester);
      final home = find.byKey(
        const ValueKey('travel-page-opacity-0'),
        skipOffstage: false,
      );
      final packing = find.byKey(
        const ValueKey('travel-page-opacity-2'),
        skipOffstage: false,
      );
      double opacity(Finder layer) =>
          layer.evaluate().isEmpty ? 0 : tester.widget<Opacity>(layer).opacity;
      final nav = find.byKey(const Key('travel-tab-capsule'));
      final navY = tester.getCenter(nav).dy;
      Future<void> switchTo(String target, List<int> steps) async {
        await tester.tap(keyed(target));
        await tester.pump();
        for (final step in steps) {
          await tester.pump(Duration(milliseconds: step));
          expect(opacity(home) * opacity(packing), 0);
          expect(tester.getCenter(nav).dy, navY);
          expect(find.byType(PackingTabTransitionCover), findsOneWidget);
        }
      }

      await switchTo('travel-packing', [25, 35, 70]);
      await switchTo('travel-home', [25, 20]);
      await switchTo('travel-packing', [45, 110, 70]);
      await tester.pumpAndSettle();
      expect(opacity(packing), 1);
      expect(find.byType(PackingTabTransitionCover), findsNothing);
    },
  );

  testWidgets(
    'home progress and library resume select the packing tab with the right stage',
    (tester) async {
      final trip = await db.createTrip(owner, '부산 여행');
      await db.addItem(owner, trip.id, '수건', 1, '');
      await start(tester);
      await press(tester, keyed('dashboard-open-stage'));
      expect(find.byType(PackingTabHeader), findsOneWidget);
      await press(tester, keyed('packing-stage-returning'));
      await press(tester, keyed('travel-library'));
      await press(tester, find.byKey(const ValueKey('continue-trip')));
      expect(find.byType(PackingTabHeader), findsOneWidget);
      expect(card(tester).cardLabel, '복귀 점검');
    },
  );

  testWidgets(
    'first trip from packing opens its summary and links back to the empty checklist',
    (tester) async {
      await start(tester);
      await press(tester, keyed('travel-packing'));
      await press(tester, find.text('여행 만들기'));
      await tester.enterText(keyed('trip-name'), '첫 준비물 여행');
      await press(tester, keyed('trip-create-save'));
      expect(keyed('travel-dashboard'), findsOneWidget);
      expect(find.text('첫 준비물 여행'), findsOneWidget);
      await press(tester, keyed('dashboard-open-stage'));
      expect(find.byType(PackingTabHeader), findsOneWidget);
      expect(find.text('첫 준비물 여행'), findsOneWidget);
      expect(keyed('packing-stage-departure'), findsOneWidget);
      expect(card(tester).total, 0);
    },
  );

  testWidgets(
    'empty packing tab and long list remain usable with large text on a small screen',
    (tester) async {
      await start(tester, compact: true);
      await press(tester, keyed('travel-packing'));
      final title = find.textContaining(RegExp(r'아직 준비할\s여행이 없어요\.'));
      expect(title, findsOneWidget);
      expect(tester.widget<Text>(title).semanticsLabel, '아직 준비할 여행이 없어요.');
      expect(find.text('여행 만들기').hitTestable(), findsOneWidget);
      final destinations = tester.getSize(keyed('travel-packing'));
      expect(destinations.width, greaterThanOrEqualTo(48));
      final trip = await db.createTrip(owner, '친구들과 떠나는 아주 긴 이름의 겨울 여행');
      for (var i = 0; i < 24; i++) {
        await db.addItem(owner, trip.id, '준비물 ${i + 1}', 1, '');
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await start(tester, compact: true);
      await press(tester, keyed('travel-packing'));
      final scroll = find.descendant(
        of: keyed('checklist-${trip.id}-packing'),
        matching: find.byType(Scrollable),
      );
      final position = tester.state<ScrollableState>(scroll.first).position;
      expect(keyed('packing-pinned-travel').hitTestable(), findsOneWidget);
      expect(find.text('준비물 1').hitTestable(), findsOneWidget);
      expect(keyed('packing-filter-completed').hitTestable(), findsOneWidget);
      // A lazy list can refine the initial scroll extent after its first fling.
      for (var attempt = 0; attempt < 3; attempt++) {
        if (find.text('준비물 24').hitTestable().evaluate().isNotEmpty) break;
        await tester.fling(scroll.first, const Offset(0, -450), 1500);
        await tester.pumpAndSettle();
      }
      expect(position.pixels, greaterThan(0));
      expect(find.text('준비물 24').hitTestable(), findsOneWidget);
      expect(keyed('save-record').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
