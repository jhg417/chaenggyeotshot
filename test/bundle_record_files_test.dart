import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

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
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  late Directory root;
  late SqliteTripRepository repo;
  late PhotoFileStore source;
  late RecordEvidenceFiles copies;
  late RecordEvidenceCoordinator service;
  late TripController session;
  late RecordSaveAttempt attempt;
  late int trip;
  final originals = <String, List<int>>{};
  setUp(() async {
    root = await Directory.systemTemp.createTemp('bundle-record-files-');
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: p.join(root.path, 'db'),
    );
    trip = (await repo.createTrip('alice', '묶음 파일')).id;
    await repo.addItem('alice', trip, '수동 준비물', 2, '');
    source = PhotoFileStore(Directory(p.join(root.path, 'app')));
    copies = RecordEvidenceFiles(source);
    service = RecordEvidenceCoordinator(repository: repo, files: copies);
    session = TripController(ownerId: 'alice', repository: repo);
    attempt = RecordSaveAttempt(
      session: session,
      tripId: trip,
      stage: ChecklistStage.departure,
      evidence: service,
    );
    final photos = <StagePhoto>[];
    for (final (index, id) in ['a', 'b', 'c'].indexed) {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder)
          .drawColor(ui.Color(0xff001100 + index * 0x220000), ui.BlendMode.src);
      final picture = recorder.endRecording();
      final image = await picture.toImage(2, 2);
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!
          .buffer
          .asUint8List();
      image.dispose();
      picture.dispose();
      originals[id * 48] = List<int>.from(bytes);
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
    final previous = await repo.getPhotoSet(
      'alice',
      trip,
      ChecklistStage.departure,
    );
    await repo.publishPhotoSet(
      previous,
      '1' * 48,
      photos,
      isCurrent: () => true,
    );
  });
  tearDown(() async {
    attempt.dispose();
    service.dispose();
    session.dispose();
    await repo.close();
    if (!p.isWithin(Directory.systemTemp.path, root.path) ||
        !p.basename(root.path).startsWith('bundle-record-files-')) {
      throw StateError('Unexpected test directory');
    }
    await root.delete(recursive: true);
  });

  test('three record copies remain independent after current set and trip deletion', () async {
    final record = await attempt.save();
    final bundle = record.evidence!.bundle!;
    expect(bundle.savedCount, 3);
    expect(bundle.photos.map((p) => p.token).toSet().length, 3);
    final current = await repo.getPhotoSet(
      'alice',
      trip,
      ChecklistStage.departure,
    );
    await repo.publishPhotoSet(current, '2' * 48, [], isCurrent: () => true);
    await source.cleanup(await repo.protectedPhotoIds());
    await repo.deleteTrip('alice', trip);
    await service.cleanup();
    for (final photo in bundle.photos) {
      expect(
        await copies.objectFile(photo.token!).readAsBytes(),
        originals[photo.photo.id],
      );
      expect(await source.objectFile(photo.photo.id).exists(), isFalse);
    }
    await service.delete('alice', record.summary.id);
    for (final photo in bundle.photos) {
      expect(await copies.objectFile(photo.token!).exists(), isFalse);
    }
  });

  test('copy failure keeps valid siblings and only explicitly excludes failed slot', () async {
    await attempt.prepare();
    await source.objectFile('b' * 48).delete();
    await expectLater(
      attempt.save(),
      throwsA(
        isA<RecordBundleCopyFailure>().having(
          (e) => e.failedPositions,
          'failed positions',
          {1},
        ),
      ),
    );
    expect((await repo.listInspectionRecords('alice')).records, isEmpty);
    final record = await attempt.save(omitPhoto: true);
    final photos = record.evidence!.bundle!.photos;
    expect(photos.map((p) => p.status), [
      RecordPhotoStatus.saved,
      RecordPhotoStatus.omittedByUser,
      RecordPhotoStatus.saved,
    ]);
    for (final i in [0, 2]) {
      expect(
        await copies.objectFile(photos[i].token!).readAsBytes(),
        originals[photos[i].photo.id],
      );
    }
    expect(photos[1].photo.id, 'b' * 48);
    expect(record.evidence!.bundle!.savedCount, 2);
  });

  test('failed live bundle copy leases survive cleanup and retry without extra files', () async {
    await attempt.prepare();
    await source.objectFile('b' * 48).delete();
    await expectLater(attempt.save(), throwsA(isA<RecordBundleCopyFailure>()));
    final objects = Directory(
      p.join(source.recordCopies().storageKey, 'objects'),
    );
    expect(await objects.list().length, 2);
    final other = RecordEvidenceCoordinator(
      repository: repo,
      files: RecordEvidenceFiles(source),
    );
    await other.cleanup();
    expect(await objects.list().length, 2);
    await source.importPhoto(
      XFile.fromData(Uint8List.fromList(originals['b' * 48]!)),
      'b' * 48,
    );
    await source.publish('b' * 48);
    final saved = await attempt.save();
    expect(saved.evidence!.bundle!.savedCount, 3);
    expect(await objects.list().length, 3);
    expect((await repo.listInspectionRecords('alice')).records.length, 1);
    other.dispose();
  });

  test(
    'cleanup and deleting one bundle record protect other UID copies',
    () async {
      final alice = await attempt.save();
      final bobTrip = (await repo.createTrip('bob', '다른 계정')).id;
      await repo.addItem('bob', bobTrip, '직접 점검', 1, '');
      final info = await source.importPhoto(
        XFile.fromData(Uint8List.fromList(originals['a' * 48]!)),
        'd' * 48,
      );
      await source.publish('d' * 48);
      final empty = await repo.getPhotoSet(
        'bob',
        bobTrip,
        ChecklistStage.departure,
      );
      await repo.publishPhotoSet(empty, '3' * 48, [
        StagePhoto(
          id: 'd' * 48,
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
      final bobPhoto = bob.evidence!.bundle!.photos.single;
      await service.delete('alice', alice.summary.id);
      expect(
        await copies.objectFile(bobPhoto.token!).readAsBytes(),
        originals['a' * 48],
      );
      expect(
        (await repo.getInspectionRecord(
          'bob',
          bob.summary.id,
        )).evidence!.bundle!.savedCount,
        1,
      );
      for (final photo in alice.evidence!.bundle!.photos) {
        expect(await copies.objectFile(photo.token!).exists(), isFalse);
      }
      bobAttempt.dispose();
      bobSession.dispose();
    },
  );
  test(
    'a second copy failure retains the previously approved omitted slot',
    () async {
      attempt.dispose();
      service.dispose();
      final fault = _PhotoFailures(source)..failedIds.add('b' * 48);
      service = RecordEvidenceCoordinator(repository: repo, files: fault);
      attempt = RecordSaveAttempt(
        session: session,
        tripId: trip,
        stage: ChecklistStage.departure,
        evidence: service,
      );
      await expectLater(
        attempt.save(),
        throwsA(isA<RecordBundleCopyFailure>()),
      );
      fault.failedIds.add('c' * 48);
      await expectLater(
        attempt.save(omitPhoto: true),
        throwsA(isA<RecordBundleCopyFailure>()),
      );
      final saved = await attempt.save(omitPhoto: true);
      expect(saved.evidence!.bundle!.photos.map((p) => p.status), [
        RecordPhotoStatus.saved,
        RecordPhotoStatus.omittedByUser,
        RecordPhotoStatus.omittedByUser,
      ]);
      expect(saved.evidence!.bundle!.savedCount, 1);
    },
  );
}

class _PhotoFailures extends RecordEvidenceFiles {
  _PhotoFailures(super.source);
  final failedIds = <String>{};
  @override
  Future<void> copy(StagePhoto photo, String token) async {
    if (failedIds.contains(photo.id)) throw const PhotoFailure('시험용 일시적 복사 실패');
    await super.copy(photo, token);
  }
}
