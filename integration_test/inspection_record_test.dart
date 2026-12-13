import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';
import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

import '../test/support/pre_importance_snapshot.dart';

import '../test/support/legacy_database.dart';

class _FixtureAuth implements AuthGateway {
  @override
  Future<void> sendPasswordResetEmail(String email) async {}

  @override
  Stream<AuthUser?> authStateChanges() =>
      Stream.value(const AuthUser(id: 'alice', email: 'history@example.test'));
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
  testWidgets(
    'native v3 upgrade preserves every current value and history survives source deletion and reopen',
    (tester) async {
      final file = path.join(
        await getDatabasesPath(),
        'record-native-${DateTime.now().microsecondsSinceEpoch}.db',
      );
      await createReturningDatabase(databaseFactory, file);
      final old = await databaseFactory.openDatabase(file);
      final original = [
        await old.query('trips', orderBy: 'id'),
        await old.query('packing_items', orderBy: 'id'),
      ];
      await old.close();
      var repo = await SqliteTripRepository.open(databasePath: file);
      try {
        final opened = await databaseFactory.openDatabase(file);
        expect(await opened.getVersion(), tripDatabaseVersion);
        expect([
          beforeImportanceRows(await opened.query('trips', orderBy: 'id')),
          beforeImportanceRows(
            await opened.query('packing_items', orderBy: 'id'),
          ),
        ], original);
        final dep = await repo.saveInspectionRecord(
          'alice',
          41,
          ChecklistStage.departure,
          'dep',
        );
        final ret = await repo.saveInspectionRecord(
          'alice',
          41,
          ChecklistStage.returning,
          'ret',
        );
        expect(
          [
            dep.summary.completedCount,
            dep.summary.targetCount,
            ret.summary.completedCount,
            ret.summary.targetCount,
          ],
          [1, 2, 2, 2],
        );
        expect([
          await opened.query('trips', orderBy: 'id'),
          await opened.query('packing_items', orderBy: 'id'),
        ], original);
        expect(
          (await repo.saveInspectionRecord(
            'alice',
            41,
            ChecklistStage.returning,
            'ret',
          )).summary.id,
          ret.summary.id,
        );
        await repo.deleteTrip('alice', 41);
        await repo.close();
        repo = await SqliteTripRepository.open(databasePath: file);
        final restored = await repo.getInspectionRecord(
          'alice',
          ret.summary.id,
        );
        expect(restored.summary.sourceTripExists, isFalse);
        expect(restored.items.length, 3);
        expect(restored.items.first.returnChecked, isTrue);
        await repo.deleteInspectionRecord('alice', dep.summary.id);
        expect((await repo.listInspectionRecords('alice')).records.length, 1);
        expect((await repo.listItems('bob', 42)).single.id, 83);
      } finally {
        await repo.close();
        await deleteDatabase(file);
      }
    },
  );
  testWidgets(
    'native UI saves incomplete snapshot displays read-only history and keeps it after trip deletion',
    (tester) async {
      final folder = await getDatabasesPath();
      final file = path.join(
        folder,
        'record-ui-${DateTime.now().microsecondsSinceEpoch}.db',
      );
      final repo = await SqliteTripRepository.open(databasePath: file);
      try {
        final trip = await repo.createTrip('alice', '제주 여행');
        final towel = await repo.addItem(
          'alice',
          trip.id,
          '수건',
          3,
          '숙소에서 사용할 수건',
        );
        await repo.addItem('alice', trip.id, '충전기', 1, 'USB-C');
        await repo.addReturnItem('alice', trip.id, '기념품', 2, '여행 중 구입');
        await repo.setDepartureChecked('alice', trip.id, towel.id, true);
        await tester.pumpWidget(
          ChaenggyeotshotApp(auth: _FixtureAuth(), repository: repo),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('제주 여행'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('filter-incomplete')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('save-record')));
        await tester.pumpAndSettle();
        expect(find.textContaining('미완료 1개'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, '이 상태로 저장'));
        await tester.pumpAndSettle();
        final saved = (await repo.listInspectionRecords('alice'))
            .records
            .single;
        expect(
          [saved.totalItemCount, saved.targetCount, saved.completedCount],
          [3, 2, 1],
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('기록 보기'));
        await tester.pumpAndSettle();
        expect(find.byType(Checkbox), findsNothing);
        expect(find.text('수건'), findsOneWidget);
        await binding.convertFlutterSurfaceToImage();
        await tester.pumpAndSettle();
        await File(path.join(folder, 'inspection-record-preview.png'))
            .writeAsBytes(await binding.takeScreenshot('inspection-record'));
        await tester.tap(find.byTooltip('뒤로'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('detail-menu')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('여행 삭제'));
        await tester.pumpAndSettle();
        expect(find.textContaining('기록과 그 안의 사진은 점검 기록에 남아요'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, '여행 삭제'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('open-records')));
        await tester.pumpAndSettle();
        expect(find.textContaining('삭제된 여행의 기록'), findsOneWidget);
        await tester.tap(find.byKey(Key('record-${saved.id}')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('record-detail-menu')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('기록 삭제'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, '삭제'));
        await tester.pumpAndSettle();
        expect(find.text('아직 저장한 점검 기록이 없어요'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      } finally {
        await repo.close();
        await deleteDatabase(file);
      }
    },
  );
}
