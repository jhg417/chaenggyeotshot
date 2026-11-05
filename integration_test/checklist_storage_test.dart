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
  Stream<AuthUser?> authStateChanges() => Stream.value(
    const AuthUser(id: 'alice', email: 'checklist@example.test'),
  );
  @override
  Future<void> register(String email, String password) =>
      throw UnsupportedError('Isolated UI fixture');
  @override
  Future<void> signIn(String email, String password) =>
      throw UnsupportedError('Isolated UI fixture');
  @override
  Future<void> signOut() async {}
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('native v1 migration edits checks reopen and save latency', (
    tester,
  ) async {
    final file = path.join(
      await getDatabasesPath(),
      'checklist-migration-${DateTime.now().microsecondsSinceEpoch}.db',
    );
    await createLegacyDatabase(databaseFactory, file);
    var repository = await SqliteTripRepository.open(databasePath: file);
    try {
      expect((await repository.listItems('alice', 41)).first.memo, '숙소용\n큰 수건');
      expect(
        (await repository.listItems('alice', 41)).first.departureChecked,
        isFalse,
      );
      final durations = <double>[];
      for (var index = 0; index < 20; index++) {
        final timer = Stopwatch()..start();
        await repository.setDepartureChecked('alice', 41, 81, index.isEven);
        timer.stop();
        durations.add(timer.elapsedMicroseconds / 1000);
      }
      durations.sort();
      debugPrint(
        'CHECKLIST_SQLITE_SAVE_MS n=20 min=${durations.first.toStringAsFixed(2)} median=${durations[10].toStringAsFixed(2)} max=${durations.last.toStringAsFixed(2)}',
      );
      await repository.setDepartureChecked('alice', 41, 81, true);
      await repository.updateItem('alice', 41, 81, '새 이름', 5, '수정 메모');
      await repository.updateTrip('alice', 41, '수정 여행');
      await repository.close();
      repository = await SqliteTripRepository.open(databasePath: file);
      expect(
        (await repository.listItems('alice', 41)).first.departureChecked,
        isTrue,
      );
      expect((await repository.listItems('alice', 41)).first.quantity, 5);
      expect((await repository.listTrips('alice')).single.completedCount, 1);
      await expectLater(
        repository.deleteItem('bob', 41, 81),
        throwsA(isA<TripAccessException>()),
      );
      await repository.deleteItem('alice', 41, 82);
      await repository.deleteTrip('alice', 41);
      expect(await repository.listTrips('alice'), isEmpty);
      expect((await repository.listItems('bob', 42)).single.id, 83);
    } finally {
      await repository.close();
      await deleteDatabase(file);
    }
  });

  testWidgets(
    'native UI saves a check and filters it with whole-trip progress',
    (tester) async {
      final folder = await getDatabasesPath();
      final file = path.join(
        folder,
        'checklist-ui-${DateTime.now().microsecondsSinceEpoch}.db',
      );
      final repository = await SqliteTripRepository.open(databasePath: file);
      try {
        final trip = await repository.createTrip('alice', '제주 여행 · 출발 준비');
        final towel = await repository.addItem(
          'alice',
          trip.id,
          '수건',
          3,
          '숙소에서 사용할 수건',
        );
        await repository.addItem('alice', trip.id, '충전기', 1, 'USB-C 케이블');
        await tester.pumpWidget(
          ChaenggyeotshotApp(auth: _FixtureAuth(), repository: repository),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(trip.name));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key('check-${towel.id}')));
        await tester.pumpAndSettle();
        expect(find.textContaining('1 / 2항목 완료'), findsOneWidget);
        expect(
          (await repository.listItems('alice', trip.id)).first.departureChecked,
          isTrue,
        );
        await tester.tap(find.byKey(const Key('filter-incomplete')));
        await tester.pumpAndSettle();
        expect(find.text('수건'), findsNothing);
        expect(find.text('충전기'), findsOneWidget);
        await tester.tap(find.byKey(const Key('filter-all')));
        await tester.pumpAndSettle();
        await binding.convertFlutterSurfaceToImage();
        await tester.pumpAndSettle();
        final screenshot = await binding.takeScreenshot('departure-checklist');
        await File(path.join(folder, 'checklist-preview.png'))
            .writeAsBytes(screenshot);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      } finally {
        await repository.close();
        await deleteDatabase(file);
      }
    },
  );
}
