import 'dart:io';
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/analysis/discovery_models.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_models.dart';
import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

import 'support/analysis_fixture.dart';

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory temp;
  late String file;
  late SqliteTripRepository repo;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('record-evidence-');
    file = '${temp.path}/data.db';
    await createAnalysisV5(file);
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: file,
    );
  });
  tearDown(() async {
    await repo.close();
    await temp.delete(recursive: true);
  });

  test(
    'queued evidence deletion rechecks session when its transaction starts',
    () async {
      final saved = await repo.saveInspectionRecord(
        'alice',
        41,
        ChecklistStage.departure,
        'guard-delete-start',
      );
      final db = await databaseFactoryFfi.openDatabase(file);
      final entered = Completer<void>(), release = Completer<void>();
      final holding = db.transaction((txn) async {
        entered.complete();
        await release.future;
      });
      await entered.future;
      var active = true;
      final deleting = repo.deleteInspectionRecordWithEvidence(
        'alice',
        saved.summary.id,
        isCurrent: () => active,
      );
      final assertion = expectLater(
        deleting,
        throwsA(isA<RecordEvidenceSessionChanged>()),
      );
      active = false;
      release.complete();
      await holding;
      await assertion;
      expect(
        (await repo.getInspectionRecord(
          'alice',
          saved.summary.id,
        )).items.length,
        saved.items.length,
      );
    },
  );
  test(
    'evidence delete end guard rolls back record and all cascading children',
    () async {
      final draft = await repo.prepareRecordEvidence(
        'alice',
        41,
        ChecklistStage.departure,
      );
      final saved = await repo.saveInspectionRecordEvidence(
        draft,
        'guard-delete-end',
        photoToken: 'e' * 48,
        isCurrent: () => true,
      );
      var checks = 0;
      await expectLater(
        repo.deleteInspectionRecordWithEvidence(
          'alice',
          saved.summary.id,
          isCurrent: () => ++checks == 1,
        ),
        throwsA(isA<RecordEvidenceSessionChanged>()),
      );
      expect(checks, 2);
      final after = await repo.getInspectionRecord('alice', saved.summary.id);
      expect(after.items.length, saved.items.length);
      expect(after.evidence!.photoToken, saved.evidence!.photoToken);
      expect(after.evidence!.results.keys, saved.evidence!.results.keys);
      expect(await repo.allRecordPhotoTokens(), contains('e' * 48));
    },
  );

  test(
    'freezes original override and source metadata independent of current rows',
    () async {
      await repo.setAnalysisKind('alice', 41, 81, AnalysisKind.towel);
      final run = await repo.beginAnalysis(
        'alice',
        41,
        ChecklistStage.departure,
        'compare',
      );
      await repo.publishAnalysis(
        run,
        AnalysisResponse({
          AnalysisKind.towel: const AnalysisFinding(
            AnalysisVerdict.seen,
            '합성 근거',
          ),
        }),
        isCurrent: () => true,
      );
      final result = (await repo.getAnalysis(
        'alice',
        41,
        ChecklistStage.departure,
      )).results[81]!;
      await repo.setAnalysisVerdict(
        'alice',
        41,
        ChecklistStage.departure,
        result,
        AnalysisVerdict.uncertain,
      );
      final db = await databaseFactoryFfi.openDatabase(file);
      await db.update(
        'ai_analyses',
        {
          'configured_model': 'historical-model',
          'prompt_version': 'historical-prompt',
        },
        where: 'id=?',
        whereArgs: [run.id],
      );
      final draft = await repo.prepareRecordEvidence(
        'alice',
        41,
        ChecklistStage.departure,
      );
      final saved = await repo.saveInspectionRecordEvidence(
        draft,
        'save',
        photoToken: 'd' * 48,
        photoStatus: RecordPhotoStatus.saved,
        isCurrent: () => true,
      );
      expect(saved.evidence!.results[81]!.model, 'historical-model');
      expect(saved.evidence!.results[81]!.promptVersion, 'historical-prompt');
      expect(saved.evidence!.results[81]!.original, AnalysisVerdict.seen);
      expect(saved.evidence!.results[81]!.override, AnalysisVerdict.uncertain);
      expect(saved.evidence!.results[82]!.state, RecordAiResultState.unmapped);
      await repo.deleteTrip('alice', 41);
      final retry = await repo.saveInspectionRecordEvidence(
        draft,
        'save',
        photoStatus: RecordPhotoStatus.omittedByUser,
        isCurrent: () => true,
      );
      expect(retry.summary.id, saved.summary.id);
      expect(retry.evidence!.photoToken, 'd' * 48);
      expect(retry.items.first.departureChecked, isTrue);
      expect((await repo.allRecordPhotoTokens()), {'d' * 48});
      expect(
        await repo.deleteInspectionRecordWithEvidence(
          'alice',
          saved.summary.id,
        ),
        'd' * 48,
      );
      expect(await repo.allRecordPhotoTokens(), isEmpty);
    },
  );

  test(
    'rejects stale snapshot and false session without partial history',
    () async {
      final draft = await repo.prepareRecordEvidence(
        'alice',
        41,
        ChecklistStage.departure,
      );
      await repo.setDepartureChecked('alice', 41, 81, false);
      await expectLater(
        repo.saveInspectionRecordEvidence(
          draft,
          'stale',
          photoStatus: RecordPhotoStatus.omittedByUser,
          isCurrent: () => true,
        ),
        throwsA(isA<RecordEvidenceChanged>()),
      );
      final fresh = await repo.prepareRecordEvidence(
        'alice',
        41,
        ChecklistStage.departure,
      );
      await expectLater(
        repo.saveInspectionRecordEvidence(
          fresh,
          'guard',
          photoStatus: RecordPhotoStatus.omittedByUser,
          isCurrent: () => false,
        ),
        throwsA(isA<RecordEvidenceSessionChanged>()),
      );
      expect((await repo.listInspectionRecords('alice')).records.length, 1);
      await expectLater(
        repo.prepareRecordEvidence('bob', 41, ChecklistStage.departure),
        throwsA(isA<TripAccessException>()),
      );
    },
  );

  test('missing evidence remains readable as local attachment error', () async {
    final saved = await repo.saveInspectionRecord(
      'alice',
      41,
      ChecklistStage.departure,
      'manual',
    );
    final db = await databaseFactoryFfi.openDatabase(file);
    final evidence = (await db.query(
      'inspection_record_evidence',
      where: 'record_id=?',
      whereArgs: [saved.summary.id],
    )).single;
    await db.delete(
      'inspection_record_evidence',
      where: 'record_id=?',
      whereArgs: [saved.summary.id],
    );
    final detail = await repo.getInspectionRecord('alice', saved.summary.id);
    expect(detail.evidenceError, isTrue);
    expect(detail.items.length, 3);
    expect(repo.storageHealth.isPaused, isTrue);
    await expectLater(
      repo.deleteInspectionRecord('alice', saved.summary.id),
      throwsA(
        isA<StorageFailure>().having(
          (failure) => failure.cause,
          'cause',
          StorageFailureCause.incompatibleData,
        ),
      ),
    );
    expect(
      (await db.query(
        'inspection_records',
        where: 'id=?',
        whereArgs: [saved.summary.id],
      )).length,
      1,
    );
    // Restore only the evidence row deleted deliberately by this fixture.
    await db.insert('inspection_record_evidence', evidence);
    await repo.recheckStorage();
    await repo.resumeStorage();
    await repo.deleteInspectionRecord('alice', saved.summary.id);
  });

  test('unknown evidence format exposes checks and aborts orphan protection lookup', () async {
    final saved = await repo.saveInspectionRecord(
      'alice',
      41,
      ChecklistStage.departure,
      'unknown',
    );
    final db = await databaseFactoryFfi.openDatabase(file);
    final evidence = (await db.query(
      'inspection_record_evidence',
      where: 'record_id=?',
      whereArgs: [saved.summary.id],
    )).single;
    await db.execute('PRAGMA ignore_check_constraints=ON');
    await db.update(
      'inspection_record_evidence',
      {'evidence_format': 99},
      where: 'record_id=?',
      whereArgs: [saved.summary.id],
    );
    await db.execute('PRAGMA ignore_check_constraints=OFF');
    final detail = await repo.getInspectionRecord('alice', saved.summary.id);
    expect(detail.items.length, 3);
    expect(detail.evidenceError, isTrue);
    expect(detail.summary.evidenceError, isTrue);
    expect(repo.storageHealth.isPaused, isTrue);
    await expectLater(
      repo.allRecordPhotoTokens(),
      throwsA(
        isA<StorageFailure>().having(
          (failure) => failure.cause,
          'cause',
          StorageFailureCause.incompatibleData,
        ),
      ),
    );
    // Restore only the format value deliberately corrupted by this fixture.
    await db.update(
      'inspection_record_evidence',
      {'evidence_format': evidence['evidence_format']},
      where: 'record_id=?',
      whereArgs: [saved.summary.id],
    );
    await repo.recheckStorage();
    await repo.resumeStorage();
    await repo.deleteInspectionRecord('alice', saved.summary.id);
  });

  test('result constraints reject absent kind and original metadata', () async {
    await repo.setAnalysisKind('alice', 41, 81, AnalysisKind.towel);
    final run = await repo.beginAnalysis(
      'alice',
      41,
      ChecklistStage.departure,
      'constraints',
    );
    await repo.publishAnalysis(
      run,
      AnalysisResponse({
        AnalysisKind.towel: const AnalysisFinding(
          AnalysisVerdict.seen,
          '합성 근거',
        ),
      }),
      isCurrent: () => true,
    );
    final draft = await repo.prepareRecordEvidence(
      'alice',
      41,
      ChecklistStage.departure,
    );
    final saved = await repo.saveInspectionRecordEvidence(
      draft,
      'constraints',
      photoStatus: RecordPhotoStatus.omittedByUser,
      isCurrent: () => true,
    );
    final db = await databaseFactoryFfi.openDatabase(file);
    for (final column in [
      'kind_key',
      'kind_label',
      'mapping_revision',
      'configured_model',
      'catalog_version',
      'prompt_version',
      'schema_version',
    ]) {
      await expectLater(
        db.update(
          'inspection_record_ai_results',
          {column: null},
          where: 'record_id=? AND source_item_id=81',
          whereArgs: [saved.summary.id],
        ),
        throwsA(isA<DatabaseException>()),
        reason: column,
      );
    }
  });

  test(
    'end guard and child insert failures roll back whole record snapshot',
    () async {
      final draft = await repo.prepareRecordEvidence(
        'alice',
        41,
        ChecklistStage.departure,
      );
      var calls = 0;
      await expectLater(
        repo.saveInspectionRecordEvidence(
          draft,
          'end-guard',
          photoStatus: RecordPhotoStatus.omittedByUser,
          isCurrent: () => ++calls == 1,
        ),
        throwsA(isA<RecordEvidenceSessionChanged>()),
      );
      final db = await databaseFactoryFfi.openDatabase(file);
      await db.execute(
        "CREATE TRIGGER reject_evidence BEFORE INSERT ON inspection_record_ai_results BEGIN SELECT RAISE(ABORT,'synthetic'); END",
      );
      await expectLater(
        repo.saveInspectionRecordEvidence(
          draft,
          'insert-failure',
          photoStatus: RecordPhotoStatus.omittedByUser,
          isCurrent: () => true,
        ),
        throwsA(
          isA<StorageFailure>().having(
            (failure) => failure.cause,
            'cause',
            StorageFailureCause.resultUnknown,
          ),
        ),
      );
      expect(repo.storageHealth.isPaused, isTrue);
      await db.execute('DROP TRIGGER reject_evidence');
      await repo.recheckStorage();
      await repo.resumeStorage();
      expect((await repo.listInspectionRecords('alice')).records.length, 1);
      expect((await db.query('inspection_record_items')).length, 3);
      expect((await db.query('inspection_record_evidence')).length, 1);
      expect(await db.query('inspection_record_ai_results'), isEmpty);
    },
  );

  test('pending failed and unanalysed states are frozen without changing direct checks', () async {
    await repo.setAnalysisKind('alice', 41, 81, AnalysisKind.towel);
    final run = await repo.beginAnalysis(
      'alice',
      41,
      ChecklistStage.departure,
      'pending',
    );
    final pending = await repo.prepareRecordEvidence(
      'alice',
      41,
      ChecklistStage.departure,
    );
    final saved = await repo.saveInspectionRecordEvidence(
      pending,
      'pending-record',
      photoStatus: RecordPhotoStatus.omittedUnavailable,
      isCurrent: () => true,
    );
    expect(saved.evidence!.comparisonState, 'pending');
    expect(saved.evidence!.results[81]!.state, RecordAiResultState.unanalyzed);
    expect(saved.evidence!.results[81]!.original, isNull);
    await repo.finishAnalysis(
      'alice',
      run.requestId,
      AnalysisRunState.failed,
      failureCode: 'NETWORK_ERROR',
    );
    final failed = await repo.prepareRecordEvidence(
      'alice',
      41,
      ChecklistStage.departure,
    );
    expect(failed.evidence.comparisonState, 'failed');
    expect(failed.evidence.comparisonFailureCode, 'NETWORK_ERROR');
    expect(
      (await repo.getInspectionRecord(
        'alice',
        saved.summary.id,
      )).evidence!.comparisonState,
      'pending',
    );
    expect((await repo.listItems('alice', 41)).first.departureChecked, isTrue);
    final returning = await repo.prepareRecordEvidence(
      'alice',
      41,
      ChecklistStage.returning,
    );
    expect(returning.photo!.id, 'b' * 48);
    expect(returning.evidence.discoveryState, 'not_applicable');
    expect(
      returning.evidence.results[81]!.state,
      RecordAiResultState.unanalyzed,
    );
    expect(returning.evidence.results[84]!.state, RecordAiResultState.unmapped);
    expect(returning.evidence.results.containsKey(82), isFalse);
  });

  test(
    'historical kind labels decode without the current kind catalog',
    () async {
      await repo.setAnalysisKind('alice', 41, 81, AnalysisKind.towel);
      final draft = await repo.prepareRecordEvidence(
        'alice',
        41,
        ChecklistStage.departure,
      );
      final saved = await repo.saveInspectionRecordEvidence(
        draft,
        'future-kind',
        photoStatus: RecordPhotoStatus.omittedByUser,
        isCurrent: () => true,
      );
      final db = await databaseFactoryFfi.openDatabase(file);
      await db.update(
        'inspection_record_ai_results',
        {'kind_key': 'retired-kind', 'kind_label': '당시 종류'},
        where: 'record_id=? AND source_item_id=81',
        whereArgs: [saved.summary.id],
      );
      final detail = await repo.getInspectionRecord('alice', saved.summary.id);
      expect(detail.evidenceError, isFalse);
      expect(detail.evidence!.results[81]!.kindLabel, '당시 종류');
    },
  );

  test(
    'comparison discovery numeric collisions retain exact source and metadata',
    () async {
      await repo.setAnalysisKind('alice', 41, 81, AnalysisKind.towel);
      final comparison = await repo.beginAnalysis(
        'alice',
        41,
        ChecklistStage.departure,
        'compare-one',
      );
      await repo.publishAnalysis(
        comparison,
        AnalysisResponse({
          AnalysisKind.towel: const AnalysisFinding(
            AnalysisVerdict.seen,
            '비교 근거',
          ),
        }),
        isCurrent: () => true,
      );
      final discovery = await repo.beginDiscovery('alice', 41, 'discover-one');
      expect(comparison.id, discovery.id);
      await repo.publishDiscovery(
        discovery,
        AnalysisResponse({
          for (final kind in AnalysisKind.values)
            kind: AnalysisFinding(AnalysisVerdict.seen, '발견 근거'),
        }),
        isCurrent: () => true,
      );
      final review = (await repo.getDiscoveryReview('alice', 41))!;
      final receipt = await repo.applyDiscovery(review, [
        const DiscoveryChoice(kind: AnalysisKind.toothbrush, name: '칫솔'),
      ], isCurrent: () => true);
      final id = receipt.itemIds[AnalysisKind.toothbrush]!;
      final found = (await repo.getAnalysis(
        'alice',
        41,
        ChecklistStage.departure,
      )).results[id]!;
      await repo.setAnalysisVerdict(
        'alice',
        41,
        ChecklistStage.departure,
        found,
        AnalysisVerdict.notSeen,
      );
      final db = await databaseFactoryFfi.openDatabase(file);
      await db.update(
        'departure_discovery_batches',
        {
          'configured_model': 'discovery-model',
          'prompt_version': 'discovery-prompt',
        },
        where: 'id=?',
        whereArgs: [discovery.id],
      );
      final draft = await repo.prepareRecordEvidence(
        'alice',
        41,
        ChecklistStage.departure,
      );
      final saved = await repo.saveInspectionRecordEvidence(
        draft,
        'mixed',
        photoStatus: RecordPhotoStatus.omittedByUser,
        isCurrent: () => true,
      );
      expect(
        saved.evidence!.results[81]!.source,
        AnalysisResultSource.comparison,
      );
      expect(
        saved.evidence!.results[id]!.source,
        AnalysisResultSource.discovery,
      );
      expect(saved.evidence!.results[id]!.sourceLocalId, comparison.id);
      expect(saved.evidence!.results[id]!.model, 'discovery-model');
      expect(saved.evidence!.results[id]!.promptVersion, 'discovery-prompt');
      expect(saved.evidence!.results[id]!.override, AnalysisVerdict.notSeen);
      expect(saved.evidence!.results[id]!.userUpdatedAtUtcMs, isNotNull);
      expect(saved.evidence!.resultCount, 2);
      expect(saved.evidence!.results.length, 3);
      final returning = await repo.prepareRecordEvidence(
        'alice',
        41,
        ChecklistStage.returning,
      );
      expect(returning.evidence.results[id]!.original, isNull);
      await repo.setAnalysisKind('alice', 41, id, AnalysisKind.towel);
      await expectLater(
        repo.saveInspectionRecordEvidence(
          draft,
          'stale-kind',
          photoStatus: RecordPhotoStatus.omittedByUser,
          isCurrent: () => true,
        ),
        throwsA(isA<RecordEvidenceChanged>()),
      );
    },
  );
}
