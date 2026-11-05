import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/records/record_controller.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_coordinator.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_files.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_models.dart';
import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  late Directory temp;
  late SqliteTripRepository repo;
  late PhotoFileStore source;
  late RecordEvidenceFiles copies;
  late RecordEvidenceCoordinator service;
  late TripController session;
  late RecordSaveAttempt attempt;
  late int trip;
  final bytes = base64Decode(
    'UklGRiIAAABXRUJQVlA4IBYAAAAwAQCdASoBAAEADsD+JaQAA3AAAAAA',
  );
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('open-record-files-');
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: p.join(temp.path, 'db'),
    );
    trip = (await repo.createTrip('alice', '독립 자유 기록')).id;
    final item = await repo.addItem('alice', trip, '노트북', 1, '');
    await repo.saveOpenProfile('alice', trip, item.id, '노트북');
    source = PhotoFileStore(Directory(p.join(temp.path, 'app')));
    final photos = <StagePhoto>[];
    for (final id in ['a', 'b']) {
      final info = await source.importPhoto(XFile.fromData(bytes), id * 48);
      await source.publish(id * 48);
      photos.add(
        StagePhoto(
          id: id * 48,
          ownerId: 'alice',
          tripId: trip,
          stage: ChecklistStage.departure,
          source: PhotoSource.gallery,
          addedAtUtcMs: 1000,
          utcOffsetMinutes: 540,
          info: info,
        ),
      );
    }
    final empty = await repo.getPhotoSet(
      'alice',
      trip,
      ChecklistStage.departure,
    );
    await repo.publishPhotoSet(empty, '1' * 48, photos, isCurrent: () => true);
    copies = RecordEvidenceFiles(source);
    service = RecordEvidenceCoordinator(repository: repo, files: copies);
    session = TripController(ownerId: 'alice', repository: repo);
    attempt = RecordSaveAttempt(
      session: session,
      tripId: trip,
      stage: ChecklistStage.departure,
      evidence: service,
    );
  });
  tearDown(() async {
    attempt.dispose();
    service.dispose();
    session.dispose();
    await repo.close();
    if (!p.isWithin(Directory.systemTemp.path, temp.path) ||
        !p.basename(temp.path).startsWith('open-record-files-')) {
      throw StateError('Unexpected test folder');
    }
    await temp.delete(recursive: true);
  });

  test('format3 keeps independent byte-identical photos after current and trip deletion', () async {
    final saved = await attempt.save();
    expect(saved.evidence!.format, 3);
    final photos = saved.evidence!.bundle!.photos;
    final current = await repo.getPhotoSet(
      'alice',
      trip,
      ChecklistStage.departure,
    );
    await repo.publishPhotoSet(current, '2' * 48, [], isCurrent: () => true);
    await source.cleanup(await repo.protectedPhotoIds());
    await repo.deleteTrip('alice', trip);
    await service.cleanup();
    for (final photo in photos) {
      expect(await copies.objectFile(photo.token!).readAsBytes(), bytes);
      expect(await source.objectFile(photo.photo.id).exists(), isFalse);
    }
    await service.delete('alice', saved.summary.id);
    for (final photo in photos) {
      expect(await copies.objectFile(photo.token!).exists(), isFalse);
    }
  });

  test('format3 failed copy keeps active sibling leases until explicit omitted-slot retry', () async {
    await attempt.prepare();
    await source.objectFile('b' * 48).delete();
    await expectLater(
      attempt.save(),
      throwsA(
        isA<RecordBundleCopyFailure>().having(
          (f) => f.failedPositions,
          'slot',
          {1},
        ),
      ),
    );
    final objects = Directory(
      p.join(source.recordCopies().storageKey, 'objects'),
    );
    expect(await objects.list().length, 1);
    final other = RecordEvidenceCoordinator(
      repository: repo,
      files: RecordEvidenceFiles(source),
    );
    await other.cleanup();
    expect(await objects.list().length, 1);
    expect((await repo.listInspectionRecords('alice')).records, isEmpty);
    final saved = await attempt.save(omitPhoto: true);
    expect(saved.evidence!.format, 3);
    expect(
      saved.evidence!.bundle!.photos.last.status,
      RecordPhotoStatus.omittedByUser,
    );
    expect(
      await copies
          .objectFile(saved.evidence!.bundle!.photos.first.token!)
          .readAsBytes(),
      bytes,
    );
    other.dispose();
  });

  test('failed all-UID new-family reference lookup skips cleanup including unreferenced objects', () async {
    final saved = await attempt.save();
    final stray = 'f' * 48;
    final photo = saved.evidence!.bundle!.photos.first;
    await copies.copy(photo.photo, stray);
    final db = await databaseFactoryFfi.openDatabase(p.join(temp.path, 'db'));
    await db.update(
      'inspection_record_open_evidence',
      {'photo_count': 3},
      where: 'record_id=?',
      whereArgs: [saved.summary.id],
    );
    await service.cleanup();
    expect(repo.storageHealth.isPaused, isTrue);
    expect(
      repo.storageHealth.failure!.cause,
      StorageFailureCause.incompatibleData,
    );
    expect(await copies.objectFile(stray).exists(), isTrue);
    for (final archive in saved.evidence!.bundle!.photos) {
      expect(await copies.objectFile(archive.token!).exists(), isTrue);
    }
    await db.update(
      'inspection_record_open_evidence',
      {'photo_count': 2},
      where: 'record_id=?',
      whereArgs: [saved.summary.id],
    );
    // Restoring only the injected fixture does not itself resume app writes.
    await service.cleanup();
    expect(await copies.objectFile(stray).exists(), isTrue);
    await repo.recheckStorage();
    await repo.resumeStorage();
    await service.cleanup();
    expect(await copies.objectFile(stray).exists(), isFalse);
    for (final archive in saved.evidence!.bundle!.photos) {
      expect(await copies.objectFile(archive.token!).readAsBytes(), bytes);
    }
  });

  test('deleting old-family record protects another UID format3 photos and current source', () async {
    final saved = await attempt.save();
    final bobTrip = (await repo.createTrip('bob', '구형 기록')).id;
    await repo.addItem('bob', bobTrip, '직접 점검', 1, '');
    final info = await source.importPhoto(
      XFile.fromData(Uint8List.fromList(bytes)),
      'c' * 48,
    );
    await source.publish('c' * 48);
    final empty = await repo.getPhotoSet(
      'bob',
      bobTrip,
      ChecklistStage.departure,
    );
    await repo.publishPhotoSet(empty, '3' * 48, [
      StagePhoto(
        id: 'c' * 48,
        ownerId: 'bob',
        tripId: bobTrip,
        stage: ChecklistStage.departure,
        source: PhotoSource.gallery,
        addedAtUtcMs: 1000,
        utcOffsetMinutes: 540,
        info: info,
      ),
    ], isCurrent: () => true);
    final bobSession = TripController(ownerId: 'bob', repository: repo);
    final bobAttempt = RecordSaveAttempt(
      session: bobSession,
      tripId: bobTrip,
      stage: ChecklistStage.departure,
      evidence: service,
    );
    final bob = await bobAttempt.save();
    expect(bob.evidence!.format, 2);
    await service.delete('bob', bob.summary.id);
    for (final photo in saved.evidence!.bundle!.photos) {
      expect(await copies.objectFile(photo.token!).readAsBytes(), bytes);
      expect(await source.objectFile(photo.photo.id).exists(), isTrue);
    }
    expect(
      await copies
          .objectFile(bob.evidence!.bundle!.photos.single.token!)
          .exists(),
      isFalse,
    );
    bobAttempt.dispose();
    bobSession.dispose();
  });
}
