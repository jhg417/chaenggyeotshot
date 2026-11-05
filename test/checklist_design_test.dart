import 'dart:async';

import 'package:chaenggyeotshot/features/storage/storage_failure.dart';

import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'auth_ui_test.dart' show FakeAuth;
import 'checklist_ui_test.dart' show ControlledUIRepository;

void main() {
  setUpAll(sqfliteFfiInit);
  late SqliteTripRepository db;
  late ControlledUIRepository repo;
  late FakeAuth auth;
  late Trip trip;
  late PackingItem towel;

  setUp(() async {
    db = await SqliteTripRepository.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    trip = await db.createTrip('alice', '제주 여행');
    towel = await db.addItem('alice', trip.id, '수건', 3, '욕실 선반');
    repo = ControlledUIRepository(db);
    auth = FakeAuth()
      ..current = const AuthUser(id: 'alice', email: 'alice@example.test');
  });
  tearDown(() async {
    await auth.events.close();
    await db.close();
  });

  Future<void> open(WidgetTester t) async {
    await t.pumpWidget(ChaenggyeotshotApp(auth: auth, repository: repo));
    await t.pumpAndSettle();
    await t.tap(find.text('제주 여행'));
    await t.pumpAndSettle();
  }

  testWidgets('filter text stays readable in selected and unselected states', (
    t,
  ) async {
    await db.addItem('alice', trip.id, '칫솔', 1, '');
    await open(t);
    Color? labelColor(String key) {
      final rich = t.widget<RichText>(
        find
            .descendant(
              of: find.byKey(Key(key)),
              matching: find.byType(RichText),
            )
            .first,
      );
      return rich.text.style?.color;
    }

    expect(labelColor('filter-all'), const Color(0xff345fc6));
    expect(labelColor('filter-incomplete'), const Color(0xff657087));
    await t.tap(find.byKey(const Key('filter-incomplete')));
    await t.pumpAndSettle();
    expect(labelColor('filter-incomplete'), const Color(0xff345fc6));
    expect(labelColor('filter-all'), const Color(0xff657087));
  });

  testWidgets(
    'large text editor remains usable above the keyboard and cancel keeps data',
    (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetViewInsets);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await open(t);
      await t.tap(find.byKey(const Key('add-item')));
      await t.pumpAndSettle();
      t.view.viewInsets = const FakeViewPadding(bottom: 240);
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('item-name')), '취소할 입력');
      await t.ensureVisible(find.byKey(const Key('item-memo')));
      await t.enterText(find.byKey(const Key('item-memo')), '키보드 위에서도 입력');
      await t.ensureVisible(find.text('취소'));
      await t.tap(find.text('취소'));
      await t.pumpAndSettle();
      expect((await db.listItems('alice', trip.id)).length, 1);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('name tap commits only its stage and menu never toggles check', (
    t,
  ) async {
    final semantics = t.ensureSemantics();
    try {
      await open(t);
      await t.tap(find.text('수건'));
      await t.pumpAndSettle();
      var saved = (await db.listItems('alice', trip.id)).single;
      expect([saved.departureChecked, saved.returnChecked], [true, false]);
      final node = t.getSemantics(find.byKey(Key('item-toggle-${towel.id}')));
      expect(node.label, '수건 출발 직접 완료');
      expect(node.value, contains('희망 수량 3개'));
      expect(repo.departureCheckCalls, 1);
      await t.tap(find.byKey(Key('check-${towel.id}')));
      await t.pumpAndSettle();
      expect(repo.departureCheckCalls, 2);
      expect(
        (await db.listItems('alice', trip.id)).single.departureChecked,
        isFalse,
      );
      await t.tap(find.byKey(Key('check-${towel.id}')));
      await t.pumpAndSettle();
      expect(repo.departureCheckCalls, 3);
      await t.tap(find.byKey(Key('item-menu-${towel.id}')));
      await t.pumpAndSettle();
      await t.tap(find.text('수정'));
      await t.pumpAndSettle();
      await t.tap(find.text('취소'));
      await t.pumpAndSettle();
      expect([repo.departureCheckCalls, repo.returnCheckCalls], [3, 0]);
      await t.tap(find.byKey(const Key('stage-return')));
      await t.pumpAndSettle();
      expect(find.text('출발 체크: 완료'), findsOneWidget);
      await t.tap(find.text('수건'));
      await t.pumpAndSettle();
      saved = (await db.listItems('alice', trip.id)).single;
      expect([saved.departureChecked, saved.returnChecked], [true, true]);
      expect([repo.departureCheckCalls, repo.returnCheckCalls], [3, 1]);
      await t.tap(find.byKey(const Key('stage-departure')));
      await t.pumpAndSettle();
      expect(
        t.widget<Checkbox>(find.byKey(Key('check-${towel.id}'))).value,
        isTrue,
      );
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('expanded check area retains committed state during failure', (
    t,
  ) async {
    await open(t);
    repo.pendingCheck = Completer<void>();
    repo.failCheck = true;
    await t.tap(find.text('수건'));
    await t.pumpAndSettle();
    expect(find.text('저장 중…'), findsOneWidget);
    final check = find.byKey(Key('check-${towel.id}'));
    expect(t.widget<Checkbox>(check).value, isFalse);
    expect(t.widget<Checkbox>(check).onChanged, isNull);
    repo.pendingCheck!.complete();
    await t.pumpAndSettle();
    expect(t.widget<Checkbox>(check).value, isFalse);
    expect(
      find.text(
        '${const StorageFailure(StorageFailureCause.resultUnknown).message} 마지막 저장 확인한 체크를 표시해요.',
      ),
      findsOneWidget,
    );
    repo.pendingCheck = null;
    repo.failCheck = false;
    await t.tap(find.text('수건'));
    await t.pumpAndSettle();
    expect(t.widget<Checkbox>(check).value, isTrue);
    expect(
      (await db.listItems('alice', trip.id)).single.returnChecked,
      isFalse,
    );
  });

  for (final scale in [1.5, 2.0]) {
    testWidgets('narrow checklist reflows at text scale $scale', (t) async {
      await t.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => t.binding.setSurfaceSize(null));
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final longItem = await db.addItem(
        'alice',
        trip.id,
        '휴대폰과 태블릿에 사용하는 아주 긴 이름의 충전기',
        999,
        '책상 아래 콘센트에서 확인하기\n긴 메모도 줄바꿈하며 끝까지 읽을 수 있어야 해요.',
      );
      await open(t);
      expect(t.takeException(), isNull);
      await t.scrollUntilVisible(
        find.byKey(Key('check-${longItem.id}')),
        160,
        scrollable: find.byType(Scrollable).last,
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(Key('check-${longItem.id}')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('save-record')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.widgetWithText(FilledButton, '이 상태로 저장'));
      await t.tap(find.widgetWithText(FilledButton, '이 상태로 저장'));
      await t.pumpAndSettle();
      final record = (await db.listInspectionRecords('alice')).records.single;
      expect([record.targetCount, record.completedCount], [2, 1]);
      await t.tap(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.byIcon(Icons.close),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      await t.drag(find.byType(Scrollable).last, const Offset(0, 2000));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('stage-return')));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.byKey(Key('check-${longItem.id}')),
        160,
        scrollable: find.byType(Scrollable).last,
      );
      await t.pumpAndSettle();
      expect(
        t.widget<Checkbox>(find.byKey(Key('check-${longItem.id}'))).value,
        isFalse,
      );
      expect(find.byKey(const Key('add-item')), findsOneWidget);
      await t.tap(find.byKey(const Key('add-item')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('item-name')), findsOneWidget);
      await t.tap(find.text('취소'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('복귀 대상 관리'),
        -160,
        scrollable: find.byType(Scrollable).last,
      );
      await t.pumpAndSettle();
      await t.tap(find.text('복귀 대상 관리'));
      await t.pumpAndSettle();
      final target = find.byKey(Key('return-target-${longItem.id}'));
      await t.scrollUntilVisible(
        target,
        100,
        scrollable: find.byType(Scrollable).last,
      );
      await t.pumpAndSettle();
      await t.tap(target);
      await t.pumpAndSettle();
      expect((await db.listItems('alice', trip.id)).last.returnTarget, isFalse);
      await t.ensureVisible(target);
      await t.pumpAndSettle();
      await t.tap(target);
      await t.pumpAndSettle();
      final restored = (await db.listItems('alice', trip.id)).last;
      expect(
        [
          restored.returnTarget,
          restored.departureChecked,
          restored.returnChecked,
        ],
        [true, true, false],
      );
      await t.tap(find.text('닫기'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }
}
