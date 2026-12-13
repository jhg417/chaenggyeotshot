import 'dart:async';

import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/trips/checklist_widgets.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'auth_ui_test.dart' show FakeAuth;
import 'important_item_controller_test.dart' show ImportantControlledRepository;

class _GenerationRaceRepository extends ImportantControlledRepository {
  _GenerationRaceRepository(super.inner);
  final finished = Completer<void>();
  @override
  Future<PackingItem> setImportant(
    String ownerId,
    int tripId,
    int itemId,
    bool important, {
    required bool Function() isCurrent,
  }) async {
    try {
      return await super.setImportant(
        ownerId,
        tripId,
        itemId,
        important,
        isCurrent: isCurrent,
      );
    } finally {
      finished.complete();
    }
  }
}

void main() {
  setUpAll(sqfliteFfiInit);
  late SqliteTripRepository db;
  late ImportantControlledRepository repository;
  late FakeAuth auth;
  late Trip trip;
  late List<PackingItem> items;
  setUp(() async {
    db = await SqliteTripRepository.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    trip = await db.createTrip('alice', '중요 물품 여행');
    items = [
      await db.addItem('alice', trip.id, '수건', 2, ''),
      await db.addItem('alice', trip.id, '충전기', 1, '가방 안쪽'),
    ];
    repository = ImportantControlledRepository(db);
    auth = FakeAuth()
      ..current = const AuthUser(id: 'alice', email: 'alice@example.test');
  });
  tearDown(() async {
    await auth.events.close();
    await db.close();
  });
  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      ChaenggyeotshotApp(auth: auth, repository: repository),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(trip.name));
    await tester.pumpAndSettle();
  }

  Finder star(int index) => find.byKey(Key('important-${items[index].id}'));
  Finder menu(int index) => find.byKey(Key('item-menu-${items[index].id}'));

  Future<void> changeImportance(WidgetTester tester, int index) async {
    await tester.tap(menu(index));
    await tester.pumpAndSettle();
    await tester.tap(find.text('중요 물품 지정'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> expectImportanceDisabled(WidgetTester tester, int index) async {
    if (!tester.widget<PopupMenuButton<String>>(menu(index)).enabled) return;
    await tester.tap(menu(index));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final action = tester.widget<PopupMenuItem<String>>(
      find.widgetWithText(PopupMenuItem<String>, '중요 물품 지정'),
    );
    expect(action.enabled, isFalse);
    await tester.tapAt(const Offset(4, 4));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets(
    'importance menu updates only after save and keeps the whole row element',
    (t) async {
      await open(t);
      final row = find.byKey(ValueKey('item-row-${items[1].id}'));
      final element = t.element(row);
      repository.pending = Completer<void>();
      await changeImportance(t, 1);
      await t.pump();
      expect(star(1), findsNothing);
      expect(find.text('중요 표시 저장 중'), findsOneWidget);
      await expectImportanceDisabled(t, 1);
      expect(repository.writes, 1);
      expect(
        t.getTopLeft(find.text('수건')).dy,
        lessThan(t.getTopLeft(find.text('충전기')).dy),
      );
      repository.pending!.complete();
      await t.pumpAndSettle();
      expect(star(1), findsOneWidget);
      expect(t.element(row), same(element));
      expect(
        t.getTopLeft(find.text('충전기')).dy,
        lessThan(t.getTopLeft(find.text('수건')).dy),
      );
      expect(
        t.widget<Checkbox>(find.byKey(Key('check-${items[1].id}'))).value,
        isFalse,
      );
      expect(
        t.widget<Text>(find.byKey(const Key('departure-progress'))).data,
        '0/2',
      );
    },
  );

  testWidgets(
    'failed importance menu action keeps state and explicit retry succeeds',
    (t) async {
      await open(t);
      repository.fail = true;
      await changeImportance(t, 1);
      await t.pumpAndSettle();
      expect(star(1), findsNothing);
      expect(find.byKey(Key('important-error-${items[1].id}')), findsOneWidget);
      await expectImportanceDisabled(t, 1);
      repository.fail = false;
      final retry = find.byKey(Key('important-retry-${items[1].id}'));
      await t.ensureVisible(retry);
      await t.pumpAndSettle();
      await t.tap(retry);
      await t.pumpAndSettle();
      expect(star(1), findsOneWidget);
      expect(find.byKey(Key('important-error-${items[1].id}')), findsNothing);
    },
  );

  testWidgets(
    'unknown result has a result-check action and no duplicate save',
    (t) async {
      await open(t);
      repository.loseReply = true;
      await changeImportance(t, 1);
      await t.pumpAndSettle();
      expect(find.text('저장 결과 확인'), findsOneWidget);
      expect(star(1), findsNothing);
      await expectImportanceDisabled(t, 1);
      await t.tap(find.text('저장 결과 확인'));
      await t.pumpAndSettle();
      expect(repository.writes, 1);
      expect(star(1), findsOneWidget);
    },
  );

  testWidgets(
    'importance menu is an independent 48dp action at 320px and 200 percent text',
    (t) async {
      t.view.physicalSize = const Size(320, 700);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final semantics = t.ensureSemantics();
      try {
        var checks = 0, stars = 0;
        await t.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(2)),
              child: child!,
            ),
            home: Scaffold(
              body: ChecklistItemTile(
                item: PackingItem(
                  id: 10,
                  tripId: 1,
                  name: '아주 긴 이름의 중요한 준비물',
                  quantity: 2,
                  memo: '줄바꿈\n메모를 유지해요',
                ),
                stage: ChecklistStage.returning,
                onChanged: (_) => checks++,
                onEdit: () {},
                onDelete: () {},
                importanceQualifier: '같은 이름 2',
                onImportanceChanged: (value) {
                  expect(value, isTrue);
                  stars++;
                },
              ),
            ),
          ),
        );
        final button = find.byKey(const Key('item-menu-10'));
        expect(t.getSize(button).width, greaterThanOrEqualTo(48));
        expect(t.getSize(button).height, greaterThanOrEqualTo(48));
        expect(find.byIcon(Icons.star_border_rounded), findsNothing);
        await t.tap(button);
        await t.pumpAndSettle();
        expect(
          find.bySemanticsLabel('아주 긴 이름의 중요한 준비물, 같은 이름 2 중요 물품 지정'),
          findsOneWidget,
        );
        final action = find.widgetWithText(PopupMenuItem<String>, '중요 물품 지정');
        expect(t.getSize(action).height, greaterThanOrEqualTo(48));
        await t.tap(action);
        await t.pumpAndSettle();
        expect(stars, 1);
        expect(checks, 0);
        expect(t.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    },
  );
  testWidgets(
    'only important rows have a read-only blue star and removal stays independent',
    (t) async {
      var checks = 0;
      final desired = <bool>[];
      var edits = 0, deletes = 0, analyses = 0;
      final item = PackingItem(
        id: 10,
        tripId: 1,
        name: '충전기',
        quantity: 1,
        memo: '',
        isImportant: true,
      );
      await t.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: ChecklistItemTile(
              item: item,
              stage: ChecklistStage.departure,
              onChanged: (_) => checks++,
              onEdit: () => edits++,
              onDelete: () => deletes++,
              onAnalysisKind: () => analyses++,
              onImportanceChanged: desired.add,
            ),
          ),
        ),
      );
      final indicator = find.byKey(const Key('important-10'));
      expect(find.byIcon(Icons.star_border_rounded), findsNothing);
      final icon = t.widget<Icon>(
        find.descendant(of: indicator, matching: find.byType(Icon)),
      );
      expect(icon.color, Theme.of(t.element(indicator)).colorScheme.primary);
      await t.tap(indicator);
      await t.pump();
      expect(checks, 0);
      expect(desired, isEmpty);
      for (final label in ['수정', '삭제', '사진 분석 종류', '중요 물품 해제']) {
        await t.tap(find.byKey(const Key('item-menu-10')));
        await t.pumpAndSettle();
        await t.tap(find.text(label));
        await t.pumpAndSettle();
      }
      expect([edits, deletes, analyses], [1, 1, 1]);
      expect(desired, [false]);
      expect(checks, 0);
      // The tile renders the last stored item, never the desired bool.
      expect(indicator, findsOneWidget);
    },
  );

  for (final state in ['saving', 'failed', 'unknown']) {
    testWidgets(
      '$state importance blocks a second menu toggle while keeping feedback',
      (t) async {
        final desired = <bool>[];
        await t.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: Scaffold(
              body: ChecklistItemTile(
                item: items[1],
                stage: ChecklistStage.departure,
                onChanged: (_) {},
                onEdit: () {},
                onDelete: () {},
                onImportanceChanged: desired.add,
                importanceSaving: state == 'saving',
                importanceError: state == 'failed' ? '저장 실패' : null,
                importanceUnknown: state == 'unknown',
              ),
            ),
          ),
        );
        await expectImportanceDisabled(t, 1);
        expect(desired, isEmpty);
        if (state == 'saving') {
          expect(find.text('중요 표시 저장 중'), findsOneWidget);
        } else if (state == 'failed') {
          expect(find.text('저장 실패'), findsOneWidget);
        }
        expect(star(1), findsNothing);
      },
    );
  }

  testWidgets('A to B to A discards the old pending importance write', (
    t,
  ) async {
    await open(t);
    repository.pending = Completer<void>();
    await changeImportance(t, 1);
    await t.pump();
    auth.switchTo('bob');
    auth.switchTo('alice');
    await t.pumpAndSettle();
    repository.pending!.complete();
    await t.pumpAndSettle();
    expect((await db.listItems('alice', trip.id))[1].isImportant, isFalse);
    expect(find.text('중요 물품 여행'), findsOneWidget);
    expect(find.byKey(Key('important-error-${items[1].id}')), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'a covering dialog does not discard a saved star or close the wrong route',
    (t) async {
      await open(t);
      repository.pending = Completer<void>();
      await changeImportance(t, 1);
      await t.pump();
      final dialog = showDialog<void>(
        context: t.element(menu(1)),
        builder: (context) => AlertDialog(
          title: const Text('임시 화면'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('닫기'),
            ),
          ],
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('임시 화면'), findsOneWidget);
      repository.pending!.complete();
      await t.pumpAndSettle();
      expect(find.text('임시 화면'), findsOneWidget);
      await t.tap(find.text('닫기'));
      await t.pumpAndSettle();
      await dialog;
      expect(star(1), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'auth generation rejects a star completing before workspace disposal frame',
    (t) async {
      final race = _GenerationRaceRepository(db);
      repository = race;
      await open(t);
      repository.pending = Completer<void>();
      await changeImportance(t, 1);
      await t.pump();
      auth.switchTo('bob');
      auth.switchTo('alice');
      await t.idle(); // Deliver auth events without a rendering/disposal frame.
      repository.pending!.complete();
      for (var i = 0; i < 100 && !race.finished.isCompleted; i++) {
        await t.idle();
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 2)),
        );
      }
      expect(race.finished.isCompleted, isTrue);
      await t.runAsync(() async {
        expect((await db.listItems('alice', trip.id))[1].isImportant, isFalse);
      });
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );
}
