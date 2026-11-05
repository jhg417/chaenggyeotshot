import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_coordinator.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_gateway.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_models.dart';
import 'package:chaenggyeotshot/features/photos/photo_coordinator.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/photos/photo_repository.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/bundle_delegate.dart';

class _LostAcknowledgement extends BundleDelegate {
  _LostAcknowledgement(super.inner);
  bool fail = true;
  @override
  Future<void> publishBundleAnalysis(
    BundleAnalysisRequest request,
    BundleAnalysisResponse response, {
    required bool Function() isCurrent,
  }) async {
    await super.publishBundleAnalysis(request, response, isCurrent: isCurrent);
    if (fail) {
      fail = false;
      throw StateError('simulated lost commit acknowledgment');
    }
  }
}

class _JournalFailure extends BundleDelegate {
  _JournalFailure(super.inner);
  bool fail = false;
  @override
  Future<void> savePendingPhotoSetRequest(
    PendingPhotoSetRequest request, {
    required bool Function() isCurrent,
  }) async {
    if (fail) throw StateError('simulated journal failure');
    await super.savePendingPhotoSetRequest(request, isCurrent: isCurrent);
  }
}

class _Picker implements PhotoGateway, MultiPhotoGateway {
  List<XFile> selected = [];
  List<XFile> lost = [];
  Completer<List<XFile>>? pending;
  int recoveries = 0;
  @override
  Future<XFile?> pick(PhotoSource source) async => selected.firstOrNull;
  @override
  Future<XFile?> recover() async => null;
  @override
  Future<List<XFile>> pickMany(int limit) async =>
      pending == null ? selected : pending!.future;
  @override
  Future<List<XFile>> recoverMany() async {
    recoveries++;
    return lost;
  }
}

class _DelayedCleanupStore extends PhotoFileStore {
  _DelayedCleanupStore(super.root);
  Completer<void>? entered, resume;
  @override
  Future<void> cleanup(Set<String> ids) async {
    final started = entered, blocked = resume;
    if (started != null && blocked != null) {
      entered = null;
      resume = null;
      started.complete();
      await blocked.future;
    }
    await super.cleanup(ids);
  }
}

class _RecoveryCommitPause extends BundleDelegate implements PhotoRepository {
  _RecoveryCommitPause(this.sqlite) : super(sqlite);
  final SqliteTripRepository sqlite;
  final saved = Completer<void>(), resume = Completer<void>();
  bool pause = true;
  @override
  Future<void> savePendingPhotoSetRequest(
    PendingPhotoSetRequest request, {
    required bool Function() isCurrent,
  }) async {
    await super.savePendingPhotoSetRequest(request, isCurrent: isCurrent);
    if (pause) {
      pause = false;
      saved.complete();
      await resume.future;
    }
  }

  @override
  Future<StagePhoto?> getPhoto(String uid, int trip, ChecklistStage stage) =>
      sqlite.getPhoto(uid, trip, stage);
  @override
  Future<PendingPhotoRequest?> getPendingPhotoRequest() =>
      sqlite.getPendingPhotoRequest();
  @override
  Future<void> beginPhotoRequest(PendingPhotoRequest request) =>
      sqlite.beginPhotoRequest(request);
  @override
  Future<void> cancelPhotoRequest(String uid, String token) =>
      sqlite.cancelPhotoRequest(uid, token);
  @override
  Future<StagePhoto> commitPhoto(
    PendingPhotoRequest request,
    StagePhoto photo,
  ) => sqlite.commitPhoto(request, photo);
  @override
  Future<Set<String>> protectedPhotoIds() => sqlite.protectedPhotoIds();
}

class _RecoveryCancelPause extends _RecoveryCommitPause {
  _RecoveryCancelPause(super.sqlite) {
    pause = false;
  }
  final cancelling = Completer<void>(), resumeCancel = Completer<void>();
  bool block = true;
  @override
  Future<void> cancelPendingPhotoSetRequest(String uid, String key) async {
    if (block) {
      block = false;
      cancelling.complete();
      await resumeCancel.future;
    }
    await super.cancelPendingPhotoSetRequest(uid, key);
  }
}

class _AI implements BundleAnalysisGateway {
  int calls = 0;
  Completer<BundleAnalysisResponse>? pending;
  @override
  bool get configured => true;
  @override
  Future<BundleAnalysisResponse> analyzeBundle({
    required String ownerId,
    required List<AnalysisKind> kinds,
    required List<Uint8List> images,
  }) async {
    calls++;
    if (pending != null) return pending!.future;
    return BundleAnalysisResponse({
      for (var i = 0; i < images.length; i++)
        'P${i + 1}': {
          for (final k in kinds)
            k: AnalysisFinding(AnalysisVerdict.seen, '종류 모양'),
        },
    });
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late Directory dir;
  late SqliteTripRepository repo;
  late Trip trip;
  late PhotoCoordinator photos;
  late BundleCoordinator bundle;
  late TripController session;
  late _Picker picker;
  late _AI ai;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('bundle-ui-');
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: '${dir.path}/test.db',
    );
    trip = await repo.createTrip('u', '여행');
    session = TripController(ownerId: 'u', repository: repo);
    final f = await File('${dir.path}/source.png').writeAsBytes(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      ),
    );
    picker = _Picker()..selected = [XFile(f.path)];
    ai = _AI();
    photos = PhotoCoordinator(
      repository: repo,
      files: PhotoFileStore(dir),
      gateway: picker,
    );
    await photos.setOwner('u');
    bundle = BundleCoordinator(
      ownerId: 'u',
      repository: repo,
      photos: photos,
      gateway: ai,
    );
  });
  tearDown(() async {
    bundle.dispose();
    photos.dispose();
    session.dispose();
    await repo.close();
    await dir.delete(recursive: true);
  });
  test('REVIEW cleanup snapshot finishes before bundle commit releases current-photo leases', () async {
    bundle.dispose();
    photos.dispose();
    final files = _DelayedCleanupStore(dir);
    photos = PhotoCoordinator(repository: repo, files: files, gateway: picker);
    await photos.setOwner('u');
    bundle = BundleCoordinator(
      ownerId: 'u',
      repository: repo,
      photos: photos,
      gateway: ai,
    );
    final entered = Completer<void>(), resume = Completer<void>();
    files.entered = entered;
    files.resume = resume;
    final cleaning = photos.cleanUnused();
    await entered.future;
    await bundle.edit(trip.id, ChecklistStage.departure);
    await bundle.pick(PhotoSource.gallery);
    final id = bundle.draft!.photos.single.id;
    final confirming = bundle.confirm();
    try {
      for (var i = 0; i < 30; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      expect(
        bundle.draft,
        isNotNull,
        reason: 'Publication must wait for the old reference-snapshot cleanup',
      );
      expect(await files.objectFile(id).exists(), isTrue);
    } finally {
      resume.complete();
      await cleaning;
      await confirming;
    }
    expect(
      (await repo.getPhotoSet(
        'u',
        trip.id,
        ChecklistStage.departure,
      )).photos.single.id,
      id,
    );
    expect(
      await files.objectFile(id).exists(),
      isTrue,
      reason: 'A committed current photo must survive stale cleanup',
    );
  });
  test('REVIEW auth switch cancels unadopted recovered durable journal and permits new owner editor', () async {
    await repo.savePendingPhotoSetRequest(
      PendingPhotoSetRequest(
        expected: await repo.getPhotoSet(
          'u',
          trip.id,
          ChecklistStage.departure,
        ),
        editKey: 'd' * 48,
        startedAtUtcMs: DateTime.now().millisecondsSinceEpoch,
        state: PendingPhotoSetState.ready,
        photos: [],
      ),
      isCurrent: () => true,
    );
    photos.dispose();
    photos = PhotoCoordinator(
      repository: repo,
      files: PhotoFileStore(dir),
      gateway: picker,
    );
    await photos.setOwner('u');
    expect(photos.bundleRecovery, isNotNull);
    await photos.setOwner('v');
    expect(await repo.getPendingPhotoSetRequest(), isNull);
    final nextTrip = await repo.createTrip('v', '다음 여행');
    final other = BundleCoordinator(
      ownerId: 'v',
      repository: repo,
      photos: photos,
    );
    try {
      await other.edit(nextTrip.id, ChecklistStage.departure);
      expect(other.draft!.ownerId, 'v');
    } finally {
      await other.cancelEdit();
      other.dispose();
    }
  });
  test('REVIEW auth switch during recovery commit acknowledgement cancels late durable journal', () async {
    await repo.savePendingPhotoSetRequest(
      PendingPhotoSetRequest(
        expected: await repo.getPhotoSet(
          'u',
          trip.id,
          ChecklistStage.departure,
        ),
        editKey: 'd' * 48,
        startedAtUtcMs: DateTime.now().millisecondsSinceEpoch,
        state: PendingPhotoSetState.ready,
        photos: [],
      ),
      isCurrent: () => true,
    );
    photos.dispose();
    final delayed = _RecoveryCommitPause(repo);
    photos = PhotoCoordinator(
      repository: delayed,
      files: PhotoFileStore(dir),
      gateway: picker,
    );
    final recovering = photos.setOwner('u');
    await delayed.saved.future;
    expect(photos.bundleRecovery, isNull);
    final switching = photos.setOwner('v');
    delayed.resume.complete();
    await recovering;
    await switching;
    expect(photos.bundleRecovery, isNull);
    expect(await repo.getPendingPhotoSetRequest(), isNull);
    final nextTrip = await repo.createTrip('v', '다음 여행');
    final other = BundleCoordinator(
      ownerId: 'v',
      repository: repo,
      photos: photos,
    );
    try {
      await other.edit(nextTrip.id, ChecklistStage.departure);
      expect(other.draft!.ownerId, 'v');
    } finally {
      await other.cancelEdit();
      other.dispose();
    }
  });
  test('REVIEW old recovery cancellation preserves a newer exact journal and its owner editor', () async {
    await repo.savePendingPhotoSetRequest(
      PendingPhotoSetRequest(
        expected: await repo.getPhotoSet(
          'u',
          trip.id,
          ChecklistStage.departure,
        ),
        editKey: 'd' * 48,
        startedAtUtcMs: DateTime.now().millisecondsSinceEpoch,
        state: PendingPhotoSetState.ready,
        photos: [],
      ),
      isCurrent: () => true,
    );
    photos.dispose();
    final delayed = _RecoveryCancelPause(repo);
    photos = PhotoCoordinator(
      repository: delayed,
      files: PhotoFileStore(dir),
      gateway: picker,
    );
    await photos.setOwner('u');
    final switching = photos.setOwner('v');
    await delayed.cancelling.future;
    await repo.cancelPendingPhotoSetRequest('u', 'd' * 48);
    final nextTrip = await repo.createTrip('v', '다음 여행');
    final next = PendingPhotoSetRequest(
      expected: await repo.getPhotoSet(
        'v',
        nextTrip.id,
        ChecklistStage.departure,
      ),
      editKey: 'e' * 48,
      startedAtUtcMs: DateTime.now().millisecondsSinceEpoch,
      state: PendingPhotoSetState.ready,
      photos: [],
    );
    await repo.savePendingPhotoSetRequest(next, isCurrent: () => true);
    delayed.resumeCancel.complete();
    await switching;
    final stored = await repo.getPendingPhotoSetRequest();
    expect(stored!.ownerId, 'v');
    expect(stored.editKey, next.editKey);
    final other = BundleCoordinator(
      ownerId: 'v',
      repository: repo,
      photos: photos,
    );
    try {
      await other.edit(
        nextTrip.id,
        ChecklistStage.departure,
        recovered: stored,
      );
      expect(other.draft!.editKey, next.editKey);
    } finally {
      await other.cancelEdit();
      other.dispose();
    }
  });
  test('excess selection is rejected and failed numbered input retains valid siblings until explicit exclusion', () async {
    await bundle.edit(trip.id, ChecklistStage.departure);
    picker.selected = List.filled(4, picker.selected.single);
    await bundle.pick(PhotoSource.gallery);
    expect(bundle.draft!.photos, isEmpty);
    expect(bundle.error, contains('남은 칸'));
    picker.selected = [picker.selected.first, XFile('${dir.path}/missing.png')];
    await bundle.pick(PhotoSource.gallery);
    expect(bundle.draft!.photos.length, 1);
    expect(bundle.inputErrors.single, contains('선택 사진 2'));
    await bundle.confirm();
    expect(
      (await repo.getPhotoSet('u', trip.id, ChecklistStage.departure)).isLegacy,
      isTrue,
    );
    bundle.excludeFailedInputs();
    await bundle.confirm();
    expect(
      (await repo.getPhotoSet(
        'u',
        trip.id,
        ChecklistStage.departure,
      )).photos.length,
      1,
    );
  });
  test('draft edit persistence failure keeps previous members and presents a retry error', () async {
    final store = _JournalFailure(repo);
    bundle.dispose();
    bundle = BundleCoordinator(
      ownerId: 'u',
      repository: store,
      photos: photos,
      gateway: ai,
    );
    await bundle.edit(trip.id, ChecklistStage.departure);
    await bundle.pick(PhotoSource.gallery);
    final id = bundle.draft!.photos.single.id;
    store.fail = true;
    await bundle.remove(0);
    expect(bundle.draft!.photos.single.id, id);
    expect(bundle.error, contains('저장'));
  });
  test('lost analysis commit acknowledgment retries only storage with the same successful source', () async {
    bundle.dispose();
    bundle = BundleCoordinator(
      ownerId: 'u',
      repository: _LostAcknowledgement(repo),
      photos: photos,
      gateway: ai,
    );
    await bundle.edit(trip.id, ChecklistStage.departure);
    await bundle.pick(PhotoSource.gallery);
    await bundle.confirm();
    bundle.transmissionAcknowledged = true;
    expect(
      await bundle.start(
        trip.id,
        ChecklistStage.departure,
        BundlePurpose.discovery,
      ),
      isFalse,
    );
    expect(bundle.hasUnsavedResult, isTrue);
    expect(ai.calls, 1);
    final before = (await repo.getBundleDiscoveryReview(
      'u',
      trip.id,
    ))!.request.id;
    expect(await bundle.retrySave(), isTrue);
    expect(ai.calls, 1);
    expect(
      (await repo.getBundleDiscoveryReview('u', trip.id))!.request.id,
      before,
    );
  });
  test('replacing one slot rejects multiple picked images instead of silently overwriting it repeatedly', () async {
    await bundle.edit(trip.id, ChecklistStage.departure);
    await bundle.pick(PhotoSource.gallery);
    final original = bundle.draft!.photos.single.id;
    picker.selected = List.filled(2, picker.selected.single);
    await bundle.pick(PhotoSource.gallery, replaceIndex: 0);
    expect(bundle.error, contains('남은 칸은 1개'));
    expect(bundle.draft!.photos.single.id, original);
  });
  test('late picker completion after editor cancellation cannot resurrect manifest or current photos', () async {
    await bundle.edit(trip.id, ChecklistStage.departure);
    picker.pending = Completer<List<XFile>>();
    final selecting = bundle.pick(PhotoSource.gallery);
    while (!photos.external) {
      await Future<void>.delayed(Duration.zero);
    }
    await bundle.cancelEdit();
    picker.pending!.complete(picker.selected);
    await selecting;
    expect(bundle.draft, isNull);
    expect(await repo.getPendingPhotoSetRequest(), isNull);
    expect(
      (await repo.getPhotoSet('u', trip.id, ChecklistStage.departure)).isLegacy,
      isTrue,
    );
  });
  test(
    'cancelled late analysis cannot publish and SDK is called once',
    () async {
      await bundle.edit(trip.id, ChecklistStage.departure);
      await bundle.pick(PhotoSource.gallery);
      await bundle.confirm();
      bundle.transmissionAcknowledged = true;
      ai.pending = Completer<BundleAnalysisResponse>();
      final running = bundle.start(
        trip.id,
        ChecklistStage.departure,
        BundlePurpose.discovery,
      );
      while (ai.calls == 0) {
        await Future<void>.delayed(Duration.zero);
      }
      await bundle.cancelForTrip(trip.id);
      ai.pending!.complete(
        BundleAnalysisResponse({
          'P1': {
            for (final kind in AnalysisKind.values)
              kind: const AnalysisFinding(AnalysisVerdict.seen, '모양'),
          },
        }),
      );
      expect(await running, isFalse);
      expect(ai.calls, 1);
      expect(await repo.getBundleDiscoveryReview('u', trip.id), isNull);
    },
  );
  test('startup list recovery is consumed once, deduplicated and remains an unconfirmed draft', () async {
    final expected = await repo.getPhotoSet(
      'u',
      trip.id,
      ChecklistStage.departure,
    );
    await repo.savePendingPhotoSetRequest(
      PendingPhotoSetRequest(
        expected: expected,
        editKey: 'd' * 48,
        startedAtUtcMs: DateTime.now().millisecondsSinceEpoch,
        state: PendingPhotoSetState.awaitingPicker,
        launchToken: 'ab${'e' * 46}',
        photos: [],
      ),
      isCurrent: () => true,
    );
    photos.dispose();
    picker.lost = [picker.selected.single, picker.selected.single];
    picker.recoveries = 0;
    photos = PhotoCoordinator(
      repository: repo,
      files: PhotoFileStore(dir),
      gateway: picker,
    );
    await photos.setOwner('u');
    expect(picker.recoveries, 1);
    expect(photos.bundleRecovery!.photos.length, 1);
    expect(
      (await repo.getPhotoSet('u', trip.id, ChecklistStage.departure)).isLegacy,
      isTrue,
    );
    await photos.setOwner('other');
    await photos.setOwner('u');
    expect(picker.recoveries, 1);
    expect(photos.bundleRecovery, isNull);
  });
  test(
    'expired bundle journal is discarded without importing lost data',
    () async {
      final expected = await repo.getPhotoSet(
        'u',
        trip.id,
        ChecklistStage.departure,
      );
      await repo.savePendingPhotoSetRequest(
        PendingPhotoSetRequest(
          expected: expected,
          editKey: 'd' * 48,
          startedAtUtcMs: 0,
          state: PendingPhotoSetState.awaitingPicker,
          launchToken: 'ab${'e' * 46}',
          photos: [],
        ),
        isCurrent: () => true,
      );
      photos.dispose();
      picker.lost = picker.selected;
      photos = PhotoCoordinator(
        repository: repo,
        files: PhotoFileStore(dir),
        gateway: picker,
      );
      await photos.setOwner('u');
      expect(photos.bundleRecovery, isNull);
      expect(await repo.getPendingPhotoSetRequest(), isNull);
      expect(
        (await repo.getPhotoSet(
          'u',
          trip.id,
          ChecklistStage.departure,
        )).isLegacy,
        isTrue,
      );
    },
  );
  test('draft imports deduplicate exact bytes, cancel keeps legacy, explicit confirm switches mode', () async {
    await bundle.edit(trip.id, ChecklistStage.departure);
    await bundle.pick(PhotoSource.gallery);
    await bundle.pick(PhotoSource.gallery);
    expect(bundle.draft!.photos.length, 1);
    expect(bundle.error, contains('이미 포함'));
    expect(
      (await repo.getPhotoSet('u', trip.id, ChecklistStage.departure)).isLegacy,
      isTrue,
    );
    await bundle.confirm();
    expect(
      (await repo.getPhotoSet('u', trip.id, ChecklistStage.departure)).isLegacy,
      isFalse,
    );
    await bundle.edit(trip.id, ChecklistStage.departure);
    await bundle.remove(0);
    await bundle.cancelEdit();
    expect(
      (await repo.getPhotoSet(
        'u',
        trip.id,
        ChecklistStage.departure,
      )).photos.length,
      1,
    );
  });
  test('joint discovery makes one call and requires explicit quantity confirmation', () async {
    await bundle.edit(trip.id, ChecklistStage.departure);
    await bundle.pick(PhotoSource.gallery);
    await bundle.confirm();
    bundle.transmissionAcknowledged = true;
    expect(
      await bundle.start(
        trip.id,
        ChecklistStage.departure,
        BundlePurpose.discovery,
      ),
      isTrue,
    );
    expect(ai.calls, 1);
    final review = (await bundle.prepareDiscovery(trip.id))!;
    await expectLater(
      bundle.applyDiscovery(review, [
        const BundleDiscoveryChoice(
          kind: AnalysisKind.towel,
          name: '수건',
          quantityConfirmed: false,
        ),
      ]),
      throwsA(isA<AnalysisFailure>()),
    );
    await bundle.applyDiscovery(review, [
      const BundleDiscoveryChoice(
        kind: AnalysisKind.towel,
        name: '수건',
        quantity: 2,
        quantityConfirmed: true,
      ),
    ]);
    expect((await repo.listItems('u', trip.id)).single.quantity, 2);
    expect(ai.calls, 1);
  });
}
