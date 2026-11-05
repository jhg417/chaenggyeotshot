import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_models.dart';

void main() {
  setUpAll(sqfliteFfiInit);
  late SqliteTripRepository repo;
  late int trip;
  setUp(() async {
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    trip = (await repo.createTrip('a', '여행')).id;
  });
  tearDown(() async => repo.close());
  StagePhoto photo(String id) => StagePhoto(
    id: id * 48,
    ownerId: 'a',
    tripId: trip,
    stage: ChecklistStage.departure,
    source: PhotoSource.gallery,
    addedAtUtcMs: 1,
    utcOffsetMinutes: 540,
    info: const PhotoImageInfo(
      mimeType: 'image/png',
      byteLength: 10,
      width: 2,
      height: 2,
    ),
  );
  test(
    'ordered publish, explicit empty, receipt retry never republishes old set',
    () async {
      final legacy = await repo.getPhotoSet(
        'a',
        trip,
        ChecklistStage.departure,
      );
      expect(legacy.isLegacy, isTrue);
      final first = await repo.publishPhotoSet(legacy, '1' * 48, [
        photo('a'),
        photo('b'),
      ], isCurrent: () => true);
      expect(first.photos.map((p) => p.id), ['a' * 48, 'b' * 48]);
      final second = await repo.publishPhotoSet(
        first,
        '2' * 48,
        [],
        isCurrent: () => true,
      );
      expect(second.isLegacy, isFalse);
      expect(second.photos, isEmpty);
      final retry = await repo.publishPhotoSet(legacy, '1' * 48, [
        photo('a'),
        photo('b'),
      ], isCurrent: () => true);
      expect(retry.setId, first.setId);
      expect(
        (await repo.getPhotoSet('a', trip, ChecklistStage.departure)).setId,
        second.setId,
      );
      await expectLater(
        repo.getPhotoSet('b', trip, ChecklistStage.departure),
        throwsA(isA<TripAccessException>()),
      );
      await expectLater(
        repo.publishPhotoSet(second, '3' * 48, [
          photo('a'),
        ], isCurrent: () => false),
        throwsA(isA<AnalysisFailure>()),
      );
    },
  );
  test('comparison original override failure retention and late snapshot rejection', () async {
    final item = await repo.addItem('a', trip, '수건', 2, '');
    await repo.setAnalysisKind('a', trip, item.id, AnalysisKind.towel);
    final initial = await repo.getPhotoSet('a', trip, ChecklistStage.departure);
    final set = await repo.publishPhotoSet(initial, '1' * 48, [
      photo('a'),
      photo('b'),
    ], isCurrent: () => true);
    final request = await repo.beginBundleAnalysis(
      'a',
      trip,
      ChecklistStage.departure,
      'r1',
      BundlePurpose.comparison,
    );
    final response = BundleAnalysisResponse({
      'P1': {
        AnalysisKind.towel: const AnalysisFinding(AnalysisVerdict.seen, '형태'),
      },
      'P2': {
        AnalysisKind.towel: const AnalysisFinding(
          AnalysisVerdict.notSeen,
          '없음',
        ),
      },
    });
    await repo.publishBundleAnalysis(request, response, isCurrent: () => true);
    var result = (await repo.getBundleAnalysis(
      'a',
      trip,
      ChecklistStage.departure,
    )).results[item.id]!;
    expect(result.original, AnalysisVerdict.seen);
    expect(result.findings.length, 2);
    await repo.setBundleVerdict(
      'a',
      trip,
      ChecklistStage.departure,
      result,
      AnalysisVerdict.uncertain,
      isCurrent: () => true,
    );
    final failing = await repo.beginBundleAnalysis(
      'a',
      trip,
      ChecklistStage.departure,
      'r2',
      BundlePurpose.comparison,
    );
    await repo.finishBundleAnalysis(
      'a',
      failing.requestId,
      AnalysisRunState.failed,
    );
    result = (await repo.getBundleAnalysis(
      'a',
      trip,
      ChecklistStage.departure,
    )).results[item.id]!;
    expect(result.override, AnalysisVerdict.uncertain);
    expect((await repo.listItems('a', trip)).single.departureChecked, isFalse);
    final late = await repo.beginBundleAnalysis(
      'a',
      trip,
      ChecklistStage.departure,
      'r3',
      BundlePurpose.comparison,
    );
    await repo.publishPhotoSet(set, '2' * 48, [
      photo('b'),
      photo('a'),
    ], isCurrent: () => true);
    await expectLater(
      repo.publishBundleAnalysis(late, response, isCurrent: () => true),
      throwsA(isA<AnalysisFailure>()),
    );
    expect(
      (await repo.getBundleAnalysis(
        'a',
        trip,
        ChecklistStage.departure,
      )).results,
      isEmpty,
    );
  });
  test(
    'legacy unchanged edit is a no-op and its receipt survives later empty set',
    () async {
      final p = photo('a');
      final pending = PendingPhotoRequest(
        token: p.id,
        ownerId: 'a',
        tripId: trip,
        stage: p.stage,
        source: p.source,
        startedAtUtcMs: 1,
      );
      await repo.beginPhotoRequest(pending);
      await repo.commitPhoto(pending, p);
      final original = await repo.getPhotoSet('a', trip, p.stage);
      final noop = await repo.publishPhotoSet(original, '1' * 48, [
        p,
      ], isCurrent: () => true);
      expect(noop.isLegacy, isTrue);
      expect((await repo.getPhoto('a', trip, p.stage))!.id, p.id);
      final empty = await repo.publishPhotoSet(
        original,
        '2' * 48,
        [],
        isCurrent: () => true,
      );
      expect(empty.setId, isNotNull);
      expect(await repo.getPhoto('a', trip, p.stage), isNull);
      final retry = await repo.publishPhotoSet(original, '1' * 48, [
        p,
      ], isCurrent: () => true);
      expect(retry.isLegacy, isTrue);
      expect((await repo.getPhotoSet('a', trip, p.stage)).setId, empty.setId);
      await expectLater(
        repo.publishPhotoSet(original, '1' * 48, [], isCurrent: () => true),
        throwsA(isA<AnalysisFailure>()),
      );
      expect(await repo.protectedPhotoIds(), isEmpty);
    },
  );
  test('pending edit persists manifests, denies competing UID and protects all current candidates', () async {
    final original = await repo.getPhotoSet(
      'a',
      trip,
      ChecklistStage.departure,
    );
    final request = PendingPhotoSetRequest(
      expected: original,
      editKey: '1' * 48,
      startedAtUtcMs: 10,
      state: PendingPhotoSetState.awaitingPicker,
      launchToken: '2' * 48,
      photos: [photo('a')],
    );
    await repo.savePendingPhotoSetRequest(request, isCurrent: () => true);
    final saved = (await repo.getPendingPhotoSetRequest())!;
    expect(saved.photos.single.id, 'a' * 48);
    expect(saved.launchToken, '2' * 48);
    expect(await repo.protectedPhotoIds(), contains('a' * 48));
    final otherTrip = (await repo.createTrip('b', '다른 여행')).id;
    final other = await repo.getPhotoSet(
      'b',
      otherTrip,
      ChecklistStage.departure,
    );
    await expectLater(
      repo.savePendingPhotoSetRequest(
        PendingPhotoSetRequest(
          expected: other,
          editKey: '3' * 48,
          startedAtUtcMs: 10,
          state: PendingPhotoSetState.editing,
          photos: [],
        ),
        isCurrent: () => true,
      ),
      throwsA(isA<AnalysisFailure>()),
    );
    await expectLater(
      repo.cancelPendingPhotoSetRequest('b', '1' * 48),
      throwsA(isA<TripAccessException>()),
    );
    await repo.cancelPendingPhotoSetRequest('a', '1' * 48);
    expect(await repo.getPendingPhotoSetRequest(), isNull);
  });
  test('bundle discovery requires confirmed quantity, atomic duplicate consent, and receipt never resurrects', () async {
    final original = await repo.getPhotoSet(
      'a',
      trip,
      ChecklistStage.departure,
    );
    await repo.publishPhotoSet(original, '1' * 48, [
      photo('a'),
    ], isCurrent: () => true);
    final request = await repo.beginBundleAnalysis(
      'a',
      trip,
      ChecklistStage.departure,
      'discovery',
      BundlePurpose.discovery,
    );
    final response = BundleAnalysisResponse({
      'P1': {
        for (final kind in AnalysisKind.values)
          kind: const AnalysisFinding(AnalysisVerdict.seen, '형태'),
      },
    });
    await repo.publishBundleAnalysis(request, response, isCurrent: () => true);
    final review = (await repo.getBundleDiscoveryReview('a', trip))!;
    await expectLater(
      repo.applyBundleDiscovery(review, [
        const BundleDiscoveryChoice(
          kind: AnalysisKind.towel,
          name: '수건',
          quantity: 3,
          quantityConfirmed: false,
        ),
      ], isCurrent: () => true),
      throwsA(isA<AnalysisFailure>()),
    );
    final choices = [
      const BundleDiscoveryChoice(
        kind: AnalysisKind.towel,
        name: '수건',
        quantity: 3,
        quantityConfirmed: true,
      ),
    ];
    final receipt = await repo.applyBundleDiscovery(
      review,
      choices,
      isCurrent: () => true,
    );
    final id = receipt.itemIds[AnalysisKind.towel]!;
    final item = (await repo.listItems('a', trip)).single;
    expect(item.quantity, 3);
    expect(item.returnTarget, isTrue);
    expect(item.departureChecked, isFalse);
    expect(item.returnChecked, isFalse);
    expect(item.isReturnOnly, isFalse);
    final result = (await repo.getBundleAnalysis(
      'a',
      trip,
      ChecklistStage.departure,
    )).results[id]!;
    expect(result.purpose, BundlePurpose.discovery);
    expect(result.analysisId, request.id);
    await repo.deleteItem('a', trip, id);
    final current = await repo.getPhotoSet('a', trip, ChecklistStage.departure);
    await repo.publishPhotoSet(current, '2' * 48, [], isCurrent: () => true);
    final retry = await repo.applyBundleDiscovery(
      review,
      choices,
      isCurrent: () => true,
    );
    expect(retry.itemIds, receipt.itemIds);
    expect(await repo.listItems('a', trip), isEmpty);
  });
  test('comparison takes priority over multiple actual discovery origins within the same set', () async {
    await repo.publishPhotoSet(
      await repo.getPhotoSet('a', trip, ChecklistStage.departure),
      '1' * 48,
      [photo('a'), photo('b'), photo('c')],
      isCurrent: () => true,
    );
    Future<BundleAnalysisRequest> discover(
      String key,
      AnalysisKind kind,
    ) async {
      final request = await repo.beginBundleAnalysis(
        'a',
        trip,
        ChecklistStage.departure,
        key,
        BundlePurpose.discovery,
      );
      await repo.publishBundleAnalysis(
        request,
        BundleAnalysisResponse({
          for (final slot in ['P1', 'P2', 'P3'])
            slot: {
              for (final k in AnalysisKind.values)
                k: const AnalysisFinding(AnalysisVerdict.seen, '종류'),
            },
        }),
        isCurrent: () => true,
      );
      await repo.applyBundleDiscovery(
        (await repo.getBundleDiscoveryReview('a', trip))!,
        [BundleDiscoveryChoice(kind: kind, name: key, quantityConfirmed: true)],
        isCurrent: () => true,
      );
      return request;
    }

    final first = await discover('d1', AnalysisKind.towel);
    final second = await discover('d2', AnalysisKind.charger);
    var overview = await repo.getBundleAnalysis(
      'a',
      trip,
      ChecklistStage.departure,
    );
    expect(
      overview.results.values.map((r) => r.analysisId),
      containsAll([first.id, second.id]),
    );
    final compared = await repo.beginBundleAnalysis(
      'a',
      trip,
      ChecklistStage.departure,
      'compare',
      BundlePurpose.comparison,
    );
    await repo.publishBundleAnalysis(
      compared,
      BundleAnalysisResponse({
        for (final slot in ['P1', 'P2', 'P3'])
          slot: {
            for (final k in compared.kinds)
              k: const AnalysisFinding(AnalysisVerdict.uncertain, '가림'),
          },
      }),
      isCurrent: () => true,
    );
    final third = await discover('d3', AnalysisKind.waterBottle);
    overview = await repo.getBundleAnalysis(
      'a',
      trip,
      ChecklistStage.departure,
    );
    expect(
      overview.results.values
          .where((r) => r.purpose == BundlePurpose.comparison)
          .length,
      2,
    );
    expect(
      overview.results.values
          .where((r) => r.purpose == BundlePurpose.discovery)
          .single
          .analysisId,
      third.id,
    );
    expect(overview.results.values.expand((r) => r.findings).length, 9);
  });

  test(
    'forged request kind snapshot cannot publish unrequested raw results',
    () async {
      await repo.setAnalysisKind(
        'a',
        trip,
        (await repo.addItem('a', trip, '수건', 1, '')).id,
        AnalysisKind.towel,
      );
      await repo.publishPhotoSet(
        await repo.getPhotoSet('a', trip, ChecklistStage.departure),
        '1' * 48,
        [photo('a')],
        isCurrent: () => true,
      );
      final real = await repo.beginBundleAnalysis(
        'a',
        trip,
        ChecklistStage.departure,
        'snapshot',
        BundlePurpose.comparison,
      );
      final forged = BundleAnalysisRequest(
        id: real.id,
        set: real.set,
        requestId: real.requestId,
        inputKey: real.inputKey,
        purpose: real.purpose,
        mappings: real.mappings,
        kinds: [AnalysisKind.towel, AnalysisKind.charger],
      );
      await expectLater(
        repo.publishBundleAnalysis(
          forged,
          BundleAnalysisResponse({
            'P1': {
              AnalysisKind.towel: const AnalysisFinding(
                AnalysisVerdict.seen,
                '수건',
              ),
              AnalysisKind.charger: const AnalysisFinding(
                AnalysisVerdict.seen,
                '충전기',
              ),
            },
          }),
          isCurrent: () => true,
        ),
        throwsA(isA<AnalysisFailure>()),
      );
    },
  );
  test(
    'new conflicts cannot reuse previous duplicate consent without re-review',
    () async {
      final item = await repo.addItem('a', trip, '원래 물품', 1, '');
      await repo.publishPhotoSet(
        await repo.getPhotoSet('a', trip, ChecklistStage.departure),
        '1' * 48,
        [photo('a')],
        isCurrent: () => true,
      );
      final req = await repo.beginBundleAnalysis(
        'a',
        trip,
        ChecklistStage.departure,
        'conflict',
        BundlePurpose.discovery,
      );
      await repo.publishBundleAnalysis(
        req,
        BundleAnalysisResponse({
          'P1': {
            for (final k in AnalysisKind.values)
              k: const AnalysisFinding(AnalysisVerdict.seen, '종류'),
          },
        }),
        isCurrent: () => true,
      );
      final review = (await repo.getBundleDiscoveryReview('a', trip))!;
      await repo.updateItem('a', trip, item.id, '수건', 1, '');
      await expectLater(
        repo.applyBundleDiscovery(review, [
          const BundleDiscoveryChoice(
            kind: AnalysisKind.towel,
            name: '수건',
            quantityConfirmed: true,
            allowDuplicate: true,
          ),
        ], isCurrent: () => true),
        throwsA(isA<AnalysisFailure>()),
      );
      expect((await repo.listItems('a', trip)).length, 1);
    },
  );
  test('end guards roll back photo publication journal and analysis with SDK-free retry', () async {
    final original = await repo.getPhotoSet(
      'a',
      trip,
      ChecklistStage.departure,
    );
    var checks = 0;
    await expectLater(
      repo.publishPhotoSet(original, '1' * 48, [
        photo('a'),
      ], isCurrent: () => ++checks == 1),
      throwsA(isA<AnalysisFailure>()),
    );
    expect(
      (await repo.getPhotoSet('a', trip, ChecklistStage.departure)).isLegacy,
      isTrue,
    );
    checks = 0;
    await expectLater(
      repo.savePendingPhotoSetRequest(
        PendingPhotoSetRequest(
          expected: original,
          editKey: '2' * 48,
          startedAtUtcMs: 1,
          state: PendingPhotoSetState.editing,
          photos: [photo('a')],
        ),
        isCurrent: () => ++checks == 1,
      ),
      throwsA(isA<AnalysisFailure>()),
    );
    expect(await repo.getPendingPhotoSetRequest(), isNull);
    await repo.publishPhotoSet(original, '1' * 48, [
      photo('a'),
    ], isCurrent: () => true);
    await repo.setAnalysisKind(
      'a',
      trip,
      (await repo.addItem('a', trip, '수건', 1, '')).id,
      AnalysisKind.towel,
    );
    final request = await repo.beginBundleAnalysis(
      'a',
      trip,
      ChecklistStage.departure,
      'guarded',
      BundlePurpose.comparison,
    );
    final response = BundleAnalysisResponse({
      'P1': {
        AnalysisKind.towel: const AnalysisFinding(AnalysisVerdict.seen, '형태'),
      },
    });
    checks = 0;
    await expectLater(
      repo.publishBundleAnalysis(
        request,
        response,
        isCurrent: () => ++checks == 1,
      ),
      throwsA(isA<AnalysisFailure>()),
    );
    expect(
      (await repo.getBundleAnalysis(
        'a',
        trip,
        ChecklistStage.departure,
      )).results,
      isEmpty,
    );
    await repo.publishBundleAnalysis(request, response, isCurrent: () => true);
    expect(
      (await repo.getBundleAnalysis(
        'a',
        trip,
        ChecklistStage.departure,
      )).results.length,
      1,
    );
  });
  test('publication rejects over-three duplicate ids and wrong UID while preserving checks', () async {
    final item = await repo.addItem('a', trip, '물품', 2, '');
    await repo.setDepartureChecked('a', trip, item.id, true);
    await repo.setReturnChecked('a', trip, item.id, true);
    final original = await repo.getPhotoSet(
      'a',
      trip,
      ChecklistStage.departure,
    );
    await expectLater(
      repo.publishPhotoSet(original, '1' * 48, [
        photo('a'),
        photo('b'),
        photo('c'),
        photo('d'),
      ], isCurrent: () => true),
      throwsA(isA<AnalysisFailure>()),
    );
    await expectLater(
      repo.publishPhotoSet(original, '1' * 48, [
        photo('a'),
        photo('a'),
      ], isCurrent: () => true),
      throwsA(isA<AnalysisFailure>()),
    );
    final other = StagePhoto(
      id: 'a' * 48,
      ownerId: 'b',
      tripId: trip,
      stage: ChecklistStage.departure,
      source: PhotoSource.gallery,
      addedAtUtcMs: 1,
      utcOffsetMinutes: 540,
      info: photo('a').info,
    );
    await expectLater(
      repo.publishPhotoSet(original, '1' * 48, [other], isCurrent: () => true),
      throwsA(isA<TripAccessException>()),
    );
    final saved = (await repo.listItems('a', trip)).single;
    expect(saved.departureChecked, isTrue);
    expect(saved.returnChecked, isTrue);
  });
  test('photo publish freezes caller list before async work and preserves receipt input', () async {
    final expected = await repo.getPhotoSet(
      'a',
      trip,
      ChecklistStage.departure,
    );
    final original = photo('a');
    final photos = [original];
    final publishing = repo.publishPhotoSet(
      expected,
      '1' * 48,
      photos,
      isCurrent: () => true,
    );
    photos[0] = StagePhoto(
      id: 'b' * 48,
      ownerId: 'b',
      tripId: trip,
      stage: ChecklistStage.departure,
      source: PhotoSource.gallery,
      addedAtUtcMs: 1,
      utcOffsetMinutes: 540,
      info: original.info,
    );
    final saved = await publishing;
    final current = await repo.getPhotoSet('a', trip, ChecklistStage.departure);
    expect(saved.photos.single.id, original.id);
    expect(saved.photos.single.ownerId, 'a');
    expect(current.photos.single.id, original.id);
    expect(current.photos.single.ownerId, 'a');
    final receipt = await repo.publishPhotoSet(expected, '1' * 48, [
      original,
    ], isCurrent: () => true);
    expect(receipt.photos.single.id, original.id);
    expect(receipt.photos.single.ownerId, 'a');
  });

  Future<BundleAnalysisRequest> readyDiscovery(String requestId) async {
    final current = await repo.getPhotoSet('a', trip, ChecklistStage.departure);
    if (current.isLegacy) {
      await repo.publishPhotoSet(current, '1' * 48, [
        photo('a'),
      ], isCurrent: () => true);
    }
    final request = await repo.beginBundleAnalysis(
      'a',
      trip,
      ChecklistStage.departure,
      requestId,
      BundlePurpose.discovery,
    );
    await repo.publishBundleAnalysis(
      request,
      BundleAnalysisResponse({
        'P1': {
          for (final kind in AnalysisKind.values)
            kind: const AnalysisFinding(AnalysisVerdict.seen, '사진에서 형태 확인'),
        },
      }),
      isCurrent: () => true,
    );
    return request;
  }

  test('fresh saved discovery review can add after unrelated manual CRUD without reanalysis', () async {
    await readyDiscovery('fresh-after-manual');
    final manual = await repo.addItem('a', trip, '여권', 3, '수동 확인');
    await repo.setDepartureChecked('a', trip, manual.id, true);
    final fresh = (await repo.getBundleDiscoveryReview('a', trip))!;
    final receipt = await repo.applyBundleDiscovery(fresh, [
      const BundleDiscoveryChoice(
        kind: AnalysisKind.towel,
        name: '수건',
        quantityConfirmed: true,
      ),
    ], isCurrent: () => true);
    final items = await repo.listItems('a', trip);
    expect(items.length, 2);
    expect(items.first.id, manual.id);
    expect(items.first.quantity, 3);
    expect(items.first.departureChecked, isTrue);
    expect(items.last.id, receipt.itemIds[AnalysisKind.towel]);
    expect(items.last.departureChecked, isFalse);
    expect(items.last.returnChecked, isFalse);
  });

  test(
    'fresh discovery duplicate consent recovers after a collision is added',
    () async {
      await readyDiscovery('fresh-after-collision');
      final before = (await repo.getBundleDiscoveryReview('a', trip))!;
      final manual = await repo.addItem('a', trip, '수건', 2, '직접 등록');
      await expectLater(
        repo.applyBundleDiscovery(before, [
          const BundleDiscoveryChoice(
            kind: AnalysisKind.towel,
            name: '수건',
            quantityConfirmed: true,
            allowDuplicate: true,
          ),
        ], isCurrent: () => true),
        throwsA(isA<AnalysisFailure>()),
      );
      final fresh = (await repo.getBundleDiscoveryReview('a', trip))!;
      await expectLater(
        repo.applyBundleDiscovery(fresh, [
          const BundleDiscoveryChoice(
            kind: AnalysisKind.towel,
            name: '수건',
            quantityConfirmed: true,
          ),
        ], isCurrent: () => true),
        throwsA(isA<AnalysisFailure>()),
      );
      final receipt = await repo.applyBundleDiscovery(fresh, [
        const BundleDiscoveryChoice(
          kind: AnalysisKind.towel,
          name: '수건',
          quantityConfirmed: true,
          allowDuplicate: true,
        ),
      ], isCurrent: () => true);
      expect(receipt.itemIds[AnalysisKind.towel], isNot(manual.id));
      expect((await repo.listItems('a', trip)).first.quantity, 2);
    },
  );

  test(
    'in-flight discovery publication still rejects changed original mappings',
    () async {
      final current = await repo.getPhotoSet(
        'a',
        trip,
        ChecklistStage.departure,
      );
      await repo.publishPhotoSet(current, '1' * 48, [
        photo('a'),
      ], isCurrent: () => true);
      final request = await repo.beginBundleAnalysis(
        'a',
        trip,
        ChecklistStage.departure,
        'pending-input',
        BundlePurpose.discovery,
      );
      await repo.addItem('a', trip, '여권', 1, '');
      await expectLater(
        repo.publishBundleAnalysis(
          request,
          BundleAnalysisResponse({
            'P1': {
              for (final kind in AnalysisKind.values)
                kind: const AnalysisFinding(AnalysisVerdict.seen, '형태'),
            },
          }),
          isCurrent: () => true,
        ),
        throwsA(isA<AnalysisFailure>()),
      );
      expect(await repo.getBundleDiscoveryReview('a', trip), isNull);
    },
  );
  test(
    'failed reanalysis keeps the latest successful unapplied discovery usable',
    () async {
      final first = await readyDiscovery('first-success');
      final next = await repo.beginBundleAnalysis(
        'a',
        trip,
        ChecklistStage.departure,
        'next-failed',
        BundlePurpose.discovery,
      );
      await repo.finishBundleAnalysis(
        'a',
        next.requestId,
        AnalysisRunState.failed,
        failureCode: 'NETWORK_ERROR',
      );
      final review = await repo.getBundleDiscoveryReview('a', trip);
      expect(review, isNotNull);
      expect(review!.request.id, first.id);
      await repo.applyBundleDiscovery(review, [
        const BundleDiscoveryChoice(
          kind: AnalysisKind.towel,
          name: '수건',
          quantityConfirmed: true,
        ),
      ], isCurrent: () => true);
      expect((await repo.listItems('a', trip)).single.name, '수건');
    },
  );
  test('pending discovery blocks prior candidates but cancellation restores review', () async {
    await readyDiscovery('before-pending');
    final prior = (await repo.getBundleDiscoveryReview('a', trip))!;
    final next = await repo.beginBundleAnalysis(
      'a',
      trip,
      ChecklistStage.departure,
      'pending-then-cancel',
      BundlePurpose.discovery,
    );
    expect(await repo.getBundleDiscoveryReview('a', trip), isNull);
    await expectLater(
      repo.applyBundleDiscovery(prior, [
        const BundleDiscoveryChoice(
          kind: AnalysisKind.towel,
          name: '수건',
          quantityConfirmed: true,
        ),
      ], isCurrent: () => true),
      throwsA(isA<AnalysisFailure>()),
    );
    await repo.finishBundleAnalysis(
      'a',
      next.requestId,
      AnalysisRunState.cancelled,
    );
    final restored = (await repo.getBundleDiscoveryReview('a', trip))!;
    await repo.applyBundleDiscovery(restored, [
      const BundleDiscoveryChoice(
        kind: AnalysisKind.towel,
        name: '수건',
        quantityConfirmed: true,
      ),
    ], isCurrent: () => true);
    expect((await repo.listItems('a', trip)).length, 1);
  });
  test('a newer applied discovery never revives an older unselected batch after failure', () async {
    await readyDiscovery('older-unapplied');
    final old = (await repo.getBundleDiscoveryReview('a', trip))!;
    await readyDiscovery('newer-success');
    await expectLater(
      repo.applyBundleDiscovery(old, [
        const BundleDiscoveryChoice(
          kind: AnalysisKind.towel,
          name: '수건',
          quantityConfirmed: true,
        ),
      ], isCurrent: () => true),
      throwsA(isA<AnalysisFailure>()),
    );
    final latest = (await repo.getBundleDiscoveryReview('a', trip))!;
    await repo.applyBundleDiscovery(latest, [
      const BundleDiscoveryChoice(
        kind: AnalysisKind.towel,
        name: '수건',
        quantityConfirmed: true,
      ),
    ], isCurrent: () => true);
    final next = await repo.beginBundleAnalysis(
      'a',
      trip,
      ChecklistStage.departure,
      'failed-after-applied',
      BundlePurpose.discovery,
    );
    await repo.finishBundleAnalysis(
      'a',
      next.requestId,
      AnalysisRunState.failed,
      failureCode: 'NETWORK_ERROR',
    );
    expect(await repo.getBundleDiscoveryReview('a', trip), isNull);
    expect((await repo.listItems('a', trip)).length, 1);
  });
}
