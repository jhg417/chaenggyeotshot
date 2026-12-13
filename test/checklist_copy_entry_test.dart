import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/travel_tools/checklist_copy_link.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/features/trips/trip_workspace.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'auth_ui_test.dart' show FakeAuth;
import 'support/storage_test_operation.dart';

void main() {
  testWidgets('a received link waits for the open sheet to close', (t) async {
    sqfliteFfiInit();
    final db = await SqliteTripRepository.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    final auth = FakeAuth();
    final pending = ValueNotifier<String?>(null);
    addTearDown(() async {
      pending.dispose();
      await auth.events.close();
      await db.close();
    });
    await t.pumpWidget(
      MaterialApp(
        home: TripWorkspace(
          user: const AuthUser(id: 'b', email: 'test@example.test'),
          auth: auth,
          repository: db,
          pendingInvite: pending,
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('travel-library')));
    await t.pumpAndSettle();
    final entry = find.text('공유받은 목록 가져오기');
    await t.ensureVisible(entry);
    await t.tap(entry);
    await t.pumpAndSettle();
    pending.value = ChecklistCopyLink.create('외부에서 받은 목록', [
      (name: '수건', quantity: 2),
    ]);
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('공유 목록 미리보기'), findsNothing);
    expect(pending.value, isNotNull);
    await t.tap(find.byTooltip('공유 목록 가져오기 닫기'));
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('외부에서 받은 목록'), findsOneWidget);
    expect(pending.value, isNull);
    expect(await db.listTrips('b'), isEmpty);
    await t.pumpWidget(const SizedBox());
    await t.pumpAndSettle();
  });

  testWidgets(
    'personal app receives a copy link before sign-in and requires recipient approval',
    (t) async {
      sqfliteFfiInit();
      final db = (await t.runAsync(
        () => SqliteTripRepository.open(
          factory: databaseFactoryFfiNoIsolate,
          databasePath: inMemoryDatabasePath,
        ),
      ))!;
      final auth = FakeAuth();
      final a = (await pumpStorageOperation(
        t,
        () => db.createTrip('a', '같이 가는 여행'),
      ))!;
      final cable = (await pumpStorageOperation(
        t,
        () => db.addItem('a', a.id, '충전기', 2, '개인 메모'),
      ))!;
      await pumpStorageOperation(
        t,
        () => db.setDepartureChecked('a', a.id, cable.id, true),
      );
      final link = ChecklistCopyLink.create(a.name, [
        (name: cable.name, quantity: cable.quantity),
      ]);
      final messenger = t.binding.defaultBinaryMessenger;
      const channel = MethodChannel('chaenggyeotshot/shared_invite');
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'takeInvite' ? link : null,
      );
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        await auth.events.close();
        await db.close();
      });
      await t.pumpWidget(ChaenggyeotshotApp(auth: auth, repository: db));
      await t.pumpAndSettle();
      expect(find.text('내 여행에 저장'), findsNothing);
      auth.switchTo('b');
      await t.pumpAndSettle();
      expect(find.text('내 여행에 저장'), findsOneWidget);
      expect(
        (await pumpStorageOperation(t, () => db.listTrips('b')))!,
        isEmpty,
      );
      await t.tap(find.text('내 여행에 저장'));
      await t.pumpAndSettle();
      final received = (await pumpStorageOperation(
        t,
        () => db.listTrips('b'),
      ))!.single;
      final item = (await pumpStorageOperation(
        t,
        () => db.listItems('b', received.id),
      ))!.single;
      expect((item.name, item.quantity, item.memo), ('충전기', 2, ''));
      expect(item.departureChecked || item.returnChecked, isFalse);
      expect(
        (await pumpStorageOperation(
          t,
          () => db.listItems('a', a.id),
        ))!.single.departureChecked,
        isTrue,
      );
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
    },
  );
}
