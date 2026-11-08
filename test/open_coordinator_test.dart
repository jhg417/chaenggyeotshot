import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chaenggyeotshot/features/analysis/analysis_image.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_activity.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_coordinator.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_gateway.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_models.dart';
import 'package:chaenggyeotshot/features/open_items/open_gateway.dart';
import 'package:chaenggyeotshot/features/open_items/open_models.dart';
import 'package:chaenggyeotshot/features/open_items/open_repository.dart';
import 'package:chaenggyeotshot/features/photos/photo_coordinator.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/bundle_delegate.dart';

class _LostAck extends BundleDelegate implements OpenRepository {
  _LostAck(this.sqlite) : super(sqlite);
  final SqliteTripRepository sqlite;
  bool failNext = true;
  @override
  Future<void> publishOpenAnalysis(
    OpenRequest request,
    OpenAnalysisResponse response, {
    required bool Function() isCurrent,
  }) async {
    await sqlite.publishOpenAnalysis(request, response, isCurrent: isCurrent);
    if (failNext) {
      failNext = false;
      throw StateError('simulated lost local acknowledgment');
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    final methods = <Symbol, Function>{
      #getOpenProfiles: sqlite.getOpenProfiles,
      #saveOpenProfile: sqlite.saveOpenProfile,
      #beginOpenAnalysis: sqlite.beginOpenAnalysis,
      #finishOpenAnalysis: sqlite.finishOpenAnalysis,
      #interruptOpenAnalyses: sqlite.interruptOpenAnalyses,
      #getOpenAnalysis: sqlite.getOpenAnalysis,
      #setOpenVerdict: sqlite.setOpenVerdict,
      #getOpenDiscoveryReview: sqlite.getOpenDiscoveryReview,
      #applyOpenDiscovery: sqlite.applyOpenDiscovery,
    };
    final method = methods[invocation.memberName];
    if (method != null) {
      return Function.apply(
        method,
        invocation.positionalArguments,
        invocation.namedArguments,
      );
    }
    return super.noSuchMethod(invocation);
  }
}

class _Picker implements PhotoGateway {
  _Picker(this.file);
  final XFile file;
  @override
  Future<XFile?> pick(PhotoSource source) async => file;
  @override
  Future<XFile?> recover() async => null;
}

class _PausedSave extends _LostAck {
  _PausedSave(super.sqlite);
  final entered = Completer<void>();
  final resume = Completer<void>();
  @override
  Future<void> publishOpenAnalysis(
    OpenRequest request,
    OpenAnalysisResponse response, {
    required bool Function() isCurrent,
  }) async {
    entered.complete();
    await resume.future;
    await sqlite.publishOpenAnalysis(request, response, isCurrent: isCurrent);
  }
}

class _PausedFailure extends _LostAck {
  _PausedFailure(super.sqlite);
  final entered = Completer<void>();
  final resume = Completer<void>();
  @override
  Future<void> finishOpenAnalysis(
    String ownerId,
    String requestId,
    AnalysisRunState state, {
    String? failureCode,
  }) async {
    if (!entered.isCompleted) entered.complete();
    await resume.future;
    await sqlite.finishOpenAnalysis(
      ownerId,
      requestId,
      state,
      failureCode: failureCode,
    );
  }
}

class _Images implements AnalysisImageSource {
  @override
  Future<Uint8List> prepare(StagePhoto photo) async => Uint8List.fromList([1]);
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
      files: PhotoFileStore(dir),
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
  test('lost save acknowledgment retries only local publication and keeps shared lock', () async {
    c.dispose();
    c = BundleCoordinator(
      ownerId: 'u',
      repository: _LostAck(repo),
      photos: photos,
      gateway: ai,
      images: _Images(),
    );
    await c.load(trip.id, ChecklistStage.departure);
    c.transmissionAcknowledged = true;
    expect(
      await c.startOpen(
        trip.id,
        ChecklistStage.departure,
        BundlePurpose.discovery,
      ),
      isFalse,
    );
    expect(c.hasUnsavedResult, isTrue);
    expect(ai.calls, 1);
    expect(
      await c.startOpen(
        trip.id,
        ChecklistStage.departure,
        BundlePurpose.discovery,
      ),
      isFalse,
    );
    await expectLater(
      c.edit(trip.id, ChecklistStage.departure),
      throwsA(isA<AnalysisFailure>()),
    );
    expect(await c.retryOpenSave(), isTrue);
    expect(c.hasUnsavedResult, isFalse);
    expect(ai.calls, 1);
    expect(await c.prepareOpenDiscovery(trip.id), isNotNull);
  });
  test(
    'analysis feedback distinguishes awaiting response from local publication',
    () async {
      c.dispose();
      final store = _PausedSave(repo);
      c = BundleCoordinator(
        ownerId: 'u',
        repository: store,
        photos: photos,
        gateway: ai,
        images: _Images(),
      );
      await c.load(trip.id, ChecklistStage.departure);
      c.transmissionAcknowledged = true;
      ai.pending = Completer<OpenAnalysisResponse>();
      final operation = c.startOpen(
        trip.id,
        ChecklistStage.departure,
        BundlePurpose.discovery,
      );
      try {
        for (var i = 0; i < 200 && ai.calls == 0; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        expect(ai.calls, 1);
        expect(c.phase, '사진 1장을 함께 분석 중');
        expect(
          c.activityFor(trip.id, ChecklistStage.departure)!.step,
          AnalysisStep.waiting,
        );
        expect(c.activityFor(trip.id, ChecklistStage.returning), isNull);
        ai.pending!.complete(
          OpenAnalysisResponse(purpose: BundlePurpose.discovery),
        );
        await store.entered.future;
        expect(c.phase, '받은 결과 확인·저장 중');
        expect(
          c.activityFor(trip.id, ChecklistStage.departure)!.step,
          AnalysisStep.saving,
        );
        expect(c.busy, isTrue);
        expect(await repo.listItems('u', trip.id), isEmpty);
      } finally {
        if (!ai.pending!.isCompleted) {
          ai.pending!.complete(
            OpenAnalysisResponse(purpose: BundlePurpose.discovery),
          );
        }
        if (!store.resume.isCompleted) store.resume.complete();
        await operation;
      }
      expect(c.busy, isFalse);
    },
  );
  tearDown(() async {
    c.dispose();
    photos.dispose();
    await Future<void>.delayed(Duration.zero);
    await repo.close();
    await dir.delete(recursive: true);
  });

  test(
    'pending refresh and cancel keep previous discovery candidates reachable',
    () async {
      expect(
        await c.startOpen(
          trip.id,
          ChecklistStage.departure,
          BundlePurpose.discovery,
        ),
        isTrue,
      );
      expect(c.pendingCandidateCount(trip.id), 1);
      ai.pending = Completer<OpenAnalysisResponse>();
      final operation = c.startOpen(
        trip.id,
        ChecklistStage.departure,
        BundlePurpose.discovery,
      );
      while (ai.calls < 2) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      try {
        await c.refreshTrip(trip.id);
        expect(c.pendingCandidateCount(trip.id), isNot(0));
        await c.cancelForTrip(trip.id);
        expect(c.pendingCandidateCount(trip.id), 1);
        expect(
          (await c.prepareOpenDiscovery(trip.id))!
              .response
              .candidates
              .single
              .name,
          '노트북',
        );
      } finally {
        ai.pending!.complete(
          OpenAnalysisResponse(purpose: BundlePurpose.discovery),
        );
        await operation;
      }
    },
  );

  test(
    'failed gateway stops waiting before delayed local failure bookkeeping',
    () async {
      c.dispose();
      final store = _PausedFailure(repo);
      c = BundleCoordinator(
        ownerId: 'u',
        repository: store,
        photos: photos,
        gateway: ai,
        images: _Images(),
      );
      c.transmissionAcknowledged = true;
      ai.pending = Completer<OpenAnalysisResponse>();
      final operation = c.startOpen(
        trip.id,
        ChecklistStage.departure,
        BundlePurpose.discovery,
      );
      while (ai.calls == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      ai.pending!.completeError(StateError('synthetic network failure'));
      await store.entered.future;
      try {
        expect(
          c.activityFor(trip.id, ChecklistStage.departure)?.step,
          isNot(AnalysisStep.waiting),
        );
        expect(c.busy, isTrue);
      } finally {
        store.resume.complete();
        expect(await operation, isFalse);
      }
    },
  );

  test('free discovery creates laptop once and preserves independent direct checks', () async {
    expect(
      await c.startOpen(
        trip.id,
        ChecklistStage.departure,
        BundlePurpose.discovery,
      ),
      isTrue,
    );
    final review = (await c.prepareOpenDiscovery(trip.id))!;
    final receipt = await c.applyOpenDiscovery(review, [
      const OpenChoice(
        candidateKey: 'C1',
        name: '노트북',
        quantityConfirmed: true,
      ),
    ]);
    expect(receipt.itemIds.length, 1);
    final items = await repo.listItems('u', trip.id);
    expect(items.single.name, '노트북');
    expect(items.single.departureChecked, isFalse);
    expect(items.single.returnChecked, isFalse);
    expect(ai.calls, 1);
    await repo.setDepartureChecked('u', trip.id, items.single.id, true);
    await c.edit(trip.id, ChecklistStage.returning);
    await c.pick(PhotoSource.gallery);
    await c.confirm();
    final before = c.openOverview(trip.id, ChecklistStage.returning)!;
    expect(
      await c.startOpen(
        trip.id,
        ChecklistStage.returning,
        BundlePurpose.comparison,
        itemIds: [items.single.id],
        expected: before,
      ),
      isTrue,
    );
    expect(ai.subjects.single.itemId, items.single.id);
    final result = c
        .openOverview(trip.id, ChecklistStage.returning)!
        .results[items.single.id]!;
    expect(result.original, AnalysisVerdict.seen);
    await c.setOpenVerdict(
      trip.id,
      ChecklistStage.returning,
      result,
      AnalysisVerdict.notSeen,
    );
    expect(
      c
          .openOverview(trip.id, ChecklistStage.returning)!
          .results[items.single.id]!
          .effective,
      AnalysisVerdict.notSeen,
    );
    await c.setOpenVerdict(
      trip.id,
      ChecklistStage.returning,
      c
          .openOverview(trip.id, ChecklistStage.returning)!
          .results[items.single.id]!,
      null,
    );
    final saved = (await repo.listItems('u', trip.id)).single;
    expect(saved.departureChecked, isTrue);
    expect(saved.returnChecked, isFalse);
    expect(ai.calls, 2);
  });

  test(
    'cancel suppresses late free result and does not create candidates',
    () async {
      ai.pending = Completer<OpenAnalysisResponse>();
      final task = c.startOpen(
        trip.id,
        ChecklistStage.departure,
        BundlePurpose.discovery,
      );
      while (ai.calls == 0) {
        await Future<void>.delayed(Duration.zero);
      }
      await c.cancelForTrip(trip.id);
      expect(c.activityFor(trip.id, ChecklistStage.departure), isNull);
      expect(c.noticeFor(trip.id, ChecklistStage.departure), contains('중단'));
      expect(c.noticeFor(trip.id, ChecklistStage.returning), isNull);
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
      expect(await task, isFalse);
      expect(await c.prepareOpenDiscovery(trip.id), isNull);
      expect(await repo.listItems('u', trip.id), isEmpty);
    },
  );

  test(
    'consent photo context is frozen and changed photo cannot be sent',
    () async {
      final before = c.openOverview(trip.id, ChecklistStage.departure)!;
      await c.edit(trip.id, ChecklistStage.departure);
      await c.remove(0);
      await c.confirm();
      expect(
        await c.startOpen(
          trip.id,
          ChecklistStage.departure,
          BundlePurpose.discovery,
          expected: before,
        ),
        isFalse,
      );
      expect(ai.calls, 0);
    },
  );
}
