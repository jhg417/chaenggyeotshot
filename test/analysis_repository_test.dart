import 'support/pre_importance_snapshot.dart';

import 'dart:io';

import 'package:chaenggyeotshot/features/storage/storage_failure.dart';

import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_repository.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/analysis_fixture.dart';

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory dir;
  late String file;
  SqliteTripRepository? repo;
  late Database db;
  AnalysisRepository store() => repo! as AnalysisRepository;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('analysis-repository-');
    file = '${dir.path}/test.db';
    await createAnalysisV5(file);
  });
  tearDown(() async {
    await repo?.close();
    repo = null;
    await dir.delete(recursive: true);
  });
  Future<void> open() async {
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: file,
    );
    db = await databaseFactoryFfi.openDatabase(file);
  }

  Future<AnalysisRequest> begin(
    String id, {
    ChecklistStage stage = ChecklistStage.departure,
  }) => store().beginAnalysis('alice', 41, stage, id);
  AnalysisResponse seen() => AnalysisResponse({
    AnalysisKind.toothbrush: const AnalysisFinding(
      AnalysisVerdict.seen,
      '칫솔 형태가 보임',
    ),
  });
  Future<void> publish(AnalysisRequest request) =>
      store().publishAnalysis(request, seen(), isCurrent: () => true);

  test('default model labels only new requests and preserves previous result model', () async {
    await open();
    final original = await originalValues(db);
    await store().setAnalysisKind('alice', 41, 81, AnalysisKind.toothbrush);
    final previous = await begin('previous-profile');
    await publish(previous);
    const previousModel = 'gemini-3.8-flash';
    await db.update(
      'ai_analyses',
      {'configured_model': previousModel},
      where: 'id=?',
      whereArgs: [previous.id],
    );
    final before = await store().getAnalysis(
      'alice',
      41,
      ChecklistStage.departure,
    );
    expect(before.results[81]!.model, previousModel);
    await store().setAnalysisVerdict(
      'alice',
      41,
      ChecklistStage.departure,
      before.results[81]!,
      AnalysisVerdict.uncertain,
    );

    final next = await begin('new-profile');
    expect(next.model, 'gemini-3.5-flash-lite');
    expect(
      (await db.query(
        'ai_analyses',
        where: 'id=?',
        whereArgs: [next.id],
      )).single['configured_model'],
      analysisModel,
    );
    final during = await store().getAnalysis(
      'alice',
      41,
      ChecklistStage.departure,
    );
    expect(during.results[81]!.model, previousModel);
    expect(during.results[81]!.original, AnalysisVerdict.seen);
    expect(during.results[81]!.override, AnalysisVerdict.uncertain);
    expect(await originalValues(db), original);
  });

  test('v5 migration adds only three tables and preserves all six tables and indexes', () async {
    final beforeDb = await databaseFactoryFfi.openDatabase(file);
    final before = await originalValues(beforeDb);
    final schema = await beforeDb.rawQuery(
      "SELECT type,name,sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY name",
    );
    final sequence = await beforeDb.query('sqlite_sequence', orderBy: 'name');
    await beforeDb.close();
    await open();
    expect(await db.getVersion(), tripDatabaseVersion);
    expect(await originalValues(db), before);
    for (final row in schema) {
      expect(
        beforeImportanceDdl(
          (await db.query(
            'sqlite_master',
            columns: ['type', 'name', 'sql'],
            where: 'name=?',
            whereArgs: [row['name']],
          )).single,
        ),
        row,
      );
    }
    expect(await db.query('sqlite_sequence', orderBy: 'name'), sequence);
    expect(await db.query('packing_item_ai_types'), isEmpty);
    expect(
      (await store().getAnalysis(
        'alice',
        41,
        ChecklistStage.departure,
      )).mappings.every((m) => m.kind == null),
      isTrue,
    );
  });

  test(
    'v5 partial DDL failure rolls back added tables and schema version',
    () async {
      db = await databaseFactoryFfi.openDatabase(file);
      final before = await originalValues(db);
      await db.execute('CREATE TABLE ai_analysis_items (occupied INTEGER)');
      await db.close();
      await expectLater(
        open,
        throwsA(
          isA<StorageFailure>().having(
            (e) => e.cause,
            'safe cause',
            StorageFailureCause.incompatibleData,
          ),
        ),
      );
      db = await databaseFactoryFfi.openDatabase(file);
      expect(await db.getVersion(), 5);
      expect(await originalValues(db), before);
      expect(
        await db.query('sqlite_master', where: "name='ai_analyses'"),
        isEmpty,
      );
      await db.close();
    },
  );

  test('shared kind gets one result but independent overrides without changing checks or history', () async {
    await open();
    final original = await originalValues(db);
    await store().setAnalysisKind('alice', 41, 81, AnalysisKind.toothbrush);
    await store().setAnalysisKind('alice', 41, 82, AnalysisKind.toothbrush);
    final request = await begin('request-1');
    expect(request.kinds, [AnalysisKind.toothbrush]);
    await publish(request);
    var overview = await store().getAnalysis(
      'alice',
      41,
      ChecklistStage.departure,
    );
    final item = overview.results[81]!;
    await store().setAnalysisVerdict(
      'alice',
      41,
      ChecklistStage.departure,
      item,
      AnalysisVerdict.notSeen,
    );
    overview = await store().getAnalysis('alice', 41, ChecklistStage.departure);
    expect(overview.results[81]!.effective, AnalysisVerdict.notSeen);
    expect(overview.results[82]!.effective, AnalysisVerdict.seen);
    expect(overview.results[81]!.original, AnalysisVerdict.seen);
    await store().setAnalysisVerdict(
      'alice',
      41,
      ChecklistStage.departure,
      overview.results[81]!,
      null,
    );
    expect(
      (await store().getAnalysis(
        'alice',
        41,
        ChecklistStage.departure,
      )).results[81]!.override,
      isNull,
    );
    expect(await originalValues(db), original);
    await repo!.close();
    repo = null;
    await open();
    expect(
      (await store().getAnalysis(
        'alice',
        41,
        ChecklistStage.departure,
      )).results[81]!.effective,
      AnalysisVerdict.seen,
    );
  });

  test(
    'UID ownership and missing photo or zero kinds prevent analysis',
    () async {
      await open();
      await expectLater(
        () => store().getAnalysis('bob', 41, ChecklistStage.departure),
        throwsA(isA<TripAccessException>()),
      );
      await expectLater(
        () => store().setAnalysisKind('bob', 41, 81, AnalysisKind.toothbrush),
        throwsA(isA<TripAccessException>()),
      );
      await expectLater(
        () => store().setAnalysisKind('alice', 41, 83, AnalysisKind.toothbrush),
        throwsA(isA<TripAccessException>()),
      );
      await expectLater(() => begin('zero'), throwsA(isA<AnalysisFailure>()));
      await store().setAnalysisKind('alice', 41, 81, AnalysisKind.toothbrush);
      await db.delete('stage_photos', where: "stage='departure'");
      await expectLater(
        () => begin('no-photo'),
        throwsA(isA<AnalysisFailure>()),
      );
    },
  );

  test(
    'rename quantity memo and both check changes preserve same-photo results',
    () async {
      await open();
      await store().setAnalysisKind('alice', 41, 81, AnalysisKind.toothbrush);
      await publish(await begin('editable'));
      await repo!.updateItem('alice', 41, 81, '새 이름', 4, '새 메모');
      await repo!.setDepartureChecked('alice', 41, 81, false);
      await repo!.setReturnChecked('alice', 41, 81, false);
      expect(
        (await store().getAnalysis(
          'alice',
          41,
          ChecklistStage.departure,
        )).results[81]!.effective,
        AnalysisVerdict.seen,
      );
    },
  );

  test('late response rejects mapping ABA photo change target change and cancellation', () async {
    await open();
    await store().setAnalysisKind('alice', 41, 81, AnalysisKind.toothbrush);
    final request = await begin('old');
    await store().setAnalysisKind('alice', 41, 81, null);
    await store().setAnalysisKind('alice', 41, 81, AnalysisKind.toothbrush);
    await expectLater(() => publish(request), throwsA(isA<AnalysisFailure>()));
    final newer = await begin('new');
    await store().finishAnalysis(
      'alice',
      newer.requestId,
      AnalysisRunState.cancelled,
    );
    await expectLater(() => publish(newer), throwsA(isA<AnalysisFailure>()));
    final photoRequest = await begin('photo');
    await db.update('stage_photos', {
      'photo_id': 'd' * 48,
    }, where: "stage='departure'");
    await expectLater(
      () => publish(photoRequest),
      throwsA(isA<AnalysisFailure>()),
    );
    final returning = await begin('return', stage: ChecklistStage.returning);
    await repo!.setReturnTarget('alice', 41, 81, false);
    await expectLater(
      () => publish(returning),
      throwsA(isA<AnalysisFailure>()),
    );
  });

  test(
    'failed reanalysis keeps original override and success clears old override',
    () async {
      await open();
      await store().setAnalysisKind('alice', 41, 81, AnalysisKind.toothbrush);
      await publish(await begin('first'));
      var result = (await store().getAnalysis(
        'alice',
        41,
        ChecklistStage.departure,
      )).results[81]!;
      await store().setAnalysisVerdict(
        'alice',
        41,
        ChecklistStage.departure,
        result,
        AnalysisVerdict.uncertain,
      );
      final failed = await begin('failed');
      await store().finishAnalysis(
        'alice',
        failed.requestId,
        AnalysisRunState.failed,
      );
      expect(
        (await store().getAnalysis(
          'alice',
          41,
          ChecklistStage.departure,
        )).results[81]!.effective,
        AnalysisVerdict.uncertain,
      );
      await publish(await begin('success'));
      result = (await store().getAnalysis(
        'alice',
        41,
        ChecklistStage.departure,
      )).results[81]!;
      expect(result.effective, AnalysisVerdict.seen);
      expect(result.override, isNull);
    },
  );

  test('result write failure is atomic and retry is idempotent while guard blocks session change', () async {
    await open();
    await store().setAnalysisKind('alice', 41, 81, AnalysisKind.toothbrush);
    final request = await begin('atomic');
    await expectLater(
      () => store().publishAnalysis(request, seen(), isCurrent: () => false),
      throwsA(isA<AnalysisFailure>()),
    );
    await db.execute(
      "CREATE TRIGGER fail_ai BEFORE UPDATE OF original_verdict ON ai_analysis_items BEGIN SELECT RAISE(ABORT,'test'); END",
    );
    await expectLater(
      () => publish(request),
      throwsA(
        isA<StorageFailure>().having(
          (e) => e.cause,
          'safe cause',
          StorageFailureCause.resultUnknown,
        ),
      ),
    );
    expect(repo!.storageHealth.isPaused, isTrue);
    expect(
      (await db.query('ai_analysis_items'))
          .every((row) => row['original_verdict'] == null),
      isTrue,
    );
    await db.execute('DROP TRIGGER fail_ai');
    await repo!.recheckStorage();
    expect(repo!.storageHealth.isPaused, isTrue);
    await repo!.resumeStorage();
    expect(
      (await store().getAnalysis(
        'alice',
        41,
        ChecklistStage.departure,
      )).results,
      isEmpty,
    );
    await publish(request);
    await publish(request);
    expect(
      (await db.query('ai_analyses', where: "state='succeeded'")).length,
      1,
    );
  });

  test(
    'catalog mismatch and old dialogs cannot restore a replaced analysis',
    () async {
      await open();
      await store().setAnalysisKind('alice', 41, 81, AnalysisKind.toothbrush);
      await publish(await begin('a'));
      final old = (await store().getAnalysis(
        'alice',
        41,
        ChecklistStage.departure,
      )).results[81]!;
      await publish(await begin('b'));
      await expectLater(
        () => store().setAnalysisVerdict(
          'alice',
          41,
          ChecklistStage.departure,
          old,
          AnalysisVerdict.notSeen,
        ),
        throwsA(isA<AnalysisFailure>()),
      );
      await db.update('ai_analyses', {'catalog_version': 'old-version'});
      expect(
        (await store().getAnalysis(
          'alice',
          41,
          ChecklistStage.departure,
        )).results,
        isEmpty,
      );
    },
  );

  test('return-only scope remains independent and trip deletion preserves inspection copies', () async {
    await open();
    final records = [
      await db.query('inspection_records'),
      await db.query('inspection_record_items'),
    ];
    await store().setAnalysisKind('alice', 41, 81, AnalysisKind.toothbrush);
    await store().setAnalysisKind('alice', 41, 84, AnalysisKind.charger);
    expect((await begin('departure')).kinds, [AnalysisKind.toothbrush]);
    await publish(await begin('published'));
    await begin('return', stage: ChecklistStage.returning);
    await store().interruptAnalyses('alice');
    expect((await db.query('ai_analyses', where: "state='pending'")), isEmpty);
    await repo!.deleteTrip('alice', 41);
    expect(await db.query('ai_analyses'), isEmpty);
    expect(await db.query('packing_item_ai_types'), isEmpty);
    expect([
      await db.query('inspection_records'),
      await db.query('inspection_record_items'),
    ], records);
    expect((await repo!.listTrips('bob')).single.id, 42);
  });
}
