import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chaenggyeotshot/features/analysis/analysis_image.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_coordinator.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_gateway.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_models.dart';
import 'package:chaenggyeotshot/features/open_items/open_gateway.dart';
import 'package:chaenggyeotshot/features/open_items/open_models.dart';
import 'package:chaenggyeotshot/features/photos/photo_coordinator.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/photos/photo_repository.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:chaenggyeotshot/features/storage/storage_failure.dart';

class _Picker implements PhotoGateway {
  _Picker(this.file);
  final XFile file;
  int calls = 0;
  @override
  Future<XFile?> pick(PhotoSource source) async {
    calls++;
    return file;
  }

  @override
  Future<XFile?> recover() async => null;
}

class _Images implements AnalysisImageSource {
  @override
  Future<Uint8List> prepare(StagePhoto photo) async => Uint8List.fromList([1]);
}

class _LostPhotoBegin implements PhotoRepository {
  _LostPhotoBegin(this.inner);
  final SqliteTripRepository inner;
  bool loseNext = true;
  String? attemptedToken;
  @override
  Future<void> beginPhotoRequest(PendingPhotoRequest request) async {
    attemptedToken = request.token;
    await inner.beginPhotoRequest(request);
    if (loseNext) {
      loseNext = false;
      const failure = StorageFailure(
        StorageFailureCause.resultUnknown,
        resultUncertain: true,
      );
      await inner.storageHealth.reportFailure(failure);
      throw failure;
    }
  }

  @override
  Future<PendingPhotoRequest?> getPendingPhotoRequest() =>
      inner.getPendingPhotoRequest();
  @override
  Future<StagePhoto?> getPhoto(String owner, int trip, ChecklistStage stage) =>
      inner.getPhoto(owner, trip, stage);
  @override
  Future<void> cancelPhotoRequest(String owner, String token) =>
      inner.cancelPhotoRequest(owner, token);
  @override
  Future<StagePhoto> commitPhoto(
    PendingPhotoRequest request,
    StagePhoto photo,
  ) => inner.commitPhoto(request, photo);
  @override
  Future<Set<String>> protectedPhotoIds() => inner.protectedPhotoIds();
}

class _AI implements BundleAnalysisGateway, OpenAnalysisGateway {
  int calls = 0;
  Completer<OpenAnalysisResponse>? pending;
  List<OpenSubject> subjects = [];
  @override
  bool get configured => true;
  @override
  Future<BundleAnalysisResponse> analyzeBundle({
    required String ownerId,
    required List<AnalysisKind> kinds,
    required List<Uint8List> images,
  }) => throw StateError('six-kind path');
  @override
  Future<OpenAnalysisResponse> analyzeOpen({
    required String ownerId,
    required BundlePurpose purpose,
    required List<OpenSubject> subjects,
    required List<Uint8List> images,
  }) async {
    calls++;
    this.subjects = subjects;
    if (pending != null) return pending!.future;
    if (purpose == BundlePurpose.discovery) {
      return OpenAnalysisResponse(
        purpose: purpose,
        candidates: [
          OpenCandidate(
            key: 'C1',
            name: '노트북',
            observations: {
              'P1': const AnalysisFinding(
                AnalysisVerdict.seen,
                '책상 위에 펼친 노트북이 보여요.',
              ),
            },
          ),
        ],
      );
    }
    return OpenAnalysisResponse(
      purpose: purpose,
      photoFindings: {
        for (var i = 0; i < images.length; i++)
          'P${i + 1}': {
            for (final s in subjects)
              s.key: const AnalysisFinding(
                AnalysisVerdict.seen,
                '사진에서 대조 물품이 보여요.',
              ),
          },
      },
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late Directory dir;
  late SqliteTripRepository repo;
  late PhotoCoordinator photos;
  late BundleCoordinator c;
  late Trip trip;
  late _AI ai;
  bool active = true;
  setUp(() async {
    active = true;
    dir = await Directory.systemTemp.createTemp('open-coordinator-');
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: '${dir.path}/test.db',
    );
    trip = await repo.createTrip('u', '시험 여행');
    final file = await File('${dir.path}/synthetic.png').writeAsBytes(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      ),
    );
    photos = PhotoCoordinator(
      repository: repo,
      files: PhotoFileStore(dir, storageHealth: repo.storageHealth),
      gateway: _Picker(XFile(file.path)),
    );
    await photos.setOwner('u');
    ai = _AI();
    c = BundleCoordinator(
      ownerId: 'u',
      repository: repo,
      photos: photos,
      gateway: ai,
      images: _Images(),
      isSessionCurrent: () => active,
    );
    await c.edit(trip.id, ChecklistStage.departure);
    await c.pick(PhotoSource.gallery);
    await c.confirm();
    c.transmissionAcknowledged = true;
  });
  tearDown(() async {
    c.dispose();
    photos.dispose();
    await Future<void>.delayed(Duration.zero);
    await repo.close();
    await dir.delete(recursive: true);
  });

  test('protection entered while SDK is running retains response and retries SDK zero times', () async {
    ai.pending = Completer<OpenAnalysisResponse>();
    final running = c.startOpen(
      trip.id,
      ChecklistStage.departure,
      BundlePurpose.discovery,
    );
    while (ai.calls == 0) {
      await Future<void>.delayed(Duration.zero);
    }
    await repo.storageHealth.reportFailure(
      const StorageFailure(StorageFailureCause.noSpace),
    );
    ai.pending!.complete(
      OpenAnalysisResponse(
        purpose: BundlePurpose.discovery,
        candidates: [
          OpenCandidate(
            key: 'C1',
            name: '책',
            observations: {
              'P1': const AnalysisFinding(AnalysisVerdict.seen, '책이 보여요.'),
            },
          ),
        ],
      ),
    );
    expect(await running, isFalse);
    expect(c.error, contains('저장 공간'));
    expect(c.hasUnsavedResult, isTrue);
    expect(await c.retryOpenSave(), isFalse);
    expect(c.hasUnsavedResult, isTrue);
    expect(ai.calls, 1);
    await repo.recheckStorage();
    await repo.resumeStorage();
    expect(await c.retryOpenSave(), isTrue);
    expect(ai.calls, 1);
    expect((await c.prepareOpenDiscovery(trip.id))!.request.tripId, trip.id);
  });

  test(
    'missing confirmed image blocks whole free request with SDK zero calls',
    () async {
      c.dispose();
      c = BundleCoordinator(
        ownerId: 'u',
        repository: repo,
        photos: photos,
        gateway: ai,
      );
      c.transmissionAcknowledged = true;
      await c.load(trip.id, ChecklistStage.departure);
      final set = await repo.getPhotoSet(
        'u',
        trip.id,
        ChecklistStage.departure,
      );
      await photos.files.objectFile(set.photos.single.id).delete();
      expect(
        await c.startOpen(
          trip.id,
          ChecklistStage.departure,
          BundlePurpose.discovery,
        ),
        isFalse,
      );
      expect(ai.calls, 0);
      expect(c.error, contains('사진'));
      expect(repo.storageHealth.isPaused, isFalse);
      expect(
        (await repo.getPhotoSet(
          'u',
          trip.id,
          ChecklistStage.departure,
        )).contextKey,
        set.contextKey,
      );
      expect(await repo.listItems('u', trip.id), isEmpty);
    },
  );

  test(
    'paused legacy cancellation drains exact journal before the next picker',
    () async {
      final legacyTrip = await repo.createTrip('u', '단일 사진 여행');
      final session = TripController(ownerId: 'u', repository: repo);
      try {
        expect(
          await photos.pick(
            session,
            legacyTrip,
            ChecklistStage.departure,
            PhotoSource.gallery,
          ),
          isTrue,
        );
        final oldToken = photos.request!.token;
        final calls = (photos.gateway as _Picker).calls;
        await repo.storageHealth.reportFailure(
          const StorageFailure(StorageFailureCause.noSpace),
        );
        await photos.cancel();
        await repo.recheckStorage();
        await repo.resumeStorage();
        expect((photos.gateway as _Picker).calls, calls);
        expect(
          await photos.pick(
            session,
            legacyTrip,
            ChecklistStage.departure,
            PhotoSource.gallery,
          ),
          isTrue,
        );
        expect(photos.request!.token, isNot(oldToken));
        await photos.cancel();
        expect(await repo.getPendingPhotoRequest(), isNull);
        expect(
          await repo.getPhoto('u', legacyTrip.id, ChecklistStage.departure),
          isNull,
        );
      } finally {
        session.dispose();
      }
    },
  );

  test('paused bundle cancellation closes safely and next editor preserves confirmed photos', () async {
    final before = await repo.getPhotoSet(
      'u',
      trip.id,
      ChecklistStage.departure,
    );
    final bytes = await photos.files
        .objectFile(before.photos.single.id)
        .readAsBytes();
    await c.edit(trip.id, ChecklistStage.departure);
    final oldKey = c.draft!.editKey;
    await repo.storageHealth.reportFailure(
      const StorageFailure(StorageFailureCause.noSpace),
    );
    await c.cancelEdit();
    expect(c.draft, isNull);
    await repo.recheckStorage();
    await repo.resumeStorage();
    await c.edit(trip.id, ChecklistStage.departure);
    expect(c.draft!.editKey, isNot(oldKey));
    await c.cancelEdit();
    expect(await repo.getPendingPhotoSetRequest(), isNull);
    expect(
      (await repo.getPhotoSet(
        'u',
        trip.id,
        ChecklistStage.departure,
      )).contextKey,
      before.contextKey,
    );
    expect(
      await photos.files.objectFile(before.photos.single.id).readAsBytes(),
      bytes,
    );
  });

  test('paused disposed bundle transfers exact cancellation to the shared photo coordinator', () async {
    await c.edit(trip.id, ChecklistStage.departure);
    final oldKey = c.draft!.editKey;
    await repo.storageHealth.reportFailure(
      const StorageFailure(StorageFailureCause.noSpace),
    );
    c.dispose();
    await Future<void>.delayed(Duration.zero);
    await repo.recheckStorage();
    await repo.resumeStorage();
    c = BundleCoordinator(
      ownerId: 'u',
      repository: repo,
      photos: photos,
      gateway: ai,
    );
    await c.edit(trip.id, ChecklistStage.departure);
    expect(c.draft!.editKey, isNot(oldKey));
    await c.cancelEdit();
    expect(await repo.getPendingPhotoSetRequest(), isNull);
  });

  test(
    'paused account switch drains only old journal before another owner starts',
    () async {
      final aTrip = await repo.createTrip('u', 'A 여행');
      final bTrip = await repo.createTrip('v', 'B 여행');
      final a = TripController(ownerId: 'u', repository: repo);
      final b = TripController(ownerId: 'v', repository: repo);
      try {
        expect(
          await photos.pick(
            a,
            aTrip,
            ChecklistStage.departure,
            PhotoSource.gallery,
          ),
          isTrue,
        );
        await repo.storageHealth.reportFailure(
          const StorageFailure(StorageFailureCause.noSpace),
        );
        await photos.setOwner('v');
        expect(photos.request, isNull);
        await repo.recheckStorage();
        await repo.resumeStorage();
        expect(
          await photos.pick(
            b,
            bTrip,
            ChecklistStage.departure,
            PhotoSource.gallery,
          ),
          isTrue,
        );
        expect(photos.request!.ownerId, 'v');
        await photos.cancel();
        expect(await repo.getPendingPhotoRequest(), isNull);
        expect(
          (await repo.listTrips('u')).map((t) => t.name),
          contains('A 여행'),
        );
      } finally {
        a.dispose();
        b.dispose();
      }
    },
  );

  test('account switch queues a live old bundle editor before its delayed disposal', () async {
    final bTrip = await repo.createTrip('v', 'B 묶음 여행');
    final before = await repo.getPhotoSet(
      'u',
      trip.id,
      ChecklistStage.departure,
    );
    await c.edit(trip.id, ChecklistStage.departure);
    await repo.storageHealth.reportFailure(
      const StorageFailure(StorageFailureCause.noSpace),
    );
    await photos.setOwner('v');
    await repo.recheckStorage();
    await repo.resumeStorage();
    final next = BundleCoordinator(
      ownerId: 'v',
      repository: repo,
      photos: photos,
    );
    try {
      await next.edit(bTrip.id, ChecklistStage.departure);
      await next.cancelEdit();
      expect(await repo.getPendingPhotoSetRequest(), isNull);
      expect(
        (await repo.getPhotoSet(
          'u',
          trip.id,
          ChecklistStage.departure,
        )).contextKey,
        before.contextKey,
      );
    } finally {
      next.dispose();
    }
  });
  test('lost legacy begin acknowledgement retains exact cancellation before the next picker', () async {
    final legacyTrip = await repo.createTrip('u', '불명확한 단일 시작');
    final before = await repo.getPhotoSet(
      'u',
      trip.id,
      ChecklistStage.departure,
    );
    final fault = _LostPhotoBegin(repo);
    final picker = photos.gateway as _Picker;
    final calls = picker.calls;
    photos.dispose();
    photos = PhotoCoordinator(
      repository: fault,
      files: PhotoFileStore(dir, storageHealth: repo.storageHealth),
      gateway: picker,
    );
    await photos.setOwner('u');
    final session = TripController(ownerId: 'u', repository: repo);
    try {
      expect(
        await photos.pick(
          session,
          legacyTrip,
          ChecklistStage.departure,
          PhotoSource.gallery,
        ),
        isFalse,
      );
      final lostToken = fault.attemptedToken;
      expect(photos.request, isNull);
      expect(picker.calls, calls);
      expect(repo.storageHealth.isPaused, isTrue);
      await repo.recheckStorage();
      await repo.resumeStorage();
      expect(picker.calls, calls);
      expect((await repo.getPendingPhotoRequest())!.token, lostToken);
      expect(
        await photos.pick(
          session,
          legacyTrip,
          ChecklistStage.departure,
          PhotoSource.gallery,
        ),
        isTrue,
      );
      expect(photos.request!.token, isNot(lostToken));
      await photos.cancel();
      expect(await repo.getPendingPhotoRequest(), isNull);
      expect(
        (await repo.getPhotoSet(
          'u',
          trip.id,
          ChecklistStage.departure,
        )).contextKey,
        before.contextKey,
      );
    } finally {
      session.dispose();
    }
  });
}
