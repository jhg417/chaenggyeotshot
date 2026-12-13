import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';
import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

import '../test/support/legacy_database.dart';

class _FixtureAuth implements AuthGateway {
  @override
  Future<void> sendPasswordResetEmail(String email) async {}

  @override
  Stream<AuthUser?> authStateChanges() =>
      Stream.value(const AuthUser(id: 'alice', email: 'return@example.test'));
  @override
  Future<void> register(String email, String password) =>
      throw UnsupportedError('Isolated fixture');
  @override
  Future<void> signIn(String email, String password) =>
      throw UnsupportedError('Isolated fixture');
  @override
  Future<void> signOut() async {}
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  Future<void> waitForNative(
    WidgetTester tester,
    bool Function() condition,
  ) async {
    for (var frame = 0; frame < 200; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (condition()) return;
    }
    fail('Native UI did not finish its pending save');
  }

  testWidgets(
    'native v2 upgrade preserves departure and persists independent return settings',
    (tester) async {
      final file = path.join(
        await getDatabasesPath(),
        'return-migration-${DateTime.now().microsecondsSinceEpoch}.db',
      );
      await createDepartureDatabase(databaseFactory, file);
      var repo = await SqliteTripRepository.open(databasePath: file);
      try {
        final old = (await repo.listItems('alice', 41)).first;
        expect(old.departureChecked, isTrue);
        expect(old.returnChecked, isFalse);
        expect(old.memo, '숙소용\n큰 수건');
        await repo.setReturnChecked('alice', 41, 81, true);
        await repo.setReturnTarget('alice', 41, 81, false);
        final only = await repo.addReturnItem('alice', 41, '기념품', 2, '여행 중 구입');
        await repo.setReturnChecked('alice', 41, only.id, true);
        await repo.close();
        repo = await SqliteTripRepository.open(databasePath: file);
        await repo.setReturnTarget('alice', 41, 81, true);
        final restored = (await repo.listItems('alice', 41)).first;
        expect(restored.departureChecked, isTrue);
        expect(restored.returnChecked, isTrue);
        final summary = (await repo.listTrips('alice')).single;
        expect(
          [
            summary.itemCount,
            summary.departureItemCount,
            summary.completedCount,
            summary.returnItemCount,
            summary.returnCompletedCount,
          ],
          [3, 2, 1, 3, 2],
        );
        await repo.deleteTrip('alice', 41);
        expect((await repo.listItems('bob', 42)).single.id, 83);
      } finally {
        await repo.close();
        await deleteDatabase(file);
      }
    },
  );
  testWidgets(
    'native return UI target management return-only addition and independent departure',
    (tester) async {
      final folder = await getDatabasesPath();
      final file = path.join(
        folder,
        'return-ui-${DateTime.now().microsecondsSinceEpoch}.db',
      );
      final repo = await SqliteTripRepository.open(databasePath: file);
      try {
        Future<void> openAction(String key) async {
          final action = find.byKey(Key(key));
          if (action.hitTestable().evaluate().isEmpty) {
            await tester.tap(find.byKey(const Key('detail-menu')));
            await tester.pumpAndSettle();
          }
          await tester.tap(action);
          await tester.pumpAndSettle();
        }

        final trip = await repo.createTrip('alice', '제주 여행 · 복귀 점검');
        final towel = await repo.addItem(
          'alice',
          trip.id,
          '수건',
          3,
          '숙소에서 사용한 수건',
        );
        await repo.setDepartureChecked('alice', trip.id, towel.id, true);
        await tester.pumpWidget(
          ChaenggyeotshotApp(auth: _FixtureAuth(), repository: repo),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(trip.name));
        await tester.pumpAndSettle();
        await binding.convertFlutterSurfaceToImage();
        await tester.pumpAndSettle();
        await File(path.join(folder, 'teal-departure-preview.png'))
            .writeAsBytes(await binding.takeScreenshot('teal-departure'));
        await tester.tap(find.byKey(const Key('stage-return')));
        await tester.pumpAndSettle();
        expect(
          (await repo.listItems('alice', trip.id)).single.departureChecked,
          isTrue,
        );
        expect(
          tester.widget<Checkbox>(find.byKey(Key('check-${towel.id}'))).value,
          isFalse,
        );
        await tester.tap(find.text('수건'));
        await tester.pumpAndSettle();
        await waitForNative(
          tester,
          () =>
              tester
                  .widget<Checkbox>(find.byKey(Key('check-${towel.id}')))
                  .value ==
              true,
        );
        await openAction('add-item');
        await tester.enterText(find.byKey(const Key('item-name')), '기념품');
        await tester.pump();
        await tester.tap(find.byKey(const Key('packing-item-save')));
        await tester.pumpAndSettle();
        await waitForNative(
          tester,
          () => find.byKey(const Key('item-name')).evaluate().isEmpty,
        );
        final only = (await repo.listItems('alice', trip.id)).last;
        await tester.scrollUntilVisible(
          find.byKey(Key('item-menu-${only.id}')),
          120,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(find.byKey(Key('item-menu-${only.id}')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('수정'));
        await tester.pumpAndSettle();
        final guidance = tester.getRect(
          find.textContaining('출발 목록에는 추가되지 않아요'),
        );
        final nameLabel = tester.getRect(find.text('준비물 이름'));
        expect(nameLabel.top, greaterThanOrEqualTo(guidance.bottom + 8));
        await tester.pumpAndSettle();
        await File(path.join(folder, 'return-editor-preview.png'))
            .writeAsBytes(await binding.takeScreenshot('return-only-editor'));
        await tester.enterText(find.byKey(const Key('item-quantity')), '2');
        await tester.pump();
        await tester.tap(find.byKey(const Key('packing-item-save')));
        await tester.pumpAndSettle();
        await waitForNative(
          tester,
          () => find.byKey(const Key('item-name')).evaluate().isEmpty,
        );
        expect((await repo.listItems('alice', trip.id)).last.quantity, 2);

        await openAction('return-targets-open');
        await tester.tap(find.byKey(Key('return-target-${towel.id}')));
        await tester.pumpAndSettle();
        await repo.listItems('alice', trip.id);
        await tester.pumpAndSettle();
        await waitForNative(
          tester,
          () =>
              tester
                  .widget<TextButton>(find.widgetWithText(TextButton, '닫기'))
                  .onPressed !=
              null,
        );
        await tester.tap(find.byKey(const Key('return-targets-close')));
        await tester.pumpAndSettle();
        expect(find.text('수건'), findsNothing);
        await openAction('return-targets-open');
        await tester.tap(find.byKey(Key('return-target-${towel.id}')));
        await tester.pumpAndSettle();
        await repo.listItems('alice', trip.id);
        await tester.pumpAndSettle();
        await waitForNative(
          tester,
          () =>
              tester
                  .widget<TextButton>(find.widgetWithText(TextButton, '닫기'))
                  .onPressed !=
              null,
        );
        await tester.tap(find.byKey(const Key('return-targets-close')));
        await tester.pumpAndSettle();
        expect(
          tester.widget<Checkbox>(find.byKey(Key('check-${towel.id}'))).value,
          isTrue,
        );
        // The bulk-review action adds height above the lazy item list. Scroll
        // the return-only row into view before asserting its visible badge.
        expect(
          (await repo.listItems(
            'alice',
            trip.id,
          )).singleWhere((item) => item.id == only.id).isReturnOnly,
          isTrue,
        );
        await tester.scrollUntilVisible(
          find.byKey(Key('check-${only.id}')),
          140,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pumpAndSettle();
        expect(find.text('여행 중 추가 · 복귀 전용'), findsOneWidget);
        await tester.pumpAndSettle();
        await File(path.join(folder, 'return-preview.png'))
            .writeAsBytes(await binding.takeScreenshot('return-checklist'));
        await tester.scrollUntilVisible(
          find.byKey(const Key('stage-departure')),
          -140,
          scrollable: find.byType(Scrollable).last,
        );
        await Scrollable.ensureVisible(
          tester.element(find.byKey(const Key('stage-departure'))),
          alignment: .5,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('stage-departure')));
        await tester.pumpAndSettle();
        expect(find.text('기념품'), findsNothing);
        expect(find.textContaining('1 / 1항목 완료'), findsOneWidget);
        expect((await repo.listItems('alice', trip.id)).last.id, only.id);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      } finally {
        await repo.close();
        await deleteDatabase(file);
      }
    },
  );
}
