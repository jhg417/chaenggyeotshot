import 'dart:io';

import 'package:chaenggyeotshot/features/storage/storage_failure.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/analysis/discovery_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

import 'support/analysis_fixture.dart';

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory dir;
  late String file;
  late SqliteTripRepository repo;
  late Database db;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('discovery-test-');
    file = '${dir.path}/test.db';
    await createAnalysisV5(file);
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: file,
    );
    db = await databaseFactoryFfi.openDatabase(file);
  });
  tearDown(() async {
    await repo.close();
    await dir.delete(recursive: true);
  });
  AnalysisResponse response() => AnalysisResponse({
    for (final kind in AnalysisKind.values)
      kind: AnalysisFinding(
        kind == AnalysisKind.powerBank
            ? AnalysisVerdict.uncertain
            : kind == AnalysisKind.charger
            ? AnalysisVerdict.notSeen
            : AnalysisVerdict.seen,
        '형태 참고',
      ),
  });
  Future<DiscoveryReview> ready(String key) async {
    final request = await repo.beginDiscovery('alice', 41, key);
    await repo.publishDiscovery(request, response(), isCurrent: () => true);
    return (await repo.getDiscoveryReview('alice', 41))!;
  }

  const towel = DiscoveryChoice(
    kind: AnalysisKind.towel,
    name: ' 새 수건 ',
    memo: ' 메모 ',
  );
  test(
    'v7 migration is add only and preserves old rows ddl and sequence',
    () async {
      expect(await db.getVersion(), tripDatabaseVersion);
      expect(await db.query('departure_discovery_batches'), isEmpty);
      expect(await db.query('departure_discovery_kinds'), isEmpty);
      expect((await repo.listItems('alice', 41)).length, 3);
    },
  );
  test('empty departure list can discover; ready defaults exclude notSeen and uncertain', () async {
    for (final item in await repo.listItems('alice', 41)) {
      await repo.deleteItem('alice', 41, item.id);
    }
    final review = await ready('empty');
    expect(review.batch.findings.length, 6);
    expect(review.defaultChoices.length, 5);
    expect(review.defaultChoices.where((c) => c.selected).length, 4);
  });
  test('atomic apply gives independent defaults, kind and discovery fallback, stable receipt after delete/photo change', () async {
    final old = await originalValues(db);
    final review = await ready('apply');
    final receipt = await repo.applyDiscovery(review, [
      towel,
    ], isCurrent: () => true);
    final id = receipt.itemIds[AnalysisKind.towel]!;
    final item = (await repo.listItems(
      'alice',
      41,
    )).firstWhere((i) => i.id == id);
    expect(item.name, '새 수건');
    expect(item.memo, '메모');
    expect(item.departureChecked, false);
    expect(item.returnChecked, false);
    expect(item.returnTarget, true);
    expect(item.isReturnOnly, false);
    final overview = await repo.getAnalysis(
      'alice',
      41,
      ChecklistStage.departure,
    );
    expect(overview.results[id]!.source, AnalysisResultSource.discovery);
    expect(
      (await repo.getAnalysis(
        'alice',
        41,
        ChecklistStage.returning,
      )).mappingFor(id).kind,
      AnalysisKind.towel,
    );
    expect(
      (await repo.getAnalysis(
        'alice',
        41,
        ChecklistStage.returning,
      )).results[id],
      isNull,
    );
    await repo.deleteItem('alice', 41, id);
    await db.update('stage_photos', {
      'photo_id': 'd' * 48,
    }, where: "stage='departure'");
    expect(
      (await repo.applyDiscovery(review, [
        towel,
      ], isCurrent: () => true)).itemIds,
      receipt.itemIds,
    );
    expect(await originalValues(db), isNot(old));
    expect((await repo.listItems('alice', 41)).length, 3);
    await expectLater(
      repo.applyDiscovery(review, [
        const DiscoveryChoice(kind: AnalysisKind.towel, name: '다름'),
      ], isCurrent: () => true),
      throwsA(isA<AnalysisFailure>()),
    );
  });
  test('partial insert rolls back all new rows and ready state', () async {
    final review = await ready('rollback');
    await db.execute(
      "CREATE TRIGGER fail_discovery BEFORE INSERT ON packing_item_ai_types WHEN NEW.type_key='water_bottle' BEGIN SELECT RAISE(ABORT,'test'); END",
    );
    await expectLater(
      repo.applyDiscovery(review, [
        towel,
        const DiscoveryChoice(kind: AnalysisKind.waterBottle, name: '물병'),
      ], isCurrent: () => true),
      throwsA(
        isA<StorageFailure>().having(
          (e) => e.cause,
          'safe cause',
          StorageFailureCause.resultUnknown,
        ),
      ),
    );
    expect(repo.storageHealth.isPaused, isTrue);
    await db.execute('DROP TRIGGER fail_discovery');
    await repo.recheckStorage();
    await repo.resumeStorage();
    expect((await repo.listItems('alice', 41)).length, 3);
    expect(
      (await repo.getDiscoveryReview('alice', 41))!.batch.state,
      DiscoveryState.ready,
    );
    expect(
      await db.query(
        'departure_discovery_kinds',
        where: 'applied_item_id IS NOT NULL',
      ),
      isEmpty,
    );
  });
  test(
    'relevant collision changes force review but unrelated edits do not',
    () async {
      var review = await ready('collision');
      await repo.addItem('alice', 41, '새 수건', 1, '');
      await expectLater(
        repo.applyDiscovery(review, [towel], isCurrent: () => true),
        throwsA(isA<DiscoveryConflict>()),
      );
      review = (await repo.getDiscoveryReview('alice', 41))!;
      await expectLater(
        repo.applyDiscovery(review, [towel], isCurrent: () => true),
        throwsA(isA<DiscoveryConflict>()),
      );
      await repo.updateItem('alice', 41, 81, '기존 수정', 7, '변경');
      final receipt = await repo.applyDiscovery(review, [
        const DiscoveryChoice(
          kind: AnalysisKind.towel,
          name: '새 수건',
          allowDuplicate: true,
        ),
      ], isCurrent: () => true);
      expect(receipt.itemIds.length, 1);
    },
  );
  test('failed reanalysis preserves old ready, pending blocks and stale guards reject', () async {
    final old = await ready('old');
    final request = await repo.beginDiscovery('alice', 41, 'new');
    await expectLater(
      repo.getDiscoveryReview('alice', 41),
      throwsA(isA<AnalysisFailure>()),
    );
    await repo.finishDiscovery('alice', 'new', DiscoveryState.failed);
    expect(
      (await repo.getDiscoveryReview('alice', 41))!.batch.id,
      old.batch.id,
    );
    await expectLater(
      repo.publishDiscovery(request, response(), isCurrent: () => true),
      throwsA(isA<AnalysisFailure>()),
    );
    await expectLater(
      repo.applyDiscovery(old, [towel], isCurrent: () => false),
      throwsA(isA<AnalysisFailure>()),
    );
    await expectLater(
      repo.getDiscoveryReview('bob', 41),
      throwsA(isA<TripAccessException>()),
    );
  });
  test('comparison wins over discovery with colliding numeric ids and stale source override rejected', () async {
    final review = await ready('origin');
    final receipt = await repo.applyDiscovery(review, [
      towel,
    ], isCurrent: () => true);
    final id = receipt.itemIds.values.single;
    var result = (await repo.getAnalysis(
      'alice',
      41,
      ChecklistStage.departure,
    )).results[id]!;
    await repo.setAnalysisVerdict(
      'alice',
      41,
      ChecklistStage.departure,
      result,
      AnalysisVerdict.notSeen,
    );
    final discovery = (await repo.getAnalysis(
      'alice',
      41,
      ChecklistStage.departure,
    )).results[id]!;
    expect(discovery.effective, AnalysisVerdict.notSeen);
    final comparison = await repo.beginAnalysis(
      'alice',
      41,
      ChecklistStage.departure,
      'comparison',
    );
    expect(comparison.id, review.batch.id);
    await repo.publishAnalysis(
      comparison,
      AnalysisResponse({
        AnalysisKind.towel: const AnalysisFinding(
          AnalysisVerdict.uncertain,
          '가림',
        ),
      }),
      isCurrent: () => true,
    );
    result = (await repo.getAnalysis(
      'alice',
      41,
      ChecklistStage.departure,
    )).results[id]!;
    expect(result.source, AnalysisResultSource.comparison);
    await expectLater(
      repo.setAnalysisVerdict(
        'alice',
        41,
        ChecklistStage.departure,
        discovery,
        AnalysisVerdict.seen,
      ),
      throwsA(isA<AnalysisFailure>()),
    );
    expect(
      (await db.query(
        'departure_discovery_kinds',
        where: 'applied_item_id=?',
        whereArgs: [id],
      )).single['user_verdict'],
      'not_seen',
    );
  });
  test(
    'database rejects half applied origins and invalid user overrides',
    () async {
      final review = await ready('constraints');
      await expectLater(
        db.update(
          'departure_discovery_kinds',
          {'applied_mapping_revision': 1},
          where: 'batch_id=? AND type_key=?',
          whereArgs: [review.batch.id, 'towel'],
        ),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        db.update(
          'departure_discovery_kinds',
          {'user_verdict': 'seen', 'user_updated_at_utc_ms': 1},
          where: 'batch_id=? AND type_key=?',
          whereArgs: [review.batch.id, 'towel'],
        ),
        throwsA(isA<DatabaseException>()),
      );
    },
  );
  test('notSeen and duplicate selected kind cannot be admitted; transaction generation guard rolls back', () async {
    final review = await ready('guard');
    await expectLater(
      repo.applyDiscovery(review, [
        const DiscoveryChoice(kind: AnalysisKind.charger, name: '충전기'),
      ], isCurrent: () => true),
      throwsA(isA<AnalysisFailure>()),
    );
    await expectLater(
      repo.applyDiscovery(review, [towel, towel], isCurrent: () => true),
      throwsA(isA<AnalysisFailure>()),
    );
    var guards = 0;
    await expectLater(
      repo.applyDiscovery(review, [towel], isCurrent: () => ++guards == 1),
      throwsA(isA<AnalysisFailure>()),
    );
    expect((await repo.listItems('alice', 41)).length, 3);
    expect(
      (await repo.getDiscoveryReview('alice', 41))!.batch.state,
      DiscoveryState.ready,
    );
  });
  test('discovery override restore keeps original and fails after mapping or photo replacement', () async {
    final review = await ready('override');
    final receipt = await repo.applyDiscovery(review, [
      const DiscoveryChoice(kind: AnalysisKind.powerBank, name: '보조배터리'),
    ], isCurrent: () => true);
    final id = receipt.itemIds.values.single;
    var result = (await repo.getAnalysis(
      'alice',
      41,
      ChecklistStage.departure,
    )).results[id]!;
    expect(result.original, AnalysisVerdict.uncertain);
    await repo.setAnalysisVerdict(
      'alice',
      41,
      ChecklistStage.departure,
      result,
      AnalysisVerdict.seen,
    );
    result = (await repo.getAnalysis(
      'alice',
      41,
      ChecklistStage.departure,
    )).results[id]!;
    expect(result.original, AnalysisVerdict.uncertain);
    await repo.setAnalysisVerdict(
      'alice',
      41,
      ChecklistStage.departure,
      result,
      null,
    );
    expect(
      (await repo.getAnalysis(
        'alice',
        41,
        ChecklistStage.departure,
      )).results[id]!.override,
      isNull,
    );
    await repo.setAnalysisKind('alice', 41, id, AnalysisKind.charger);
    await expectLater(
      repo.setAnalysisVerdict(
        'alice',
        41,
        ChecklistStage.departure,
        result,
        AnalysisVerdict.seen,
      ),
      throwsA(isA<AnalysisFailure>()),
    );
    expect(
      (await repo.getAnalysis(
        'alice',
        41,
        ChecklistStage.departure,
      )).results[id],
      isNull,
    );
  });
  test(
    'obsolete pending discovery cannot block valid verdict after newer success',
    () async {
      final review = await ready('first');
      final receipt = await repo.applyDiscovery(review, [
        towel,
      ], isCurrent: () => true);
      final id = receipt.itemIds.values.single;
      await repo.beginDiscovery('alice', 41, 'obsolete-pending');
      await ready('newest-success');
      final result = (await repo.getAnalysis(
        'alice',
        41,
        ChecklistStage.departure,
      )).results[id]!;
      await repo.setAnalysisVerdict(
        'alice',
        41,
        ChecklistStage.departure,
        result,
        AnalysisVerdict.uncertain,
      );
      expect(
        (await repo.getAnalysis(
          'alice',
          41,
          ChecklistStage.departure,
        )).results[id]!.effective,
        AnalysisVerdict.uncertain,
      );
    },
  );
  test(
    'apply snapshots mutable form choices before waiting for transaction',
    () async {
      final review = await ready('snapshot-form');
      final choices = [towel];
      final pending = repo.applyDiscovery(
        review,
        choices,
        isCurrent: () => true,
      );
      choices[0] = const DiscoveryChoice(
        kind: AnalysisKind.waterBottle,
        name: '나중 수정',
      );
      final receipt = await pending;
      expect(receipt.itemIds.keys, [AnalysisKind.towel]);
      expect(
        (await repo.applyDiscovery(review, [
          towel,
        ], isCurrent: () => true)).itemIds,
        receipt.itemIds,
      );
    },
  );
  test('existing comparison originals overrides and all legacy rows stay unchanged by discovery apply', () async {
    await repo.setAnalysisKind('alice', 41, 81, AnalysisKind.towel);
    final comparison = await repo.beginAnalysis(
      'alice',
      41,
      ChecklistStage.departure,
      'prior-comparison',
    );
    await repo.publishAnalysis(
      comparison,
      AnalysisResponse({
        AnalysisKind.towel: const AnalysisFinding(
          AnalysisVerdict.seen,
          '기존 수건',
        ),
      }),
      isCurrent: () => true,
    );
    var overview = await repo.getAnalysis(
      'alice',
      41,
      ChecklistStage.departure,
    );
    await repo.setAnalysisVerdict(
      'alice',
      41,
      ChecklistStage.departure,
      overview.results[81]!,
      AnalysisVerdict.uncertain,
    );
    final names = [
      ...originalTables,
      'packing_item_ai_types',
      'ai_analyses',
      'ai_analysis_items',
    ];
    final old = {
      for (final name in names)
        name: await db.rawQuery('SELECT * FROM $name ORDER BY 1,2'),
    };
    final review = await ready('additional');
    await repo.applyDiscovery(review, [
      const DiscoveryChoice(kind: AnalysisKind.powerBank, name: '보조배터리'),
    ], isCurrent: () => true);
    for (final name in names) {
      final after = await db.rawQuery('SELECT * FROM $name ORDER BY 1,2');
      for (final row in old[name]!) {
        expect(after, contains(equals(row)), reason: name);
      }
    }
    overview = await repo.getAnalysis('alice', 41, ChecklistStage.departure);
    expect(overview.results[81]!.source, AnalysisResultSource.comparison);
    expect(overview.results[81]!.original, AnalysisVerdict.seen);
    expect(overview.results[81]!.override, AnalysisVerdict.uncertain);
    final receipt = (await db.query(
      'departure_discovery_kinds',
      where: 'applied_item_id IS NOT NULL',
    )).single;
    expect(
      overview.results[receipt['applied_item_id']]!.original,
      AnalysisVerdict.uncertain,
    );
  });
  test('all notSeen is a valid empty review and ready survives reopen without generating', () async {
    final request = await repo.beginDiscovery('alice', 41, 'empty-valid');
    await repo.publishDiscovery(
      request,
      AnalysisResponse({
        for (final kind in AnalysisKind.values)
          kind: const AnalysisFinding(AnalysisVerdict.notSeen, '확인 어려움'),
      }),
      isCurrent: () => true,
    );
    await repo.close();
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: file,
    );
    db = await databaseFactoryFfi.openDatabase(file);
    final review = (await repo.getDiscoveryReview('alice', 41))!;
    expect(review.batch.id, request.id);
    expect(review.defaultChoices, isEmpty);
    await expectLater(
      repo.applyDiscovery(review, [], isCurrent: () => true),
      throwsA(isA<AnalysisFailure>()),
    );
    expect((await repo.listItems('alice', 41)).length, 3);
  });
  test('photo replacement and newer batch reject old review; trip deletion preserves independent record', () async {
    final old = await ready('old-review');
    await ready('new-review');
    await expectLater(
      repo.applyDiscovery(old, [towel], isCurrent: () => true),
      throwsA(isA<AnalysisFailure>()),
    );
    final current = (await repo.getDiscoveryReview('alice', 41))!;
    await db.update('stage_photos', {
      'photo_id': 'e' * 48,
    }, where: "trip_id=41 AND stage='departure'");
    await expectLater(
      repo.applyDiscovery(current, [towel], isCurrent: () => true),
      throwsA(isA<AnalysisFailure>()),
    );
    await repo.deleteTrip('alice', 41);
    expect(await db.query('departure_discovery_batches'), isEmpty);
    expect(await db.query('departure_discovery_kinds'), isEmpty);
    expect(await db.query('inspection_records', where: 'id=7'), hasLength(1));
  });
}
