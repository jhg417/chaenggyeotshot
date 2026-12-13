import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/photos/photo_evidence_box.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_models.dart';
import 'package:chaenggyeotshot/features/open_items/open_models.dart';
import 'package:chaenggyeotshot/features/open_items/item_photo_marks.dart';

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
  StagePhoto photo(ChecklistStage s, [String id = 'a']) => StagePhoto(
    id: s == ChecklistStage.returning ? id * 47 + 'f' : id * 48,
    ownerId: 'a',
    tripId: trip,
    stage: s,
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
  Future<void> photos(ChecklistStage s, [String id = 'a']) async {
    final old = await repo.getPhotoSet('a', trip, s);
    await repo.publishPhotoSet(
      old,
      id * 47 + (s == ChecklistStage.returning ? 'e' : 'd'),
      [photo(s, id)],
      isCurrent: () => true,
    );
  }

  Future<int> item(
    String name, {
    String hint = '',
    bool returnOnly = false,
  }) async {
    final p = returnOnly
        ? await repo.addReturnItem('a', trip, name, 1, 'memo')
        : await repo.addItem('a', trip, name, 1, 'memo');
    await repo.saveOpenProfile('a', trip, p.id, name, hint: hint);
    return p.id;
  }

  OpenAnalysisResponse response(
    OpenRequest request, [
    AnalysisVerdict verdict = AnalysisVerdict.seen,
  ]) => OpenAnalysisResponse(
    purpose: BundlePurpose.comparison,
    photoFindings: {
      for (final slot in request.set.slots)
        slot: {
          for (final s in request.subjects)
            s.key: AnalysisFinding(verdict, '형태 확인'),
        },
    },
  );
  Future<OpenRequest> compare(
    String key,
    List<int> ids, {
    ChecklistStage stage = ChecklistStage.returning,
  }) async {
    final r = await repo.beginOpenAnalysis(
      'a',
      trip,
      stage,
      key,
      BundlePurpose.comparison,
      itemIds: ids,
    );
    await repo.publishOpenAnalysis(r, response(r), isCurrent: () => true);
    return r;
  }

  OpenAnalysisResponse discovery([List<String> names = const ['노트북']]) =>
      OpenAnalysisResponse(
        purpose: BundlePurpose.discovery,
        candidates: [
          for (var i = 0; i < names.length; i++)
            OpenCandidate(
              key: 'C${i + 1}',
              name: names[i],
              observations: {
                'P1': const AnalysisFinding(AnalysisVerdict.seen, '형태'),
              },
            ),
        ],
      );
  Future<OpenReview> review([List<String> names = const ['노트북']]) async {
    await photos(ChecklistStage.departure);
    final r = await repo.beginOpenAnalysis(
      'a',
      trip,
      ChecklistStage.departure,
      'discover',
      BundlePurpose.discovery,
    );
    await repo.publishOpenAnalysis(r, discovery(names), isCurrent: () => true);
    return (await repo.getOpenDiscoveryReview('a', trip))!;
  }

  test('manual list and reads create no implicit profile and profile has UID and bounds guards', () async {
    final p = await repo.addItem('a', trip, '수건', 1, '');
    expect(
      await repo.getOpenProfiles('a', trip, ChecklistStage.departure),
      isEmpty,
    );
    await expectLater(
      repo.saveOpenProfile('b', trip, p.id, '수건'),
      throwsA(isA<TripAccessException>()),
    );
    await expectLater(
      repo.saveOpenProfile('a', trip, p.id, '😀' * 81),
      throwsA(isA<AnalysisFailure>()),
    );
    await expectLater(
      repo.saveOpenProfile('a', trip, p.id, '수건', hint: 'x' * 161),
      throwsA(isA<AnalysisFailure>()),
    );
    await expectLater(
      repo.saveOpenProfile('a', trip, p.id, '수건', isCurrent: () => false),
      throwsA(isA<AnalysisFailure>()),
    );
    expect(
      await repo.getOpenProfiles('a', trip, ChecklistStage.departure),
      isEmpty,
    );
  });

  test('discovery keeps suggested category and photo evidence, stores confirmed category', () async {
    const stage = ChecklistStage.departure;
    final first = photo(stage),
        second = photo(stage, 'b'),
        third = photo(stage, 'c');
    final initial = await repo.getPhotoSet('a', trip, stage);
    final pair = await repo.publishPhotoSet(initial, '1' * 48, [
      first,
      second,
    ], isCurrent: () => true);
    final request = await repo.beginOpenAnalysis(
      'a',
      trip,
      ChecklistStage.departure,
      'with-location',
      BundlePurpose.discovery,
    );
    await repo.publishOpenAnalysis(
      request,
      OpenAnalysisResponse(
        purpose: BundlePurpose.discovery,
        candidates: [
          OpenCandidate(
            key: 'C1',
            name: '노트북',
            suggestedCategory: PackingCategory.electronics,
            observations: {
              'P1': AnalysisFinding(
                AnalysisVerdict.seen,
                '형태',
                box: PhotoEvidenceBox.fromJson([100, 200, 700, 900]),
              ),
              'P2': AnalysisFinding(
                AnalysisVerdict.seen,
                '다른 각도',
                box: PhotoEvidenceBox.fromJson([10, 20, 70, 90]),
              ),
            },
          ),
        ],
      ),
      isCurrent: () => true,
    );
    final stored = (await repo.getOpenDiscoveryReview('a', trip))!;
    expect(
      stored.response.candidates.single.suggestedCategory,
      PackingCategory.electronics,
    );
    expect(
      stored.response.candidates.single.observations['P1']!.box?.toJson(),
      [100, 200, 700, 900],
    );
    final selected = [
      const OpenChoice(
        candidateKey: 'C1',
        name: '노트북',
        quantityConfirmed: true,
        category: PackingCategory.other,
      ),
    ];
    final receipt = await repo.applyOpenDiscovery(
      stored,
      selected,
      isCurrent: () => true,
    );
    final saved = (await repo.listItems('a', trip)).single;
    expect(saved.category, PackingCategory.other);
    expect(saved.departureChecked, isFalse);
    expect(saved.returnChecked, isFalse);
    final retried = await repo.applyOpenDiscovery(
      stored,
      selected,
      isCurrent: () => true,
    );
    expect(retried.itemIds, receipt.itemIds);
    final current = await repo.getOpenAnalysis(
      'a',
      trip,
      ChecklistStage.departure,
    );
    expect(current.results[saved.id]?.findings.first.finding.box?.toJson(), [
      100,
      200,
      700,
      900,
    ]);
    List<MarkedItemPhoto> marks(OpenOverview view) => markedItemPhotos(
      overview: view,
      owner: 'a',
      tripId: trip,
      stage: stage,
      items: [saved],
      qualifiers: {},
    );
    final albums = marks(current);
    expect(albums.map((a) => a.photo.id), [first.id, second.id]);
    expect(albums.last.marks[saved.id]!.box!.toJson(), [10, 20, 70, 90]);
    expect(
      albums.first.marks[saved.id]!.color,
      albums.last.marks[saved.id]!.color,
    );
    expect(saved.quantity, 1);
    final three = await repo.publishPhotoSet(pair, '2' * 48, [
      first,
      second,
      third,
    ], isCurrent: () => true);
    final previous = await repo.getOpenAnalysis('a', trip, stage);
    expect(previous.results, isEmpty);
    expect(marks(previous).map((a) => a.photo.id), [first.id, second.id]);
    expect(marks(previous).every((a) => a.marks[saved.id]!.previous), isTrue);
    await repo.publishPhotoSet(three, '3' * 48, [
      third,
      first,
    ], isCurrent: () => true);
    final surviving = marks(await repo.getOpenAnalysis('a', trip, stage))
        .single;
    expect(surviving.photo.id, first.id);
    expect(surviving.number, 2);
    expect(surviving.marks[saved.id]!.box!.toJson(), [100, 200, 700, 900]);
    await repo.saveOpenProfile('a', trip, saved.id, '새 대조 이름');
    expect(marks(await repo.getOpenAnalysis('a', trip, stage)), isEmpty);
  });
  test('discovery applies all atomically quantity confirmation duplicate guard and idempotent receipt', () async {
    final v = await review(['노트북', '마우스']);
    await expectLater(
      repo.applyOpenDiscovery(v, [
        const OpenChoice(
          candidateKey: 'C1',
          name: '노트북',
          quantityConfirmed: true,
        ),
        const OpenChoice(
          candidateKey: 'C2',
          name: '마우스',
          quantityConfirmed: false,
        ),
      ], isCurrent: () => true),
      throwsA(isA<AnalysisFailure>()),
    );
    expect(await repo.listItems('a', trip), isEmpty);
    const choices = [
      OpenChoice(
        candidateKey: 'C1',
        name: '내 노트북',
        quantity: 2,
        quantityConfirmed: true,
      ),
      OpenChoice(candidateKey: 'C2', name: '마우스', quantityConfirmed: true),
    ];
    final first = await repo.applyOpenDiscovery(
      v,
      choices,
      isCurrent: () => true,
    );
    final again = await repo.applyOpenDiscovery(
      v,
      choices,
      isCurrent: () => true,
    );
    expect(again.itemIds, first.itemIds);
    expect((await repo.listItems('a', trip)).length, 2);
    expect(await repo.getOpenDiscoveryReview('a', trip), isNull);
    for (final p in await repo.listItems('a', trip)) {
      expect(p.departureChecked, false);
      expect(p.returnChecked, false);
      expect(p.returnTarget, true);
      expect(p.isReturnOnly, false);
    }
    final view = await repo.getOpenAnalysis(
      'a',
      trip,
      ChecklistStage.departure,
    );
    expect(view.results.length, 2);
    expect(view.results[first.itemIds['C1']]!.comparisonName, '내 노트북');
    await expectLater(
      repo.applyOpenDiscovery(v, [
        const OpenChoice(
          candidateKey: 'C1',
          name: '다른 입력',
          quantityConfirmed: true,
        ),
      ], isCurrent: () => true),
      throwsA(isA<AnalysisFailure>()),
    );
  });
  test('duplicate displayed or comparison names require explicit separate-add consent', () async {
    await repo.addItem('a', trip, '  LAPTOP ', 1, '');
    final v = await review(['laptop']);
    await expectLater(
      repo.applyOpenDiscovery(v, [
        const OpenChoice(
          candidateKey: 'C1',
          name: 'laptop',
          quantityConfirmed: true,
        ),
      ], isCurrent: () => true),
      throwsA(isA<AnalysisFailure>()),
    );
    expect((await repo.listItems('a', trip)).length, 1);
    await repo.applyOpenDiscovery(v, [
      const OpenChoice(
        candidateKey: 'C1',
        name: 'laptop',
        quantityConfirmed: true,
        allowDuplicate: true,
      ),
    ], isCurrent: () => true);
    expect((await repo.listItems('a', trip)).length, 2);
  });
  test('five existing items plus two confirmed candidates preserve fields, checks and evidence', () async {
    const stage = ChecklistStage.departure;
    final original = await repo.addCategorizedItem(
      'a',
      trip,
      '칫솔',
      3,
      '기존 메모',
      PackingCategory.toiletries,
      returnOnly: false,
    );
    await repo.setDepartureChecked('a', trip, original.id, true);
    for (final name in ['치약', '수건', '물병', '우산']) {
      await repo.addItem('a', trip, name, 1, '');
    }
    final before = await repo.listItems('a', trip);
    expect(before, hasLength(5));
    final pair = [photo(stage, 'b'), photo(stage, 'c')];
    await repo.publishPhotoSet(
      await repo.getPhotoSet('a', trip, stage),
      'e' * 48,
      pair,
      isCurrent: () => true,
    );
    final request = await repo.beginOpenAnalysis(
      'a',
      trip,
      stage,
      'review-audit',
      BundlePurpose.discovery,
    );
    final box = PhotoEvidenceBox.fromJson([100, 200, 600, 800]);
    const reason = '두 번째 사진의 물품';
    await repo.publishOpenAnalysis(
      request,
      OpenAnalysisResponse(
        purpose: BundlePurpose.discovery,
        candidates: [
          for (final (key, name) in [
            ('C1', '칫솔'),
            ('C2', '충전기'),
            ('C3', '보조배터리'),
          ])
            OpenCandidate(
              key: key,
              name: name,
              observations: {
                'P2': AnalysisFinding(AnalysisVerdict.seen, reason, box: box),
              },
            ),
        ],
      ),
      isCurrent: () => true,
    );
    final draft = (await repo.getOpenDiscoveryReview('a', trip))!;
    const newItem = OpenChoice(
      candidateKey: 'C2',
      name: '충전기',
      quantity: 2,
      memo: '별도 보관',
      category: PackingCategory.electronics,
      quantityConfirmed: true,
    );
    await expectLater(
      repo.applyOpenDiscovery(draft, [
        newItem,
        const OpenChoice(
          candidateKey: 'C1',
          name: '칫솔',
          quantityConfirmed: true,
        ),
      ], isCurrent: () => true),
      throwsA(
        isA<AnalysisFailure>().having((e) => e.code, 'code', 'DUPLICATE_ITEM'),
      ),
    );
    expect(await repo.listItems('a', trip), hasLength(5));
    final receipt = await repo.applyOpenDiscovery(draft, [
      const OpenChoice(
        candidateKey: 'C1',
        name: '칫솔',
        quantity: 4,
        memo: '여분',
        category: PackingCategory.toiletries,
        quantityConfirmed: true,
        allowDuplicate: true,
      ),
      newItem,
      const OpenChoice(
        candidateKey: 'C3',
        name: '보조배터리',
        selected: false,
        quantityConfirmed: false,
      ),
    ], isCurrent: () => true);
    expect(receipt.itemIds.keys, unorderedEquals(['C1', 'C2']));
    final after = {for (final p in await repo.listItems('a', trip)) p.id: p};
    expect(after, hasLength(7));
    Object values(PackingItem p) => (
      p.name,
      p.quantity,
      p.category,
      p.memo,
      p.departureChecked,
      p.returnChecked,
    );
    for (final original in before) {
      expect(values(after[original.id]!), values(original));
    }
    expect(values(after[receipt.itemIds['C1']]!), (
      '칫솔',
      4,
      PackingCategory.toiletries,
      '여분',
      false,
      false,
    ));
    expect(values(after[receipt.itemIds['C2']]!), (
      '충전기',
      2,
      PackingCategory.electronics,
      '별도 보관',
      false,
      false,
    ));
    expect(after.values.map((p) => p.name), isNot(contains('보조배터리')));
    final results = (await repo.getOpenAnalysis('a', trip, stage)).results;
    expect(results.keys, unorderedEquals(receipt.itemIds.values));
    for (final entry in receipt.itemIds.entries) {
      final result = results[entry.value]!;
      expect(result.subjectKey, entry.key);
      expect(result.original, AnalysisVerdict.seen);
      expect(
        result.analysisPhotos!.photos.map((p) => p.id),
        pair.map((p) => p.id),
      );
      expect(result.findings.single.slot, 'P2');
      expect(result.findings.single.finding.reason, reason);
      expect(result.findings.single.finding.box!.toJson(), box!.toJson());
    }
  });
  test('edited candidate duplicate names guarded in same batch', () async {
    final v = await review(['노트북', '마우스']);
    await expectLater(
      repo.applyOpenDiscovery(v, [
        const OpenChoice(
          candidateKey: 'C1',
          name: '동일',
          quantityConfirmed: true,
        ),
        const OpenChoice(
          candidateKey: 'C2',
          name: '동일',
          quantityConfirmed: true,
        ),
      ], isCurrent: () => true),
      throwsA(isA<AnalysisFailure>()),
    );
    expect(await repo.listItems('a', trip), isEmpty);
  });
  test(
    'partial comparison preserves outside selection original and override',
    () async {
      final a = await item('수건'), b = await item('우산');
      await photos(ChecklistStage.returning);
      await compare('one', [a, b]);
      var view = await repo.getOpenAnalysis(
        'a',
        trip,
        ChecklistStage.returning,
      );
      await repo.setOpenVerdict(
        'a',
        trip,
        ChecklistStage.returning,
        view.results[b]!,
        AnalysisVerdict.uncertain,
        isCurrent: () => true,
      );
      await compare('two', [a]);
      view = await repo.getOpenAnalysis('a', trip, ChecklistStage.returning);
      expect(view.results.length, 2);
      expect(
        view.results[a]!.analysisId,
        greaterThan(view.results[b]!.analysisId),
      );
      expect(view.results[b]!.override, AnalysisVerdict.uncertain);
      final fail = await repo.beginOpenAnalysis(
        'a',
        trip,
        ChecklistStage.returning,
        'fail',
        BundlePurpose.comparison,
        itemIds: [a],
      );
      await repo.finishOpenAnalysis(
        'a',
        fail.requestId,
        AnalysisRunState.failed,
      );
      expect(
        (await repo.getOpenAnalysis(
          'a',
          trip,
          ChecklistStage.returning,
        )).results[b]!.override,
        AnalysisVerdict.uncertain,
      );
    },
  );
  test('whole stage duplicate group caps selected subset and group changes stale untouched IDs permanently', () async {
    final a = await item('물병', hint: '검정'), b = await item('물병', hint: '흰색');
    await photos(ChecklistStage.returning);
    await compare('first', [a, b]);
    final c = await item('물병');
    var view = await repo.getOpenAnalysis('a', trip, ChecklistStage.returning);
    expect(view.results, isEmpty);
    expect(view.staleResults.keys, unorderedEquals([a, b]));
    await compare('subset', [a]);
    view = await repo.getOpenAnalysis('a', trip, ChecklistStage.returning);
    expect(view.results[a]!.original, AnalysisVerdict.uncertain);
    expect(view.results[a]!.indistinguishable, true);
    expect(view.staleResults.containsKey(b), true);
    await repo.deleteItem('a', trip, c);
    view = await repo.getOpenAnalysis('a', trip, ChecklistStage.returning);
    expect(view.results, isEmpty);
    expect(view.staleResults.length, 2);
    await compare('new', [a]);
    expect(
      (await repo.getOpenAnalysis(
        'a',
        trip,
        ChecklistStage.returning,
      )).results.keys,
      [a],
    );
  });
  test('target exclude include invalidates returning group only and never resurrects', () async {
    final a = await item('물병', hint: '검정'), b = await item('물병', hint: '흰색');
    await photos(ChecklistStage.departure);
    await photos(ChecklistStage.returning);
    await compare('dep', [a, b], stage: ChecklistStage.departure);
    await compare('ret', [a, b]);
    await repo.setReturnTarget('a', trip, b, false);
    expect(
      (await repo.getOpenAnalysis(
        'a',
        trip,
        ChecklistStage.departure,
      )).results.length,
      2,
    );
    expect(
      (await repo.getOpenAnalysis('a', trip, ChecklistStage.returning)).results,
      isEmpty,
    );
    await repo.setReturnTarget('a', trip, b, true);
    expect(
      (await repo.getOpenAnalysis('a', trip, ChecklistStage.returning)).results,
      isEmpty,
    );
  });
  test('display name quantity memo and checks do not invalidate profile or in-flight response', () async {
    final a = await item('수건');
    await photos(ChecklistStage.returning);
    final req = await repo.beginOpenAnalysis(
      'a',
      trip,
      ChecklistStage.returning,
      'first',
      BundlePurpose.comparison,
    );
    final old = (await repo.getOpenProfiles(
      'a',
      trip,
      ChecklistStage.returning,
    )).single;
    await repo.updateItem('a', trip, a, '별명', 3, '새 메모');
    await repo.setDepartureChecked('a', trip, a, true);
    await repo.setReturnChecked('a', trip, a, true);
    await repo.publishOpenAnalysis(req, response(req), isCurrent: () => true);
    final p = (await repo.getOpenProfiles(
      'a',
      trip,
      ChecklistStage.returning,
    )).single;
    expect(p.revision, old.revision);
    expect(p.returnContextRevision, old.returnContextRevision);
    expect(p.comparisonName, '수건');
    final value = (await repo.listItems('a', trip)).single;
    expect(value.departureChecked, true);
    expect(value.returnChecked, true);
  });
  test('late response rejected after full group outside selection changes, photo changes, latest request and UID guards', () async {
    final a = await item('물병', hint: '검정'), b = await item('물병', hint: '흰색');
    await photos(ChecklistStage.returning);
    final req = await repo.beginOpenAnalysis(
      'a',
      trip,
      ChecklistStage.returning,
      'one',
      BundlePurpose.comparison,
      itemIds: [a],
    );
    await repo.saveOpenProfile('a', trip, b, '물병', hint: '파랑');
    await expectLater(
      repo.publishOpenAnalysis(req, response(req), isCurrent: () => true),
      throwsA(isA<AnalysisFailure>()),
    );
    final next = await repo.beginOpenAnalysis(
      'a',
      trip,
      ChecklistStage.returning,
      'two',
      BundlePurpose.comparison,
      itemIds: [a],
    );
    await expectLater(
      repo.publishOpenAnalysis(next, response(next), isCurrent: () => false),
      throwsA(isA<AnalysisFailure>()),
    );
    await photos(ChecklistStage.returning, 'b');
    await expectLater(
      repo.publishOpenAnalysis(next, response(next), isCurrent: () => true),
      throwsA(isA<AnalysisFailure>()),
    );
    await expectLater(
      repo.getOpenAnalysis('b', trip, ChecklistStage.returning),
      throwsA(isA<TripAccessException>()),
    );
  });
  test('consent freezes whole stage profiles and photo context', () async {
    final a = await item('물병');
    await photos(ChecklistStage.returning);
    final v = await repo.getOpenAnalysis('a', trip, ChecklistStage.returning);
    await repo.saveOpenProfile('a', trip, a, '새 물병');
    await expectLater(
      repo.beginOpenAnalysis(
        'a',
        trip,
        ChecklistStage.returning,
        'consent',
        BundlePurpose.comparison,
        itemIds: [a],
        expectedProfiles: v.profiles,
        expectedPhotoContextKey: v.set.contextKey,
      ),
      throwsA(isA<AnalysisFailure>()),
    );
  });
  test(
    'evidence retains the analysis photo IDs and slots after reordering',
    () async {
      const stage = ChecklistStage.returning;
      final itemId = await item('수건');
      final first = photo(stage);
      final second = photo(stage, 'b');
      final initial = await repo.getPhotoSet('a', trip, stage);
      final set = await repo.publishPhotoSet(initial, 'c' * 48, [
        first,
        second,
      ], isCurrent: () => true);
      final request = await compare('original-order', [itemId]);
      await repo.publishPhotoSet(set, 'd' * 48, [
        second,
        first,
      ], isCurrent: () => true);
      final view = await repo.getOpenAnalysis('a', trip, stage);
      final result = view.staleResults[itemId]!;
      expect(view.results, isEmpty);
      expect(view.set.photos.map((photo) => photo.id), [second.id, first.id]);
      expect(result.analysisPhotos?.contextKey, request.set.contextKey);
      expect(result.analysisPhotos?.photos.map((photo) => photo.id), [
        first.id,
        second.id,
      ]);
      expect(result.findings.map((row) => (row.slot, row.photoId)), [
        ('P1', first.id),
        ('P2', second.id),
      ]);
    },
  );

  test('stale override and out-of-date override snapshot cannot overwrite newer modification', () async {
    final a = await item('수건');
    await photos(ChecklistStage.returning);
    await compare('first', [a]);
    final old = (await repo.getOpenAnalysis(
      'a',
      trip,
      ChecklistStage.returning,
    )).results[a]!;
    await repo.setOpenVerdict(
      'a',
      trip,
      ChecklistStage.returning,
      old,
      AnalysisVerdict.uncertain,
      isCurrent: () => true,
    );
    await expectLater(
      repo.setOpenVerdict(
        'a',
        trip,
        ChecklistStage.returning,
        old,
        AnalysisVerdict.notSeen,
        isCurrent: () => true,
      ),
      throwsA(isA<AnalysisFailure>()),
    );
    final updated = (await repo.getOpenAnalysis(
      'a',
      trip,
      ChecklistStage.returning,
    )).results[a]!;
    await repo.saveOpenProfile('a', trip, a, '큰 수건');
    await expectLater(
      repo.setOpenVerdict(
        'a',
        trip,
        ChecklistStage.returning,
        updated,
        null,
        isCurrent: () => true,
      ),
      throwsA(isA<AnalysisFailure>()),
    );
    expect(
      (await repo.getOpenAnalysis(
        'a',
        trip,
        ChecklistStage.returning,
      )).staleResults[a]!.override,
      AnalysisVerdict.uncertain,
    );
  });
  test(
    'explicit empty bundle prevents legacy single-photo adapter resurrection',
    () async {
      final a = await item('수건');
      final p = photo(ChecklistStage.departure);
      final pending = PendingPhotoRequest(
        ownerId: 'a',
        tripId: trip,
        stage: ChecklistStage.departure,
        token: 'a' * 48,
        source: PhotoSource.gallery,
        startedAtUtcMs: 1,
      );
      await repo.beginPhotoRequest(pending);
      await repo.commitPhoto(pending, p);
      final request = await repo.beginOpenAnalysis(
        'a',
        trip,
        ChecklistStage.departure,
        'single',
        BundlePurpose.comparison,
        itemIds: [a],
      );
      expect(request.set.isLegacy, true);
      await repo.publishOpenAnalysis(
        request,
        response(request),
        isCurrent: () => true,
      );
      expect(
        (await repo.getOpenAnalysis(
          'a',
          trip,
          ChecklistStage.departure,
        )).results[a]!.findings.single.photoId,
        p.id,
      );
      await repo.publishPhotoSet(
        request.set,
        'c' * 48,
        [],
        isCurrent: () => true,
      );
      await expectLater(
        repo.beginOpenAnalysis(
          'a',
          trip,
          ChecklistStage.departure,
          'empty',
          BundlePurpose.comparison,
          itemIds: [a],
        ),
        throwsA(isA<AnalysisFailure>()),
      );
      expect(
        (await repo.getOpenAnalysis(
          'a',
          trip,
          ChecklistStage.departure,
        )).results,
        isEmpty,
      );
    },
  );
  test('comparison max20 only, manual list remains unlimited', () async {
    final ids = <int>[];
    for (var i = 0; i < 21; i++) {
      ids.add(await item('항목$i'));
    }
    await photos(ChecklistStage.returning);
    await expectLater(
      repo.beginOpenAnalysis(
        'a',
        trip,
        ChecklistStage.returning,
        'too-many',
        BundlePurpose.comparison,
      ),
      throwsA(isA<AnalysisFailure>()),
    );
    await compare('subset', ids.take(20).toList());
    expect((await repo.listItems('a', trip)).length, 21);
    expect(
      (await repo.getOpenAnalysis(
        'a',
        trip,
        ChecklistStage.returning,
      )).results.length,
      20,
    );
  });
  test(
    'return-only context edits do not invalidate departure consent',
    () async {
      final a = await item('수건');
      await photos(ChecklistStage.departure);
      final before = await repo.getOpenAnalysis(
        'a',
        trip,
        ChecklistStage.departure,
      );
      await repo.setReturnTarget('a', trip, a, false);
      final req = await repo.beginOpenAnalysis(
        'a',
        trip,
        ChecklistStage.departure,
        'dep-consent',
        BundlePurpose.comparison,
        itemIds: [a],
        expectedProfiles: before.profiles,
        expectedPhotoContextKey: before.set.contextKey,
      );
      await repo.publishOpenAnalysis(req, response(req), isCurrent: () => true);
      expect(
        (await repo.getOpenAnalysis(
          'a',
          trip,
          ChecklistStage.departure,
        )).results.containsKey(a),
        true,
      );
    },
  );
  test('profile control characters rejected before database write', () async {
    final p = await repo.addItem('a', trip, '수건', 1, '');
    await expectLater(
      repo.saveOpenProfile('a', trip, p.id, 'bad\u0000name'),
      throwsA(isA<AnalysisFailure>()),
    );
    expect(
      await repo.getOpenProfiles('a', trip, ChecklistStage.departure),
      isEmpty,
    );
  });
  test(
    'forged request metadata and model rejected by persisted snapshot',
    () async {
      final a = await item('수건');
      await photos(ChecklistStage.returning);
      final req = await repo.beginOpenAnalysis(
        'a',
        trip,
        ChecklistStage.returning,
        'one',
        BundlePurpose.comparison,
        itemIds: [a],
      );
      final fake = OpenRequest(
        id: req.id,
        set: req.set,
        requestId: 'different',
        inputKey: req.inputKey,
        fullContextKey: req.fullContextKey,
        purpose: req.purpose,
        subjects: req.subjects,
        model: 'different-model',
      );
      await expectLater(
        repo.publishOpenAnalysis(fake, response(req), isCurrent: () => true),
        throwsA(isA<AnalysisFailure>()),
      );
      expect(
        (await repo.getOpenAnalysis(
          'a',
          trip,
          ChecklistStage.returning,
        )).results,
        isEmpty,
      );
    },
  );
  test('final current guard rolls back discovery whole batch and allows same-input retry', () async {
    final v = await review(['노트북', '마우스']);
    var guards = 0;
    const choices = [
      OpenChoice(candidateKey: 'C1', name: '노트북', quantityConfirmed: true),
      OpenChoice(candidateKey: 'C2', name: '마우스', quantityConfirmed: true),
    ];
    await expectLater(
      repo.applyOpenDiscovery(v, choices, isCurrent: () => ++guards == 1),
      throwsA(isA<AnalysisFailure>()),
    );
    expect(await repo.listItems('a', trip), isEmpty);
    expect(
      await repo.getOpenProfiles('a', trip, ChecklistStage.departure),
      isEmpty,
    );
    await repo.applyOpenDiscovery(v, choices, isCurrent: () => true);
    expect((await repo.listItems('a', trip)).length, 2);
  });
  test(
    'failed latest discovery keeps prior valid candidates applicable',
    () async {
      final original = await review();
      final failed = await repo.beginOpenAnalysis(
        'a',
        trip,
        ChecklistStage.departure,
        'failed-new',
        BundlePurpose.discovery,
      );
      await repo.finishOpenAnalysis(
        'a',
        failed.requestId,
        AnalysisRunState.failed,
      );
      final restored = await repo.getOpenDiscoveryReview('a', trip);
      expect(restored!.request.id, original.request.id);
      await repo.applyOpenDiscovery(restored, [
        const OpenChoice(
          candidateKey: 'C1',
          name: '노트북',
          quantityConfirmed: true,
        ),
      ], isCurrent: () => true);
      expect((await repo.listItems('a', trip)).length, 1);
    },
  );
  test(
    'explicit same-name discovery additions retain observed originals',
    () async {
      final v = await review(['물병', '다른 물병']);
      final receipt = await repo.applyOpenDiscovery(v, [
        const OpenChoice(
          candidateKey: 'C1',
          name: '물병',
          quantityConfirmed: true,
          allowDuplicate: true,
        ),
        const OpenChoice(
          candidateKey: 'C2',
          name: '물병',
          quantityConfirmed: true,
          allowDuplicate: true,
        ),
      ], isCurrent: () => true);
      final overview = await repo.getOpenAnalysis(
        'a',
        trip,
        ChecklistStage.departure,
      );
      for (final id in receipt.itemIds.values) {
        expect(overview.results[id]!.original, AnalysisVerdict.seen);
      }
    },
  );
}
