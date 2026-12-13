import 'dart:io';
import 'dart:convert';

import 'package:chaenggyeotshot/features/storage/storage_failure.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_models.dart';
import 'package:chaenggyeotshot/features/open_items/open_models.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory temp;
  late SqliteTripRepository repo;
  late int trip, legacyId, freeId;
  late String path;
  const stage = ChecklistStage.departure;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('open-record-');
    path = '${temp.path}/test.db';
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: path,
    );
    trip = (await repo.createTrip('alice', '자유 기록')).id;
    legacyId = (await repo.addItem('alice', trip, '칫솔', 1, '옛 항목')).id;
    freeId = (await repo.addItem('alice', trip, '노트북', 2, '수동 추가')).id;
    await repo.setAnalysisKind(
      'alice',
      trip,
      legacyId,
      AnalysisKind.toothbrush,
    );
    final empty = await repo.getPhotoSet('alice', trip, stage);
    await repo.publishPhotoSet(empty, '1' * 48, [
      for (final id in ['a', 'b'])
        StagePhoto(
          id: id * 48,
          ownerId: 'alice',
          tripId: trip,
          stage: stage,
          source: PhotoSource.gallery,
          addedAtUtcMs: 1000,
          utcOffsetMinutes: 540,
          info: const PhotoImageInfo(
            mimeType: 'image/png',
            byteLength: 10,
            width: 1,
            height: 1,
          ),
        ),
    ], isCurrent: () => true);
    final old = await repo.beginBundleAnalysis(
      'alice',
      trip,
      stage,
      'old',
      BundlePurpose.comparison,
    );
    await repo.publishBundleAnalysis(
      old,
      BundleAnalysisResponse({
        for (final slot in ['P1', 'P2'])
          slot: {
            AnalysisKind.toothbrush: const AnalysisFinding(
              AnalysisVerdict.seen,
              '칫솔 형태',
            ),
          },
      }),
      isCurrent: () => true,
    );
  });
  tearDown(() async {
    await repo.close();
    await temp.delete(recursive: true);
  });

  Future<OpenResult> analyze() async {
    await repo.saveOpenProfile('alice', trip, freeId, '노트북', hint: '은색');
    final request = await repo.beginOpenAnalysis(
      'alice',
      trip,
      stage,
      'free',
      BundlePurpose.comparison,
      itemIds: [freeId],
    );
    await repo.publishOpenAnalysis(
      request,
      OpenAnalysisResponse(
        purpose: BundlePurpose.comparison,
        photoFindings: {
          'P1': {'T1': const AnalysisFinding(AnalysisVerdict.seen, '은색 노트북')},
          'P2': {
            'T1': const AnalysisFinding(AnalysisVerdict.notSeen, '관찰되지 않음'),
          },
        },
      ),
      isCurrent: () => true,
    );
    return (await repo.getOpenAnalysis('alice', trip, stage)).results[freeId]!;
  }

  test('new request header never inherits failure code from an older analysis family', () async {
    final old = await repo.beginBundleAnalysis(
      'alice',
      trip,
      stage,
      'old-failure',
      BundlePurpose.comparison,
    );
    await repo.finishBundleAnalysis(
      'alice',
      old.requestId,
      AnalysisRunState.failed,
      failureCode: 'NETWORK_ERROR',
    );
    await analyze();
    final draft = await repo.prepareRecordEvidence('alice', trip, stage);
    expect(draft.evidence.comparisonState, 'succeeded');
    expect(draft.evidence.comparisonFailureCode, isNull);
    final request = await repo.beginOpenAnalysis(
      'alice',
      trip,
      stage,
      'new-failure',
      BundlePurpose.comparison,
      itemIds: [freeId],
    );
    await repo.finishOpenAnalysis(
      'alice',
      request.requestId,
      AnalysisRunState.failed,
      failureCode: 'ANALYSIS_TIMEOUT',
    );
    final failed = await repo.prepareRecordEvidence('alice', trip, stage);
    expect(failed.evidence.comparisonState, 'failed');
    expect(failed.evidence.comparisonFailureCode, 'ANALYSIS_TIMEOUT');
    expect(failed.evidence.results[freeId]!.state, RecordAiResultState.result);
  });

  test('mixed actual families and user corrections survive live changes and trip deletion', () async {
    final result = await analyze();
    await repo.setOpenVerdict(
      'alice',
      trip,
      stage,
      result,
      AnalysisVerdict.uncertain,
      isCurrent: () => true,
    );
    final draft = await repo.prepareRecordEvidence('alice', trip, stage);
    expect(draft.evidence.format, 3);
    expect(
      draft.evidence.results[legacyId]!.origin,
      RecordResultOrigin.legacyBundle,
    );
    expect(
      draft.evidence.results[freeId]!.origin,
      RecordResultOrigin.openComparison,
    );
    final saved = await repo.saveBundleRecordEvidence(
      draft,
      'mixed',
      photoTokens: {0: '4' * 48},
      omittedPositions: {1},
      isCurrent: () => true,
    );
    expect(saved.evidenceError, isFalse);
    expect(saved.evidence!.resultCount, 2);
    expect(
      saved.evidence!.results[freeId]!.override,
      AnalysisVerdict.uncertain,
    );
    expect(saved.evidence!.results[freeId]!.bundle!.findings.length, 2);
    expect(saved.summary.evidenceSummary!.format, 3);
    await repo.saveOpenProfile('alice', trip, freeId, '새 대조 이름', hint: '다른 힌트');
    final set = await repo.getPhotoSet('alice', trip, stage);
    await repo.publishPhotoSet(set, '2' * 48, [], isCurrent: () => true);
    await repo.deleteTrip('alice', trip);
    final reread = await repo.getInspectionRecord('alice', saved.summary.id);
    expect(reread.evidenceError, isFalse);
    expect(reread.evidence!.results[freeId]!.comparisonName, '노트북');
    expect(reread.evidence!.results[freeId]!.comparisonHint, '은색');
    expect(
      reread.evidence!.results[freeId]!.override,
      AnalysisVerdict.uncertain,
    );
    expect(
      reread.evidence!.bundle!.photos.last.status,
      RecordPhotoStatus.omittedByUser,
    );
    expect(await repo.allRecordPhotoTokens(), {'4' * 48});
    final retry = await repo.saveBundleRecordEvidence(
      draft,
      'mixed',
      photoTokens: {},
      omittedPositions: {},
      isCurrent: () => true,
    );
    expect(retry.summary.id, saved.summary.id);
    await expectLater(
      repo.getInspectionRecord('bob', saved.summary.id),
      throwsA(isA<TripAccessException>()),
    );
  });

  test('legacy single source remains single while archive adapter copies its one photo', () async {
    final other = (await repo.createTrip('alice', '기존 단일 사진')).id;
    final item = await repo.addItem('alice', other, '칫솔', 1, '');
    await repo.setAnalysisKind(
      'alice',
      other,
      item.id,
      AnalysisKind.toothbrush,
    );
    final db = await databaseFactoryFfi.openDatabase(path);
    await db.insert('stage_photos', {
      'photo_id': 'c' * 48,
      'owner_id': 'alice',
      'trip_id': other,
      'stage': 'departure',
      'source': 'gallery',
      'added_at_utc_ms': 1000,
      'utc_offset_minutes': 540,
      'mime_type': 'image/png',
      'byte_length': 10,
      'width': 1,
      'height': 1,
    });
    final request = await repo.beginAnalysis('alice', other, stage, 'single');
    await repo.publishAnalysis(
      request,
      AnalysisResponse({
        AnalysisKind.toothbrush: const AnalysisFinding(
          AnalysisVerdict.seen,
          '단일 칫솔',
        ),
      }),
      isCurrent: () => true,
    );
    await repo.saveOpenProfile('alice', other, item.id, '사용자가 확인한 새 이름');
    final draft = await repo.prepareRecordEvidence('alice', other, stage);
    expect(draft.evidence.format, 3);
    final saved = await repo.saveBundleRecordEvidence(
      draft,
      'single-format3',
      photoTokens: {0: '8' * 48},
      omittedPositions: {},
      isCurrent: () => true,
    );
    final source = saved.evidence!.results[item.id]!;
    expect(source.origin, RecordResultOrigin.legacySingle);
    expect(source.comparisonName, isNull);
    expect(source.kindLabel, AnalysisKind.toothbrush.label);
    expect(source.reason, '단일 칫솔');
    expect(saved.evidence!.bundle!.photos.single.photo.id, 'c' * 48);
    expect((await repo.getPhotoSet('alice', other, stage)).isLegacy, isTrue);
    expect(
      await db.query('photo_sets', where: 'trip_id=?', whereArgs: [other]),
      isEmpty,
    );
  });

  test('stale references retain old source photo IDs without copying removed photos', () async {
    await analyze();
    final set = await repo.getPhotoSet('alice', trip, stage);
    await repo.publishPhotoSet(set, '2' * 48, [], isCurrent: () => true);
    final draft = await repo.prepareRecordEvidence('alice', trip, stage);
    expect(draft.evidence.format, 3);
    expect(draft.evidence.results[freeId]!.state, RecordAiResultState.stale);
    expect(draft.evidence.resultCount, 0);
    expect(draft.photos, isEmpty);
    final saved = await repo.saveBundleRecordEvidence(
      draft,
      'stale',
      photoTokens: {},
      omittedPositions: {},
      isCurrent: () => true,
    );
    expect(saved.evidenceError, isFalse);
    expect(saved.evidence!.staleCount, 1);
    expect(
      saved.evidence!.results[freeId]!.bundle!.findings.first.photoId,
      'a' * 48,
    );
    expect(saved.evidence!.bundle!.photos, isEmpty);
    expect(await repo.allRecordPhotoTokens(), isEmpty);
  });

  test('discovery snapshot retains AI proposed name and user chosen name independently', () async {
    final request = await repo.beginOpenAnalysis(
      'alice',
      trip,
      stage,
      'discover',
      BundlePurpose.discovery,
    );
    await repo.publishOpenAnalysis(
      request,
      OpenAnalysisResponse(
        purpose: BundlePurpose.discovery,
        candidates: [
          OpenCandidate(
            key: 'C1',
            name: '재킷',
            observations: {
              'P2': const AnalysisFinding(AnalysisVerdict.seen, '접힌 겉옷'),
            },
          ),
        ],
      ),
      isCurrent: () => true,
    );
    final review = (await repo.getOpenDiscoveryReview('alice', trip))!;
    final receipt = await repo.applyOpenDiscovery(review, [
      const OpenChoice(
        candidateKey: 'C1',
        name: '검은 겉옷',
        quantityConfirmed: true,
        hint: '검정',
      ),
    ], isCurrent: () => true);
    final id = receipt.itemIds['C1']!;
    final draft = await repo.prepareRecordEvidence('alice', trip, stage);
    final saved = await repo.saveBundleRecordEvidence(
      draft,
      'discovery-record',
      photoTokens: {0: '4' * 48, 1: '5' * 48},
      omittedPositions: {},
      isCurrent: () => true,
    );
    final result = saved.evidence!.results[id]!;
    expect(result.origin, RecordResultOrigin.openDiscovery);
    expect(result.originalName, '재킷');
    expect(result.comparisonName, '검은 겉옷');
    expect(result.bundle!.findings.length, 1);
    expect(result.bundle!.findings.single.slot, 'P2');
    await repo.deleteTrip('alice', trip);
    expect(
      (await repo.getInspectionRecord(
        'alice',
        saved.summary.id,
      )).evidence!.results[id]!.originalName,
      '재킷',
    );
  });

  test('format3 deletion preserves current state and other families; duplicate tokens rejected', () async {
    final oldDraft = await repo.prepareRecordEvidence('alice', trip, stage);
    final old = await repo.saveBundleRecordEvidence(
      oldDraft,
      'old-record',
      photoTokens: {0: '4' * 48, 1: '5' * 48},
      omittedPositions: {},
      isCurrent: () => true,
    );
    await analyze();
    final draft = await repo.prepareRecordEvidence('alice', trip, stage);
    await expectLater(
      repo.saveBundleRecordEvidence(
        draft,
        'duplicate',
        photoTokens: {0: '4' * 48, 1: '6' * 48},
        omittedPositions: {},
        isCurrent: () => true,
      ),
      throwsA(isA<RegistrationException>()),
    );
    final saved = await repo.saveBundleRecordEvidence(
      draft,
      'new-record',
      photoTokens: {0: '6' * 48, 1: '7' * 48},
      omittedPositions: {},
      isCurrent: () => true,
    );
    expect(await repo.allRecordPhotoTokens(), {
      '4' * 48,
      '5' * 48,
      '6' * 48,
      '7' * 48,
    });
    await expectLater(
      repo.deleteInspectionRecordWithEvidence('bob', saved.summary.id),
      throwsA(isA<TripAccessException>()),
    );
    await repo.deleteInspectionRecordWithEvidence('alice', saved.summary.id);
    expect(await repo.allRecordPhotoTokens(), {'4' * 48, '5' * 48});
    expect((await repo.getPhotoSet('alice', trip, stage)).photos.length, 2);
    expect(
      (await repo.getOpenAnalysis(
        'alice',
        trip,
        stage,
      )).results[freeId]!.original,
      AnalysisVerdict.seen,
    );
    expect(
      (await repo.getInspectionRecord(
        'alice',
        old.summary.id,
      )).evidence!.format,
      2,
    );
  });

  test('changed snapshot and session invalidate atomically without partial archives', () async {
    await analyze();
    final draft = await repo.prepareRecordEvidence('alice', trip, stage);
    await repo.saveOpenProfile('alice', trip, freeId, '별도 이름');
    await expectLater(
      repo.saveBundleRecordEvidence(
        draft,
        'changed',
        photoTokens: {0: '4' * 48, 1: '5' * 48},
        omittedPositions: {},
        isCurrent: () => true,
      ),
      throwsA(isA<RecordEvidenceChanged>()),
    );
    final fresh = await repo.prepareRecordEvidence('alice', trip, stage);
    await expectLater(
      repo.saveBundleRecordEvidence(
        fresh,
        'session',
        photoTokens: {0: '4' * 48, 1: '5' * 48},
        omittedPositions: {},
        isCurrent: () => false,
      ),
      throwsA(isA<RecordEvidenceSessionChanged>()),
    );
    expect((await repo.listInspectionRecords('alice')).records, isEmpty);
    expect(await repo.allRecordPhotoTokens(), isEmpty);
  });

  test(
    'broken new family references are never treated as empty cleanup set',
    () async {
      await analyze();
      final draft = await repo.prepareRecordEvidence('alice', trip, stage);
      final saved = await repo.saveBundleRecordEvidence(
        draft,
        'damage',
        photoTokens: {0: '4' * 48, 1: '5' * 48},
        omittedPositions: {},
        isCurrent: () => true,
      );
      final db = await databaseFactoryFfi.openDatabase(path);
      final removedPhoto = (await db.query(
        'inspection_record_open_photos',
        where: 'record_id=? AND position=1',
        whereArgs: [saved.summary.id],
      )).single;
      await db.delete(
        'inspection_record_open_photos',
        where: 'record_id=? AND position=1',
        whereArgs: [saved.summary.id],
      );
      expect(
        (await repo.getInspectionRecord(
          'alice',
          saved.summary.id,
        )).evidenceError,
        isTrue,
      );
      expect(repo.storageHealth.isPaused, isTrue);
      await expectLater(
        repo.allRecordPhotoTokens(),
        throwsA(
          isA<StorageFailure>().having(
            (error) => error.cause,
            'safe cause',
            StorageFailureCause.incompatibleData,
          ),
        ),
      );
      // Restore only this isolated fixture's injected missing reference before
      // the explicit read-only check; production never repairs archived rows.
      await db.insert('inspection_record_open_photos', removedPhoto);
      await repo.recheckStorage();
      await repo.resumeStorage();
      expect(await repo.allRecordPhotoTokens(), {'4' * 48, '5' * 48});
      expect(
        (await repo.getInspectionRecord(
          'alice',
          saved.summary.id,
        )).items.length,
        2,
      );
    },
  );

  test('a missing archived item cannot be hidden by duplicating another snapshot row', () async {
    await analyze();
    final draft = await repo.prepareRecordEvidence('alice', trip, stage);
    final saved = await repo.saveBundleRecordEvidence(
      draft,
      'no-live-join',
      photoTokens: {0: '4' * 48, 1: '5' * 48},
      omittedPositions: {},
      isCurrent: () => true,
    );
    final db = await databaseFactoryFfi.openDatabase(path);
    await db.delete(
      'inspection_record_open_items',
      where: 'record_id=? AND source_item_id=?',
      whereArgs: [saved.summary.id, freeId],
    );
    final read = await repo.getInspectionRecord('alice', saved.summary.id);
    expect(read.evidenceError, isTrue);
    expect(read.items.singleWhere((i) => i.id == freeId).name, '노트북');
  });

  test('source family and fresh photo correspondence are validated without live reconstruction', () async {
    await analyze();
    final draft = await repo.prepareRecordEvidence('alice', trip, stage);
    final saved = await repo.saveBundleRecordEvidence(
      draft,
      'bad-source',
      photoTokens: {0: '4' * 48, 1: '5' * 48},
      omittedPositions: {},
      isCurrent: () => true,
    );
    final db = await databaseFactoryFfi.openDatabase(path);
    final row = (await db.query(
      'inspection_record_open_items',
      where: 'record_id=? AND source_item_id=?',
      whereArgs: [saved.summary.id, freeId],
    )).single;
    final raw =
        jsonDecode(row['snapshot_json'] as String) as Map<String, dynamic>;
    raw['origin'] = 'legacySingle';
    await db.update(
      'inspection_record_open_items',
      {'result_origin': 'legacySingle', 'snapshot_json': jsonEncode(raw)},
      where: 'record_id=? AND source_item_id=?',
      whereArgs: [saved.summary.id, freeId],
    );
    expect(
      (await repo.getInspectionRecord('alice', saved.summary.id)).evidenceError,
      isTrue,
    );
    expect(repo.storageHealth.isPaused, isTrue);
    // The next corruption is an independent case. Restore the captured fixture
    // row and explicitly validate storage before injecting that second fault.
    await db.update(
      'inspection_record_open_items',
      {
        'result_origin': row['result_origin'],
        'snapshot_json': row['snapshot_json'],
      },
      where: 'record_id=? AND source_item_id=?',
      whereArgs: [saved.summary.id, freeId],
    );
    await repo.recheckStorage();
    await repo.resumeStorage();
    raw['origin'] = 'openComparison';
    ((raw['findings'] as List).first as Map)['photoId'] = 'e' * 48;
    await db.update(
      'inspection_record_open_items',
      {'result_origin': 'openComparison', 'snapshot_json': jsonEncode(raw)},
      where: 'record_id=? AND source_item_id=?',
      whereArgs: [saved.summary.id, freeId],
    );
    expect(
      (await repo.getInspectionRecord('alice', saved.summary.id)).evidenceError,
      isTrue,
    );
  });
  test('importance preserves free analysis profiles results and prepared format3 evidence', () async {
    final result = await analyze();
    final draft = await repo.prepareRecordEvidence('alice', trip, stage);
    final database = await databaseFactoryFfi.openDatabase(path);
    final profiles = await database.query(
      'open_item_profiles',
      orderBy: 'item_id',
    );
    await repo.setImportant('alice', trip, freeId, true, isCurrent: () => true);
    expect(
      await database.query('open_item_profiles', orderBy: 'item_id'),
      profiles,
    );
    expect(
      (await repo.getOpenAnalysis(
        'alice',
        trip,
        stage,
      )).results[freeId]!.effective,
      result.effective,
    );
    expect(
      (await repo.prepareRecordEvidence('alice', trip, stage)).fingerprint,
      draft.fingerprint,
    );
    final record = await repo.saveBundleRecordEvidence(
      draft,
      'star-format3',
      photoTokens: {0: '4' * 48, 1: '5' * 48},
      omittedPositions: {},
      isCurrent: () => true,
    );
    expect(record.evidence!.format, 3);
    expect(record.items.every((item) => !item.isImportant), isTrue);
  });
}
