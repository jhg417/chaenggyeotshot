import 'dart:convert';
import 'dart:io';

import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_coordinator.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_gateway.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_image.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_coordinator.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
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
  Stream<AuthUser?> authStateChanges() => Stream.value(
    const AuthUser(id: 'alice', email: 'native-discovery@example.test'),
  );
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

class _Model implements AnalysisGateway {
  int calls = 0;
  @override
  bool get configured => true;
  @override
  Future<AnalysisResponse> analyze(AnalysisInput input) async {
    calls++;
    expect(input.image.length, lessThanOrEqualTo(4 * 1024 * 1024));
    return AnalysisResponse({
      for (final kind in input.kinds)
        kind: AnalysisFinding(
          kind == AnalysisKind.toothbrush ||
                  (input.kinds.length == 6 && kind == AnalysisKind.charger)
              ? AnalysisVerdict.seen
              : AnalysisVerdict.notSeen,
          '합성 시험 판정',
        ),
    });
  }
}

Future<Map<String, List<Map<String, Object?>>>> _rows(Database db) async => {
  for (final row in await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
  ))
    row['name']! as String: await db.rawQuery(
      'SELECT * FROM "${row['name']}" ORDER BY rowid',
    ),
};

Future<void> _photo(
  SqliteTripRepository repo,
  PhotoFileStore files,
  int tripId,
  ChecklistStage stage,
) async {
  final token = newPhotoToken();
  final info = await files.importPhoto(XFile.fromData(_png), token);
  await files.publish(token);
  final pending = PendingPhotoRequest(
    token: token,
    ownerId: 'alice',
    tripId: tripId,
    stage: stage,
    source: PhotoSource.gallery,
    startedAtUtcMs: DateTime.now().toUtc().millisecondsSinceEpoch,
  );
  await repo.beginPhotoRequest(pending);
  await repo.commitPhoto(
    pending,
    StagePhoto(
      id: token,
      ownerId: 'alice',
      tripId: tripId,
      stage: stage,
      source: PhotoSource.gallery,
      addedAtUtcMs: pending.startedAtUtcMs,
      utcOffsetMinutes: 540,
      info: info,
    ),
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('native v6 to v7 keeps all old values and verdict sources', (
    tester,
  ) async {
    final tag = DateTime.now().microsecondsSinceEpoch;
    final file = p.join(await getDatabasesPath(), 'discovery-test-$tag.db');
    await createAnalysisV5(file, factory: databaseFactory);
    var db = await databaseFactory.openDatabase(
      file,
      options: OpenDatabaseOptions(version: 6, onUpgrade: upgradeTripDatabase),
    );
    await db.insert('packing_item_ai_types', {
      'item_id': 81,
      'owner_id': 'alice',
      'trip_id': 41,
      'type_key': 'toothbrush',
      'mapping_revision': 1,
    });
    await db.insert('ai_analyses', {
      'id': 1,
      'owner_id': 'alice',
      'trip_id': 41,
      'stage': 'departure',
      'photo_id': 'a' * 48,
      'request_id': 'v6-legacy',
      'input_key': 'legacy-context',
      'catalog_version': analysisCatalogVersion,
      'state': 'succeeded',
      'requested_at_utc_ms': 1,
      'completed_at_utc_ms': 2,
      'provider': 'firebase_ai_google',
      'configured_model': 'gemini-3.8-flash',
      'prompt_version': analysisPromptVersion,
      'schema_version': 1,
    });
    await db.insert('ai_analysis_items', {
      'analysis_id': 1,
      'source_item_id': 81,
      'type_key': 'toothbrush',
      'mapping_revision': 1,
      'original_verdict': 'seen',
      'original_reason': '기존 원래 판정',
      'user_verdict': 'not_seen',
      'user_updated_at_utc_ms': 3,
    });
    final before = await _rows(db);
    final oldSchema = await db.rawQuery(
      "SELECT type,name,sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY type,name",
    );
    final oldSequence = await db.query('sqlite_sequence', orderBy: 'name');
    await db.close();
    var repo = await SqliteTripRepository.open(databasePath: file);
    db = await openDatabase(file);
    try {
      expect(await db.getVersion(), tripDatabaseVersion);
      final after = await _rows(db);
      for (final table in before.keys) {
        expect(beforeImportanceRows(after[table]!), before[table]);
      }
      expect(after['departure_discovery_batches'], isEmpty);
      expect(after['departure_discovery_kinds'], isEmpty);
      final schema = await db.rawQuery(
        "SELECT type,name,sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY type,name",
      );
      for (final row in oldSchema) {
        expect(
          schema.any(
            (value) =>
                jsonEncode(beforeImportanceDdl(value)) == jsonEncode(row),
          ),
          isTrue,
        );
      }
      expect(await db.query('sqlite_sequence', orderBy: 'name'), oldSequence);
      final request = await repo.beginDiscovery(
        'alice',
        41,
        'native-discovery',
      );
      await repo.publishDiscovery(
        request,
        await _Model().analyze(
          AnalysisInput(ownerId: 'alice', kinds: request.kinds, image: _png),
        ),
        isCurrent: () => true,
      );
      final review = (await repo.getDiscoveryReview('alice', 41))!;
      final receipt = await repo.applyDiscovery(
        review,
        review.defaultChoices,
        isCurrent: () => true,
      );
      expect(receipt.itemIds.keys, [AnalysisKind.charger]);
      final addedId = receipt.itemIds[AnalysisKind.charger]!;
      final overview = await repo.getAnalysis(
        'alice',
        41,
        ChecklistStage.departure,
      );
      expect(overview.results[81]!.override, AnalysisVerdict.notSeen);
      expect(overview.results[81]!.source, AnalysisResultSource.comparison);
      expect(overview.results[addedId]!.source, AnalysisResultSource.discovery);
      expect(
        overview.results[81]!.analysisId,
        overview.results[addedId]!.analysisId,
      );
      await repo.setAnalysisVerdict(
        'alice',
        41,
        ChecklistStage.departure,
        overview.results[addedId]!,
        AnalysisVerdict.notSeen,
      );
      final changed = await repo.getAnalysis(
        'alice',
        41,
        ChecklistStage.departure,
      );
      await repo.setAnalysisVerdict(
        'alice',
        41,
        ChecklistStage.departure,
        changed.results[addedId]!,
        null,
      );
      expect(
        (await repo.getAnalysis(
          'alice',
          41,
          ChecklistStage.departure,
        )).results[81]!.override,
        AnalysisVerdict.notSeen,
      );
      await repo.deleteItem('alice', 41, addedId);
      expect(
        (await repo.applyDiscovery(
          review,
          review.defaultChoices,
          isCurrent: () => true,
        )).itemIds,
        receipt.itemIds,
      );
      expect(
        (await repo.listItems('alice', 41)).any((i) => i.id == addedId),
        isFalse,
      );
      expect(await db.rawQuery('PRAGMA integrity_check'), [
        {'integrity_check': 'ok'},
      ]);
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      await repo.close();
      repo = await SqliteTripRepository.open(databasePath: file);
      expect(
        (await repo.getAnalysis(
          'alice',
          41,
          ChecklistStage.departure,
        )).results[81]!.override,
        AnalysisVerdict.notSeen,
      );
      await repo.deleteTrip('alice', 41);
      expect((await repo.getInspectionRecord('alice', 7)).items, isNotEmpty);
    } finally {
      await repo.close();
      expect(p.basename(file), startsWith('discovery-test-'));
      await deleteDatabase(file);
    }
  });

  testWidgets(
    'native empty departure photo creates list and returns compare it',
    (tester) async {
      final tag = DateTime.now().microsecondsSinceEpoch;
      final file = p.join(
        await getDatabasesPath(),
        'discovery-ui-test-$tag.db',
      );
      final root = Directory(
        p.join(
          (await getApplicationDocumentsDirectory()).path,
          'discovery-ui-test-$tag',
        ),
      );
      await root.create();
      var repo = await SqliteTripRepository.open(databasePath: file);
      final trip = await repo.createTrip('alice', '사진 자동 목록 통합 시험');
      final files = PhotoFileStore(root);
      await _photo(repo, files, trip.id, ChecklistStage.departure);
      await _photo(repo, files, trip.id, ChecklistStage.returning);
      final photos = PhotoCoordinator(
        repository: repo,
        files: files,
        gateway: _NoPicker(),
      );
      final gateway = _Model();
      final analysis = AnalysisCoordinator(
        ownerId: 'alice',
        repository: repo,
        gateway: gateway,
        images: StoredAnalysisImageSource(files),
      );
      Future<void> until(bool Function() condition) async {
        for (var i = 0; i < 300; i++) {
          await tester.pump(const Duration(milliseconds: 30));
          if (condition()) return;
        }
        fail('Native discovery UI did not reach expected state');
      }

      Future<void> show(Finder finder, {double delta = 150}) async {
        await tester.scrollUntilVisible(
          finder,
          delta,
          scrollable: find.byType(Scrollable).first,
        );
        await Scrollable.ensureVisible(tester.element(finder), alignment: .5);
        await tester.pumpAndSettle();
      }

      try {
        await tester.pumpWidget(
          ChaenggyeotshotApp(
            auth: _Auth(),
            repository: repo,
            photos: photos,
            createAnalysis: (_) => analysis,
          ),
        );
        await until(() => find.text(trip.name).evaluate().isNotEmpty);
        await tester.tap(find.text(trip.name));
        await until(() => find.byType(CustomScrollView).evaluate().isNotEmpty);
        await tester.pumpAndSettle();
        await show(find.byKey(const Key('discovery-start-departure')));
        await tester.tap(find.byKey(const Key('discovery-start-departure')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('사진 1장 보내고 분석'));
        await until(() => gateway.calls == 1 && !analysis.busy);
        await tester.pumpAndSettle();
        if (find.byKey(const Key('discovery-apply')).evaluate().isEmpty) {
          await tester.tap(find.byKey(const Key('discovery-review-departure')));
          await tester.pumpAndSettle();
        }
        final expand = find.byKey(const Key('discovery-expand-charger'));
        await show(expand);
        await tester.tap(expand);
        await tester.pumpAndSettle();
        final quantity = find.byKey(const Key('discovery-quantity-charger'));
        await show(quantity);
        expect(tester.widget<TextFormField>(quantity).controller!.text, '1');
        await tester.enterText(quantity, '3');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('discovery-apply')));
        await until(
          () => find.byKey(const Key('discovery-apply')).evaluate().isEmpty,
        );
        await tester.pumpAndSettle();
        var items = await repo.listItems('alice', trip.id);
        expect(items, hasLength(2));
        expect(
          items.every(
            (i) =>
                !i.departureChecked &&
                !i.returnChecked &&
                i.returnTarget &&
                !i.isReturnOnly,
          ),
          isTrue,
        );
        final toothbrush = items.singleWhere((i) => i.name == '칫솔');
        final charger = items.singleWhere((i) => i.name == '충전기');
        expect(toothbrush.quantity, 1);
        expect(charger.quantity, 3);
        await show(find.byKey(Key('check-${toothbrush.id}')), delta: -150);
        await tester.tap(find.byKey(Key('check-${toothbrush.id}')));
        await until(
          () =>
              tester
                  .widget<Checkbox>(find.byKey(Key('check-${toothbrush.id}')))
                  .value ==
              true,
        );
        await show(find.byKey(const Key('stage-return')), delta: -150);
        await tester.tap(find.byKey(const Key('stage-return')));
        await tester.pumpAndSettle();
        await show(find.byKey(const Key('analysis-start-returning')));
        await tester.tap(find.byKey(const Key('analysis-start-returning')));
        await until(() => gateway.calls == 2 && !analysis.busy);
        final compared = await repo.getAnalysis(
          'alice',
          trip.id,
          ChecklistStage.returning,
        );
        expect(compared.results.keys.toSet(), {toothbrush.id, charger.id});
        expect(compared.results[charger.id]!.original, AnalysisVerdict.notSeen);
        await until(
          () => find
              .byKey(const Key('return-review-cancel'))
              .evaluate()
              .isNotEmpty,
        );
        await tester.tap(find.byKey(const Key('return-review-cancel')));
        await tester.pumpAndSettle();
        items = await repo.listItems('alice', trip.id);
        expect(
          items.singleWhere((i) => i.id == toothbrush.id).departureChecked,
          isTrue,
        );
        expect(items.every((i) => !i.returnChecked), isTrue);
        final record = await repo.saveInspectionRecord(
          'alice',
          trip.id,
          ChecklistStage.returning,
          'native-return-record',
        );
        await tester.pumpWidget(const SizedBox.shrink());
        photos.dispose();
        await repo.close();
        repo = await SqliteTripRepository.open(databasePath: file);
        expect(
          (await repo.listItems(
            'alice',
            trip.id,
          )).singleWhere((i) => i.id == charger.id).quantity,
          3,
        );
        expect(
          (await repo.getInspectionRecord('alice', record.summary.id)).items,
          hasLength(2),
        );
        final photo = (await repo.getPhoto(
          'alice',
          trip.id,
          ChecklistStage.departure,
        ))!;
        expect(await files.objectFile(photo.id).readAsBytes(), _png);
        expect(gateway.calls, 2);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        analysis.dispose();
        await repo.close();
        expect(p.basename(file), startsWith('discovery-ui-test-'));
        await deleteDatabase(file);
        await root.delete(recursive: true);
      }
    },
  );
}
