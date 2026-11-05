import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:chaenggyeotshot/features/storage/storage_failure.dart';

import 'package:chaenggyeotshot/features/analysis/analysis_coordinator.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_gateway.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_image.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_repository.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/analysis_fixture.dart';

class _Gateway implements AnalysisGateway {
  final requests = <AnalysisInput>[];
  Future<AnalysisResponse> Function()? handler;
  @override
  bool get configured => true;
  @override
  Future<AnalysisResponse> analyze(AnalysisInput input) async {
    requests.add(input);
    return handler!();
  }
}

class _Images implements AnalysisImageSource {
  Completer<Uint8List>? stalled;
  @override
  Future<Uint8List> prepare(StagePhoto photo) async =>
      stalled?.future ?? Uint8List.fromList([1, 2, 3]);
}

class _AckLossStore implements AnalysisRepository {
  _AckLossStore(this.inner);
  final AnalysisRepository inner;
  bool loseAcknowledgment = true;
  @override
  Future<AnalysisOverview> getAnalysis(
    String ownerId,
    int tripId,
    ChecklistStage stage,
  ) => inner.getAnalysis(ownerId, tripId, stage);
  @override
  Future<void> setAnalysisKind(
    String ownerId,
    int tripId,
    int itemId,
    AnalysisKind? kind,
  ) => inner.setAnalysisKind(ownerId, tripId, itemId, kind);
  @override
  Future<AnalysisRequest> beginAnalysis(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    String requestId,
  ) => inner.beginAnalysis(ownerId, tripId, stage, requestId);
  @override
  Future<void> publishAnalysis(
    AnalysisRequest request,
    AnalysisResponse response, {
    required bool Function() isCurrent,
  }) async {
    await inner.publishAnalysis(request, response, isCurrent: isCurrent);
    if (loseAcknowledgment) {
      loseAcknowledgment = false;
      throw StateError('Synthetic lost commit acknowledgment');
    }
  }

  @override
  Future<void> finishAnalysis(
    String ownerId,
    String requestId,
    AnalysisRunState state, {
    String? failureCode,
  }) =>
      inner.finishAnalysis(ownerId, requestId, state, failureCode: failureCode);
  @override
  Future<void> interruptAnalyses(String ownerId) =>
      inner.interruptAnalyses(ownerId);
  @override
  Future<void> setAnalysisVerdict(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    AnalysisItemResult expected,
    AnalysisVerdict? verdict,
  ) => inner.setAnalysisVerdict(ownerId, tripId, stage, expected, verdict);
}

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory dir;
  late SqliteTripRepository repo;
  late Database db;
  late _Gateway gateway;
  late _Images images;
  late AnalysisCoordinator coordinator;
  late Completer<AnalysisResponse> response;
  final seen = AnalysisResponse({
    AnalysisKind.toothbrush: const AnalysisFinding(
      AnalysisVerdict.seen,
      '칫솔이 보임',
    ),
  });
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('analysis-coordinator-');
    final file = '${dir.path}/test.db';
    await createAnalysisV5(file);
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: file,
    );
    db = await databaseFactoryFfi.openDatabase(file);
    await repo.setAnalysisKind('alice', 41, 81, AnalysisKind.toothbrush);
    gateway = _Gateway();
    images = _Images();
    response = Completer<AnalysisResponse>();
    gateway.handler = () => response.future;
    coordinator = AnalysisCoordinator(
      ownerId: 'alice',
      repository: repo,
      gateway: gateway,
      images: images,
    );
    await coordinator.load(41, ChecklistStage.departure);
  });
  tearDown(() async {
    coordinator.dispose();
    if (!response.isCompleted) response.complete(seen);
    await Future<void>.delayed(Duration.zero);
    await repo.close();
    await dir.delete(recursive: true);
  });
  Future<void> sent() async {
    for (var i = 0; i < 100 && gateway.requests.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(gateway.requests.length, 1);
  }

  test(
    'duplicate submit is blocked while manual writes stay available',
    () async {
      final work = coordinator.start(41, ChecklistStage.departure);
      await sent();
      expect(await coordinator.start(41, ChecklistStage.departure), isFalse);
      await repo.setDepartureChecked('alice', 41, 81, false);
      response.complete(seen);
      expect(await work, isTrue);
      expect(gateway.requests.single.kinds, [AnalysisKind.toothbrush]);
      expect(
        (await repo.listItems('alice', 41)).first.departureChecked,
        isFalse,
      );
      expect(
        coordinator
            .overview(41, ChecklistStage.departure)!
            .results[81]!
            .original,
        AnalysisVerdict.seen,
      );
    },
  );

  test(
    'cancelled response never publishes and no automatic request is made',
    () async {
      final work = coordinator.start(41, ChecklistStage.departure);
      await sent();
      await coordinator.cancelForTrip(41);
      response.complete(seen);
      expect(await work, isFalse);
      expect(
        (await repo.getAnalysis('alice', 41, ChecklistStage.departure)).results,
        isEmpty,
      );
      expect(gateway.requests.length, 1);
      expect(coordinator.busy, isFalse);
    },
  );

  test(
    'disposal during image preparation prevents sending another account photo',
    () async {
      images.stalled = Completer<Uint8List>();
      final work = coordinator.start(41, ChecklistStage.departure);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      coordinator.dispose();
      images.stalled!.complete(Uint8List.fromList([1]));
      expect(await work, isFalse);
      expect(gateway.requests, isEmpty);
    },
  );

  test(
    'valid response save failure retries SQLite without another SDK call',
    () async {
      await db.execute(
        "CREATE TRIGGER fail_result BEFORE UPDATE OF original_verdict ON ai_analysis_items BEGIN SELECT RAISE(ABORT,'test'); END",
      );
      final work = coordinator.start(41, ChecklistStage.departure);
      await sent();
      response.complete(seen);
      expect(await work, isFalse);
      expect(coordinator.canRetrySave(41, ChecklistStage.departure), isTrue);
      expect(repo.storageHealth.isPaused, isTrue);
      await expectLater(
        repo.getAnalysis('alice', 41, ChecklistStage.departure),
        throwsA(isA<StorageFailure>()),
      );
      expect(
        (await db.query('ai_analysis_items'))
            .every((row) => row['original_verdict'] == null),
        isTrue,
      );
      await db.execute('DROP TRIGGER fail_result');
      await repo.recheckStorage();
      expect(repo.storageHealth.isPaused, isTrue);
      await repo.resumeStorage();
      expect(
        (await repo.getAnalysis('alice', 41, ChecklistStage.departure)).results,
        isEmpty,
      );
      expect(await coordinator.retrySave(), isTrue);
      expect(gateway.requests.length, 1);
      expect(
        (await repo.getAnalysis(
          'alice',
          41,
          ChecklistStage.departure,
        )).results[81]!.original,
        AnalysisVerdict.seen,
      );
    },
  );

  test('lost commit acknowledgment retries one saved analysis without another SDK call', () async {
    coordinator.dispose();
    coordinator = AnalysisCoordinator(
      ownerId: 'alice',
      repository: _AckLossStore(repo),
      gateway: gateway,
      images: images,
    );
    response.complete(seen);
    expect(await coordinator.start(41, ChecklistStage.departure), isFalse);
    expect(
      (await repo.getAnalysis(
        'alice',
        41,
        ChecklistStage.departure,
      )).results[81]!.original,
      AnalysisVerdict.seen,
    );
    expect(coordinator.canRetrySave(41, ChecklistStage.departure), isTrue);
    expect(await coordinator.retrySave(), isTrue);
    expect(gateway.requests.length, 1);
    expect(
      (await db.rawQuery(
        "SELECT COUNT(*) AS total FROM ai_analyses WHERE state='succeeded'",
      )).single['total'],
      1,
    );
  });

  test('new photo and mapping changes reject a delayed response', () async {
    final work = coordinator.start(41, ChecklistStage.departure);
    await sent();
    await db.update('stage_photos', {
      'photo_id': 'e' * 48,
    }, where: "stage='departure'");
    response.complete(seen);
    expect(await work, isFalse);
    expect(coordinator.canRetrySave(41, ChecklistStage.departure), isFalse);
    expect(
      (await repo.getAnalysis('alice', 41, ChecklistStage.departure)).results,
      isEmpty,
    );
  });

  test(
    'timeout discards the later result and restart never calls the SDK',
    () async {
      coordinator.dispose();
      coordinator = AnalysisCoordinator(
        ownerId: 'alice',
        repository: repo,
        gateway: gateway,
        images: images,
        timeout: const Duration(milliseconds: 80),
      );
      final work = coordinator.start(41, ChecklistStage.departure);
      await sent();
      expect(await work, isFalse);
      response.complete(seen);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(
        (await repo.getAnalysis('alice', 41, ChecklistStage.departure)).results,
        isEmpty,
      );
      coordinator.dispose();
      coordinator = AnalysisCoordinator(
        ownerId: 'alice',
        repository: repo,
        gateway: gateway,
        images: images,
      );
      await coordinator.load(41, ChecklistStage.departure);
      expect(gateway.requests.length, 1);
      expect(coordinator.errorFor(41, ChecklistStage.departure), isNotNull);
    },
  );

  test('restart retains a sanitized failure reason instead of looking never analyzed', () async {
    gateway.handler = () => Future.error(const AnalysisFailure('RATE_LIMITED'));
    expect(await coordinator.start(41, ChecklistStage.departure), isFalse);
    coordinator.dispose();
    coordinator = AnalysisCoordinator(
      ownerId: 'alice',
      repository: repo,
      gateway: gateway,
      images: images,
    );
    await coordinator.load(41, ChecklistStage.departure);
    expect(coordinator.errorFor(41, ChecklistStage.departure), contains('한도'));
    expect(gateway.requests.length, 1);
  });
  test(
    'reanalysis failure retains saved override and independent return result',
    () async {
      response.complete(seen);
      expect(await coordinator.start(41, ChecklistStage.departure), isTrue);
      final original = coordinator
          .overview(41, ChecklistStage.departure)!
          .results[81]!;
      await coordinator.setVerdict(
        41,
        ChecklistStage.departure,
        original,
        AnalysisVerdict.uncertain,
      );
      gateway.handler = () =>
          Future.error(const AnalysisFailure('NETWORK_ERROR'));
      expect(await coordinator.start(41, ChecklistStage.departure), isFalse);
      expect(
        coordinator
            .overview(41, ChecklistStage.departure)!
            .results[81]!
            .effective,
        AnalysisVerdict.uncertain,
      );
      expect(
        (await repo.getAnalysis('alice', 41, ChecklistStage.returning)).results,
        isEmpty,
      );
    },
  );
}
