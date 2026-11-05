import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/features/photos/photo_coordinator.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

class _Gateway implements PhotoGateway {
  Future<XFile?> Function()? selected;
  XFile? lost;
  int recoveries = 0;
  @override
  Future<XFile?> pick(PhotoSource source) async => selected?.call();
  @override
  Future<XFile?> recover() async {
    recoveries++;
    return lost;
  }
}

class _StalledPhoto extends XFile {
  _StalledPhoto(this.stream, this.size) : super('delayed-provider');
  final Stream<Uint8List> stream;
  final int size;
  @override
  Future<int> length() async => size;
  @override
  Stream<Uint8List> openRead([int? start, int? end]) => stream;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late Directory dir;
  late SqliteTripRepository repo;
  late TripController session;
  late Trip trip;
  late _Gateway gateway;
  late PhotoFileStore files;
  late PhotoCoordinator photos;
  late File original;
  final clock = DateTime.utc(2026, 10, 30, 12);
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('photo-coordinator-');
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: '${dir.path}/test.db',
    );
    trip = await repo.createTrip('u', '여행');
    final item = await repo.addItem('u', trip.id, '수건', 2, '메모');
    await repo.setDepartureChecked('u', trip.id, item.id, true);
    await repo.saveInspectionRecord(
      'u',
      trip.id,
      ChecklistStage.departure,
      'r',
    );
    session = TripController(ownerId: 'u', repository: repo);
    gateway = _Gateway();
    files = PhotoFileStore(dir);
    photos = PhotoCoordinator(
      repository: repo,
      files: files,
      gateway: gateway,
      now: () => clock,
    );
    original = File('${dir.path}/original.png');
    await original.writeAsBytes(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      ),
    );
    gateway.selected = () async => XFile(original.path);
    await photos.setOwner('u');
  });
  tearDown(() async {
    await photos.cancel();
    photos.dispose();
    session.dispose();
    await repo.close();
    await dir.delete(recursive: true);
  });

  test('only confirmation publishes a stage photo, copies source and keeps checks/history', () async {
    expect(
      await photos.pick(
        session,
        trip,
        ChecklistStage.departure,
        PhotoSource.gallery,
      ),
      isTrue,
    );
    expect(await repo.getPhoto('u', trip.id, ChecklistStage.departure), isNull);
    final saved = await photos.confirm(session);
    expect(await files.objectFile(saved.id).exists(), isTrue);
    await original.delete();
    expect(await files.objectFile(saved.id).exists(), isTrue);
    final items = await repo.listItems('u', trip.id);
    expect(items.single.departureChecked, isTrue);
    expect(items.single.returnChecked, isFalse);
    expect((await repo.listInspectionRecords('u')).records.length, 1);
    expect(await repo.getPhoto('u', trip.id, ChecklistStage.returning), isNull);
    final restarted = PhotoCoordinator(
      repository: repo,
      files: files,
      gateway: _Gateway(),
      now: () => clock,
    );
    await restarted.setOwner('u');
    expect(
      (await repo.getPhoto('u', trip.id, ChecklistStage.departure))?.id,
      saved.id,
    );
    await files.validateStored(saved);
    restarted.dispose();
  });

  test(
    'OS cancel and preview cancel keep prior photo and opposite stage',
    () async {
      await photos.pick(
        session,
        trip,
        ChecklistStage.departure,
        PhotoSource.camera,
      );
      final first = await photos.confirm(session);
      await photos.pick(
        session,
        trip,
        ChecklistStage.returning,
        PhotoSource.gallery,
      );
      final returning = await photos.confirm(session);
      gateway.selected = () async => null;
      expect(
        await photos.pick(
          session,
          trip,
          ChecklistStage.departure,
          PhotoSource.gallery,
        ),
        isFalse,
      );
      gateway.selected = () async => XFile(original.path);
      await photos.pick(
        session,
        trip,
        ChecklistStage.departure,
        PhotoSource.gallery,
      );
      await photos.cancel();
      expect(
        (await repo.getPhoto('u', trip.id, ChecklistStage.departure))?.id,
        first.id,
      );
      expect(
        (await repo.getPhoto('u', trip.id, ChecklistStage.returning))?.id,
        returning.id,
      );
      expect(await files.objectFile(first.id).exists(), isTrue);
      expect(await original.exists(), isTrue);
    },
  );

  test('late native result after account change is discarded and recovery runs once', () async {
    final late = Completer<XFile?>();
    gateway.selected = () => late.future;
    final picking = photos.pick(
      session,
      trip,
      ChecklistStage.departure,
      PhotoSource.gallery,
    );
    while (!photos.external) {
      await Future<void>.delayed(Duration.zero);
    }
    await photos.setOwner('other');
    late.complete(XFile(original.path));
    expect(await picking, isFalse);
    expect(photos.candidate, isNull);
    expect(await repo.getPendingPhotoRequest(), isNull);
    expect(await repo.getPhoto('u', trip.id, ChecklistStage.departure), isNull);
    expect(gateway.recoveries, 1);
  });

  test(
    'cancel during import or external picker cannot resurrect a candidate',
    () async {
      final late = Completer<XFile?>();
      gateway.selected = () => late.future;
      final picking = photos.pick(
        session,
        trip,
        ChecklistStage.returning,
        PhotoSource.gallery,
      );
      while (!photos.external) {
        await Future<void>.delayed(Duration.zero);
      }
      await photos.cancel();
      late.complete(XFile(original.path));
      expect(await picking, isFalse);
      expect(photos.request, isNull);
      expect(photos.candidate, isNull);
    },
  );

  test(
    'recovery requires matching pending context and explicit confirmation',
    () async {
      final pending = PendingPhotoRequest(
        token: 'a' * 48,
        ownerId: 'u',
        tripId: trip.id,
        stage: ChecklistStage.returning,
        source: PhotoSource.camera,
        startedAtUtcMs: clock.millisecondsSinceEpoch,
      );
      await repo.beginPhotoRequest(pending);
      final recoveringGateway = _Gateway()..lost = XFile(original.path);
      final recovered = PhotoCoordinator(
        repository: repo,
        files: files,
        gateway: recoveringGateway,
        now: () => clock,
      );
      await recovered.setOwner('u');
      expect(recovered.recovered, isTrue);
      expect(recovered.request?.stage, ChecklistStage.returning);
      expect(
        await repo.getPhoto('u', trip.id, ChecklistStage.returning),
        isNull,
      );
      await recovered.confirm(session);
      expect(
        (await repo.getPhoto('u', trip.id, ChecklistStage.returning))?.id,
        pending.token,
      );
      recovered.dispose();
    },
  );

  test(
    'expired recovery is discarded without changing stored records',
    () async {
      await repo.beginPhotoRequest(
        PendingPhotoRequest(
          token: 'b' * 48,
          ownerId: 'u',
          tripId: trip.id,
          stage: ChecklistStage.departure,
          source: PhotoSource.camera,
          startedAtUtcMs: clock
              .subtract(const Duration(hours: 25))
              .millisecondsSinceEpoch,
        ),
      );
      final recovered = PhotoCoordinator(
        repository: repo,
        files: files,
        gateway: _Gateway()..lost = XFile(original.path),
        now: () => clock,
      );
      await recovered.setOwner('u');
      expect(recovered.candidate, isNull);
      expect(await repo.getPendingPhotoRequest(), isNull);
      expect((await repo.listInspectionRecords('u')).records.length, 1);
      recovered.dispose();
    },
  );

  test(
    'cancelled slow import immediately unlocks manual checklist and back',
    () async {
      final stream = StreamController<Uint8List>();
      final bytes = await original.readAsBytes();
      gateway.selected = () async => _StalledPhoto(stream.stream, bytes.length);
      final picking = photos.pick(
        session,
        trip,
        ChecklistStage.departure,
        PhotoSource.gallery,
      );
      while (!photos.importing) {
        await Future<void>.delayed(Duration.zero);
      }
      final cancellation = photos.cancel();
      try {
        expect(photos.busy, isFalse);
        final item = (await repo.listItems('u', trip.id)).single;
        await session.mutate(
          () => repo.setReturnChecked('u', trip.id, item.id, true),
          (_) {},
        );
        expect(
          (await repo.listItems('u', trip.id)).single.returnChecked,
          isTrue,
        );
      } finally {
        stream.add(bytes);
        await stream.close();
        await picking;
        await cancellation;
      }
    },
  );

  test(
    'DB failure after publishing keeps old photo and retry can confirm',
    () async {
      await photos.pick(
        session,
        trip,
        ChecklistStage.departure,
        PhotoSource.gallery,
      );
      final old = await photos.confirm(session);
      await photos.pick(
        session,
        trip,
        ChecklistStage.departure,
        PhotoSource.gallery,
      );
      final db = await databaseFactoryFfi.openDatabase('${dir.path}/test.db');
      await db.execute(
        "CREATE TRIGGER fail_photo BEFORE INSERT ON stage_photos BEGIN SELECT RAISE(ABORT, 'test'); END",
      );
      await expectLater(photos.confirm(session), throwsA(isA<PhotoFailure>()));
      expect(repo.storageHealth.isPaused, isTrue);
      // Repair only the isolated fault fixture, then use explicit recovery.
      await db.execute('DROP TRIGGER fail_photo');
      await repo.recheckStorage();
      await repo.resumeStorage();
      expect(
        (await repo.getPhoto('u', trip.id, ChecklistStage.departure))?.id,
        old.id,
      );
      expect(await files.objectFile(old.id).exists(), isTrue);
      expect(photos.candidate, isNotNull);
      final saved = await photos.confirm(session);
      expect(saved.id, isNot(old.id));
      expect(await files.objectFile(saved.id).exists(), isTrue);
    },
  );
}
