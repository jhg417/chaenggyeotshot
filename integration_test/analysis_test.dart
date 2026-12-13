import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_coordinator.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_gateway.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_image.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../test/support/analysis_fixture.dart';

class _Auth implements AuthGateway {
  @override
  Future<void> sendPasswordResetEmail(String email) async {}

  @override
  Stream<AuthUser?> authStateChanges() =>
      Stream.value(const AuthUser(id: 'alice', email: 'analysis@example.test'));
  @override
  Future<void> signIn(String email, String password) async {}
  @override
  Future<void> register(String email, String password) async {}
  @override
  Future<void> signOut() async {}
}

class _Gateway implements AnalysisGateway {
  final response = Completer<AnalysisResponse>();
  int calls = 0;
  @override
  bool get configured => true;
  @override
  Future<AnalysisResponse> analyze(AnalysisInput input) {
    calls++;
    expect(input.image.length, lessThanOrEqualTo(4 * 1024 * 1024));
    expect(input.kinds, [AnalysisKind.toothbrush]);
    return response.future;
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  Future<void> until(WidgetTester tester, bool Function() condition) async {
    for (var i = 0; i < 300; i++) {
      await tester.pump(const Duration(milliseconds: 30));
      if (condition()) return;
    }
    fail('Native analysis UI did not reach expected state');
  }

  testWidgets(
    'native v5 preservation and photo verdict override restore keep independent checks and history',
    (tester) async {
      final tag = DateTime.now().microsecondsSinceEpoch.toString();
      final dbFile = path.join(
        await getDatabasesPath(),
        'analysis-test-$tag.db',
      );
      final root = Directory(
        path.join(
          (await getApplicationDocumentsDirectory()).path,
          'analysis-test-$tag',
        ),
      );
      await root.create();
      await createAnalysisV5(dbFile, factory: databaseFactory);
      var db = await openDatabase(dbFile);
      final files = PhotoFileStore(root);
      final image = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      );
      for (final prefix in ['a', 'b']) {
        final file = files.objectFile(prefix * 48);
        await file.parent.create(recursive: true);
        await file.writeAsBytes(image);
      }
      await db.update('stage_photos', {'byte_length': image.length});
      final before = await originalValues(db);
      await db.close();
      var repo = await SqliteTripRepository.open(databasePath: dbFile);
      db = await openDatabase(dbFile);
      expect(await db.getVersion(), tripDatabaseVersion);
      expect(await originalValues(db), before);
      await repo.setAnalysisKind('alice', 41, 81, AnalysisKind.toothbrush);
      await repo.setAnalysisKind('alice', 41, 82, AnalysisKind.toothbrush);
      final gateway = _Gateway();
      final analysis = AnalysisCoordinator(
        ownerId: 'alice',
        repository: repo,
        gateway: gateway,
        images: StoredAnalysisImageSource(files),
      );
      try {
        await tester.pumpWidget(
          ChaenggyeotshotApp(
            auth: _Auth(),
            repository: repo,
            createAnalysis: (_) => analysis,
          ),
        );
        await until(tester, () => find.text('기존 제주 여행').evaluate().isNotEmpty);
        await tester.pumpAndSettle();
        await tester.tap(find.text('기존 제주 여행'));
        await until(
          tester,
          () => find.byType(CustomScrollView).evaluate().isNotEmpty,
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const Key('departure-comparison-expand')),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await Scrollable.ensureVisible(
          tester.element(find.byKey(const Key('departure-comparison-expand'))),
          alignment: .5,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('departure-comparison-expand')));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const Key('analysis-start-departure')),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await Scrollable.ensureVisible(
          tester.element(find.byKey(const Key('analysis-start-departure'))),
          alignment: .5,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('analysis-start-departure')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('분석 시작'));
        await tester.pump(const Duration(milliseconds: 400));
        await until(tester, () => gateway.calls == 1);
        await tester.scrollUntilVisible(
          find.byKey(const Key('check-81')),
          -180,
          scrollable: find.byType(Scrollable).first,
        );
        await Scrollable.ensureVisible(
          tester.element(find.byKey(const Key('check-81'))),
          alignment: .5,
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('check-81')));
        await until(
          tester,
          () =>
              tester
                  .widget<Checkbox>(find.byKey(const Key('check-81')))
                  .value ==
              false,
        );
        final checked = await repo.listItems('alice', 41);
        expect(checked.first.departureChecked, isFalse);
        expect(checked.first.returnChecked, isTrue);
        gateway.response.complete(
          AnalysisResponse({
            AnalysisKind.toothbrush: const AnalysisFinding(
              AnalysisVerdict.seen,
              '칫솔 형태가 보임',
            ),
          }),
        );
        await until(
          tester,
          () =>
              !analysis.busy &&
              analysis.overview(41, ChecklistStage.departure)?.results.length ==
                  2,
        );
        await tester.ensureVisible(find.byKey(const Key('analysis-result-81')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('analysis-result-81')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('verdict-not_seen')));
        await tester.tap(find.byKey(const Key('analysis-verdict-save')));
        await until(
          tester,
          () =>
              find.byKey(const Key('analysis-verdict-save')).evaluate().isEmpty,
        );
        final changed = await repo.getAnalysis(
          'alice',
          41,
          ChecklistStage.departure,
        );
        expect(changed.results[81]!.effective, AnalysisVerdict.notSeen);
        expect(changed.results[82]!.effective, AnalysisVerdict.seen);
        expect(
          (await repo.getAnalysis(
            'alice',
            41,
            ChecklistStage.returning,
          )).results,
          isEmpty,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await repo.close();
        repo = await SqliteTripRepository.open(databasePath: dbFile);
        final restored = await repo.getAnalysis(
          'alice',
          41,
          ChecklistStage.departure,
        );
        expect(restored.results[81]!.original, AnalysisVerdict.seen);
        expect(restored.results[81]!.override, AnalysisVerdict.notSeen);
        await repo.setAnalysisVerdict(
          'alice',
          41,
          ChecklistStage.departure,
          restored.results[81]!,
          null,
        );
        expect(
          (await repo.getAnalysis(
            'alice',
            41,
            ChecklistStage.departure,
          )).results[81]!.effective,
          AnalysisVerdict.seen,
        );
        expect(
          (await repo.listItems('alice', 41)).first.departureChecked,
          isFalse,
        );
        expect((await repo.listItems('alice', 41)).first.returnChecked, isTrue);
        expect(
          (await repo.getPhoto('alice', 41, ChecklistStage.departure))!.id,
          'a' * 48,
        );
        final records = await repo.listInspectionRecords('alice');
        expect(records.records.length, 1);
        await repo.deleteTrip('alice', 41);
        expect(
          (await repo.listInspectionRecords('alice')).records.single.id,
          records.records.single.id,
        );
        expect(gateway.calls, 1);
      } finally {
        if (!gateway.response.isCompleted) {
          gateway.response.complete(
            AnalysisResponse({
              AnalysisKind.toothbrush: const AnalysisFinding(
                AnalysisVerdict.seen,
                '시험 결과',
              ),
            }),
          );
        }
        await tester.pumpWidget(const SizedBox.shrink());
        analysis.dispose();
        await repo.close();
        await deleteDatabase(dbFile);
        final docs = (await getApplicationDocumentsDirectory()).absolute.path;
        if (!root.absolute.path.startsWith(
          '$docs${Platform.pathSeparator}analysis-test-',
        )) {
          throw StateError('Unsafe fixture path');
        }
        await root.delete(recursive: true);
      }
    },
  );
}
