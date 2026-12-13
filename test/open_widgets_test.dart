import 'dart:async';

import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_models.dart';
import 'package:chaenggyeotshot/features/open_items/open_models.dart';
import 'package:chaenggyeotshot/features/open_items/open_preparation_layout.dart';
import 'package:chaenggyeotshot/features/open_items/open_widgets.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  OpenReview review({
    bool duplicate = false,
    List<String> names = const ['노트북'],
    PackingCategory? suggestedCategory,
  }) => OpenReview(
    request: OpenRequest(
      id: 1,
      set: BundlePhotoSet(
        ownerId: 'u',
        tripId: 1,
        stage: ChecklistStage.departure,
        photos: const [],
      ),
      requestId: 'r',
      inputKey: 'k',
      purpose: BundlePurpose.discovery,
    ),
    response: OpenAnalysisResponse(
      purpose: BundlePurpose.discovery,
      candidates: [
        for (final (index, name) in names.indexed)
          OpenCandidate(
            key: 'C${index + 1}',
            name: name,
            suggestedCategory: suggestedCategory,
            observations: {
              'P1': AnalysisFinding(AnalysisVerdict.seen, '$name 사진 근거'),
            },
          ),
      ],
    ),
    existingItems: duplicate
        ? [const OpenExistingItem(itemId: 8, name: '노트북')]
        : [],
  );

  OpenReceipt receipt() =>
      OpenReceipt(analysisId: 1, inputKey: 'x', itemIds: {'C1': 9});

  Future<void> openReview(
    WidgetTester t,
    OpenReview data,
    Future<OpenReceipt> Function(OpenReview, List<OpenChoice>) apply, {
    double textScale = 1,
  }) async {
    await t.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => pushOpenPreparation<OpenReceipt>(
                context,
                OpenDiscoveryDialog(review: data, onApply: apply),
              ),
              child: const Text('후보 열기'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('후보 열기'));
    await t.pumpAndSettle();
  }

  Finder control(String key) => find.byKey(Key(key));
  bool quantityConfirmed(String key) => find
      .descendant(of: control(key), matching: find.text('수량 확인됨'))
      .evaluate()
      .isNotEmpty;
  Finder editable(String key) =>
      find.descendant(of: control(key), matching: find.byType(EditableText));

  Future<void> tapVisible(WidgetTester t, Finder target) async {
    await t.ensureVisible(target);
    await t.tap(target);
    await t.pumpAndSettle();
  }

  testWidgets('empty discovery has no enabled add action', (t) async {
    await openReview(t, review(names: []), (r, choices) async {
      throw StateError('Empty discovery must not save');
    });
    expect(find.textContaining('준비물 후보를 찾지 못했어요'), findsOneWidget);
    expect(
      t.widget<FilledButton>(control('open-review-action')).onPressed,
      isNull,
    );
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('quantity steps reset confirmation and count progress by item', (
    t,
  ) async {
    await openReview(t, review(names: ['노트북', '충전기']), (r, choices) async {
      throw StateError('Review has not been applied');
    });
    final first = control('open-confirm-quantity-C1');
    await tapVisible(t, first);
    expect(find.text('1/2'), findsOneWidget);
    expect(find.text('아직 1개 항목의 수량 확인이 필요해요.'), findsOneWidget);
    await tapVisible(t, find.byTooltip('수량 늘리기').first);
    expect(
      t.widget<TextFormField>(control('open-quantity-C1')).controller!.text,
      '2',
    );
    expect(quantityConfirmed('open-confirm-quantity-C1'), isFalse);
    expect(find.text('0/2'), findsOneWidget);
    expect(find.text('아직 2개 항목의 수량 확인이 필요해요.'), findsOneWidget);
    await tapVisible(t, find.byTooltip('수량 줄이기').first);
    expect(
      t.widget<TextFormField>(control('open-quantity-C1')).controller!.text,
      '1',
    );
    expect(
      t
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      0,
    );
    await tapVisible(t, first);
    await tapVisible(t, control('open-confirm-quantity-C2'));
    expect(find.text('선택한 2개 추가'), findsOneWidget);
    await t.enterText(control('open-quantity-C1'), '4');
    await t.pumpAndSettle();
    expect(find.text('1/2'), findsOneWidget);
    expect(quantityConfirmed('open-confirm-quantity-C1'), isFalse);
    expect(find.text('미확인 항목 확인'), findsOneWidget);
    await tapVisible(t, first);
    await tapVisible(t, control('open-select-C1'));
    expect(find.text('1/1'), findsOneWidget);
    await tapVisible(t, control('open-select-C1'));
    expect(find.text('2/2'), findsOneWidget);
    expect(
      t.widget<TextFormField>(control('open-quantity-C1')).controller!.text,
      '4',
    );
  });

  for (final scale in [1.0, 1.6]) {
    testWidgets(
      'last memo is reachable at scale $scale, including above the keyboard',
      (t) async {
        t.view.physicalSize = scale == 1
            ? const Size(412, 820)
            : const Size(320, 640);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await openReview(
          t,
          review(names: ['노트북', '케이블']),
          (r, choices) async => receipt(),
          textScale: scale,
        );
        await tapVisible(t, control('open-expand-C2'));
        final memo = control('open-memo-C2');
        final scroll = control('open-review-scroll');
        await t.ensureVisible(memo);
        await t.pumpAndSettle();
        expect(
          t
              .getRect(scroll)
              .contains(t.getRect(memo).bottomCenter - const Offset(0, 1)),
          isTrue,
        );
        expect(t.getRect(scroll).contains(t.getRect(memo).topCenter), isTrue);
        await t.enterText(memo, '별도 보관');
        t.view.viewInsets = const FakeViewPadding(bottom: 250);
        await t.pumpAndSettle();
        await t.ensureVisible(memo);
        await t.pumpAndSettle();
        expect(memo.hitTestable(), findsOneWidget);
        expect(
          t.getBottomLeft(memo).dy,
          lessThanOrEqualTo(t.getBottomLeft(scroll).dy),
        );
        expect(
          t.widget<EditableText>(editable('open-memo-C2')).focusNode.hasFocus,
          isTrue,
        );
        await t.enterText(memo, '별도 보관 확인');
        t.view.viewInsets = const FakeViewPadding();
        await t.pumpAndSettle();
        await tapVisible(t, control('open-expand-C2'));
        await tapVisible(t, control('open-select-C1'));
        await tapVisible(t, control('open-expand-C2'));
        expect(t.widget<TextFormField>(memo).controller!.text, '별도 보관 확인');
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'candidate category is editable before saving remains unchecked',
    (t) async {
      OpenChoice? saved;
      await openReview(
        t,
        review(suggestedCategory: PackingCategory.electronics),
        (r, choices) async {
          saved = choices.single;
          return receipt();
        },
      );
      expect(find.textContaining('전자기기'), findsOneWidget);
      await tapVisible(t, control('open-expand-C1'));
      await tapVisible(t, control('open-category-C1'));
      await t.tap(find.text('기타').last);
      await t.pumpAndSettle();
      await tapVisible(t, control('open-confirm-quantity-C1'));
      await tapVisible(t, find.text('선택한 1개 추가'));
      expect(saved?.category, PackingCategory.other);
      expect(saved?.quantityConfirmed, isTrue);
    },
  );

  testWidgets(
    'final review hardware page down scrolls the candidate body before a row is focused',
    (t) async {
      await openReview(
        t,
        review(names: List.generate(20, (i) => '준비물 ${i + 1}')),
        (r, choices) async => receipt(),
      );
      await t.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      final controller = PrimaryScrollController.of(
        t.element(control('open-review-scroll')),
      );
      expect(controller.positions, hasLength(1));
      expect(controller.offset, greaterThan(0));
      expect(find.text('출발 사진 검토'), findsOneWidget);
      await tapVisible(t, find.byTooltip('검토 취소'));
      expect(find.byType(OpenDiscoveryDialog), findsNothing);
    },
    variant: TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets(
    'name is accepted by batch add; quantity confirmation stays outside collapsed detail',
    (t) async {
      List<OpenChoice>? saved;
      await openReview(t, review(), (r, choices) async {
        saved = choices;
        return receipt();
      });
      expect(t.getSize(find.byType(OpenDiscoveryDialog)), const Size(800, 600));
      expect(
        find.bySemanticsLabel('발견한 후보 1개 · 추가 선택 1개 · 수량 확인 0/1'),
        findsOneWidget,
      );
      expect(find.text('0/1'), findsOneWidget);
      expect(find.byKey(const Key('open-name-C1')), findsNothing);
      expect(find.byKey(const Key('open-quantity-C1')), findsOneWidget);
      expect(find.byKey(const Key('open-confirm-quantity-C1')), findsOneWidget);
      expect(find.widgetWithText(FilledButton, '수량 확인'), findsOneWidget);
      expect(find.text('노트북 사진 근거'), findsNothing);
      expect(find.text('노트북'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('노트북 목록에 추가')), findsOneWidget);
      await tapVisible(t, find.bySemanticsLabel('수량 확인 0/1 · 노트북 확인하기'));
      await t.pumpAndSettle();
      expect(saved, isNull);
      expect(quantityConfirmed('open-confirm-quantity-C1'), isFalse);
      await t.tap(find.byKey(const Key('open-confirm-quantity-C1')));
      await t.pump();
      await t.enterText(control('open-quantity-C1'), '');
      await t.pumpAndSettle();
      expect(
        t.widget<EditableText>(editable('open-quantity-C1')).focusNode.hasFocus,
        isTrue,
      );
      t.testTextInput.enterText('2');
      await t.pump();
      expect(
        t.widget<EditableText>(editable('open-quantity-C1')).controller.text,
        '2',
      );
      expect(quantityConfirmed('open-confirm-quantity-C1'), isFalse);
      await t.tap(find.byKey(const Key('open-confirm-quantity-C1')));
      await t.pump();
      await t.tap(find.text('선택한 1개 추가'));
      await t.pumpAndSettle();
      expect(saved!.single.name, '노트북');
      expect(saved!.single.quantity, 2);
      expect(saved!.single.quantityConfirmed, isTrue);
    },
  );
  testWidgets(
    'twenty candidates retain final action and invalid-field access with keyboard at 320px text two',
    (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      List<OpenChoice>? saved;
      await openReview(
        t,
        review(names: [for (var i = 1; i <= 20; i++) '준비물 $i']),
        (r, choices) async {
          saved = choices;
          return receipt();
        },
        textScale: 2,
      );
      expect(t.getSize(find.byType(OpenDiscoveryDialog)), const Size(320, 640));
      await tapVisible(t, control('open-expand-C20'));
      await t.enterText(control('open-name-C20'), ' ');
      await t.pumpAndSettle();
      await tapVisible(t, control('open-expand-C20'));
      t.view.viewInsets = const FakeViewPadding(bottom: 260);
      await t.pumpAndSettle();
      // A bounded header/footer must leave a scrollable path through all rows.
      final firstAction = find.bySemanticsLabel('수량 확인 0/20 · 준비물 1 확인하기');
      await tapVisible(t, firstAction);
      expect(control('open-confirm-quantity-C1').hitTestable(), findsOneWidget);
      expect(saved, isNull);
      for (var i = 1; i < 20; i++) {
        await tapVisible(t, control('open-select-C$i'));
      }
      final invalid = find.bySemanticsLabel('준비물 20 이름 고치기');
      await tapVisible(t, invalid);
      expect(editable('open-name-C20').hitTestable(), findsOneWidget);
      expect(
        t.widget<EditableText>(editable('open-name-C20')).focusNode.hasFocus,
        isTrue,
      );
      expect(saved, isNull);
      await tapVisible(t, find.byTooltip('검토 취소'));
      expect(find.byType(OpenDiscoveryDialog), findsNothing);
      expect(saved, isNull);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'same-name candidate starts excluded and failure preserves edited input',
    (t) async {
      final write = Completer<OpenReceipt>();
      var writes = 0;
      await openReview(t, review(duplicate: true), (r, c) {
        writes++;
        return write.future;
      });
      expect(
        t.widget<Checkbox>(find.byKey(const Key('open-select-C1'))).value,
        isFalse,
      );
      await t.tap(find.byKey(const Key('open-expand-C1')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('open-name-C1')), '업무용 노트북');
      await t.pumpAndSettle();
      await tapVisible(t, control('open-select-C1'));
      await tapVisible(t, control('open-confirm-quantity-C1'));
      await tapVisible(t, find.text('선택한 1개 추가'));
      await t.pumpAndSettle();
      expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, '저장 중…'))
            .onPressed,
        isNull,
      );
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byType(OpenDiscoveryDialog), findsOneWidget);
      expect(writes, 1);
      write.completeError(StateError('save failure'));
      await t.pumpAndSettle();
      expect(
        find.text(
          const StorageFailure(StorageFailureCause.resultUnknown).message,
        ),
        findsOneWidget,
      );
      expect(
        t
            .widget<TextFormField>(find.byKey(const Key('open-name-C1')))
            .controller!
            .text,
        '업무용 노트북',
      );
    },
  );
  testWidgets(
    'pending action scrolls to the named last quantity and allows keyboard confirmation',
    (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      List<OpenChoice>? saved;
      await openReview(t, review(names: ['수건', '물병', '칫솔']), (
        r,
        choices,
      ) async {
        saved = choices;
        return receipt();
      }, textScale: 2);
      await tapVisible(t, control('open-confirm-quantity-C1'));
      await tapVisible(t, control('open-confirm-quantity-C2'));
      await t.ensureVisible(control('open-select-C1'));
      await t.pumpAndSettle();
      final last = control('open-confirm-quantity-C3');
      expect(last.hitTestable(), findsNothing);
      await tapVisible(t, find.bySemanticsLabel('수량 확인 2/3 · 칫솔 확인하기'));
      await t.pumpAndSettle();
      expect(last.hitTestable(), findsOneWidget);
      expect(t.widget<FilledButton>(last).focusNode?.hasFocus, isTrue);
      expect(saved, isNull);
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.pumpAndSettle();
      expect(quantityConfirmed('open-confirm-quantity-C3'), isTrue);
      await tapVisible(t, find.text('선택한 3개 추가'));
      await t.pumpAndSettle();
      expect(saved!.where((choice) => choice.quantityConfirmed), hasLength(3));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'name and invalid quantity actions expose the field above the keyboard',
    (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetViewInsets);
      await openReview(
        t,
        review(),
        (r, choices) async => receipt(),
        textScale: 1.7,
      );
      await tapVisible(t, control('open-expand-C1'));
      await t.enterText(control('open-name-C1'), ' ');
      await t.pump();
      await tapVisible(t, control('open-expand-C1'));
      expect(control('open-name-C1'), findsNothing);
      await tapVisible(t, find.bySemanticsLabel('노트북 이름 고치기'));
      await t.pumpAndSettle();
      t.view.viewInsets = const FakeViewPadding(bottom: 190);
      await t.pumpAndSettle();
      final name = editable('open-name-C1');
      expect(name.hitTestable(), findsOneWidget);
      expect(t.widget<EditableText>(name).focusNode.hasFocus, isTrue);
      expect(find.text('준비물 이름을 입력해주세요.'), findsOneWidget);
      await t.enterText(control('open-name-C1'), '가' * 81);
      await t.pumpAndSettle();
      expect(find.text('이름을 80자 이내로 입력해주세요.'), findsOneWidget);
      await t.enterText(control('open-name-C1'), '카메라');
      await t.pumpAndSettle();
      await t.enterText(control('open-quantity-C1'), '0');
      await t.pumpAndSettle();
      await tapVisible(t, find.bySemanticsLabel('카메라 수량 고치기'));
      await t.pumpAndSettle();
      final quantity = editable('open-quantity-C1');
      expect(quantity.hitTestable(), findsOneWidget);
      expect(t.widget<EditableText>(quantity).focusNode.hasFocus, isTrue);
      expect(find.text('1 이상의 정수를 입력해주세요.'), findsOneWidget);
      expect(
        t.getBottomLeft(quantity).dy,
        lessThan(t.getTopLeft(find.bySemanticsLabel('카메라 수량 고치기')).dy),
      );
      await t.enterText(control('open-quantity-C1'), '2');
      await t.pumpAndSettle();
      await t.ensureVisible(find.bySemanticsLabel('수량 확인 0/1 · 카메라 확인하기'));
      await t.pumpAndSettle();
      expect(
        find.bySemanticsLabel('수량 확인 0/1 · 카메라 확인하기').hitTestable(),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'only selected candidates count and explicit duplicate consent has a focus target',
    (t) async {
      List<OpenChoice>? saved;
      await openReview(t, review(duplicate: true, names: ['노트북', '수건']), (
        r,
        choices,
      ) async {
        saved = choices;
        return receipt();
      });
      expect(find.bySemanticsLabel('수량 확인 0/1 · 수건 확인하기'), findsOneWidget);
      await tapVisible(t, control('open-select-C2'));
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, '추가할 준비물을 선택하세요'),
            )
            .onPressed,
        isNull,
      );
      await tapVisible(t, control('open-select-C1'));
      await tapVisible(t, control('open-confirm-quantity-C1'));
      expect(control('open-duplicate-C1'), findsOneWidget);
      await tapVisible(t, find.bySemanticsLabel('노트북 별도 추가 확인하기'));
      await t.pumpAndSettle();
      final consent = control('open-duplicate-C1');
      expect(consent.hitTestable(), findsOneWidget);
      expect(t.widget<CheckboxListTile>(consent).focusNode?.hasFocus, isTrue);
      expect(t.widget<CheckboxListTile>(consent).value, isFalse);
      expect(saved, isNull);
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.pumpAndSettle();
      await t.tap(find.text('선택한 1개 추가'));
      await t.pumpAndSettle();
      expect(saved!.where((c) => c.selected).single.allowDuplicate, isTrue);
      expect(saved!.last.quantityConfirmed, isFalse);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'editing another name preserves prior consent until its duplicate group changes',
    (t) async {
      await openReview(
        t,
        review(duplicate: true, names: ['노트북', '수건']),
        (r, choices) async => receipt(),
      );
      bool checked(String key) => key.startsWith('open-select-')
          ? t.widget<Checkbox>(control(key)).value!
          : key.startsWith('open-confirm-quantity-')
          ? quantityConfirmed(key)
          : t.widget<CheckboxListTile>(control(key)).value!;
      await tapVisible(t, control('open-select-C1'));
      await tapVisible(t, control('open-confirm-quantity-C1'));
      await tapVisible(t, control('open-expand-C1'));
      await tapVisible(t, control('open-duplicate-C1'));
      await tapVisible(t, control('open-confirm-quantity-C2'));
      await tapVisible(t, control('open-expand-C2'));
      await t.enterText(control('open-name-C2'), '큰 수건');
      await t.pumpAndSettle();
      expect(checked('open-select-C1'), isTrue);
      expect(checked('open-duplicate-C1'), isTrue);
      expect(find.text('선택한 2개 추가'), findsOneWidget);
      await t.enterText(control('open-name-C2'), ' 노트북 ');
      await t.pumpAndSettle();
      expect(checked('open-select-C1'), isFalse);
      expect(control('open-duplicate-C1'), findsNothing);
      expect(checked('open-select-C2'), isFalse);
      expect(control('open-duplicate-C2'), findsNothing);
      await tapVisible(t, control('open-select-C1'));
      await tapVisible(t, control('open-select-C2'));
      expect(checked('open-duplicate-C1'), isFalse);
      expect(checked('open-duplicate-C2'), isFalse);
      expect(checked('open-confirm-quantity-C1'), isTrue);
      expect(checked('open-confirm-quantity-C2'), isTrue);
    },
  );

  testWidgets(
    'an 80-character candidate keeps the shortcut action visible at 320px and 200% text',
    (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final name = '칫솔${'가' * 78}';
      await openReview(
        t,
        review(names: [name]),
        (r, choices) async => receipt(),
        textScale: 2,
      );
      final button = control('open-review-action');
      expect(find.bySemanticsLabel('수량 확인 0/1 · $name 확인하기'), findsOneWidget);
      final paragraphs = t.renderObjectList<RenderParagraph>(
        find.descendant(of: button, matching: find.byType(RichText)),
      );
      final action = paragraphs.firstWhere(
        (p) => p.text.toPlainText().contains('미확인 항목 확인'),
      );
      final verbEnd =
          action.text.toPlainText().indexOf('미확인 항목 확인') + '미확인 항목 확인'.length;
      expect(
        action
            .getBoxesForSelection(
              TextSelection(baseOffset: verbEnd - 1, extentOffset: verbEnd),
            )
            .where(
              (box) =>
                  box.right > box.left &&
                  action.paintBounds.contains(box.toRect().center),
            ),
        isNotEmpty,
      );
      await tapVisible(t, button);
      await t.pumpAndSettle();
      expect(
        t
            .widget<FilledButton>(control('open-confirm-quantity-C1'))
            .focusNode
            ?.hasFocus,
        isTrue,
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'photo first deselection hides controls and restores the same draft',
    (t) async {
      List<OpenChoice>? saved;
      await openReview(t, review(duplicate: true), (r, choices) async {
        saved = choices;
        return receipt();
      });
      expect(control('open-quantity-C1'), findsNothing);
      await tapVisible(t, control('open-select-C1'));
      await t.enterText(control('open-quantity-C1'), '3');
      await tapVisible(t, control('open-confirm-quantity-C1'));
      await tapVisible(t, control('open-duplicate-C1'));
      await tapVisible(t, control('open-select-C1'));
      expect(control('open-quantity-C1'), findsNothing);
      expect(control('open-confirm-quantity-C1'), findsNothing);
      expect(control('open-duplicate-C1'), findsNothing);
      await tapVisible(t, control('open-select-C1'));
      expect(
        t.widget<EditableText>(editable('open-quantity-C1')).controller.text,
        '3',
      );
      expect(quantityConfirmed('open-confirm-quantity-C1'), isTrue);
      expect(
        t.widget<CheckboxListTile>(control('open-duplicate-C1')).value,
        isTrue,
      );
      await tapVisible(t, find.text('선택한 1개 추가'));
      expect(saved!.single.quantity, 3);
      expect(saved!.single.quantityConfirmed, isTrue);
      expect(saved!.single.allowDuplicate, isTrue);
    },
  );

  testWidgets(
    'same-name candidate shortcut names its canonical candidate number',
    (t) async {
      await openReview(
        t,
        review(names: ['충전기', '충전기']),
        (r, choices) async => receipt(),
      );
      await tapVisible(t, control('open-select-C1'));
      expect(
        find.bySemanticsLabel('수량 확인 0/1 · 충전기 · 후보 1 확인하기'),
        findsOneWidget,
      );
      await tapVisible(t, find.text('미확인 항목 확인'));
      expect(
        t
            .widget<FilledButton>(control('open-confirm-quantity-C1'))
            .focusNode!
            .hasFocus,
        isTrue,
      );
      expect(control('open-confirm-quantity-C2'), findsNothing);
    },
  );

  testWidgets(
    'photo first review uses one scroll with large text and keyboard',
    (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      t.view.viewInsets = const FakeViewPadding(bottom: 240);
      addTearDown(t.view.reset);
      await openReview(
        t,
        review(names: ['노트북', '물병', '충전기']),
        (r, choices) async => receipt(),
        textScale: 2,
      );
      expect(
        find.descendant(
          of: find.byType(OpenDiscoveryDialog),
          matching: find.byType(SingleChildScrollView),
        ),
        findsOneWidget,
      );
      await tapVisible(t, find.text('미확인 항목 확인'));
      expect(
        t
            .widget<FilledButton>(control('open-confirm-quantity-C1'))
            .focusNode!
            .hasFocus,
        isTrue,
      );
      expect(control('open-confirm-quantity-C1').hitTestable(), findsOneWidget);
      await tapVisible(t, find.byTooltip('검토 취소'));
      expect(find.byType(OpenDiscoveryDialog), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
}
