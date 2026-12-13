import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:chaenggyeotshot/features/analysis/analysis_coordinator.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_gateway.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_image.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_repository.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_widgets.dart';
import 'package:chaenggyeotshot/features/analysis/discovery_models.dart';
import 'package:chaenggyeotshot/features/analysis/discovery_repository.dart';
import 'package:chaenggyeotshot/features/analysis/discovery_widgets.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/analysis_fixture.dart';
import 'support/storage_test_operation.dart';

class _Repository implements AnalysisRepository, DepartureDiscoveryRepository {
  @override
  Future<void> interruptAnalyses(String ownerId) async {}
  @override
  Future<void> interruptDiscoveries(String ownerId) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Gateway implements AnalysisGateway {
  @override
  bool get configured => true;
  @override
  Future<AnalysisResponse> analyze(AnalysisInput input) async =>
      AnalysisResponse({});
}

class _Images implements AnalysisImageSource {
  @override
  Future<Uint8List> prepare(StagePhoto photo) async => Uint8List(0);
}

class _Coordinator extends AnalysisCoordinator {
  _Coordinator()
    : super(
        ownerId: 'test-owner',
        repository: _Repository(),
        gateway: _Gateway(),
        images: _Images(),
      );
  int starts = 0;
  int prepares = 0;
  int applies = 0;
  int cancels = 0;
  bool discoveryRunning = false;
  AnalysisOverview? savedOverview;
  @override
  bool discoveringFor(int tripId) => discoveryRunning;
  @override
  AnalysisOverview? overview(int tripId, ChecklistStage stage) => savedOverview;
  DiscoveryBatch? batch;
  @override
  Future<void> cancelForTrip(int tripId, {bool notify = true}) async {
    cancels++;
  }

  @override
  Future<bool> startDiscovery(int tripId) async {
    starts++;
    return false;
  }

  @override
  DiscoveryBatch? discovery(int tripId) => batch;
  @override
  Future<DiscoveryReview?> prepareDiscovery(int tripId) async {
    prepares++;
    return review();
  }

  @override
  Future<DiscoveryReceipt> applyDiscovery(
    DiscoveryReview review,
    List<DiscoveryChoice> choices,
  ) async {
    applies++;
    batch = null;
    notifyListeners();
    return DiscoveryReceipt(batchId: 1, itemIds: {AnalysisKind.towel: 9});
  }
}

Future<void> showSection(
  WidgetTester tester,
  AnalysisCoordinator analysis, {
  ChecklistStage stage = ChecklistStage.departure,
  Future<void> Function()? added,
}) => tester.pumpWidget(
  MaterialApp(
    theme: buildAppTheme(),
    home: Scaffold(
      body: SingleChildScrollView(
        child: AnimatedBuilder(
          animation: analysis,
          builder: (_, child) => AnalysisSection(
            analysis: analysis,
            tripId: 1,
            stage: stage,
            items: const [],
            enabled: true,
            onItemsAdded: added,
          ),
        ),
      ),
    ),
  ),
);

DiscoveryReview review({List<DiscoveryExistingItem> existing = const []}) =>
    DiscoveryReview(
      batch: DiscoveryBatch(
        request: const DiscoveryRequest(
          id: 1,
          ownerId: 'test-owner',
          tripId: 1,
          requestId: 'request',
          photo: StagePhoto(
            id: 'photo',
            ownerId: 'test-owner',
            tripId: 1,
            stage: ChecklistStage.departure,
            source: PhotoSource.gallery,
            addedAtUtcMs: 1000,
            utcOffsetMinutes: 540,
            info: PhotoImageInfo(
              mimeType: 'image/png',
              byteLength: 10,
              width: 1,
              height: 1,
            ),
          ),
        ),
        state: DiscoveryState.ready,
        findings: const {
          AnalysisKind.towel: AnalysisFinding(AnalysisVerdict.seen, '수건 모양'),
          AnalysisKind.toothbrush: AnalysisFinding(
            AnalysisVerdict.uncertain,
            '가려짐',
          ),
          AnalysisKind.waterBottle: AnalysisFinding(
            AnalysisVerdict.notSeen,
            '없음',
          ),
        },
        completedAtUtcMs: 2000,
      ),
      existingItems: existing,
    );

Future<void> showReview(
  WidgetTester tester, {
  DiscoveryReview? initial,
  required Future<DiscoveryReceipt> Function(
    DiscoveryReview,
    List<DiscoveryChoice>,
  )
  apply,
  Future<DiscoveryReview?> Function()? refresh,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<DiscoveryReceipt>(
              context: context,
              builder: (_) => DiscoveryReviewDialog(
                review: initial ?? review(),
                onApply: apply,
                onRefresh: refresh ?? () async => initial ?? review(),
              ),
            ),
            child: const Text('검토 열기'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('검토 열기'));
  await tester.pumpAndSettle();
}

Future<void> reveal(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.pumpAndSettle();
}

Future<void> expandCandidate(WidgetTester tester, String kind) async {
  final key = Key('discovery-expand-$kind');
  await reveal(tester, key);
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(sqfliteFfiInit);

  testWidgets(
    'candidate summary starts collapsed and selection does not expand it',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await showReview(
        tester,
        apply: (_, choices) async => DiscoveryReceipt(batchId: 1, itemIds: {}),
      );
      expect(find.byType(TextFormField), findsNothing);
      expect(find.textContaining('수건 · 수량 1'), findsOneWidget);
      expect(find.textContaining('확인됨'), findsWidgets);
      expect(find.textContaining('수건 모양'), findsNothing);
      final arrow = find.byKey(const Key('discovery-expand-towel'));
      expect(tester.getSize(arrow).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(arrow).height, greaterThanOrEqualTo(48));
      expect(tester.widget<IconButton>(arrow).tooltip, '수건 상세 펼치기');
      expect(
        tester.getSemantics(arrow),
        isSemantics(
          tooltip: '수건 상세 펼치기',
          isButton: true,
          hasTapAction: true,
          hasExpandedState: true,
          isExpanded: false,
          hasCheckedState: false,
        ),
      );
      await tester.tap(find.byKey(const Key('discovery-select-towel')));
      await tester.pumpAndSettle();
      expect(find.byType(TextFormField), findsNothing);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('discovery-apply')))
            .onPressed,
        isNull,
      );
      await expandCandidate(tester, 'towel');
      expect(find.byKey(const Key('discovery-name-towel')), findsOneWidget);
      expect(find.textContaining('수건 모양'), findsOneWidget);
      expect(tester.widget<IconButton>(arrow).tooltip, '수건 상세 접기');
      semantics.dispose();
    },
  );

  testWidgets(
    'collapsing candidate preserves every edited draft value for apply',
    (tester) async {
      List<DiscoveryChoice>? saved;
      await showReview(
        tester,
        initial: review(
          existing: const [
            DiscoveryExistingItem(
              itemId: 3,
              name: '기존 수건',
              kind: AnalysisKind.towel,
              revision: 1,
            ),
          ],
        ),
        apply: (_, choices) async {
          saved = choices;
          return DiscoveryReceipt(batchId: 1, itemIds: {});
        },
      );
      expect(find.textContaining('기존 항목과 중복'), findsOneWidget);
      await expandCandidate(tester, 'towel');
      await tester.enterText(
        find.byKey(const Key('discovery-name-towel')),
        '내 수건',
      );
      await tester.enterText(
        find.byKey(const Key('discovery-quantity-towel')),
        '4',
      );
      await reveal(tester, const Key('discovery-memo-towel'));
      await tester.enterText(
        find.byKey(const Key('discovery-memo-towel')),
        '접어둔\n여분',
      );
      await reveal(tester, const Key('discovery-duplicate-towel'));
      await tester.tap(find.byKey(const Key('discovery-duplicate-towel')));
      await expandCandidate(tester, 'towel');
      expect(find.byType(TextFormField), findsNothing);
      expect(find.textContaining('내 수건 · 수량 4'), findsOneWidget);
      await expandCandidate(tester, 'towel');
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('discovery-memo-towel')),
            )
            .controller!
            .text,
        '접어둔\n여분',
      );
      await expandCandidate(tester, 'towel');
      await tester.tap(find.byKey(const Key('discovery-apply')));
      await tester.pumpAndSettle();
      final selected = saved!.where((choice) => choice.selected).single;
      expect(selected.name, '내 수건');
      expect(selected.quantity, 4);
      expect(selected.memo, '접어둔\n여분');
      expect(selected.allowDuplicate, isTrue);
    },
  );

  testWidgets(
    'apply expands selected hidden invalid drafts and blocks registration',
    (tester) async {
      var calls = 0;
      await showReview(
        tester,
        apply: (_, choices) async {
          calls++;
          return DiscoveryReceipt(batchId: 1, itemIds: {});
        },
      );
      await expandCandidate(tester, 'towel');
      await tester.enterText(
        find.byKey(const Key('discovery-name-towel')),
        '   ',
      );
      await tester.enterText(
        find.byKey(const Key('discovery-quantity-towel')),
        '0',
      );
      await expandCandidate(tester, 'towel');
      expect(find.byType(TextFormField), findsNothing);
      await tester.tap(find.byKey(const Key('discovery-apply')));
      await tester.pumpAndSettle();
      expect(calls, 0);
      expect(find.byKey(const Key('discovery-name-towel')), findsOneWidget);
      expect(find.text('이름을 입력해주세요.'), findsOneWidget);
      expect(find.text('양의 정수를 입력해주세요.'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('discovery-name-towel')),
        '수건',
      );
      await tester.enterText(
        find.byKey(const Key('discovery-quantity-towel')),
        '2',
      );
      await tester.tap(find.byKey(const Key('discovery-apply')));
      await tester.pumpAndSettle();
      expect(calls, 1);
    },
  );

  testWidgets(
    'same-name sibling candidates create two real stored IDs only after separate consent for both',
    (tester) async {
      late Directory directory;
      late SqliteTripRepository repository;
      final initial = (await tester.runAsync(() async {
        directory = await Directory.systemTemp.createTemp(
          'discovery-ui-siblings-',
        );
        final file = '${directory.path}/test.db';
        await createAnalysisV5(file);
        repository = await SqliteTripRepository.open(
          factory: databaseFactoryFfi,
          databasePath: file,
        );
        for (final item in await repository.listItems('alice', 41)) {
          await repository.deleteItem('alice', 41, item.id);
        }
        final request = await repository.beginDiscovery(
          'alice',
          41,
          'sibling-ui',
        );
        await repository.publishDiscovery(
          request,
          AnalysisResponse({
            for (final kind in AnalysisKind.values)
              kind: AnalysisFinding(
                kind == AnalysisKind.towel || kind == AnalysisKind.toothbrush
                    ? AnalysisVerdict.seen
                    : AnalysisVerdict.notSeen,
                '시험용 형태',
              ),
          }),
          isCurrent: () => true,
        );
        return repository.getDiscoveryReview('alice', 41);
      }))!;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await pumpStorageOperation(tester, () async {
          await repository.close();
          await directory.delete(recursive: true);
        });
      });
      var applies = 0;
      await showReview(
        tester,
        initial: initial,
        apply: (registered, choices) {
          applies++;
          return repository.applyDiscovery(
            registered,
            choices,
            isCurrent: () => true,
          );
        },
        refresh: () => repository.getDiscoveryReview('alice', 41),
      );
      await expandCandidate(tester, 'towel');
      await tester.enterText(
        find.byKey(const Key('discovery-name-towel')),
        '세면도구',
      );
      await expandCandidate(tester, 'toothbrush');
      await reveal(tester, const Key('discovery-name-toothbrush'));
      await tester.enterText(
        find.byKey(const Key('discovery-name-toothbrush')),
        ' 세면도구 ',
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const Key('discovery-select-towel')),
            )
            .value,
        isFalse,
      );
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const Key('discovery-select-toothbrush')),
            )
            .value,
        isFalse,
      );
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('discovery-apply')))
            .onPressed,
        isNull,
      );
      expect(
        await pumpStorageOperation(
          tester,
          () => repository.listItems('alice', 41),
        ),
        isEmpty,
      );
      expect(applies, 0);
      await reveal(tester, const Key('discovery-duplicate-towel'));
      await tester.tap(find.byKey(const Key('discovery-duplicate-towel')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const Key('discovery-select-toothbrush')),
            )
            .value,
        isFalse,
      );
      await reveal(tester, const Key('discovery-duplicate-toothbrush'));
      await tester.tap(find.byKey(const Key('discovery-duplicate-toothbrush')));
      await tester.pumpAndSettle();
      expect(find.text('선택 2개 추가'), findsOneWidget);
      await tester.tap(find.byKey(const Key('discovery-apply')));
      for (
        var i = 0;
        i < 500 &&
            find.byKey(const Key('discovery-apply')).evaluate().isNotEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(find.byKey(const Key('discovery-apply')), findsNothing);
      expect(applies, 1);
      final items = (await pumpStorageOperation(
        tester,
        () => repository.listItems('alice', 41),
      ))!;
      expect(items.length, 2);
      expect(items.map((item) => item.id).toSet().length, 2);
      expect(items.map((item) => item.name), everyElement('세면도구'));
      expect(
        items.every((item) => !item.departureChecked && !item.returnChecked),
        isTrue,
      );
    },
  );

  testWidgets('empty departure exposes photo discovery without kind setup', (
    tester,
  ) async {
    final analysis = AnalysisCoordinator(
      ownerId: 'test-owner',
      repository: _Repository(),
      gateway: _Gateway(),
      images: _Images(),
    );
    addTearDown(analysis.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: AnalysisSection(
              analysis: analysis,
              tripId: 1,
              stage: ChecklistStage.departure,
              items: const [],
              enabled: true,
            ),
          ),
        ),
      ),
    );
    expect(find.text('사진에서 준비물 찾기'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const Key('discovery-start-departure')),
          )
          .onPressed,
      isNotNull,
    );
    expect(find.text('기존 목록과 사진 대조(선택)'), findsOneWidget);
    expect(find.text('등록 목록과 사진 대조'), findsNothing);
  });

  testWidgets(
    'discovery requires transmission consent and never starts on render or cancel',
    (tester) async {
      final analysis = _Coordinator();
      addTearDown(analysis.dispose);
      await showSection(tester, analysis);
      expect(analysis.starts, 0);
      await tester.tap(find.byKey(const Key('discovery-start-departure')));
      await tester.pumpAndSettle();
      expect(find.text('외부 사진 전송'), findsOneWidget);
      expect(find.textContaining('준비물 후보 정보를 Google'), findsOneWidget);
      expect(analysis.starts, 0);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      expect(analysis.starts, 0);
      expect(analysis.transmissionAcknowledged, isFalse);
      await tester.tap(find.byKey(const Key('discovery-start-departure')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('사진 1장 보내고 분석'));
      await tester.pumpAndSettle();
      expect(analysis.starts, 1);
      expect(analysis.transmissionAcknowledged, isTrue);
    },
  );

  testWidgets(
    'ready review reopens without generation and successful apply reloads items once',
    (tester) async {
      final analysis = _Coordinator()..batch = review().batch;
      addTearDown(analysis.dispose);
      var reloads = 0;
      await showSection(
        tester,
        analysis,
        added: () async {
          reloads++;
        },
      );
      await tester.tap(find.byKey(const Key('discovery-review-departure')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      expect(analysis.applies, 0);
      expect(analysis.cancels, 1);
      expect(reloads, 0);
      await tester.tap(find.byKey(const Key('discovery-review-departure')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('discovery-apply')));
      await tester.pumpAndSettle();
      expect(analysis.prepares, 2);
      expect(analysis.starts, 0);
      expect(analysis.applies, 1);
      expect(reloads, 1);
      expect(find.byKey(const Key('discovery-review-departure')), findsNothing);
    },
  );

  testWidgets(
    'departure discovery keeps prior verdict readable and blocks edit and restore until finished',
    (tester) async {
      final analysis = _Coordinator()
        ..discoveryRunning = true
        ..savedOverview = AnalysisOverview(
          photoId: 'photo',
          mappings: const [AnalysisMapping(9, AnalysisKind.towel, 1)],
          results: const {
            9: AnalysisItemResult(
              analysisId: 1,
              itemId: 9,
              photoId: 'photo',
              kind: AnalysisKind.towel,
              revision: 1,
              original: AnalysisVerdict.seen,
              reason: '수건 모양',
              completedAtUtcMs: 2000,
              model: analysisModel,
              override: AnalysisVerdict.uncertain,
            ),
          },
        );
      addTearDown(analysis.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: AnalysisResultRow(
              analysis: analysis,
              tripId: 1,
              stage: ChecklistStage.departure,
              item: const PackingItem(
                id: 9,
                tripId: 1,
                name: '수건',
                quantity: 1,
                memo: '',
              ),
              enabled: true,
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('analysis-result-9')));
      await tester.pumpAndSettle();
      expect(find.text('원래 AI 판정: 확인됨'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('analysis-verdict-save')),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<TextButton>(
              find.byKey(const Key('analysis-verdict-restore')),
            )
            .onPressed,
        isNull,
      );
      final choice = find.descendant(
        of: find.byKey(const Key('verdict-not_seen')),
        matching: find.byType(ListTile),
      );
      expect(tester.widget<ListTile>(choice).onTap, isNull);
      analysis.discoveryRunning = false;
      analysis.notifyListeners();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('analysis-verdict-save')),
            )
            .onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<TextButton>(
              find.byKey(const Key('analysis-verdict-restore')),
            )
            .onPressed,
        isNotNull,
      );
      expect(tester.widget<ListTile>(choice).onTap, isNotNull);
    },
  );

  testWidgets('return stage keeps comparison and has no discovery action', (
    tester,
  ) async {
    final analysis = _Coordinator();
    addTearDown(analysis.dispose);
    await showSection(tester, analysis, stage: ChecklistStage.returning);
    expect(find.byKey(const Key('discovery-start-departure')), findsNothing);
    expect(find.byKey(const Key('analysis-start-returning')), findsOneWidget);
  });

  testWidgets(
    'review defaults seen only, qty one, excludes not seen and applies edits',
    (tester) async {
      List<DiscoveryChoice>? saved;
      await showReview(
        tester,
        apply: (_, choices) async {
          saved = choices;
          return DiscoveryReceipt(batchId: 1, itemIds: {AnalysisKind.towel: 9});
        },
      );
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const Key('discovery-select-towel')),
            )
            .value,
        isTrue,
      );
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const Key('discovery-select-toothbrush')),
            )
            .value,
        isFalse,
      );
      expect(
        find.byKey(const Key('discovery-select-water_bottle')),
        findsNothing,
      );
      await expandCandidate(tester, 'towel');
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('discovery-quantity-towel')),
            )
            .controller!
            .text,
        '1',
      );
      await tester.enterText(
        find.byKey(const Key('discovery-name-towel')),
        '파란 수건',
      );
      await tester.enterText(
        find.byKey(const Key('discovery-quantity-towel')),
        '3',
      );
      await reveal(tester, const Key('discovery-memo-towel'));
      await tester.enterText(
        find.byKey(const Key('discovery-memo-towel')),
        '내 물건\n여분 포함',
      );
      await tester.tap(find.byKey(const Key('discovery-apply')));
      await tester.pumpAndSettle();
      final selected = saved!.where((c) => c.selected).single;
      expect(selected.kind, AnalysisKind.towel);
      expect(selected.name, '파란 수건');
      expect(selected.quantity, 3);
      expect(selected.memo, '내 물건\n여분 포함');
    },
  );

  testWidgets('zero candidates keeps manual route and cannot submit', (
    tester,
  ) async {
    final base = review();
    var applied = false;
    await showReview(
      tester,
      initial: DiscoveryReview(
        batch: DiscoveryBatch(
          request: base.batch.request,
          state: DiscoveryState.ready,
          findings: {
            for (final kind in AnalysisKind.values)
              kind: const AnalysisFinding(AnalysisVerdict.notSeen, '없음'),
          },
        ),
        existingItems: const [],
      ),
      apply: (_, choices) async {
        applied = true;
        return DiscoveryReceipt(batchId: 1, itemIds: {});
      },
    );
    expect(
      find.text('추가할 후보가 없어요. 수동으로 준비물을 등록하고 직접 점검할 수 있어요.'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('discovery-apply')))
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(applied, isFalse);
  });

  testWidgets(
    'same kind defaults excluded until explicit separate item opt in',
    (tester) async {
      await showReview(
        tester,
        initial: review(
          existing: const [
            DiscoveryExistingItem(
              itemId: 3,
              name: '작은 수건',
              kind: AnalysisKind.towel,
              revision: 1,
            ),
          ],
        ),
        apply: (_, choices) async => DiscoveryReceipt(batchId: 1, itemIds: {}),
      );
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const Key('discovery-select-towel')),
            )
            .value,
        isFalse,
      );
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('discovery-apply')))
            .onPressed,
        isNull,
      );
      await expandCandidate(tester, 'towel');
      await reveal(tester, const Key('discovery-duplicate-towel'));
      await tester.tap(find.byKey(const Key('discovery-duplicate-towel')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const Key('discovery-select-towel')),
            )
            .value,
        isTrue,
      );
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('discovery-apply')))
            .onPressed,
        isNotNull,
      );
    },
  );

  testWidgets(
    'save pending prevents duplicate taps and failure retains form fields',
    (tester) async {
      final pending = Completer<DiscoveryReceipt>();
      var calls = 0;
      await showReview(
        tester,
        apply: (_, choices) {
          calls++;
          return pending.future;
        },
      );
      await expandCandidate(tester, 'towel');
      await tester.enterText(
        find.byKey(const Key('discovery-name-towel')),
        '편집한 수건',
      );
      await tester.enterText(
        find.byKey(const Key('discovery-quantity-towel')),
        '2',
      );
      await tester.tap(find.byKey(const Key('discovery-apply')));
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('discovery-apply')))
            .onPressed,
        isNull,
      );
      await tester.tap(find.byKey(const Key('discovery-apply')));
      expect(calls, 1);
      pending.completeError(Exception('local save failed'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('discovery-name-towel')),
            )
            .controller!
            .text,
        '편집한 수건',
      );
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('discovery-quantity-towel')),
            )
            .controller!
            .text,
        '2',
      );
      expect(find.text('준비물을 추가하지 못했어요. 입력을 확인하고 다시 시도해주세요.'), findsOneWidget);
    },
  );

  testWidgets(
    'editing to an existing name excludes candidate until separate item consent',
    (tester) async {
      await showReview(
        tester,
        initial: review(
          existing: const [
            DiscoveryExistingItem(
              itemId: 7,
              name: '기존 이름',
              kind: null,
              revision: 0,
            ),
          ],
        ),
        apply: (_, choices) async => DiscoveryReceipt(batchId: 1, itemIds: {}),
      );
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const Key('discovery-select-towel')),
            )
            .value,
        isTrue,
      );
      await expandCandidate(tester, 'towel');
      await tester.enterText(
        find.byKey(const Key('discovery-name-towel')),
        '기존 이름',
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const Key('discovery-select-towel')),
            )
            .value,
        isFalse,
      );
      await reveal(tester, const Key('discovery-duplicate-towel'));
      expect(find.textContaining('이미 등록된 동종·동명 항목: 기존 이름'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('discovery-apply')))
            .onPressed,
        isNull,
      );
    },
  );

  testWidgets(
    'conflict refresh registers current review and uses edited name while preserving inputs',
    (tester) async {
      final updated = review(
        existing: const [
          DiscoveryExistingItem(
            itemId: 7,
            name: '새 이름',
            kind: null,
            revision: 0,
          ),
        ],
      );
      DiscoveryReview? appliedReview;
      List<DiscoveryChoice>? saved;
      var attempts = 0;
      var refreshes = 0;
      await showReview(
        tester,
        apply: (value, choices) async {
          attempts++;
          if (attempts == 1) throw DiscoveryConflict(updated);
          appliedReview = value;
          saved = choices;
          return DiscoveryReceipt(batchId: 1, itemIds: {AnalysisKind.towel: 9});
        },
        refresh: () async {
          refreshes++;
          return updated;
        },
      );
      await expandCandidate(tester, 'towel');
      await tester.enterText(
        find.byKey(const Key('discovery-name-towel')),
        '새 이름',
      );
      await tester.enterText(
        find.byKey(const Key('discovery-quantity-towel')),
        '4',
      );
      await reveal(tester, const Key('discovery-memo-towel'));
      await tester.enterText(
        find.byKey(const Key('discovery-memo-towel')),
        '내 메모',
      );
      await tester.tap(find.byKey(const Key('discovery-apply')));
      await tester.pumpAndSettle();
      expect(refreshes, 1);
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const Key('discovery-select-towel')),
            )
            .value,
        isFalse,
      );
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('discovery-name-towel')),
            )
            .controller!
            .text,
        '새 이름',
      );
      await reveal(tester, const Key('discovery-duplicate-towel'));
      expect(find.textContaining('새 이름'), findsWidgets);
      await tester.tap(find.byKey(const Key('discovery-duplicate-towel')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('discovery-apply')));
      await tester.pumpAndSettle();
      expect(identical(appliedReview, updated), isTrue);
      expect(saved!.first.quantity, 4);
      expect(saved!.first.memo, '내 메모');
      expect(saved!.first.allowDuplicate, isTrue);
    },
  );

  testWidgets(
    'small screen large text and keyboard keep positive quantity and save reachable',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetViewInsets();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      var applied = false;
      await showReview(
        tester,
        apply: (_, choices) async {
          applied = true;
          return DiscoveryReceipt(batchId: 1, itemIds: {});
        },
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      await expandCandidate(tester, 'towel');
      await reveal(tester, const Key('discovery-quantity-towel'));
      await tester.enterText(
        find.byKey(const Key('discovery-quantity-towel')),
        '0',
      );
      await tester.tap(find.byKey(const Key('discovery-apply')));
      await tester.pumpAndSettle();
      expect(applied, isFalse);
      expect(find.text('양의 정수를 입력해주세요.'), findsOneWidget);
      await reveal(tester, const Key('discovery-quantity-towel'));
      await tester.enterText(
        find.byKey(const Key('discovery-quantity-towel')),
        '2',
      );
      await tester.tap(find.byKey(const Key('discovery-apply')));
      await tester.pumpAndSettle();
      expect(applied, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
