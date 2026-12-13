import 'dart:typed_data';

import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_coordinator.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_gateway.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_image.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../test/support/analysis_fixture.dart';

class _Auth implements AuthGateway {
  @override
  Future<void> sendPasswordResetEmail(String email) async {}

  @override
  Stream<AuthUser?> authStateChanges() =>
      Stream.value(const AuthUser(id: 'alice', email: 'review@example.test'));
  @override
  Future<void> register(String email, String password) async {}
  @override
  Future<void> signIn(String email, String password) async {}
  @override
  Future<void> signOut() async {}
}

class _Images implements AnalysisImageSource {
  @override
  Future<Uint8List> prepare(StagePhoto photo) async => Uint8List.fromList([1]);
}

class _Gateway implements AnalysisGateway {
  int calls = 0;
  @override
  bool get configured => true;
  @override
  Future<AnalysisResponse> analyze(AnalysisInput input) async {
    calls++;
    return AnalysisResponse({
      for (final kind in input.kinds)
        kind: const AnalysisFinding(AnalysisVerdict.seen, '합성 시험 판정'),
    });
  }
}

Future<void> _until(WidgetTester tester, bool Function() condition) async {
  for (var i = 0; i < 300; i++) {
    await tester.pump(const Duration(milliseconds: 30));
    if (condition()) return;
  }
  fail('Native return review did not reach expected state');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'return analysis opens explicit bulk review and preserves departure photos and history',
    (tester) async {
      final file = p.join(
        await getDatabasesPath(),
        'return-review-${DateTime.now().microsecondsSinceEpoch}.db',
      );
      await createAnalysisV5(file, factory: databaseFactory);
      var repo = await SqliteTripRepository.open(databasePath: file);
      final db = await openDatabase(file);
      final oldItems = await repo.listItems('alice', 41);
      final oldPhotos = await db.query('stage_photos', orderBy: 'photo_id');
      final oldRecords = await db.query('inspection_records', orderBy: 'id');
      final oldRecordItems = await db.query('inspection_record_items');
      await repo.setAnalysisKind('alice', 41, 81, AnalysisKind.toothbrush);
      final gateway = _Gateway();
      final analysis = AnalysisCoordinator(
        ownerId: 'alice',
        repository: repo,
        gateway: gateway,
        images: _Images(),
      )..transmissionAcknowledged = true;
      try {
        await tester.pumpWidget(
          ChaenggyeotshotApp(
            auth: _Auth(),
            repository: repo,
            createAnalysis: (_) => analysis,
          ),
        );
        await _until(tester, () => find.text('기존 제주 여행').evaluate().isNotEmpty);
        await tester.pumpAndSettle();
        await tester.tap(find.text('기존 제주 여행'));
        await _until(
          tester,
          () => find.byKey(const Key('stage-return')).evaluate().isNotEmpty,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('stage-return')));
        await tester.pumpAndSettle();
        final start = find.byKey(const Key('analysis-start-returning'));
        await tester.scrollUntilVisible(
          start,
          220,
          scrollable: find.byType(Scrollable).first,
        );
        await Scrollable.ensureVisible(tester.element(start), alignment: .5);
        await tester.pumpAndSettle();
        await tester.tap(start);
        await _until(
          tester,
          () => find.text('복귀 체크리스트 확인').evaluate().isNotEmpty,
        );
        await tester.pumpAndSettle();
        expect(gateway.calls, 1);
        for (final item in oldItems.where((item) => item.returnTarget)) {
          expect(
            tester
                .widget<CheckboxListTile>(
                  find.byKey(Key('return-review-select-${item.id}')),
                )
                .value,
            item.returnChecked,
          );
        }
        await tester.tap(find.byKey(const Key('return-review-select-all')));
        await tester.tap(find.byKey(const Key('return-review-save')));
        await _until(
          tester,
          () => find.byKey(const Key('return-review-save')).evaluate().isEmpty,
        );
        final saved = await repo.listItems('alice', 41);
        for (final old in oldItems) {
          final item = saved.singleWhere((value) => value.id == old.id);
          expect(item.departureChecked, old.departureChecked);
          expect(
            item.returnChecked,
            old.returnTarget ? true : old.returnChecked,
          );
          expect(
            [
              item.name,
              item.quantity,
              item.memo,
              item.returnTarget,
              item.isReturnOnly,
            ],
            [
              old.name,
              old.quantity,
              old.memo,
              old.returnTarget,
              old.isReturnOnly,
            ],
          );
        }
        expect(await db.query('stage_photos', orderBy: 'photo_id'), oldPhotos);
        expect(await db.query('inspection_records', orderBy: 'id'), oldRecords);
        expect(await db.query('inspection_record_items'), oldRecordItems);
        expect(await db.getVersion(), tripDatabaseVersion);
        await tester.pumpWidget(const SizedBox.shrink());
        await repo.close();
        repo = await SqliteTripRepository.open(databasePath: file);
        expect(
          (await repo.listItems('alice', 41))
              .where((item) => item.returnTarget)
              .every((item) => item.returnChecked),
          isTrue,
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        analysis.dispose();
        await repo.close();
        // This uniquely named fixture is independent of chaenggyeotshot.db.
        await deleteDatabase(file);
      }
    },
  );
}
