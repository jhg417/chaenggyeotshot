import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:chaenggyeotshot/features/trips/registration_dialog.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

void main() {
  testWidgets('item edit enables only valid changes and keeps a failed draft', (
    t,
  ) async {
    var saves = 0;
    (String, int, String, PackingCategory)? saved;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showPackingItemForm(
                context,
                (key) => RegistrationDialog(
                  key: key,
                  item: true,
                  editing: true,
                  initialName: '여행용 세면도구',
                  initialMemo: '욕실 선반',
                  initialCategory: PackingCategory.toiletries,
                  onSave: (_, _, _) async =>
                      fail('Expected the categorized save'),
                  onSaveItem: (name, quantity, memo, category) async {
                    if (++saves == 1) {
                      throw const RegistrationException('저장 오류 시험');
                    }
                    saved = (name, quantity, memo, category);
                  },
                ),
              ),
              child: const Text('열기'),
            ),
          ),
        ),
      ),
    );
    final save = find.byKey(const Key('packing-item-save'));
    final quantity = find.byKey(const Key('item-quantity'));
    FilledButton button() => t.widget<FilledButton>(save);
    IconButton stepper(String label) => t.widget<IconButton>(
      find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == label,
      ),
    );
    Future<void> enter(String text) async {
      await t.enterText(quantity, text);
      await t.pumpAndSettle();
    }

    await t.tap(find.text('열기'));
    await t.pumpAndSettle();
    expect(button().onPressed, isNull);
    expect(stepper('수량 줄이기').onPressed, isNull);
    await t.tap(find.byTooltip('수량 늘리기'));
    await t.pumpAndSettle();
    expect(button().onPressed, isNotNull);
    await t.tap(find.byTooltip('수량 줄이기'));
    await t.pumpAndSettle();
    expect(button().onPressed, isNull);
    for (final invalid in ['', '-1', '0', '1.5']) {
      await enter(invalid);
      expect(button().onPressed, isNull);
    }
    await enter('9223372036854775807');
    expect(stepper('수량 늘리기').onPressed, isNull);
    await enter('12');
    await t.tap(find.byKey(const Key('item-category')));
    await t.pumpAndSettle();
    await t.tap(find.text('전자기기'));
    await t.pumpAndSettle();
    await t.tap(save);
    await t.pumpAndSettle();
    expect(find.text('저장 오류 시험'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(find.text('전자기기'), findsOneWidget);
    expect(find.text('욕실 선반'), findsOneWidget);
    await t.tap(save);
    await t.pumpAndSettle();
    expect(saved, ('여행용 세면도구', 12, '욕실 선반', PackingCategory.electronics));
    expect(save, findsNothing);
  });

  for (final scale in [1.0, 1.5]) {
    testWidgets(
      'return-only editor separates guidance from name label at scale $scale',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 740));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              inputDecorationTheme: const InputDecorationTheme(
                border: OutlineInputBorder(),
              ),
            ),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showPackingItemForm(
                    context,
                    (key) => RegistrationDialog(
                      key: key,
                      item: true,
                      returnOnly: true,
                      editing: true,
                      initialName: '기념품',
                      initialQuantity: 2,
                      onSave: (_, quantity, memo) async {},
                    ),
                  ),
                  child: const Text('수정 열기'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('수정 열기'));
        await tester.pumpAndSettle();
        final guide = tester.getRect(find.textContaining('출발 목록에는 추가되지 않아요'));
        final label = tester.getRect(find.text('준비물 이름'));
        expect(
          label.top,
          greaterThanOrEqualTo(guide.bottom + 8),
          reason: 'The label must not paint over the return-only guidance.',
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
