import 'dart:async';

import 'package:chaenggyeotshot/features/travel_tools/checklist_copy_link.dart';
import 'package:chaenggyeotshot/features/travel_tools/checklist_copy_review.dart';
import 'package:chaenggyeotshot/features/travel_tools/checklist_share.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _CopyRepository extends Fake
    implements TripRepository, ChecklistCopyRepository {
  final keys = <String>[];
  final saved = Completer<Trip>();

  @override
  Future<Trip> createChecklistCopy(
    String ownerId, {
    required String name,
    required List<({String name, int quantity})> items,
    required String requestKey,
    required bool Function() isCurrent,
  }) async {
    expect(isCurrent(), isTrue);
    expect(ownerId, 'recipient');
    expect(name, '경주 여행');
    expect(items, [(name: '충전기', quantity: 2)]);
    keys.add(requestKey);
    if (keys.length == 1) throw const RegistrationException('저장을 다시 시도해주세요.');
    return saved.future;
  }
}

Widget _host(void Function(BuildContext) open) => MaterialApp(
  home: Scaffold(
    body: Builder(
      builder: (context) =>
          TextButton(onPressed: () => open(context), child: const Text('열기')),
    ),
  ),
);

Future<void> _tap(WidgetTester tester, String label) async {
  final button = find.text(label);
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'copy sender previews only the current trip and stage, shares on confirmation',
    (tester) async {
      const channel = MethodChannel('chaenggyeotshot/checklist_share');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final sent = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'shareText');
        sent.add(call.arguments as String);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        _host(
          (context) => showChecklistShare(
            context,
            trip: const Trip(id: 3, name: '경주 여행'),
            stage: ChecklistStage.returning,
            items: const [
              PackingItem(
                id: 1,
                tripId: 3,
                name: '충전기',
                quantity: 2,
                memo: '개인 메모',
                returnChecked: true,
              ),
              PackingItem(
                id: 2,
                tripId: 3,
                name: '제외 항목',
                quantity: 1,
                memo: '',
                returnTarget: false,
              ),
              PackingItem(
                id: 3,
                tripId: 7,
                name: '다른 여행 물품',
                quantity: 1,
                memo: '',
              ),
            ],
          ),
        ),
      );
      await _tap(tester, '열기');
      expect(
        tester
            .widget<ListTile>(find.widgetWithText(ListTile, '함께 체크하기'))
            .enabled,
        isFalse,
      );
      await _tap(tester, '복사용 링크 보내기');
      expect(find.text('경주 여행'), findsOneWidget);
      expect(find.text('충전기 · 2개'), findsOneWidget);
      expect(find.textContaining('만료일'), findsOneWidget);
      for (final privateText in ['개인 메모', '제외 항목', '다른 여행 물품', '완료']) {
        expect(find.textContaining(privateText), findsNothing);
      }
      await _tap(tester, '취소');
      expect(sent, isEmpty);
      await _tap(tester, '열기');
      await _tap(tester, '복사용 링크 보내기');
      expect(sent, isEmpty);
      await _tap(tester, '공유 화면 열기');
      final link = ChecklistCopyLink.parse(sent.single)!;
      expect(link.name, '경주 여행');
      expect(link.items, [(name: '충전기', quantity: 2)]);
    },
  );

  testWidgets(
    'oversized lists keep all items until the sender chooses which ones to share',
    (tester) async {
      const channel = MethodChannel('chaenggyeotshot/checklist_share');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final sent = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        sent.add(call.arguments as String);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _host(
          (context) => showChecklistShare(
            context,
            trip: const Trip(id: 3, name: '경주 여행'),
            stage: ChecklistStage.departure,
            items: [
              for (var id = 1; id <= 101; id++)
                PackingItem(
                  id: id,
                  tripId: 3,
                  name: '물품 $id',
                  quantity: 1,
                  memo: '',
                ),
            ],
          ),
        ),
      );
      await _tap(tester, '열기');
      await _tap(tester, '복사용 링크 보내기');
      expect(find.text('101개 중 101개 선택'), findsOneWidget);
      final submit = find.widgetWithText(FilledButton, '공유 화면 열기');
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      await _tap(tester, '전체 해제');
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      await _tap(tester, '물품 1 · 1개');
      expect(find.text('101개 중 1개 선택'), findsOneWidget);
      expect(sent, isEmpty);
      await _tap(tester, '공유 화면 열기');
      expect(ChecklistCopyLink.parse(sent.single)!.items, [
        (name: '물품 1', quantity: 1),
      ]);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'selecting collaboration delegates only after the user chooses it',
    (tester) async {
      var opens = 0;
      await tester.pumpWidget(
        _host(
          (context) => showChecklistShare(
            context,
            trip: const Trip(id: 3, name: '경주 여행'),
            stage: ChecklistStage.departure,
            items: const [],
            onCollaborate: () => opens++,
          ),
        ),
      );
      await _tap(tester, '열기');
      expect(opens, 0);
      await _tap(tester, '함께 체크하기');
      expect(opens, 1);
      expect(find.text('체크리스트 공유'), findsNothing);
    },
  );

  testWidgets(
    'pasted links require preview and consent, retry keeps the same copy key',
    (tester) async {
      final storage = _CopyRepository();
      final controller = TripController(
        ownerId: 'recipient',
        repository: storage,
      );
      addTearDown(controller.dispose);
      final raw = ChecklistCopyLink.create('경주 여행', [
        (name: '충전기', quantity: 2),
      ]);
      Trip? result;
      await tester.pumpWidget(
        _host((context) async {
          result = await showChecklistCopyReview(
            context,
            controller: controller,
            isCurrent: () => true,
          );
        }),
      );
      await _tap(tester, '열기');
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '목록 미리보기'))
            .onPressed,
        isNull,
      );
      await tester.enterText(find.byType(TextField), '잘못된 링크');
      await tester.pumpAndSettle();
      await _tap(tester, '목록 미리보기');
      expect(find.textContaining('링크 전체'), findsOneWidget);
      expect(find.text('내 여행에 저장'), findsNothing);
      await tester.enterText(find.byType(TextField), raw);
      await tester.pumpAndSettle();
      await _tap(tester, '목록 미리보기');
      expect(find.text('충전기'), findsOneWidget);
      expect(find.text('2개'), findsOneWidget);
      expect(find.textContaining('모두 미완료'), findsOneWidget);
      expect(storage.keys, isEmpty);
      await _tap(tester, '내 여행에 저장');
      expect(find.text('저장을 다시 시도해주세요.'), findsOneWidget);
      expect(find.text('충전기'), findsOneWidget);
      await tester.tap(find.text('내 여행에 저장'));
      await tester.tap(find.text('내 여행에 저장'));
      await tester.pump();
      expect(find.text('저장 중…'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      final grip =
          tester.getRect(find.byType(BottomSheet)).topCenter +
          const Offset(0, 22);
      await tester.dragFrom(grip, const Offset(0, 280));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(
        storage.keys,
        List.filled(2, ChecklistCopyLink.parse(raw)!.requestKey),
      );
      expect(result, isNull);
      storage.saved.complete(const Trip(id: 9, name: '경주 여행'));
      await tester.pumpAndSettle();
      expect(result?.id, 9);
    },
  );

  testWidgets(
    'opening and cancelling a received link creates no trip; a stale session cannot confirm',
    (tester) async {
      final storage = _CopyRepository();
      var current = true;
      final controller = TripController(
        ownerId: 'recipient',
        repository: storage,
      );
      addTearDown(controller.dispose);
      final raw = ChecklistCopyLink.create('경주 여행', [
        (name: '충전기', quantity: 2),
      ]);
      await tester.pumpWidget(
        _host(
          (context) => showChecklistCopyReview(
            context,
            initialLink: raw,
            controller: controller,
            isCurrent: () => current,
          ),
        ),
      );
      await _tap(tester, '열기');
      expect(find.text('공유 목록 미리보기'), findsOneWidget);
      expect(storage.keys, isEmpty);
      current = false;
      await _tap(tester, '내 여행에 저장');
      expect(storage.keys, isEmpty);
      await tester.tap(find.byTooltip('공유 목록 가져오기 닫기'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(controller.trips, isEmpty);
      expect(storage.keys, isEmpty);
    },
  );

  testWidgets(
    'explicit paste fills the link and back restores it in the same sheet',
    (tester) async {
      final storage = _CopyRepository();
      final controller = TripController(
        ownerId: 'recipient',
        repository: storage,
      );
      addTearDown(controller.dispose);
      final raw = ChecklistCopyLink.create('경주 여행', [
        (name: '충전기', quantity: 2),
      ]);
      final messenger = tester.binding.defaultBinaryMessenger;
      var reads = 0;
      String? clipboard;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method != 'Clipboard.getData') return null;
        reads++;
        return clipboard == null ? null : {'text': clipboard};
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.pumpWidget(
        _host(
          (context) => showChecklistCopyReview(
            context,
            controller: controller,
            isCurrent: () => true,
          ),
        ),
      );
      await _tap(tester, '열기');
      final sheet = tester.element(find.byType(BottomSheet));
      expect(reads, 0);
      await tester.tap(find.byTooltip('붙여넣기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('클립보드에'), findsOneWidget);
      clipboard = raw;
      await tester.tap(find.byTooltip('붙여넣기'));
      await tester.pumpAndSettle();
      final input = find.byType(TextField);
      expect(tester.widget<TextField>(input).controller!.text, raw);
      expect(reads, 2);
      expect(find.text('내 여행에 저장'), findsNothing);
      await _tap(tester, '목록 미리보기');
      expect(tester.element(find.byType(BottomSheet)), same(sheet));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.element(find.byType(BottomSheet)), same(sheet));
      expect(tester.widget<TextField>(input).controller!.text, raw);
      await tester.tap(find.byTooltip('입력 지우기'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      expect(storage.keys, isEmpty);
    },
  );

  testWidgets(
    'compact keyboard entry and a long list leave the action reachable',
    (tester) async {
      final controller = TripController(
        ownerId: 'recipient',
        repository: _CopyRepository(),
      );
      addTearDown(controller.dispose);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 620);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final raw = ChecklistCopyLink.create('여행에서 받은 길고 긴 준비물 목록', [
        for (var i = 1; i <= 50; i++) (name: '품목 $i', quantity: i),
      ]);
      await tester.pumpWidget(
        _host(
          (context) => showChecklistCopyReview(
            context,
            controller: controller,
            isCurrent: () => true,
          ),
        ),
      );
      await _tap(tester, '열기');
      await tester.enterText(find.byType(TextField), raw);
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      final preview = find.widgetWithText(FilledButton, '목록 미리보기');
      await tester.ensureVisible(preview);
      await tester.pumpAndSettle();
      expect(preview.hitTestable(), findsOneWidget);
      await _tap(tester, '목록 미리보기');
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      final list = find.descendant(
        of: find.byKey(const Key('checklist-copy-items')),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.text('품목 50'),
        200,
        scrollable: list,
      );
      await tester.pumpAndSettle();
      expect(find.text('품목 50').hitTestable(), findsOneWidget);
      expect(
        tester.getRect(find.text('50개')).right,
        closeTo(tester.getRect(list).right - 20, 1),
      );
      expect(
        find.widgetWithText(FilledButton, '내 여행에 저장').hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
