import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

import 'auth_ui_test.dart' show FakeAuth;
import 'return_controller_test.dart' show ControlledReturnRepository;

void main() {
  setUpAll(sqfliteFfiInit);
  late SqliteTripRepository db;
  late ControlledReturnRepository repo;
  late FakeAuth auth;
  late Trip trip;
  late PackingItem towel;
  setUp(() async {
    db = await SqliteTripRepository.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    trip = await db.createTrip('alice', '제주 여행');
    towel = await db.addItem('alice', trip.id, '수건', 3, '숙소용');
    await db.setDepartureChecked('alice', trip.id, towel.id, true);
    repo = ControlledReturnRepository(db);
    auth = FakeAuth()
      ..current = const AuthUser(id: 'alice', email: 'alice@example.com');
  });
  tearDown(() async {
    await auth.events.close();
    await db.close();
  });
  Future<void> start(WidgetTester t) async {
    await t.pumpWidget(ChaenggyeotshotApp(auth: auth, repository: repo));
    await t.pumpAndSettle();
    await t.tap(find.text('제주 여행'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('stage-return')));
    await t.pumpAndSettle();
  }

  Future<void> action(WidgetTester t, String key) async {
    final entry = find.byKey(Key(key));
    if (entry.hitTestable().evaluate().isEmpty) {
      await t.tap(find.byKey(const Key('detail-menu')));
      await t.pumpAndSettle();
    }
    await t.tap(entry);
    await t.pumpAndSettle();
  }

  void expectProgress(WidgetTester t, String stage) {
    expect(t.widget<Text>(find.byKey(Key('$stage-progress'))).data, '1/1');
  }

  testWidgets('return stage keeps its own check filter and progress', (
    t,
  ) async {
    await start(t);
    expect(
      (await db.listItems('alice', trip.id)).single.departureChecked,
      isTrue,
    );
    expect(
      t.widget<Checkbox>(find.byKey(Key('check-${towel.id}'))).value,
      isFalse,
    );
    await t.tap(find.byKey(Key('check-${towel.id}')));
    await t.pumpAndSettle();
    expectProgress(t, 'return');
    await t.tap(find.byKey(const Key('filter-incomplete')));
    await t.pumpAndSettle();
    expect(find.text('수건'), findsNothing);
    await t.tap(find.byKey(const Key('stage-departure')));
    await t.pumpAndSettle();
    expect(
      t.widget<Checkbox>(find.byKey(Key('check-${towel.id}'))).value,
      isTrue,
    );
    await t.tap(find.byTooltip('뒤로'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('travel-dashboard')), findsOneWidget);
    expect(find.text('출발 준비'), findsOneWidget);
    expect(find.text('1/1개'), findsOneWidget);
  });
  testWidgets(
    'return-only add exclusion reinclude editing and deletion remain reachable',
    (t) async {
      await start(t);
      await action(t, 'add-item');
      expect(find.textContaining('출발 목록에는 추가되지 않아요'), findsOneWidget);
      await t.enterText(find.byKey(const Key('item-name')), '기념품');
      await t.pump();
      await t.tap(find.byKey(const Key('packing-item-save')));
      await t.pumpAndSettle();
      final only = (await db.listItems('alice', trip.id)).last;
      expect(find.text('복귀 전용'), findsOneWidget);
      await t.tap(find.byKey(Key('check-${only.id}')));
      await t.pumpAndSettle();
      await action(t, 'return-targets-open');
      await t.tap(find.byKey(Key('return-target-${only.id}')));
      await t.pumpAndSettle();
      expect(
        t.widget<Switch>(find.byKey(Key('return-target-${only.id}'))).value,
        isFalse,
      );
      await t.tap(find.byKey(Key('target-menu-${only.id}')));
      await t.pumpAndSettle();
      await t.tap(find.text('수정'));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('item-name')), '새 기념품');
      await t.enterText(find.byKey(const Key('item-quantity')), '5');
      await t.pump();
      await t.tap(find.byKey(const Key('packing-item-save')));
      await t.pumpAndSettle();
      expect(find.text('새 기념품'), findsOneWidget);
      await t.tap(find.byKey(Key('return-target-${only.id}')));
      await t.pumpAndSettle();
      expect((await db.listItems('alice', trip.id)).last.returnChecked, isTrue);
      await t.tap(find.byKey(Key('target-menu-${only.id}')));
      await t.pumpAndSettle();
      await t.tap(find.text('삭제'));
      await t.pumpAndSettle();
      expect(find.textContaining('출발·복귀 체크'), findsOneWidget);
      await t.tap(find.widgetWithText(FilledButton, '삭제'));
      await t.pumpAndSettle();
      expect(find.text('새 기념품'), findsNothing);
      await t.tap(find.byKey(const Key('return-targets-close')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('stage-departure')));
      await t.pumpAndSettle();
      expectProgress(t, 'departure');
    },
  );
  testWidgets(
    'pending return check blocks stage switching and back then failure retains old check',
    (t) async {
      await start(t);
      repo.pending = Completer<void>();
      repo.fail = true;
      await t.tap(find.byKey(Key('check-${towel.id}')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('stage-departure')));
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byKey(const Key('return-progress')), findsOneWidget);
      expect(
        t.widget<Checkbox>(find.byKey(Key('check-${towel.id}'))).value,
        isFalse,
      );
      repo.pending!.complete();
      await t.pumpAndSettle();
      expect(
        find.text(
          '${const StorageFailure(StorageFailureCause.resultUnknown).message} 마지막 저장 확인한 체크를 표시해요.',
        ),
        findsOneWidget,
      );
    },
  );
  testWidgets(
    'target failure keeps switch; pending back and account replacement are safe',
    (t) async {
      await start(t);
      await action(t, 'return-targets-open');
      repo.pending = Completer<void>();
      repo.fail = true;
      await t.tap(find.byKey(Key('return-target-${towel.id}')));
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('복귀 대상 관리'), findsOneWidget);
      repo.pending!.complete();
      await t.pumpAndSettle();
      expect(
        t.widget<Switch>(find.byKey(Key('return-target-${towel.id}'))).value,
        isTrue,
      );
      expect(find.text('복귀 대상을 저장하지 못했어요. 다시 시도해주세요.'), findsOneWidget);
      repo.fail = false;
      repo.pending = Completer<void>();
      await t.tap(find.byKey(Key('return-target-${towel.id}')));
      await t.pump();
      auth.switchTo('bob');
      await t.pumpAndSettle();
      repo.pending!.complete();
      await t.pumpAndSettle();
      expect(find.text('수건'), findsNothing);
      expect(find.byKey(const Key('travel-dashboard')), findsOneWidget);
    },
  );
  testWidgets(
    'zero return targets omits empty progress and can reinclude saved checks',
    (t) async {
      await db.setReturnChecked('alice', trip.id, towel.id, true);
      await db.setReturnTarget('alice', trip.id, towel.id, false);
      await start(t);
      expect(find.text('복귀 대상 준비물이 없어요'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.byKey(const Key('filter-all')), findsNothing);
      await action(t, 'return-targets-open');
      await t.tap(find.byKey(Key('return-target-${towel.id}')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('return-targets-close')));
      await t.pumpAndSettle();
      expectProgress(t, 'return');
    },
  );
}
