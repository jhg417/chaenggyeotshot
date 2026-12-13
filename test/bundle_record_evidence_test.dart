import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_models.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_models.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

void main() {
  setUpAll(sqfliteFfiInit);
  late SqliteTripRepository repository;
  late int tripId;
  late Directory temp;
  late String databasePath;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('bundle-record-');
    databasePath = '${temp.path}/data.db';
    repository = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: databasePath,
    );
    tripId = (await repository.createTrip('alice', '사진 묶음 여행')).id;
    final item = await repository.addItem('alice', tripId, '칫솔', 1, '기존 메모');
    await repository.setAnalysisKind(
      'alice',
      tripId,
      item.id,
      AnalysisKind.toothbrush,
    );
    final previous = await repository.getPhotoSet(
      'alice',
      tripId,
      ChecklistStage.departure,
    );
    await repository.publishPhotoSet(previous, '1' * 48, [
      for (final id in ['a', 'b', 'c'])
        StagePhoto(
          id: id * 48,
          ownerId: 'alice',
          tripId: tripId,
          stage: ChecklistStage.departure,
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
    final request = await repository.beginBundleAnalysis(
      'alice',
      tripId,
      ChecklistStage.departure,
      'bundle-record-analysis',
      BundlePurpose.comparison,
    );
    await repository.publishBundleAnalysis(
      request,
      BundleAnalysisResponse({
        'P1': {
          AnalysisKind.toothbrush: const AnalysisFinding(
            AnalysisVerdict.seen,
            '칫솔 형태',
          ),
        },
        'P2': {
          AnalysisKind.toothbrush: const AnalysisFinding(
            AnalysisVerdict.notSeen,
            '사진에서 확인되지 않음',
          ),
        },
        'P3': {
          AnalysisKind.toothbrush: const AnalysisFinding(
            AnalysisVerdict.uncertain,
            '일부 가려짐',
          ),
        },
      }),
      isCurrent: () => true,
    );
  });
  tearDown(() async {
    await repository.close();
    await temp.delete(recursive: true);
  });

  test(
    'bundle record preparation chooses the current bundle attachment family',
    () async {
      final draft = await repository.prepareRecordEvidence(
        'alice',
        tripId,
        ChecklistStage.departure,
      );
      expect(draft.evidence.format, 2);
      expect(draft.evidence.resultCount, 1);
      expect(
        draft.evidence.results.values.single.original,
        AnalysisVerdict.seen,
      );
      expect(draft.targets.single.departureChecked, isFalse);
    },
  );

  test('bundle record stores all ordered photos and actual raw source independently', () async {
    final draft = await repository.prepareRecordEvidence(
      'alice',
      tripId,
      ChecklistStage.departure,
    );
    final saved = await repository.saveBundleRecordEvidence(
      draft,
      'record-all-three',
      photoTokens: {0: '4' * 48, 1: '5' * 48, 2: '6' * 48},
      omittedPositions: {},
      isCurrent: () => true,
    );
    expect(saved.evidenceError, isFalse);
    expect(saved.evidence!.format, 2);
    expect(await repository.allRecordPhotoTokens(), {
      '4' * 48,
      '5' * 48,
      '6' * 48,
    });
    expect(saved.evidence!.bundle!.photos.map((p) => p.photo.id), [
      'a' * 48,
      'b' * 48,
      'c' * 48,
    ]);
    final original = saved.evidence!.results.values.single;
    expect(original.bundle!.findings.map((f) => f.verdict), [
      AnalysisVerdict.seen,
      AnalysisVerdict.notSeen,
      AnalysisVerdict.uncertain,
    ]);
    expect(original.original, AnalysisVerdict.seen);
    final set = await repository.getPhotoSet(
      'alice',
      tripId,
      ChecklistStage.departure,
    );
    await repository.publishPhotoSet(set, '2' * 48, [], isCurrent: () => true);
    await repository.deleteTrip('alice', tripId);
    final reread = await repository.getInspectionRecord(
      'alice',
      saved.summary.id,
    );
    expect(reread.evidence!.bundle!.photos.length, 3);
    expect(reread.summary.sourceTripExists, isFalse);
    final retry = await repository.saveBundleRecordEvidence(
      draft,
      'record-all-three',
      photoTokens: {},
      omittedPositions: {},
      isCurrent: () => true,
    );
    expect(retry.summary.id, saved.summary.id);
    expect(reread.items.single.departureChecked, isFalse);
  });

  test(
    'explicit omitted slot retains all photo metadata and original findings',
    () async {
      final draft = await repository.prepareRecordEvidence(
        'alice',
        tripId,
        ChecklistStage.departure,
      );
      final saved = await repository.saveBundleRecordEvidence(
        draft,
        'omit-one',
        photoTokens: {1: '7' * 48, 2: '8' * 48},
        omittedPositions: {0},
        isCurrent: () => true,
      );
      expect(saved.evidence!.bundle!.photos.length, 3);
      expect(saved.evidence!.bundle!.savedCount, 2);
      expect(
        saved.evidence!.bundle!.photos.first.status,
        RecordPhotoStatus.omittedByUser,
      );
      expect(
        saved.evidence!.results.values.single.original,
        AnalysisVerdict.seen,
      );
      expect(
        saved.evidence!.results.values.single.bundle!.findings.first.reason,
        '칫솔 형태',
      );
      expect(saved.summary.evidenceSummary!.photoCount, 3);
      expect(saved.summary.evidenceSummary!.savedPhotoCount, 2);
    },
  );

  test(
    'same set mixed discovery origins archive more than eighteen findings',
    () async {
      final receipts = <int, Set<int>>{};
      for (final label in ['첫번째', '두번째']) {
        final request = await repository.beginBundleAnalysis(
          'alice',
          tripId,
          ChecklistStage.departure,
          'discover-$label',
          BundlePurpose.discovery,
        );
        await repository.publishBundleAnalysis(
          request,
          BundleAnalysisResponse({
            for (final slot in ['P1', 'P2', 'P3'])
              slot: {
                for (final kind in AnalysisKind.values)
                  kind: AnalysisFinding(AnalysisVerdict.seen, '$label 근거'),
              },
          }),
          isCurrent: () => true,
        );
        final review = (await repository.getBundleDiscoveryReview(
          'alice',
          tripId,
        ))!;
        final receipt = await repository.applyBundleDiscovery(review, [
          for (final kind in AnalysisKind.values)
            BundleDiscoveryChoice(
              kind: kind,
              name: '$label ${kind.label}',
              quantityConfirmed: true,
              allowDuplicate: true,
            ),
        ], isCurrent: () => true);
        receipts[request.id] = receipt.itemIds.values.toSet();
      }
      final draft = await repository.prepareRecordEvidence(
        'alice',
        tripId,
        ChecklistStage.departure,
      );
      final record = await repository.saveBundleRecordEvidence(
        draft,
        'mixed-origins',
        photoTokens: {0: '4' * 48, 1: '5' * 48, 2: '6' * 48},
        omittedPositions: {},
        isCurrent: () => true,
      );
      expect(record.evidence!.results.length, 13);
      expect(
        record.evidence!.results.values
            .expand((r) => r.bundle!.findings)
            .length,
        39,
      );
      for (final entry in receipts.entries) {
        for (final id in entry.value) {
          expect(record.evidence!.results[id]!.sourceLocalId, entry.key);
        }
      }
      expect(
        record.evidence!.results.values
            .map((r) => r.sourceLocalId)
            .toSet()
            .length,
        3,
      );
    },
  );

  test(
    'changed check or session prevents record commit and keeps current data',
    () async {
      final draft = await repository.prepareRecordEvidence(
        'alice',
        tripId,
        ChecklistStage.departure,
      );
      await repository.setDepartureChecked(
        'alice',
        tripId,
        draft.targets.single.id,
        true,
      );
      await expectLater(
        repository.saveBundleRecordEvidence(
          draft,
          'stale',
          photoTokens: {0: '4' * 48, 1: '5' * 48, 2: '6' * 48},
          omittedPositions: {},
          isCurrent: () => true,
        ),
        throwsA(isA<RecordEvidenceChanged>()),
      );
      final current = await repository.prepareRecordEvidence(
        'alice',
        tripId,
        ChecklistStage.departure,
      );
      var calls = 0;
      await expectLater(
        repository.saveBundleRecordEvidence(
          current,
          'guard',
          photoTokens: {0: '4' * 48, 1: '5' * 48, 2: '6' * 48},
          omittedPositions: {},
          isCurrent: () => ++calls == 1,
        ),
        throwsA(isA<RecordEvidenceSessionChanged>()),
      );
      expect(
        (await repository.listInspectionRecords('alice')).records,
        isEmpty,
      );
      expect(
        (await repository.listItems('alice', tripId)).single.departureChecked,
        isTrue,
      );
    },
  );

  test('bad raw photo source and conflicting families preserve text and protect further work', () async {
    final draft = await repository.prepareRecordEvidence(
      'alice',
      tripId,
      ChecklistStage.departure,
    );
    final record = await repository.saveBundleRecordEvidence(
      draft,
      'corruption',
      photoTokens: {0: '4' * 48, 1: '5' * 48, 2: '6' * 48},
      omittedPositions: {},
      isCurrent: () => true,
    );
    final db = await databaseFactoryFfi.openDatabase(databasePath);
    final row = (await db.query('inspection_record_bundle_items')).single;
    final raw = jsonDecode(
      row['photo_findings_json'] as String,
    ) as Map<String, dynamic>;
    (raw['photos'] as List).first['photoId'] = 'f' * 48;
    await db.update('inspection_record_bundle_items', {
      'photo_findings_json': jsonEncode(raw),
    });
    final bad = await repository.getInspectionRecord(
      'alice',
      record.summary.id,
    );
    expect(bad.evidenceError, isTrue);
    expect(bad.items.single.memo, '기존 메모');
    expect(repository.storageHealth.isPaused, isTrue);
    expect(
      repository.storageHealth.failure!.cause,
      StorageFailureCause.incompatibleData,
    );
    await expectLater(
      repository.recheckStorage(),
      throwsA(isA<StorageFailure>()),
    );
    expect(repository.storageHealth.isPaused, isTrue);
    // Restore only the intentionally malformed fixture, never app data.
    await db.update('inspection_record_bundle_items', {
      'photo_findings_json': row['photo_findings_json'],
    });
    await repository.recheckStorage();
    await repository.resumeStorage();
    await db.insert('inspection_record_evidence', {
      'record_id': record.summary.id,
      'evidence_format': 0,
      'photo_status': 'legacy',
    });
    expect(
      (await repository.listInspectionRecords('alice'))
          .records
          .single
          .evidenceError,
      isTrue,
    );
    expect(repository.storageHealth.isPaused, isTrue);
    // Remove the injected conflicting fixture family before verification.
    await db.delete(
      'inspection_record_evidence',
      where: 'record_id=?',
      whereArgs: [record.summary.id],
    );
    await repository.recheckStorage();
    await repository.resumeStorage();
    await repository.deleteInspectionRecord('alice', record.summary.id);
    expect((await repository.listInspectionRecords('alice')).records, isEmpty);
    expect((await repository.listItems('alice', tripId)).length, 1);
  });
  test(
    'importance alone preserves a prepared bundle record snapshot',
    () async {
      final draft = await repository.prepareRecordEvidence(
        'alice',
        tripId,
        ChecklistStage.departure,
      );
      final item = (await repository.listItems('alice', tripId)).single;
      await repository.setImportant(
        'alice',
        tripId,
        item.id,
        true,
        isCurrent: () => true,
      );
      final fresh = await repository.prepareRecordEvidence(
        'alice',
        tripId,
        ChecklistStage.departure,
      );
      expect(fresh.fingerprint, draft.fingerprint);
      final record = await repository.saveBundleRecordEvidence(
        draft,
        'star-bundle',
        photoTokens: {0: '4' * 48, 1: '5' * 48, 2: '6' * 48},
        omittedPositions: {},
        isCurrent: () => true,
      );
      expect(record.evidence!.format, 2);
      expect(record.items.single.isImportant, isFalse);
      expect(
        (await repository.listItems('alice', tripId)).single.isImportant,
        isTrue,
      );
    },
  );
}
