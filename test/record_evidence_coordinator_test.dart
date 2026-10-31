import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/records/inspection_record.dart';
import 'package:chaenggyeotshot/features/records/record_controller.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_coordinator.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_files.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_models.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_repository.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/analysis_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  late Directory root;
  late SqliteTripRepository repo;
  late TripController session;
  late PhotoFileStore source;
  late _BlockingFiles files;
  late _FaultRepository fault;
  late RecordEvidenceCoordinator coordinator;
  late RecordSaveAttempt attempt;
  final bytes = base64Decode(
    'UklGRiIAAABXRUJQVlA4IBYAAAAwAQCdASoBAAEADsD+JaQAA3AAAAAA',
  );
  setUp(() async {
    root = await Directory.systemTemp.createTemp('record-coordinator-');
    final path = p.join(root.path, 'db');
    await createAnalysisV5(path);
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: path,
    );
    source = PhotoFileStore(Directory(p.join(root.path, 'app')));
    final info = await source.importPhoto(XFile.fromData(bytes), 'a' * 48);
    await source.publish('a' * 48);
    final db = await databaseFactoryFfi.openDatabase(path);
    await db.update(
      'stage_photos',
      {
        'mime_type': info.mimeType,
        'byte_length': info.byteLength,
        'width': info.width,
        'height': info.height,
      },
      where: 'photo_id=?',
      whereArgs: ['a' * 48],
    );
    files = _BlockingFiles(source);
    fault = _FaultRepository(repo);
    coordinator = RecordEvidenceCoordinator(repository: fault, files: files);
    session = TripController(ownerId: 'alice', repository: repo);
    attempt = RecordSaveAttempt(
      session: session,
      tripId: 41,
      stage: ChecklistStage.departure,
      evidence: coordinator,
    );
  });
  tearDown(() async {
    attempt.dispose();
    if (session.active) session.dispose();
    await repo.close();
    if (!p.isWithin(Directory.systemTemp.path, root.path) ||
        !p.basename(root.path).startsWith('record-coordinator-')) {
      throw StateError('Unexpected test directory');
    }
    await root.delete(recursive: true);
  });

  test(
    'queued deletion from a disposed record controller preserves DB and photo',
    () async {
      final saved = await attempt.save();
      final entered = Completer<void>(), release = Completer<void>();
      final holding = files.run(() async {
        entered.complete();
        await release.future;
      });
      await entered.future;
      final controller = RecordDetailController(
        session: session,
        recordId: saved.summary.id,
        evidence: coordinator,
      );
      final deleting = controller.delete();
      final assertion = expectLater(
        deleting,
        throwsA(isA<RecordEvidenceSessionChanged>()),
      );
      controller.dispose();
      release.complete();
      await holding;
      await assertion;
      expect(
        (await repo.getInspectionRecord('alice', saved.summary.id)).summary.id,
        saved.summary.id,
      );
      expect(
        await files.objectFile(saved.evidence!.photoToken!).exists(),
        isTrue,
      );
    },
  );

  test('lost commit response recovers the same file and record after trip deletion', () async {
    await attempt.prepare();
    fault.loseResponse = true;
    await expectLater(attempt.save(), throwsStateError);
    final first = (await repo.listInspectionRecords('alice')).records.first;
    await repo.deleteTrip('alice', 41);
    final retry = await attempt.save(omitPhoto: true);
    expect(retry.summary.id, first.id);
    expect(retry.evidence!.photoStatus, RecordPhotoStatus.saved);
    expect(
      await files.objectFile(retry.evidence!.photoToken!).readAsBytes(),
      bytes,
    );
    expect((await repo.listInspectionRecords('alice')).records.length, 2);
  });

  test(
    'missing source requires explicit omission while preserving record state',
    () async {
      await attempt.prepare();
      await source.objectFile('a' * 48).delete();
      await expectLater(attempt.save(), throwsA(isA<PhotoFailure>()));
      expect((await repo.listInspectionRecords('alice')).records.length, 1);
      final saved = await attempt.save(omitPhoto: true);
      expect(saved.evidence!.photoStatus, RecordPhotoStatus.omittedByUser);
      expect(saved.evidence!.photoToken, isNull);
      expect(saved.evidence!.photo!.id, 'a' * 48);
      expect(saved.items.first.departureChecked, isTrue);
    },
  );

  test('source snapshot change during copy requires refreshed explicit confirmation', () async {
    await attempt.prepare();
    files.block = true;
    final saving = attempt.save();
    await files.entered.future;
    await repo.setDepartureChecked('alice', 41, 81, false);
    files.resume.complete();
    await expectLater(saving, throwsA(isA<RecordEvidenceChanged>()));
    expect((await repo.listInspectionRecords('alice')).records.length, 1);
    await attempt.refresh();
    files.block = false;
    final saved = await attempt.save();
    expect(saved.items.first.departureChecked, isFalse);
  });

  test(
    'disposed UID session cannot commit a photo after its copy finishes',
    () async {
      await attempt.prepare();
      files.block = true;
      final saving = attempt.save();
      await files.entered.future;
      session.dispose();
      files.resume.complete();
      await expectLater(
        saving,
        throwsA(
          anyOf(
            isA<TripAccessException>(),
            isA<RecordEvidenceSessionChanged>(),
          ),
        ),
      );
      expect((await repo.listInspectionRecords('alice')).records.length, 1);
    },
  );

  test(
    'reference query failure skips cleanup and deletion failure keeps photo',
    () async {
      final saved = await attempt.save();
      final token = saved.evidence!.photoToken!;
      fault.failReferences = true;
      await coordinator.cleanup();
      expect(await files.objectFile(token).exists(), isTrue);
      fault.failDelete = true;
      await expectLater(
        coordinator.delete('alice', saved.summary.id),
        throwsStateError,
      );
      expect(await files.objectFile(token).exists(), isTrue);
      fault.failDelete = false;
      fault.failReferences = false;
      await coordinator.delete('alice', saved.summary.id);
      expect(await files.objectFile(token).exists(), isFalse);
      expect(await source.objectFile('a' * 48).readAsBytes(), bytes);
    },
  );

  test('a new workspace cleanup protects a failed live attempt then retry reuses one copy', () async {
    fault.failSave = true;
    await expectLater(attempt.save(), throwsStateError);
    final directory = Directory(
      p.join(root.path, 'app', 'photos', 'records', 'objects'),
    );
    final before = await directory.list().toList();
    expect(before, hasLength(1));
    final replacement = RecordEvidenceCoordinator(
      repository: repo,
      files: RecordEvidenceFiles(
        PhotoFileStore(Directory(p.join(root.path, 'app'))),
      ),
    );
    await replacement.cleanup();
    expect(await File(before.single.path).exists(), isTrue);
    fault.failSave = false;
    final saved = await attempt.save();
    expect(
      files.objectFile(saved.evidence!.photoToken!).path,
      before.single.path,
    );
    expect(await directory.list().toList(), hasLength(1));
  });

  test(
    'cleanup preserves all UID records and deletes only unreferenced copies',
    () async {
      final alice = await attempt.save();
      final trip = await repo.createTrip('bob', '다른 계정');
      await repo.addItem('bob', trip.id, '수동 물품', 1, '');
      final info = await source.importPhoto(XFile.fromData(bytes), 'd' * 48);
      await source.publish('d' * 48);
      final pending = PendingPhotoRequest(
        token: 'd' * 48,
        ownerId: 'bob',
        tripId: trip.id,
        stage: ChecklistStage.departure,
        source: PhotoSource.gallery,
        startedAtUtcMs: 2000,
      );
      await repo.cancelPhotoRequest('bob', 'c' * 48);
      await repo.beginPhotoRequest(pending);
      await repo.commitPhoto(
        pending,
        StagePhoto(
          id: 'd' * 48,
          ownerId: 'bob',
          tripId: trip.id,
          stage: ChecklistStage.departure,
          source: PhotoSource.gallery,
          addedAtUtcMs: 2000,
          utcOffsetMinutes: 540,
          info: info,
        ),
      );
      final bobSession = TripController(ownerId: 'bob', repository: repo);
      final bobAttempt = RecordSaveAttempt(
        session: bobSession,
        tripId: trip.id,
        stage: ChecklistStage.departure,
        evidence: coordinator,
      );
      final bob = await bobAttempt.save();
      bobAttempt.dispose();
      bobSession.dispose();
      final draft = await repo.prepareRecordEvidence(
        'alice',
        41,
        ChecklistStage.departure,
      );
      await files.copy(draft.photo!, 'e' * 48);
      await coordinator.cleanup();
      expect(await files.objectFile('e' * 48).exists(), isFalse);
      expect(
        await files.objectFile(alice.evidence!.photoToken!).readAsBytes(),
        bytes,
      );
      expect(
        await files.objectFile(bob.evidence!.photoToken!).readAsBytes(),
        bytes,
      );
      await coordinator.delete('alice', alice.summary.id);
      expect(
        await files.objectFile(bob.evidence!.photoToken!).readAsBytes(),
        bytes,
      );
    },
  );
}

class _BlockingFiles extends RecordEvidenceFiles {
  _BlockingFiles(super.source);
  bool block = false;
  final entered = Completer<void>(), resume = Completer<void>();
  @override
  Future<void> copy(StagePhoto photo, String token) async {
    await super.copy(photo, token);
    if (block) {
      entered.complete();
      await resume.future;
    }
  }
}

class _FaultRepository implements RecordEvidenceRepository {
  _FaultRepository(this.inner);
  final RecordEvidenceRepository inner;
  bool loseResponse = false,
      failReferences = false,
      failDelete = false,
      failSave = false;
  @override
  Future<InspectionRecordDetail?> findInspectionRecordByRequest(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    String key,
  ) => inner.findInspectionRecordByRequest(ownerId, tripId, stage, key);
  @override
  Future<RecordEvidenceDraft> prepareRecordEvidence(
    String ownerId,
    int tripId,
    ChecklistStage stage,
  ) => inner.prepareRecordEvidence(ownerId, tripId, stage);
  @override
  Future<InspectionRecordDetail> saveInspectionRecordEvidence(
    RecordEvidenceDraft draft,
    String key, {
    String? photoToken,
    RecordPhotoStatus? photoStatus,
    required bool Function() isCurrent,
  }) async {
    if (failSave) throw StateError('save failed');
    final saved = await inner.saveInspectionRecordEvidence(
      draft,
      key,
      photoToken: photoToken,
      photoStatus: photoStatus,
      isCurrent: isCurrent,
    );
    if (loseResponse) {
      loseResponse = false;
      throw StateError('lost response');
    }
    return saved;
  }

  @override
  Future<Set<String>> allRecordPhotoTokens() {
    if (failReferences) throw StateError('read failed');
    return inner.allRecordPhotoTokens();
  }

  @override
  Future<String?> deleteInspectionRecordWithEvidence(
    String ownerId,
    int recordId, {
    bool Function()? isCurrent,
  }) {
    if (failDelete) throw StateError('delete failed');
    return inner.deleteInspectionRecordWithEvidence(
      ownerId,
      recordId,
      isCurrent: isCurrent,
    );
  }
}
