import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:chaenggyeotshot/features/analysis/analysis_coordinator.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_gateway.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_image.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_repository.dart';
import 'package:chaenggyeotshot/features/analysis/discovery_models.dart';
import 'package:chaenggyeotshot/features/analysis/discovery_repository.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/analysis_fixture.dart';

class _Gateway implements AnalysisGateway {
  final inputs = <AnalysisInput>[];
  Future<AnalysisResponse> Function()? handler;
  @override
  bool get configured => true;
  @override
  Future<AnalysisResponse> analyze(AnalysisInput input) async {
    inputs.add(input);
    return handler!();
  }
}

class _Images implements AnalysisImageSource {
  Completer<Uint8List>? stalled;
  @override
  Future<Uint8List> prepare(StagePhoto photo) async =>
      stalled?.future ?? Uint8List.fromList([1, 2, 3]);
}

// Only transport/commit acknowledgments are intercepted; all persistence,
// ownership, collision and transaction checks use the actual SQLite store.
class _Intercept implements AnalysisRepository, DepartureDiscoveryRepository {
  _Intercept(this.inner);
  final SqliteTripRepository inner;
  bool failPublish = false;
  bool loseApplyAck = false;
  Completer<void>? beforeApply;
  Completer<void>? afterApply;
  Completer<void>? beforeReview;
  Completer<void>? reviewStarted;
  Completer<void>? beforeInterrupt;
  int overviewReads = 0;
  @override
  Future<DiscoveryRequest> beginDiscovery(String uid, int trip, String token) =>
      inner.beginDiscovery(uid, trip, token);
  @override
  Future<void> publishDiscovery(
    DiscoveryRequest request,
    AnalysisResponse response, {
    required bool Function() isCurrent,
  }) async {
    if (failPublish) throw StateError('synthetic persistence failure');
    await inner.publishDiscovery(request, response, isCurrent: isCurrent);
  }

  @override
  Future<void> finishDiscovery(
    String uid,
    String token,
    DiscoveryState state, {
    String? failureCode,
  }) => inner.finishDiscovery(uid, token, state, failureCode: failureCode);
  @override
  Future<void> interruptDiscoveries(String uid) =>
      inner.interruptDiscoveries(uid);
  @override
  Future<DiscoveryReview?> getDiscoveryReview(String uid, int trip) async {
    if (reviewStarted != null && !reviewStarted!.isCompleted) {
      reviewStarted!.complete();
    }
    if (beforeReview != null) await beforeReview!.future;
    return inner.getDiscoveryReview(uid, trip);
  }

  @override
  Future<DiscoveryReceipt> applyDiscovery(
    DiscoveryReview review,
    List<DiscoveryChoice> choices, {
    required bool Function() isCurrent,
  }) async {
    if (beforeApply != null) await beforeApply!.future;
    final receipt = await inner.applyDiscovery(
      review,
      choices,
      isCurrent: isCurrent,
    );
    if (afterApply != null) await afterApply!.future;
    if (loseApplyAck) {
      loseApplyAck = false;
      throw StateError('synthetic lost apply acknowledgment');
    }
    return receipt;
  }

  @override
  Future<AnalysisOverview> getAnalysis(
    String uid,
    int trip,
    ChecklistStage stage,
  ) {
    overviewReads++;
    return inner.getAnalysis(uid, trip, stage);
  }

  @override
  Future<void> interruptAnalyses(String uid) async {
    final waiting = beforeInterrupt;
    if (waiting != null) await waiting.future;
    await inner.interruptAnalyses(uid);
  }

  @override
  Future<AnalysisRequest> beginAnalysis(
    String uid,
    int trip,
    ChecklistStage stage,
    String token,
  ) => inner.beginAnalysis(uid, trip, stage, token);
  @override
  Future<void> publishAnalysis(
    AnalysisRequest request,
    AnalysisResponse response, {
    required bool Function() isCurrent,
  }) => inner.publishAnalysis(request, response, isCurrent: isCurrent);
  @override
  Future<void> finishAnalysis(
    String uid,
    String token,
    AnalysisRunState state, {
    String? failureCode,
  }) => inner.finishAnalysis(uid, token, state, failureCode: failureCode);
  @override
  Future<void> setAnalysisKind(
    String uid,
    int trip,
    int item,
    AnalysisKind? kind,
  ) => inner.setAnalysisKind(uid, trip, item, kind);
  @override
  Future<void> setAnalysisVerdict(
    String uid,
    int trip,
    ChecklistStage stage,
    AnalysisItemResult expected,
    AnalysisVerdict? verdict,
  ) => inner.setAnalysisVerdict(uid, trip, stage, expected, verdict);
}

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory directory;
  late SqliteTripRepository repository;
  late Database db;
  late _Intercept store;
  late _Gateway gateway;
  late _Images images;
  late AnalysisCoordinator coordinator;
  late Completer<AnalysisResponse> response;
  AnalysisResponse findings({bool empty = false}) => AnalysisResponse({
    for (final kind in AnalysisKind.values)
      kind: AnalysisFinding(
        !empty && kind == AnalysisKind.waterBottle
            ? AnalysisVerdict.seen
            : !empty && kind == AnalysisKind.charger
            ? AnalysisVerdict.uncertain
            : AnalysisVerdict.notSeen,
        '합성 사진 시험 판정',
      ),
  });
  AnalysisCoordinator create({
    Duration timeout = const Duration(seconds: 40),
  }) => AnalysisCoordinator(
    ownerId: 'alice',
    repository: store,
    gateway: gateway,
    images: images,
    timeout: timeout,
  )..transmissionAcknowledged = true;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('discovery-coordinator-');
    final file = '${directory.path}/test.db';
    await createAnalysisV5(file);
    repository = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: file,
    );
    db = await databaseFactoryFfi.openDatabase(file);
    store = _Intercept(repository);
    gateway = _Gateway();
    images = _Images();
    response = Completer<AnalysisResponse>();
    gateway.handler = () => response.future;
    coordinator = create();
    await coordinator.load(41, ChecklistStage.departure);
  });
  tearDown(() async {
    coordinator.dispose();
    if (!response.isCompleted) response.complete(findings());
    await Future<void>.delayed(Duration.zero);
    await repository.close();
    await directory.delete(recursive: true);
  });
  Future<void> sent() async {
    for (var i = 0; i < 100 && gateway.inputs.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(gateway.inputs, hasLength(1));
  }

  Future<DiscoveryReview> ready() async {
    response.complete(findings());
    expect(await coordinator.startDiscovery(41), isTrue);
    return (await coordinator.prepareDiscovery(41))!;
  }

  final stale = throwsA(
    isA<AnalysisFailure>().having(
      (failure) => failure.code,
      'code',
      'SESSION_CHANGED',
    ),
  );

  test(
    'empty item list sends six candidates once with shared busy guard',
    () async {
      await db.delete('packing_items', where: 'trip_id=41');
      final work = coordinator.startDiscovery(41);
      await sent();
      expect(coordinator.discoveringFor(41), isTrue);
      expect(await coordinator.start(41, ChecklistStage.departure), isFalse);
      expect(await coordinator.startDiscovery(41), isFalse);
      expect(gateway.inputs.single.kinds.map((kind) => kind.key), [
        'towel',
        'toothbrush',
        'water_bottle',
        'folding_umbrella',
        'charger',
        'power_bank',
      ]);
      response.complete(findings());
      expect(await work, isTrue);
      expect(await repository.listItems('alice', 41), isEmpty);
      expect(
        (await coordinator.prepareDiscovery(41))!.defaultChoices,
        hasLength(2),
      );
    },
  );

  test(
    'discovery requires transmission consent before photo preparation',
    () async {
      coordinator.transmissionAcknowledged = false;
      expect(await coordinator.startDiscovery(41), isFalse);
      expect(gateway.inputs, isEmpty);
      expect(coordinator.busy, isFalse);
    },
  );

  test(
    'all absent is a valid saved batch without an automatic SDK retry',
    () async {
      response.complete(findings(empty: true));
      expect(await coordinator.startDiscovery(41), isTrue);
      expect((await coordinator.prepareDiscovery(41))!.defaultChoices, isEmpty);
      expect(coordinator.discoveryErrorFor(41), isNull);
      expect(gateway.inputs, hasLength(1));
    },
  );

  test('response save retry performs no additional SDK generation', () async {
    store.failPublish = true;
    response.complete(findings());
    expect(await coordinator.startDiscovery(41), isFalse);
    expect(coordinator.hasUnsavedResult, isTrue);
    expect(coordinator.canRetryDiscoverySave(41), isTrue);
    expect(await coordinator.start(41, ChecklistStage.departure), isFalse);
    store.failPublish = false;
    expect(await coordinator.retryDiscoverySave(), isTrue);
    expect(coordinator.hasUnsavedResult, isFalse);
    expect(coordinator.discovery(41)!.state, DiscoveryState.ready);
    expect(gateway.inputs, hasLength(1));
  });

  test(
    'cancel rejects delayed generation and leaves previous ready candidates',
    () async {
      final previous = await ready();
      response = Completer<AnalysisResponse>();
      final work = coordinator.startDiscovery(41);
      while (gateway.inputs.length < 2) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(await coordinator.prepareDiscovery(41), isNull);
      await coordinator.cancelForTrip(41);
      response.complete(findings(empty: true));
      expect(await work, isFalse);
      expect(
        (await coordinator.prepareDiscovery(41))!.batch.id,
        previous.batch.id,
      );
    },
  );

  test('finished review handle is invalidated by page exit without a pending request', () async {
    final review = await ready();
    await coordinator.cancelForTrip(41);
    await expectLater(
      coordinator.applyDiscovery(review, review.defaultChoices),
      stale,
    );
    expect(await repository.listItems('alice', 41), hasLength(3));
  });

  test('page exit invalidates an in-flight review preparation', () async {
    response.complete(findings());
    expect(await coordinator.startDiscovery(41), isTrue);
    store.beforeReview = Completer<void>();
    store.reviewStarted = Completer<void>();
    final preparing = coordinator.prepareDiscovery(41);
    await store.reviewStarted!.future;
    final cancellation = coordinator.cancelForTrip(41);
    store.beforeReview!.complete();
    await cancellation;
    expect(await preparing, isNull);
  });

  test('silent page disposal invalidates review without listener notifications or reload', () async {
    final review = await ready();
    var notifications = 0;
    coordinator.addListener(() => notifications++);
    final reads = store.overviewReads;
    await coordinator.cancelForTrip(41, notify: false);
    expect(notifications, 0);
    expect(store.overviewReads, reads);
    await expectLater(
      coordinator.applyDiscovery(review, review.defaultChoices),
      stale,
    );
    expect(notifications, 0);
  });

  test(
    'silent page disposal cancels pending generation before a late response',
    () async {
      final work = coordinator.startDiscovery(41);
      await sent();
      var notifications = 0;
      coordinator.addListener(() => notifications++);
      final cancelling = coordinator.cancelForTrip(41, notify: false);
      expect(coordinator.busy, isFalse);
      expect(coordinator.hasUnsavedResult, isFalse);
      expect(notifications, 0);
      await cancelling;
      response.complete(findings());
      expect(await work, isFalse);
      expect(notifications, 0);
      expect(
        (await db.query('departure_discovery_batches')).single['state'],
        'cancelled',
      );
      expect(await repository.getDiscoveryReview('alice', 41), isNull);
    },
  );

  test(
    'successful apply review cleanup never reports a cancelled discovery',
    () async {
      final review = await ready();
      final receipt = await coordinator.applyDiscovery(
        review,
        review.defaultChoices,
      );
      expect(receipt.itemIds, isNotEmpty);
      await coordinator.cancelForTrip(41);
      expect(coordinator.discoveryErrorFor(41), isNull);
      await expectLater(
        coordinator.applyDiscovery(review, review.defaultChoices),
        stale,
      );
    },
  );

  test(
    'idle ready review close preserves the preceding failed reanalysis error',
    () async {
      final previous = await ready();
      gateway.handler = () =>
          Future.error(const AnalysisFailure('NETWORK_ERROR'));
      expect(await coordinator.startDiscovery(41), isFalse);
      final failure = coordinator.discoveryErrorFor(41);
      final review = (await coordinator.prepareDiscovery(41))!;
      await coordinator.cancelForTrip(41);
      expect(coordinator.discoveryErrorFor(41), failure);
      expect(coordinator.discovery(41)!.id, previous.batch.id);
      await expectLater(
        coordinator.applyDiscovery(review, review.defaultChoices),
        stale,
      );
    },
  );

  test('cancelling an unsaved discovery still reports cancellation and clears retry', () async {
    store.failPublish = true;
    response.complete(findings());
    expect(await coordinator.startDiscovery(41), isFalse);
    expect(coordinator.canRetryDiscoverySave(41), isTrue);
    await coordinator.cancelForTrip(41);
    expect(
      coordinator.discoveryErrorFor(41),
      const AnalysisFailure('CANCELLED').message,
    );
    expect(coordinator.canRetryDiscoverySave(41), isFalse);
  });

  test('comparison request invalidates a completed discovery review', () async {
    final review = await ready();
    await repository.setAnalysisKind('alice', 41, 81, AnalysisKind.toothbrush);
    gateway.handler = () async => AnalysisResponse({
      AnalysisKind.toothbrush: const AnalysisFinding(
        AnalysisVerdict.seen,
        '합성 칫솔',
      ),
    });
    expect(await coordinator.start(41, ChecklistStage.departure), isTrue);
    await expectLater(
      coordinator.applyDiscovery(review, review.defaultChoices),
      stale,
    );
  });

  test(
    'conflict review is registered and edited form values survive its retry',
    () async {
      final review = await ready();
      await repository.addItem('alice', 41, '내 물병', 2, '동시 수동 등록');
      const choices = [
        DiscoveryChoice(
          kind: AnalysisKind.waterBottle,
          name: '내 물병',
          quantity: 3,
          memo: '편집한 메모',
        ),
      ];
      DiscoveryReview? refreshed;
      try {
        await coordinator.applyDiscovery(review, choices);
        fail('changed collisions must require review');
      } on DiscoveryConflict catch (conflict) {
        refreshed = conflict.review;
      }
      await expectLater(coordinator.applyDiscovery(review, choices), stale);
      final receipt = await coordinator.applyDiscovery(refreshed, const [
        DiscoveryChoice(
          kind: AnalysisKind.waterBottle,
          name: '내 물병',
          quantity: 3,
          memo: '편집한 메모',
          allowDuplicate: true,
        ),
      ]);
      final item = (await repository.listItems('alice', 41)).singleWhere(
        (item) => item.id == receipt.itemIds[AnalysisKind.waterBottle],
      );
      expect(item.name, '내 물병');
      expect(item.quantity, 3);
      expect(item.memo, '편집한 메모');
    },
  );

  test(
    'check and quantity edits do not cancel discovery or revert on apply',
    () async {
      final work = coordinator.startDiscovery(41);
      await sent();
      await repository.setDepartureChecked('alice', 41, 81, false);
      await repository.updateItem('alice', 41, 81, '큰 수건', 5, '새 메모');
      await coordinator.refreshTrip(41);
      expect(coordinator.discoveringFor(41), isTrue);
      response.complete(findings());
      expect(await work, isTrue);
      final review = (await coordinator.prepareDiscovery(41))!;
      await coordinator.applyDiscovery(review, review.defaultChoices);
      final original = (await repository.listItems(
        'alice',
        41,
      )).singleWhere((item) => item.id == 81);
      expect(original.name, '큰 수건');
      expect(original.quantity, 5);
      expect(original.memo, '새 메모');
      expect(original.departureChecked, isFalse);
      expect(original.returnChecked, isTrue);
    },
  );

  test('discovery holds the shared departure verdict editing guard', () async {
    final review = await ready();
    final receipt = await coordinator.applyDiscovery(
      review,
      review.defaultChoices,
    );
    final result = coordinator
        .overview(41, ChecklistStage.departure)!
        .results[receipt.itemIds[AnalysisKind.waterBottle]]!;
    response = Completer<AnalysisResponse>();
    final work = coordinator.startDiscovery(41);
    for (var i = 0; i < 100 && gateway.inputs.length < 2; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await expectLater(
      coordinator.setVerdict(
        41,
        ChecklistStage.departure,
        result,
        AnalysisVerdict.uncertain,
      ),
      throwsA(
        isA<AnalysisFailure>().having(
          (failure) => failure.code,
          'code',
          'BUSY',
        ),
      ),
    );
    await coordinator.cancelForTrip(41);
    response.complete(findings());
    expect(await work, isFalse);
  });

  test(
    'disposed initialization never interrupts a newer same-owner discovery',
    () async {
      coordinator.dispose();
      final waiting = Completer<void>();
      store.beforeInterrupt = waiting;
      final oldSession = create();
      oldSession.dispose();
      store.beforeInterrupt = null;
      coordinator = create();
      final work = coordinator.startDiscovery(41);
      await sent();
      waiting.complete();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      response.complete(findings());
      expect(await work, isTrue);
      expect(coordinator.discovery(41)!.state, DiscoveryState.ready);
    },
  );

  test('new request invalidates a completed review handle even when it later fails', () async {
    final review = await ready();
    gateway.handler = () =>
        Future.error(const AnalysisFailure('NETWORK_ERROR'));
    expect(await coordinator.startDiscovery(41), isFalse);
    await expectLater(
      coordinator.applyDiscovery(review, review.defaultChoices),
      stale,
    );
    expect((await coordinator.prepareDiscovery(41))!.batch.id, review.batch.id);
  });

  test(
    'lost apply acknowledgment preserves handle for identical receipt retry',
    () async {
      final review = await ready();
      store.loseApplyAck = true;
      await expectLater(
        coordinator.applyDiscovery(review, review.defaultChoices),
        throwsA(isA<StateError>()),
      );
      final receipt = await coordinator.applyDiscovery(
        review,
        review.defaultChoices,
      );
      expect(receipt.itemIds.keys, [AnalysisKind.waterBottle]);
      expect(await repository.listItems('alice', 41), hasLength(4));
      expect(gateway.inputs, hasLength(1));
    },
  );

  test(
    'apply is guarded inside transaction and duplicate submit is blocked',
    () async {
      final review = await ready();
      store.beforeApply = Completer<void>();
      final applying = coordinator.applyDiscovery(
        review,
        review.defaultChoices,
      );
      expect(coordinator.writing, isTrue);
      await expectLater(
        coordinator.applyDiscovery(review, review.defaultChoices),
        throwsA(
          isA<AnalysisFailure>().having(
            (failure) => failure.code,
            'code',
            'BUSY',
          ),
        ),
      );
      await coordinator.cancelForTrip(41);
      store.beforeApply!.complete();
      await expectLater(applying, throwsA(isA<AnalysisFailure>()));
      expect(await repository.listItems('alice', 41), hasLength(3));
    },
  );

  test('late successful apply does not notify or return receipt after session disposal', () async {
    final review = await ready();
    store.afterApply = Completer<void>();
    final applying = coordinator.applyDiscovery(review, review.defaultChoices);
    for (
      var i = 0;
      i < 100 && (await repository.listItems('alice', 41)).length == 3;
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    coordinator.dispose();
    store.afterApply!.complete();
    await expectLater(applying, stale);
    expect(await repository.listItems('alice', 41), hasLength(4));
  });

  test(
    'photo refresh cancels discovery before a delayed response is adopted',
    () async {
      final work = coordinator.startDiscovery(41);
      await sent();
      await db.update('stage_photos', {
        'photo_id': 'e' * 48,
      }, where: "stage='departure'");
      await coordinator.refreshTrip(41);
      expect(coordinator.busy, isFalse);
      response.complete(findings());
      expect(await work, isFalse);
      expect(await coordinator.prepareDiscovery(41), isNull);
    },
  );

  test(
    'timeout never adopts its eventual result or reruns the gateway',
    () async {
      coordinator.dispose();
      coordinator = create(timeout: const Duration(milliseconds: 50));
      expect(await coordinator.startDiscovery(41), isFalse);
      response.complete(findings());
      await Future<void>.delayed(Duration.zero);
      expect(coordinator.canRetryDiscoverySave(41), isFalse);
      expect(await coordinator.prepareDiscovery(41), isNull);
      expect(coordinator.discoveryErrorFor(41), contains('시간'));
      expect(gateway.inputs, hasLength(1));
    },
  );

  test(
    'disposal during image preparation prevents sending another session photo',
    () async {
      images.stalled = Completer<Uint8List>();
      final work = coordinator.startDiscovery(41);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      coordinator.dispose();
      images.stalled!.complete(Uint8List.fromList([1]));
      expect(await work, isFalse);
      expect(gateway.inputs, isEmpty);
    },
  );

  test(
    'restart interrupts pending discovery without automatic generation',
    () async {
      await repository.beginDiscovery('alice', 41, 'synthetic-pending');
      coordinator.dispose();
      coordinator = create();
      await coordinator.load(41, ChecklistStage.departure);
      expect(
        (await db.query('departure_discovery_batches')).single['state'],
        'interrupted',
      );
      expect(gateway.inputs, isEmpty);
    },
  );
}
