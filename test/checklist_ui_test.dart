import 'dart:async';

import 'package:chaenggyeotshot/features/storage/storage_failure.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

import 'auth_ui_test.dart' show FakeAuth;
import 'support/delegating_repository.dart';

class ControlledUIRepository extends DelegatingRepository {
  ControlledUIRepository(super.inner);
  Completer<void>? pendingCheck;
  Completer<void>? pendingDelete;
  bool failCheck = false;
  bool failDelete = false;
  int departureCheckCalls = 0;
  int returnCheckCalls = 0;
  @override
  Future<PackingItem> setDepartureChecked(
    String ownerId,
    int tripId,
    int itemId,
    bool checked,
  ) async {
    departureCheckCalls++;
    await pendingCheck?.future;
    if (failCheck) throw StateError('test disk failure');
    return super.setDepartureChecked(ownerId, tripId, itemId, checked);
  }

  @override
  Future<PackingItem> setReturnChecked(
    String ownerId,
    int tripId,
    int itemId,
    bool checked,
  ) {
    returnCheckCalls++;
    return super.setReturnChecked(ownerId, tripId, itemId, checked);
  }

  @override
  Future<void> deleteTrip(String ownerId, int tripId) async {
    await pendingDelete?.future;
    if (failDelete) throw StateError('test delete failure');
    return super.deleteTrip(ownerId, tripId);
  }
}

void main() {
  setUpAll(sqfliteFfiInit);
  late SqliteTripRepository database;
  late ControlledUIRepository repository;
  late FakeAuth auth;
  late Trip trip;
  late PackingItem towel;
  setUp(() async {
    database = await SqliteTripRepository.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    trip = await database.createTrip('alice', '제주 여행');
    towel = await database.addItem('alice', trip.id, '수건', 3, '숙소용');
    await database.addItem('alice', trip.id, '충전기', 1, '');
    repository = ControlledUIRepository(database);
    auth = FakeAuth()
      ..current = const AuthUser(id: 'alice', email: 'alice@example.com');
  });
  tearDown(() async {
    await auth.events.close();
    await database.close();
  });
  Future<void> start(WidgetTester tester) async {
    await tester.pumpWidget(
      ChaenggyeotshotApp(auth: auth, repository: repository),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('제주 여행'));
    await tester.pumpAndSettle();
  }

  Future<void> itemMenu(WidgetTester tester, String action) async {
    await tester.tap(find.byKey(Key('item-menu-${towel.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(action));
    await tester.pumpAndSettle();
  }

  Future<void> tripMenu(WidgetTester tester, String action) async {
    await tester.tap(find.byKey(const Key('detail-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(action));
    await tester.pumpAndSettle();
  }

  Finder check() => find.byKey(Key('check-${towel.id}'));

  testWidgets(
    'idle autosave copy is removed but record and add actions remain',
    (tester) async {
      await start(tester);
      expect(find.text('체크 자동 저장'), findsNothing);
      expect(find.byKey(const Key('save-record')), findsOneWidget);
      await tester.tap(find.byKey(const Key('detail-menu')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('add-item')), findsOneWidget);
    },
  );

  testWidgets(
    'empty checklist keeps starting actions without zero-count controls',
    (tester) async {
      for (final item in await database.listItems('alice', trip.id)) {
        await database.deleteItem('alice', trip.id, item.id);
      }
      await start(tester);
      expect(find.byKey(const Key('filter-all')), findsNothing);
      expect(find.byKey(const Key('filter-incomplete')), findsNothing);
      expect(find.byKey(const Key('save-record')), findsNothing);
      expect(find.text('저장할 대상이 없어요'), findsNothing);
      expect(find.text('0/0'), findsNothing);
      expect(find.byKey(const Key('add-item')), findsOneWidget);
    },
  );

  testWidgets('check uncheck and incomplete filter show whole-trip progress', (
    tester,
  ) async {
    await start(tester);
    expect(find.text('0/2'), findsOneWidget);
    await tester.tap(check());
    await tester.pumpAndSettle();
    expect(find.text('1/2'), findsOneWidget);
    await tester.tap(find.byKey(const Key('filter-incomplete')));
    await tester.pumpAndSettle();
    expect(find.text('수건'), findsNothing);
    expect(find.text('충전기'), findsOneWidget);
    expect(find.text('1/2'), findsOneWidget);
    await tester.tap(find.byKey(const Key('filter-incomplete')));
    await tester.pumpAndSettle();
    await tester.tap(check());
    await tester.pumpAndSettle();
    expect(find.text('0/2'), findsOneWidget);
  });

  testWidgets(
    'trip and item editors preserve checks and refresh title and root summary',
    (tester) async {
      await start(tester);
      await tester.tap(check());
      await tester.pumpAndSettle();
      await tripMenu(tester, '여행 이름 수정');
      await tester.enterText(find.byKey(const Key('trip-name')), '부산 여행');
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();
      expect(find.text('부산 여행'), findsOneWidget);
      await itemMenu(tester, '수정');
      expect(find.widgetWithText(TextFormField, '수건'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('item-name')), '큰 수건');
      await tester.enterText(find.byKey(const Key('item-quantity')), '5');
      await tester.enterText(find.byKey(const Key('item-memo')), '새 메모');
      await tester.tap(find.byKey(const Key('packing-item-save')));
      await tester.pumpAndSettle();
      expect(tester.widget<Checkbox>(check()).value, isTrue);
      expect(find.text('큰 수건'), findsOneWidget);
      expect(find.text('5개'), findsOneWidget);
      await tester.tap(find.byTooltip('뒤로'));
      await tester.pumpAndSettle();
      expect(find.text('부산 여행'), findsOneWidget);
      expect(find.text('1/2개'), findsOneWidget);
    },
  );

  testWidgets(
    'item deletion requires confirmation and cancel preserves the record',
    (tester) async {
      await start(tester);
      await itemMenu(tester, '삭제');
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      expect((await database.listItems('alice', trip.id)).length, 2);
      await itemMenu(tester, '삭제');
      await tester.tap(find.widgetWithText(FilledButton, '삭제'));
      await tester.pumpAndSettle();
      expect(find.text('수건'), findsNothing);
      expect(find.text('0/1'), findsOneWidget);
    },
  );

  for (final fail in [false, true]) {
    testWidgets(
      'pending checkbox respects back and save result (failure: $fail)',
      (tester) async {
        await start(tester);
        repository.pendingCheck = Completer<void>();
        repository.failCheck = fail;
        await tester.tap(check());
        await tester.pumpAndSettle();
        expect(tester.widget<Checkbox>(check()).value, isFalse);
        expect(find.text('0/2'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('제주 여행'), findsOneWidget);
        repository.pendingCheck!.complete();
        await tester.pumpAndSettle();
        expect(tester.widget<Checkbox>(check()).value, !fail);
        if (fail) {
          expect(
            find.text(
              '${const StorageFailure(StorageFailureCause.resultUnknown).message} 마지막 저장 확인한 체크를 표시해요.',
            ),
            findsOneWidget,
          );
        }
        expect(
          (await database.listItems('alice', trip.id)).first.departureChecked,
          !fail,
        );
      },
    );
  }

  testWidgets(
    'failed trip deletion keeps dialog and data then succeeds on retry',
    (tester) async {
      await start(tester);
      repository.failDelete = true;
      await tripMenu(tester, '여행 삭제');
      expect(find.text('여행을 삭제할까요?'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(trip.name),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('준비물 2항목'), findsOneWidget);
      expect(find.textContaining('그 안의 사진은 점검 기록에 남아요'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '여행 삭제'));
      await tester.pumpAndSettle();
      expect(find.text('삭제하지 못했어요. 다시 시도해주세요.'), findsOneWidget);
      expect((await database.listItems('alice', trip.id)).length, 2);
      repository.failDelete = false;
      await tester.tap(find.widgetWithText(FilledButton, '여행 삭제'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('travel-dashboard')), findsOneWidget);
      expect(find.text('제주 여행'), findsNothing);
      expect(await database.listTrips('alice'), isEmpty);
    },
  );

  testWidgets('account switch removes a pending old-account check and detail', (
    tester,
  ) async {
    await start(tester);
    repository.pendingCheck = Completer<void>();
    await tester.tap(check());
    await tester.pump();
    auth.switchTo('bob');
    await tester.pumpAndSettle();
    repository.pendingCheck!.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('travel-dashboard')), findsOneWidget);
    expect(find.text('제주 여행'), findsNothing);
    expect(find.text('수건'), findsNothing);
    expect(await database.listTrips('bob'), isEmpty);
  });

  testWidgets(
    'all-items view announces completion after the final saved check',
    (tester) async {
      await start(tester);
      final items = await database.listItems('alice', trip.id);
      for (final item in items) {
        await tester.tap(find.byKey(Key('check-${item.id}')));
        await tester.pumpAndSettle();
      }
      expect(find.text('2/2'), findsOneWidget);
    },
  );
}
