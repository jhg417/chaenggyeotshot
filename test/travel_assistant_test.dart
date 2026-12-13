import 'dart:async';
import 'dart:convert';

import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/analysis/firebase_analysis_gateway.dart';
import 'package:chaenggyeotshot/features/travel_assistant/travel_assistant_gateway.dart';
import 'package:chaenggyeotshot/features/travel_assistant/assistant_header.dart';
import 'package:chaenggyeotshot/features/travel_assistant/assistant_keyboard.dart';
import 'package:chaenggyeotshot/features/travel_assistant/travel_assistant_section.dart';
import 'package:chaenggyeotshot/features/travel_assistant/travel_chat_store.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/travel_tab_stack.dart';
import 'package:firebase_ai/firebase_ai.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _MockAssistant implements TravelAssistantGateway {
  final inputs = <TravelAssistantInput>[];
  final answer = Completer<TravelAssistantAdvice>();

  @override
  Future<TravelAssistantAdvice> askTravelAssistant(TravelAssistantInput input) {
    inputs.add(input);
    return answer.future;
  }
}

class _ChatStore implements TravelChatStore {
  final chats = <(String, int), List<TravelChatTurn>>{};
  final writes = <String>[];
  bool failLoad = false;
  bool failSave = false;

  @override
  Future<List<TravelChatTurn>> loadChat(String ownerId, int tripId) async {
    if (failLoad) throw StateError('read');
    return List.of(chats[(ownerId, tripId)] ?? []);
  }

  @override
  Future<void> saveChat(
    String ownerId,
    int tripId,
    TravelChatTurn turn,
    bool Function() isCurrent,
  ) async {
    expect(isCurrent(), isTrue);
    writes.add(turn.id);
    if (failSave) throw StateError('write');
    (chats[(ownerId, tripId)] ??= []).add(turn);
  }
}

void main() {
  const example = TravelAssistantAdvice('비 예보에 대비해요.', [
    TravelAssistantSuggestion('우산', '현지에 비 예보가 있어요.'),
    TravelAssistantSuggestion('충전기', '휴대전화를 쓸 수 있게 챙겨요.'),
  ]);

  testWidgets('switching tabs preserves an unsent draft for the same trip', (
    t,
  ) async {
    final gateway = _MockAssistant();
    final pages = [
      const SizedBox(),
      const SizedBox(),
      const SizedBox(),
      TravelAssistantSection(
        ownerId: 'u',
        tripId: 1,
        gateway: gateway,
        destination: '런던',
        schedule: '',
        weather: '',
        items: const [],
        isCurrent: () => true,
        onAdd: (_) async {},
      ),
    ];
    Future<void> openTab(int i) => t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TravelTabStack(index: i, pages: pages),
        ),
      ),
    );
    await openTab(3);
    final field = find.byKey(const Key('travel-assistant-question'));
    await t.enterText(field, '우산을 챙길까요?');
    for (final index in [2, 0, 1, 3]) {
      await openTab(index);
      await t.pump(const Duration(milliseconds: 35));
    }
    await t.pumpAndSettle();
    expect(t.widget<TextField>(field).controller!.text, '우산을 챙길까요?');
    expect(gateway.inputs, isEmpty);
  });

  test(
    'SDK callback receives text only and sends only explicit payload fields',
    () async {
      var signedIn = 'private-user';
      final gateway = FirebaseAnalysisGateway(
        currentOwner: () => signedIn,
        generate: (input, contents, settings) async {
          expect(input.ownerId, signedIn);
          expect(input.image, isEmpty);
          final parts = contents.single.toJson()['parts'] as List;
          expect(parts, hasLength(2));
          expect(jsonEncode(parts), isNot(contains('private-user')));
          expect(jsonDecode((parts.last as Map)['text'] as String), {
            'question': '뭘 더 준비할까요?',
            'destination': '부산',
          });
          expect(settings.responseMimeType, 'application/json');
          signedIn = 'other-user';
          return GenerateContentResponse([
            Candidate(
              Content.text('{"answer":"우산을 챙겨요.","suggestions":[]}'),
              null,
              null,
              FinishReason.stop,
              null,
            ),
          ], null);
        },
      );
      await expectLater(
        gateway.askTravelAssistant(
          const TravelAssistantInput(
            ownerId: 'private-user',
            question: '뭘 더 준비할까요?',
            destination: '부산',
          ),
        ),
        throwsA(
          isA<AnalysisFailure>().having(
            (failure) => failure.code,
            'code',
            'SESSION_CHANGED',
          ),
        ),
      );
    },
  );

  test('assistant response accepts bounded suggestions and collapses duplicate names', () {
    final advice = TravelAssistantAdvice.parse(
      jsonEncode({
        'answer': '현지 비에 대비해요.',
        'suggestions': [
          {'name': ' USB-C   충전기 ', 'reason': '충전기 확인'},
          {'name': 'usb-c 충전기', 'reason': '같은 물품'},
        ],
      }),
    );
    expect(advice.suggestions.single.name, 'USB-C   충전기');
    expect(
      () => TravelAssistantAdvice.parse('{"answer":"","suggestions":[]}'),
      throwsA(isA<AnalysisFailure>()),
    );
  });

  test('history keeps the most recent whole turns within the UTF-8 budget', () {
    final longAnswer = List.filled(600, '큰').join();
    final turns = [
      for (var n = 0; n < 20; n++)
        (
          question: '질문 $n',
          advice: TravelAssistantAdvice(longAnswer, example.suggestions),
        ),
    ];
    final input = const TravelAssistantInput(
      ownerId: 'private',
      question: '다음',
    ).withRecentHistory(turns);
    final payload = input.encodePayload();
    expect(utf8.encode(payload).length, lessThanOrEqualTo(12000));
    expect(input.history, isNotEmpty);
    expect(input.history.length, lessThan(turns.length));
    expect(input.history, turns.sublist(turns.length - input.history.length));
    final rows = jsonDecode(payload)['history'] as List;
    expect(rows.last, {'question': '질문 19', ...turns.last.advice.toJson()});
    expect(payload, isNot(contains('private')));
  });

  Future<void> showChat(
    WidgetTester t,
    _MockAssistant gateway,
    _ChatStore store, {
    String owner = 'u',
    int trip = 1,
    bool canWrite = true,
    List<PackingItem> items = const [],
  }) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TravelAssistantSection(
            gateway: gateway,
            store: store,
            tripId: trip,
            ownerId: owner,
            destination: '도쿄',
            schedule: '',
            weather: '',
            items: items,
            canWrite: canWrite,
            isCurrent: () => true,
            onAdd: (_) async {},
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  final sendQuestion = find.byKey(const Key('travel-assistant-ask'));
  final options = find.byKey(const Key('assistant-send-options'));
  final done = find.byKey(const Key('assistant-options-done'));

  Future<void> draft(WidgetTester t, String question) async {
    await t.enterText(
      find.byKey(const Key('travel-assistant-question')),
      question,
    );
    await t.pump();
  }

  Future<void> preview(WidgetTester t, String question) async {
    await draft(t, question);
    await t.tap(options);
    await t.pumpAndSettle();
  }

  testWidgets(
    'restores the selected chat and previews the exact follow-up context',
    (t) async {
      final gateway = _MockAssistant();
      final store = _ChatStore();
      await showChat(t, gateway, store);
      await draft(t, '우산이 필요할까?');
      await t.tap(sendQuestion);
      await t.pump();
      expect(find.text('질문 전송 확인'), findsNothing);
      expect(find.text('전송 정보'), findsNothing);
      expect(gateway.inputs.single.question, '우산이 필요할까?');
      gateway.answer.complete(example);
      await t.pumpAndSettle();
      expect(store.chats[('u', 1)]!.single.advice.answer, example.answer);
      await t.pumpWidget(const SizedBox());
      final restarted = _MockAssistant();
      await showChat(t, restarted, store, trip: 2);
      expect(find.text(example.answer), findsNothing);
      await showChat(t, restarted, store, owner: 'another');
      expect(find.text(example.answer), findsNothing);
      await showChat(t, restarted, store);
      expect(restarted.inputs, isEmpty);
      expect(find.text(example.answer), findsOneWidget);
      await preview(t, '그럼 접이식도 괜찮아?');
      expect(find.text('함께 전송할 이전 대화 1개'), findsOneWidget);
      await t.pumpAndSettle();
      expect(find.text('나 · 우산이 필요할까?'), findsOneWidget);
      expect(find.text('도우미 · ${example.answer}'), findsOneWidget);
      expect(find.text('우산 · 현지에 비 예보가 있어요.'), findsOneWidget);
      expect(restarted.inputs, isEmpty);
      await t.tap(done);
      await t.pumpAndSettle();
      expect(restarted.inputs, isEmpty);
      await t.tap(sendQuestion);
      await t.pump();
      expect(restarted.inputs.single.question, '그럼 접이식도 괜찮아?');
      expect(restarted.inputs.single.history.single.question, '우산이 필요할까?');
      expect(
        restarted.inputs.single.history.single.advice.toJson(),
        example.toJson(),
      );
      restarted.answer.complete(const TravelAssistantAdvice('접이식도 좋아요.', []));
      await t.pumpAndSettle();
      expect(store.chats[('u', 1)], hasLength(2));
    },
  );

  testWidgets(
    'changing the list cannot silently attach different names to the draft',
    (t) async {
      final gateway = _MockAssistant();
      final store = _ChatStore();
      Future<void> showWithItem(String name) => showChat(
        t,
        gateway,
        store,
        items: [
          PackingItem(id: 1, tripId: 1, name: name, quantity: 1, memo: ''),
        ],
      );
      await showWithItem('양말');
      await t.tap(options);
      await t.pumpAndSettle();
      expect(find.text('보낼 질문'), findsNothing);
      expect(find.textContaining('너무 길어요'), findsNothing);
      await t.tap(find.text('준비물 이름도 보내기'));
      await t.pumpAndSettle();
      await t.tap(done);
      await t.pumpAndSettle();
      await draft(t, '무엇을 챙길까?');
      expect(find.textContaining('준비물 1개 포함'), findsOneWidget);
      await showWithItem('여권');
      expect(find.textContaining('준비물 1개 포함'), findsNothing);
      expect(gateway.inputs, isEmpty);
      await t.tap(sendQuestion);
      expect(gateway.inputs.single.itemNames, isEmpty);
      gateway.answer.complete(example);
      await t.pumpAndSettle();
    },
  );

  testWidgets(
    'dismissing optional settings does not send or opt in, and read-only blocks sending',
    (t) async {
      final gateway = _MockAssistant();
      final store = _ChatStore();
      const items = [
        PackingItem(id: 1, tripId: 1, name: '수건', quantity: 1, memo: ''),
      ];
      await showChat(t, gateway, store, items: items);
      await preview(t, '날씨는?');
      await t.tap(find.text('준비물 이름도 보내기'));
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await showChat(t, gateway, store, items: items, canWrite: false);
      expect(t.widget<IconButton>(sendQuestion).onPressed, isNull);
      expect(gateway.inputs, isEmpty);
      await showChat(t, gateway, store, items: items);
      await t.tap(sendQuestion);
      expect(gateway.inputs.single.itemNames, isEmpty);
      gateway.answer.complete(example);
      await t.pumpAndSettle();
    },
  );

  testWidgets(
    'read retry restores without sending and failed save retries only the local write',
    (t) async {
      final gateway = _MockAssistant();
      final store = _ChatStore()..failLoad = true;
      await showChat(t, gateway, store);
      expect(find.textContaining('다시 불러오기'), findsOneWidget);
      store.failLoad = false;
      await t.tap(find.textContaining('다시 불러오기'));
      await t.pumpAndSettle();
      expect(gateway.inputs, isEmpty);
      store.failSave = true;
      await draft(t, '오늘 준비물은?');
      await t.tap(sendQuestion);
      gateway.answer.complete(example);
      await t.pumpAndSettle();
      expect(find.text(example.answer), findsOneWidget);
      expect(find.text('문답 다시 저장'), findsOneWidget);
      await showChat(t, gateway, store, canWrite: false);
      expect(
        t
            .widget<TextButton>(find.widgetWithText(TextButton, '문답 다시 저장'))
            .onPressed,
        isNull,
      );
      await showChat(t, gateway, store);
      store.failSave = false;
      await t.tap(find.text('문답 다시 저장'));
      await t.pumpAndSettle();
      expect(gateway.inputs, hasLength(1));
      expect(store.writes, [store.writes.first, store.writes.first]);
      expect(store.chats[('u', 1)], hasLength(1));
      expect(find.text('문답 다시 저장'), findsNothing);
    },
  );

  testWidgets(
    'switching travel discards late answers and closes stale options',
    (t) async {
      final gateway = _MockAssistant();
      final store = _ChatStore();
      await showChat(t, gateway, store);
      await preview(t, '예전 여행 질문');
      await showChat(t, gateway, store, trip: 2);
      expect(done, findsNothing);
      expect(gateway.inputs, isEmpty);
      await draft(t, '여행 2 질문');
      await t.tap(sendQuestion);
      await t.pump();
      await showChat(t, gateway, store, owner: 'other');
      gateway.answer.complete(example);
      await t.pumpAndSettle();
      expect(find.text(example.answer), findsNothing);
      expect(store.writes, isEmpty);
    },
  );

  Future<void> open(
    WidgetTester t,
    _MockAssistant gateway,
    List<String> added,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TravelAssistantSection(
            gateway: gateway,
            ownerId: 'u',
            destination: '부산',
            schedule: '11월 26일 ~ 11월 29일',
            weather: '26일 비 예보',
            items: const [
              PackingItem(
                id: 1,
                tripId: 2,
                name: '충전기',
                quantity: 1,
                memo: '개인 메모',
              ),
            ],
            isCurrent: () => true,
            onAdd: (name) async {
              added.add(name);
            },
          ),
        ),
      ),
    );
    await t.enterText(
      find.byKey(const Key('travel-assistant-question')),
      '추가로 챙길 물품이 있을까?',
    );
    await t.pump();
    expect(gateway.inputs, isEmpty);
  }

  testWidgets(
    'optional names apply once and only a manually tapped recommendation is added',
    (t) async {
      final gateway = _MockAssistant();
      final added = <String>[];
      await open(t, gateway, added);
      await t.tap(options);
      await t.pumpAndSettle();
      expect(gateway.inputs, isEmpty);
      expect(find.text('• 충전기'), findsNothing);
      await t.tap(find.text('준비물 이름도 보내기'));
      await t.pumpAndSettle();
      expect(find.text('• 충전기'), findsOneWidget);
      await t.tap(done);
      await t.pumpAndSettle();
      expect(gateway.inputs, isEmpty);
      expect(find.textContaining('준비물 1개 포함'), findsOneWidget);
      await t.tap(sendQuestion);
      await t.pump();
      gateway.answer.complete(example);
      await t.pumpAndSettle();
      expect(gateway.inputs.single.itemNames, ['충전기']);
      expect(gateway.inputs.single.encodePayload(), isNot(contains('개인 메모')));
      expect(added, isEmpty);
      expect(find.byTooltip('충전기 추가'), findsNothing);
      await t.ensureVisible(find.byTooltip('우산 추가'));
      await t.tap(find.byTooltip('우산 추가'));
      await t.pumpAndSettle();
      expect(added, ['우산']);
      await draft(t, '후속 질문');
      await t.tap(sendQuestion);
      await t.pumpAndSettle();
      expect(gateway.inputs, hasLength(2));
      expect(gateway.inputs.last.itemNames, isEmpty);
    },
  );

  testWidgets(
    'full forecast is available on demand without sending or losing the draft',
    (t) async {
      await t.binding.setSurfaceSize(const Size(360, 680));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final gateway = _MockAssistant();
      final weather = List.generate(
        14,
        (i) => '12월 ${i + 1}일 · 이슬비 · 강수 확률 80%',
      ).join('\n');
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TravelAssistantSection(
              ownerId: 'u',
              gateway: gateway,
              destination: '런던',
              schedule: '12월 1일 ~ 14일',
              weather: weather,
              items: const [],
              isCurrent: () => true,
              onAdd: (_) async {},
            ),
          ),
        ),
      );
      await preview(t, '우산을 가져갈까요?');
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('함께 전송하는 정보'), findsOneWidget);
      expect(find.text('Google AI'), findsOneWidget);
      final fullWeather = find.text(weather);
      expect(fullWeather, findsOneWidget);
      await t.ensureVisible(fullWeather);
      await t.pumpAndSettle();
      expect(done.hitTestable(), findsOneWidget);
      await t.tap(done);
      await t.pumpAndSettle();
      expect(gateway.inputs, isEmpty);
      expect(
        t
            .widget<TextField>(
              find.byKey(const Key('travel-assistant-question')),
            )
            .controller!
            .text,
        '우산을 가져갈까요?',
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'forecast question sends the selected hour only on an explicit send',
    (t) async {
      const heading = '도쿄 · 현지 2026년 11월 23일 (오늘) · 22시 예보';
      const reading = '22시 · 10°C · 흐림 · 강수확률 5%';
      final gateway = _MockAssistant();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TravelAssistantSection(
              forecastQuestion: true,
              gateway: gateway,
              ownerId: 'u',
              destination: '도쿄',
              schedule: '12월 22일 ~ 12월 25일',
              weather: '$heading\n$reading',
              items: const [],
              isCurrent: () => true,
              onAdd: (_) async => fail('Unexpected item write'),
            ),
          ),
        ),
      );
      expect(find.text(heading), findsOneWidget);
      expect(gateway.inputs, isEmpty);
      await t.tap(options);
      await t.pumpAndSettle();
      expect(find.text('함께 전송하는 정보'), findsOneWidget);
      await t.pumpAndSettle();
      expect(find.text('$heading\n$reading'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(gateway.inputs, isEmpty);
      await t.tap(sendQuestion);
      await t.pump();
      expect(gateway.inputs.single.weather, '$heading\n$reading');
      gateway.answer.complete(example);
      await t.pumpAndSettle();
      expect(find.text(example.answer), findsOneWidget);
    },
  );

  testWidgets('cancel invalidates an already sent late response', (t) async {
    final gateway = _MockAssistant();
    await open(t, gateway, []);
    await t.tap(sendQuestion);
    await t.pump(const Duration(milliseconds: 450));
    expect(gateway.inputs.single.itemNames, isEmpty);
    await t.tap(find.text('기다리기 중단'));
    gateway.answer.complete(example);
    await t.pumpAndSettle();
    expect(find.text(example.answer), findsNothing);
    expect(find.textContaining('기다리기를 중단했어요'), findsOneWidget);
  });

  testWidgets(
    'adding a tip waits for success, retries, and follows actual list updates',
    (t) async {
      final requests = <Completer<void>>[];
      final gateway = _MockAssistant();
      Future<void> render(List<PackingItem> items) async {
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TravelAssistantSection(
                ownerId: 'u',
                tripId: 1,
                tripName: '런던',
                destination: '런던',
                schedule: '',
                weather: '런던 현재 9°C',
                gateway: gateway,
                items: items,
                isCurrent: () => true,
                brief: const (
                  place: '런던',
                  conditions: '9°C · 흐림',
                  basis: '현지 기준',
                  code: 3,
                  text: '런던 현재 9°C',
                  tips: [(name: '겉옷', reason: '현재 9°C')],
                ),
                onAdd: (name) {
                  expect(name, '겉옷');
                  final pending = Completer<void>();
                  requests.add(pending);
                  return pending.future;
                },
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
      }

      await render(const []);
      final add = find.byTooltip('겉옷 추가');
      await t.tap(add);
      await t.tap(add);
      await t.pump();
      expect(requests, hasLength(1));
      expect(find.byTooltip('겉옷 추가 중'), findsOneWidget);
      expect(find.text('준비물에 추가됨'), findsNothing);
      requests.single.completeError(StateError('write'));
      await t.pumpAndSettle();
      expect(add, findsOneWidget);
      expect(find.textContaining('추가하지 못했어요'), findsOneWidget);
      await t.tap(add);
      requests.last.complete();
      await t.pumpAndSettle();
      expect(find.text('준비물에 추가됨'), findsOneWidget);
      await render(const [
        PackingItem(id: 42, tripId: 1, name: '겉옷', quantity: 1, memo: ''),
      ]);
      expect(add, findsNothing);
      await render(<PackingItem>[]);
      expect(add, findsOneWidget);
      expect(gateway.inputs, isEmpty);
    },
  );

  testWidgets('retry sends only on demand and does not reuse optional names', (
    t,
  ) async {
    final gateway = _MockAssistant();
    await open(t, gateway, []);
    await t.tap(options);
    await t.pumpAndSettle();
    await t.tap(find.text('준비물 이름도 보내기'));
    await t.pumpAndSettle();
    await t.tap(done);
    await t.pumpAndSettle();
    await t.tap(sendQuestion);
    await t.pump(const Duration(milliseconds: 350));
    expect(find.text('답변을 준비하고 있어요.'), findsOneWidget);
    gateway.answer.completeError(const AnalysisFailure('NETWORK_ERROR'));
    await t.pumpAndSettle();
    expect(find.textContaining('네트워크'), findsOneWidget);
    expect(gateway.inputs.single.itemNames, ['충전기']);
    expect(
      t.widget<TextField>(find.byType(TextField)).controller!.text,
      '추가로 챙길 물품이 있을까?',
    );
    expect(gateway.inputs, hasLength(1));
    await t.tap(find.text('다시 시도'));
    await t.pumpAndSettle();
    expect(gateway.inputs, hasLength(2));
    expect(gateway.inputs.last.itemNames, isEmpty);
    expect(gateway.inputs.last.question, gateway.inputs.first.question);
  });

  testWidgets(
    '320dp and 160 percent text keep composing and send options accessible',
    (t) async {
      await t.binding.setSurfaceSize(const Size(320, 680));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final gateway = _MockAssistant();
      final keyboard = ValueNotifier<bool>(false);
      addTearDown(keyboard.dispose);
      await t.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(1.6)),
            child: child!,
          ),
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: keyboard,
              builder: (context, visible, child) => SizedBox(
                height: visible ? 360 : 680,
                child: MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    viewInsets: EdgeInsets.only(bottom: visible ? 320 : 0),
                  ),
                  child: AssistantFrame(
                    trip: const Trip(id: 1, name: '아주 긴 여행 이름을 써도 여행지 선택 가능'),
                    onChooseTrip: () {},
                    action: const SizedBox.square(dimension: 48),
                    onBack: () {},
                    child: child!,
                  ),
                ),
              ),
              child: TravelAssistantSection(
                tripName: '아주 긴 여행 이름을 써도 여행지 선택 가능',
                ownerId: 'u',
                gateway: gateway,
                tripId: 1,
                destination: '',
                schedule: '',
                weather: '',
                items: const [],
                isCurrent: () => true,
                onAdd: (_) async {},
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('추천 준비물'), findsNothing);
      final field = find.byKey(const Key('travel-assistant-question'));
      final send = find.byKey(const Key('travel-assistant-ask'));
      await t.enterText(field, '   ');
      await t.pump();
      expect(t.widget<IconButton>(send).onPressed, isNull);
      await t.showKeyboard(field);
      const draft = TextEditingValue(
        text: '빠뜨린 ㅁ',
        selection: TextSelection.collapsed(offset: 5),
        composing: TextRange(start: 4, end: 5),
      );
      t.testTextInput.updateEditingValue(draft);
      keyboard.value = true;
      await t.pumpAndSettle();
      expect(t.widget<TextField>(field).controller!.value, draft);
      expect(find.byKey(const Key('choose-chat-trip')), findsOneWidget);
      expect(find.text('여행 도우미'), findsNothing);
      final long = '여행 준비물 확인 ' * 31;
      await t.enterText(field, long);
      await t.pumpAndSettle();
      expect(send.hitTestable(), findsOneWidget);
      keyboard.value = false;
      await t.pumpAndSettle();
      await t.tap(options);
      await t.pumpAndSettle();
      await t.ensureVisible(done);
      await t.pumpAndSettle();
      expect(done.hitTestable(), findsOneWidget);
      await t.tap(done);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(field).controller!.text, long);
      expect(gateway.inputs, isEmpty);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('reversing the IME preserves the active chat and composition', (
    t,
  ) async {
    final store = _ChatStore();
    store.chats[('u', 1)] = List.generate(
      16,
      (i) => TravelChatTurn(
        id: 'turn-$i',
        question: '질문 $i',
        advice: TravelAssistantAdvice('답변 $i', const []),
      ),
    );
    final inset = ValueNotifier(0.0);
    addTearDown(inset.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder(
          valueListenable: inset,
          builder: (_, bottom, child) =>
              AssistantInset(bottom: bottom, child: child!),
          child: Scaffold(
            bottomNavigationBar: const SizedBox(height: 80),
            body: AssistantViewport(
              reserved: 80,
              child: AssistantFrame(
                trip: const Trip(id: 1, name: '런던 여행'),
                onBack: () {},
                onChooseTrip: () {},
                action: const SizedBox(),
                child: TravelAssistantSection(
                  gateway: _MockAssistant(),
                  store: store,
                  tripId: 1,
                  ownerId: 'u',
                  destination: '런던',
                  schedule: '',
                  weather: '',
                  items: const [],
                  isCurrent: () => true,
                  onAdd: (_) async {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    final field = find.byKey(const Key('travel-assistant-question'));
    final history = find.byKey(const Key('travel-chat-history'));
    final pane = find.byKey(const ValueKey('assistant-content'));
    final list = t.widget<ListView>(history);
    list.controller!.jumpTo(186);
    await t.showKeyboard(field);
    const draft = TextEditingValue(
      text: '런던 여',
      composing: TextRange(start: 3, end: 4),
      selection: TextSelection.collapsed(offset: 4),
    );
    t.testTextInput.updateEditingValue(draft);
    await t.pumpAndSettle();
    final editor = t.state<EditableTextState>(find.byType(EditableText));
    final controller = editor.widget.controller;
    final bounds = t.getRect(pane);
    // Reopen before dismissal finishes, without settling between samples.
    for (final height in [24.0, 120.0, 260.0, 138.0, 240.0, 54.0, 0.0]) {
      inset.value = height;
      await t.pump(const Duration(milliseconds: 16));
      expect(t.getRect(pane).top, bounds.top);
      expect(t.widget<ListView>(history), same(list));
      expect(list.controller!.offset, 186);
      expect(
        t.state<EditableTextState>(find.byType(EditableText)),
        same(editor),
      );
      expect(editor.widget.controller, same(controller));
      expect(editor.widget.focusNode.hasFocus, isTrue);
      expect(controller.value, draft);
    }
    await t.pumpAndSettle();
    expect(t.getRect(pane), bounds);
    expect(store.writes, isEmpty);
  });

  testWidgets('a late reply respects the part of the history being read', (
    t,
  ) async {
    final gateway = _MockAssistant();
    final store = _ChatStore();
    store.chats[('u', 1)] = List.generate(
      18,
      (i) => TravelChatTurn(
        id: 'turn-$i',
        question: '질문 $i',
        advice: TravelAssistantAdvice(
          '답변 $i. ${'준비물 조언을 읽어 보세요. ' * 12}',
          const [],
        ),
      ),
    );
    await showChat(t, gateway, store);
    final history = find
        .descendant(
          of: find.byKey(const Key('travel-chat-history')),
          matching: find.byType(Scrollable),
        )
        .first;
    ScrollPosition position() => t.state<ScrollableState>(history).position;
    await draft(t, '추가 질문');
    await t.tap(sendQuestion);
    await t.pump();
    await t.pump(const Duration(milliseconds: 450));
    expect(gateway.inputs, hasLength(1));
    expect(gateway.inputs.single.history.last.question, '질문 17');
    position().jumpTo(180);
    await t.pump();
    final offset = position().pixels;
    expect(position().extentAfter, greaterThan(500));
    gateway.answer.complete(const TravelAssistantAdvice('새로운 답변입니다.', []));
    await t.pumpAndSettle();
    expect(position().pixels, offset);
    expect(store.chats[('u', 1)]!.last.advice.answer, '새로운 답변입니다.');
    await preview(t, '이어지는 질문');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(position().pixels, offset);
    expect(gateway.inputs, hasLength(1));
  });
  testWidgets(
    'starter fills only the composer and plain answers have no item actions',
    (t) async {
      final gateway = _MockAssistant();
      await showChat(t, gateway, _ChatStore());
      await t.tap(find.text('짐 가볍게 싸기'));
      await t.pumpAndSettle();
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        '짐을 가볍게 챙기려면?',
      );
      expect(gateway.inputs, isEmpty);
      await t.tap(sendQuestion);
      await t.pump();
      expect(gateway.inputs.single.question, '짐을 가볍게 챙기려면?');
      expect(find.text('준비물 이름도 보내기'), findsNothing);
      gateway.answer.complete(
        const TravelAssistantAdvice('우산이나 재킷을 확인해 보세요.', []),
      );
      await t.pumpAndSettle();
      expect(find.text('우산이나 재킷을 확인해 보세요.'), findsOneWidget);
      expect(find.byTooltip('우산 추가'), findsNothing);
      expect(find.text('준비물에 추가'), findsNothing);
    },
  );

  testWidgets(
    'double tap sends exactly once with the displayed fields and first 20 names',
    (t) async {
      final gateway = _MockAssistant();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TravelAssistantSection(
              tripId: 1,
              tripName: '개인 여행명',
              ownerId: 'private-owner',
              destination: '런던',
              schedule: '12월 13일',
              weather: '현재 흐림',
              gateway: gateway,
              isCurrent: () => true,
              onAdd: (_) async {},
              items: List.generate(
                21,
                (i) => PackingItem(
                  id: i + 1,
                  tripId: 1,
                  name: '물품 ${i + 1}',
                  memo: '개인 메모',
                  quantity: 11,
                ),
              ),
            ),
          ),
        ),
      );
      await preview(t, '  비가 올까?  ');
      expect(find.text('비가 올까?'), findsOneWidget);
      expect(find.text('현재 흐림'), findsOneWidget);
      expect(find.textContaining('20개 미포함'), findsOneWidget);
      expect(find.text('• 물품 1'), findsNothing);
      await t.tap(find.text('준비물 이름도 보내기'));
      await t.pumpAndSettle();
      expect(find.textContaining('20개 포함'), findsOneWidget);
      expect(find.text('• 물품 20'), findsOneWidget);
      expect(find.text('• 물품 21'), findsNothing);
      expect(gateway.inputs, isEmpty);
      await t.tap(done);
      await t.pumpAndSettle();
      expect(gateway.inputs, isEmpty);
      await t.tap(sendQuestion);
      await t.tap(sendQuestion, warnIfMissed: false);
      await t.pump();
      expect(jsonDecode(gateway.inputs.single.encodePayload()), {
        'question': '비가 올까?',
        'destination': '런던',
        'schedule': '12월 13일',
        'weather': '현재 흐림',
        'itemNames': List.generate(20, (i) => '물품 ${i + 1}'),
      });
      gateway.answer.completeError(const AnalysisFailure('RATE_LIMITED'));
      await t.pumpAndSettle();
      expect(find.textContaining('사용 한도'), findsOneWidget);
      expect(
        find.byKey(const Key('travel-assistant-question')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'chat stays compact through IME and only opens the photo on a deliberate pull',
    (t) async {
      final gateway = _MockAssistant();
      final keyboard = ValueNotifier<double>(0);
      addTearDown(keyboard.dispose);
      await t.binding.setSurfaceSize(const Size(390, 824));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: keyboard,
              builder: (context, inset, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(viewInsets: EdgeInsets.only(bottom: inset)),
                child: Padding(
                  padding: EdgeInsets.only(bottom: inset),
                  child: AssistantFrame(
                    trip: const Trip(id: 3, name: '런던 여행'),
                    onBack: () {},
                    onChooseTrip: () {},
                    action: const SizedBox.square(dimension: 48),
                    child: child!,
                  ),
                ),
              ),
              child: TravelAssistantSection(
                ownerId: 'u',
                tripId: 3,
                gateway: gateway,
                store: _ChatStore(),
                destination: '런던',
                schedule: '',
                weather: '런던 현재 9°C',
                brief: const (
                  place: '런던',
                  conditions: '9°C · 흐림',
                  basis: '현지 기준 13:45',
                  code: 3,
                  text: '런던 현재 9°C',
                  tips: [(name: '목도리', reason: '현재 9°C')],
                ),
                items: const [],
                isCurrent: () => true,
                onAdd: (_) async {},
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final title = find.text('여행 도우미');
      final line = find.byKey(const Key('assistant-weather-line'));
      final history = find.byKey(const Key('travel-chat-history'));
      expect(title, findsOneWidget);
      expect(line, findsNothing);
      final content = find.byKey(const ValueKey('assistant-content'));
      final original = t.getRect(content);
      keyboard.value = 240;
      await t.pump();
      final compact = t.getRect(content);
      keyboard.value = 60;
      await t.pump(const Duration(milliseconds: 16));
      expect(
        t.getRect(content).top,
        inExclusiveRange(compact.top, original.top),
      );
      keyboard.value = 0;
      await t.pump(const Duration(milliseconds: 16));
      expect(t.getRect(content), original);
      for (final h in [240.0, 0.0]) {
        keyboard.value = h;
        await t.pumpAndSettle();
        expect(title, h == 0 ? findsOneWidget : findsNothing);
      }
      await draft(t, '무엇을 챙길까요?');
      await t.tap(sendQuestion);
      await t.pump();
      await t.pump(const Duration(milliseconds: 450));
      expect(find.text('기다리기 중단'), findsOneWidget);
      expect(title, findsNothing);
      gateway.answer.complete(example);
      await t.pumpAndSettle();
      expect(title, findsNothing);
      expect(t.getSize(line).height, 48);
      expect(find.text('런던 9°C · 흐림'), findsOneWidget);
      await t.tap(line);
      await t.pump(const Duration(milliseconds: 210));
      expect(find.textContaining('13:45', findRichText: true), findsWidgets);
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();
      final field = find.byKey(const Key('travel-assistant-question'));
      await t.enterText(field, '후속 질문');
      for (final h in [90.0, 230.0, 132.0, 0.0, 280.0, 0.0]) {
        keyboard.value = h;
        await t.pump(const Duration(milliseconds: 16));
        expect(title, findsNothing);
        expect(t.widget<TextField>(field).controller!.text, '후속 질문');
      }
      await t.pumpAndSettle();
      await t.drag(history, const Offset(0, 26));
      await t.pumpAndSettle();
      expect(title, findsNothing);
      await t.drag(history, const Offset(0, 128));
      await t.pumpAndSettle();
      expect(title, findsOneWidget);
      await t.drag(history, const Offset(0, -132));
      await t.pumpAndSettle();
      expect(title, findsNothing);
      expect(t.widget<TextField>(field).controller!.text, '후속 질문');
      expect(gateway.inputs, hasLength(1));
    },
  );
  testWidgets('eight long recommendations remain reachable in enlarged text', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(320, 680));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final store = _ChatStore();
    store.chats[('u', 3)] = [
      TravelChatTurn(
        id: 'existing',
        question: '가방에 뭘 넣을까요?',
        advice: TravelAssistantAdvice(
          '알려드릴게요.',
          List.generate(
            8,
            (i) =>
                TravelAssistantSuggestion('여행용 소품 $i', '목적지에서 필요할 수 있어요. ' * 7),
          ),
        ),
      ),
    ];
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(1.6)),
            child: Scaffold(
              body: TravelAssistantSection(
                ownerId: 'u',
                tripId: 3,
                gateway: _MockAssistant(),
                store: store,
                destination: '런던',
                schedule: '',
                weather: '',
                items: const [],
                isCurrent: () => true,
                onAdd: (_) async {},
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    final last = find.byTooltip('여행용 소품 7 추가');
    await t.ensureVisible(last);
    await t.pumpAndSettle();
    await t.tap(last);
    await t.pumpAndSettle();
    expect(find.text('준비물에 추가됨'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
