import 'dart:convert';
import 'dart:io';

import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_coordinator.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/records/record_controller.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_coordinator.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_files.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../test/support/analysis_fixture.dart';
import '../test/support/pre_importance_snapshot.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

class _Auth implements AuthGateway {
  @override
  Future<void> sendPasswordResetEmail(String email) async {}

  @override
  Stream<AuthUser?> authStateChanges() =>
      Stream.value(const AuthUser(id: 'alice', email: 'evidence@example.test'));
  @override
  Future<void> register(String email, String password) async {}
  @override
  Future<void> signIn(String email, String password) async {}
  @override
  Future<void> signOut() async {}
}

class _NoPicker implements PhotoGateway {
  @override
  Future<XFile?> pick(PhotoSource source) async => null;
  @override
  Future<XFile?> recover() async => null;
}

Future<void> _until(WidgetTester tester, bool Function() condition) async {
  for (var i = 0; i < 300; i++) {
    await tester.pump(const Duration(milliseconds: 30));
    if (condition()) return;
  }
  fail('Native record evidence UI did not reach expected state');
}

Future<List<Object>> _all(Database db) async => [
  for (final row in await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
  ))
    [
      row['name'],
      beforeImportanceRows(
        await db.rawQuery('SELECT * FROM "${row['name']}" ORDER BY rowid'),
      ),
    ],
];

Future<(String, Directory, PhotoFileStore)> _fixture() async {
  final tag = DateTime.now().microsecondsSinceEpoch;
  final file = p.join(await getDatabasesPath(), 'record-evidence-test-$tag.db');
  final documents = (await getApplicationDocumentsDirectory()).path;
  final root = Directory(p.join(documents, 'record-evidence-test-$tag'));
  assert(p.isWithin(documents, root.path));
  await root.create();
  final files = PhotoFileStore(root);
  await createAnalysisV5(file, factory: databaseFactory);
  final db = await openDatabase(
    file,
    version: 7,
    onUpgrade: upgradeTripDatabase,
  );
  await db.update('stage_photos', {'byte_length': _png.length});
  for (final prefix in ['a', 'b']) {
    final image = files.objectFile(prefix * 48);
    await image.parent.create(recursive: true);
    await image.writeAsBytes(_png, flush: true);
  }
  await db.close();
  return (file, root, files);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'native v8 preserves v7 values and independent frozen evidence survives source deletion',
    (tester) async {
      final (file, root, photos) = await _fixture();
      var db = await openDatabase(file);
      final before = await _all(db);
      final oldSchema = await db.rawQuery(
        "SELECT type,name,tbl_name,sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY type,name",
      );
      final sequence = await db.query('sqlite_sequence', orderBy: 'name');
      await db.close();
      final repo = await SqliteTripRepository.open(databasePath: file);
      final session = TripController(ownerId: 'alice', repository: repo);
      final media = RecordEvidenceCoordinator(
        repository: repo,
        files: RecordEvidenceFiles(photos),
      );
      try {
        db = await openDatabase(file);
        expect(await db.getVersion(), tripDatabaseVersion);
        final after = await _all(db);
        for (final table in before) {
          final expected = table as List<Object?>;
          expect(
            after.singleWhere(
              (entry) => (entry as List<Object?>).first == expected.first,
            ),
            expected,
          );
        }
        final schema = await db.rawQuery(
          "SELECT type,name,tbl_name,sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY type,name",
        );
        for (final old in oldSchema) {
          expect(
            schema.any(
              (row) => jsonEncode(beforeImportanceDdl(row)) == jsonEncode(old),
            ),
            isTrue,
          );
        }
        expect(await db.query('sqlite_sequence', orderBy: 'name'), sequence);
        expect(
          (await repo.getInspectionRecord('alice', 7)).evidence!.format,
          0,
        );
        await repo.setAnalysisKind('alice', 41, 81, AnalysisKind.toothbrush);
        final comparison = await repo.beginAnalysis(
          'alice',
          41,
          ChecklistStage.departure,
          'native-evidence-comparison',
        );
        await repo.publishAnalysis(
          comparison,
          AnalysisResponse({
            AnalysisKind.toothbrush: const AnalysisFinding(
              AnalysisVerdict.seen,
              '합성 칫솔 근거',
            ),
          }),
          isCurrent: () => true,
        );
        final value = (await repo.getAnalysis(
          'alice',
          41,
          ChecklistStage.departure,
        )).results[81]!;
        await repo.setAnalysisVerdict(
          'alice',
          41,
          ChecklistStage.departure,
          value,
          AnalysisVerdict.notSeen,
        );
        final discovery = await repo.beginDiscovery(
          'alice',
          41,
          'native-evidence-discovery',
        );
        await repo.publishDiscovery(
          discovery,
          AnalysisResponse({
            for (final kind in AnalysisKind.values)
              kind: AnalysisFinding(
                kind == AnalysisKind.waterBottle
                    ? AnalysisVerdict.seen
                    : AnalysisVerdict.notSeen,
                '합성 발견 근거',
              ),
          }),
          isCurrent: () => true,
        );
        final review = (await repo.getDiscoveryReview('alice', 41))!;
        await repo.applyDiscovery(
          review,
          review.defaultChoices,
          isCurrent: () => true,
        );
        final current = await repo.listItems('alice', 41);
        final first = RecordSaveAttempt(
          session: session,
          tripId: 41,
          stage: ChecklistStage.departure,
          evidence: media,
        );
        await first.prepare();
        final saved = await first.save();
        final same = await first.save();
        expect(same.summary.id, saved.summary.id);
        final evidence = saved.evidence!;
        expect(evidence.photoStatus, RecordPhotoStatus.saved);
        expect(evidence.results[81]!.original, AnalysisVerdict.seen);
        expect(evidence.results[81]!.override, AnalysisVerdict.notSeen);
        expect(
          evidence.results.values
              .where((r) => r.state == RecordAiResultState.result)
              .map((r) => r.source)
              .toSet(),
          {AnalysisResultSource.comparison, AnalysisResultSource.discovery},
        );
        final firstPath = await media.photoPath(evidence);
        expect(await File(firstPath).readAsBytes(), _png);
        expect(await repo.listItems('alice', 41), isNotEmpty);
        for (final old in current) {
          final now = (await repo.listItems(
            'alice',
            41,
          )).singleWhere((item) => item.id == old.id);
          expect(
            [
              now.departureChecked,
              now.returnChecked,
              now.returnTarget,
              now.isReturnOnly,
            ],
            [
              old.departureChecked,
              old.returnChecked,
              old.returnTarget,
              old.isReturnOnly,
            ],
          );
        }
        final second = RecordSaveAttempt(
          session: session,
          tripId: 41,
          stage: ChecklistStage.departure,
          evidence: media,
        );
        await second.prepare();
        final another = await second.save();
        expect(another.evidence!.photoToken, isNot(evidence.photoToken));
        final secondPath = await media.photoPath(another.evidence!);
        await repo.updateItem('alice', 41, 81, '바뀐 현재 이름', 9, '현재 메모');
        await repo.deleteTrip('alice', 41);
        await photos.cleanup(await repo.protectedPhotoIds());
        expect(await photos.objectFile('a' * 48).exists(), isFalse);
        final preserved = await repo.getInspectionRecord(
          'alice',
          saved.summary.id,
        );
        expect(preserved.items.first.name, isNot('바뀐 현재 이름'));
        expect(
          preserved.evidence!.results[81]!.override,
          AnalysisVerdict.notSeen,
        );
        expect(
          await File(await media.photoPath(preserved.evidence!)).readAsBytes(),
          _png,
        );
        await media.delete('alice', saved.summary.id);
        expect(await File(firstPath).exists(), isFalse);
        expect(await File(secondPath).readAsBytes(), _png);
        expect((await repo.getInspectionRecord('alice', 7)).summary.id, 7);
        first.dispose();
        second.dispose();
      } finally {
        session.dispose();
        media.dispose();
        await repo.close();
        await deleteDatabase(file);
        await root.delete(recursive: true);
      }
    },
  );

  testWidgets(
    'native app saves record photo and shows readonly evidence after reopening history',
    (tester) async {
      final (file, root, files) = await _fixture();
      final repo = await SqliteTripRepository.open(databasePath: file);
      final photos = PhotoCoordinator(
        repository: repo,
        files: files,
        gateway: _NoPicker(),
      );
      try {
        await repo.setAnalysisKind('alice', 41, 81, AnalysisKind.toothbrush);
        final request = await repo.beginAnalysis(
          'alice',
          41,
          ChecklistStage.departure,
          'native-history-ui',
        );
        await repo.publishAnalysis(
          request,
          AnalysisResponse({
            AnalysisKind.toothbrush: const AnalysisFinding(
              AnalysisVerdict.uncertain,
              '합성 불확실 근거',
            ),
          }),
          isCurrent: () => true,
        );
        await tester.pumpWidget(
          ChaenggyeotshotApp(auth: _Auth(), repository: repo, photos: photos),
        );
        await _until(tester, () => find.text('기존 제주 여행').evaluate().isNotEmpty);
        await tester.pumpAndSettle();
        await tester.tap(find.text('기존 제주 여행'));
        await _until(
          tester,
          () => find.byKey(const Key('save-record')).evaluate().isNotEmpty,
        );
        await tester.tap(find.byKey(const Key('save-record')));
        await _until(tester, () => find.text('이 상태로 저장').evaluate().isNotEmpty);
        await tester.pumpAndSettle();
        await tester.tap(find.text('이 상태로 저장'));
        await _until(tester, () => find.text('기록 보기').evaluate().isNotEmpty);
        await tester.pumpAndSettle();
        await tester.tap(find.text('기록 보기'));
        await _until(tester, () => find.text('점검 기록 상세').evaluate().isNotEmpty);
        await tester.pumpAndSettle();
        expect(find.textContaining('저장 당시의 점검 상태'), findsOneWidget);
        await tester.tap(find.byKey(const Key('record-evidence-shortcut')));
        await _until(
          tester,
          () => find
              .byKey(const Key('record-photo-enlarge'))
              .evaluate()
              .isNotEmpty,
        );
        final enlarge = find.byKey(const Key('record-photo-enlarge'));
        await tester.scrollUntilVisible(
          enlarge,
          140,
          scrollable: find.byType(Scrollable).first,
        );
        await Scrollable.ensureVisible(tester.element(enlarge), alignment: .5);
        await tester.pumpAndSettle();
        await tester.tap(enlarge);
        await _until(
          tester,
          () => find.text('기록 당시 사진 1').evaluate().isNotEmpty,
        );
        await tester.pumpAndSettle();
        expect(find.byType(InteractiveViewer), findsOneWidget);
        await tester.tap(find.byTooltip('뒤로'));
        await tester.pumpAndSettle();
        final verdict = find.text('사진 판정: 판단 불확실');
        await tester.scrollUntilVisible(
          verdict,
          150,
          scrollable: find.byType(Scrollable).first,
        );
        expect(verdict, findsOneWidget);
        await Scrollable.ensureVisible(
          tester.element(find.text('판정 상세')),
          alignment: .5,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('판정 상세'));
        await tester.pumpAndSettle();
        expect(find.text('원래 AI: 판단 불확실'), findsOneWidget);
        expect(find.text('근거: 합성 불확실 근거'), findsOneWidget);
        expect(find.byKey(const Key('analysis-verdict-save')), findsNothing);
        final page = (await repo.listInspectionRecords(
          'alice',
          tripId: 41,
        )).records.first;
        final saved = await repo.getInspectionRecord('alice', page.id);
        expect(saved.evidence!.photoStatus, RecordPhotoStatus.saved);
        expect(
          saved.evidence!.results[81]!.original,
          AnalysisVerdict.uncertain,
        );
        expect(saved.items.first.departureChecked, isTrue);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        photos.dispose();
        await repo.close();
        await deleteDatabase(file);
        await root.delete(recursive: true);
      }
    },
  );
}
