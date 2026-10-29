import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:chaenggyeotshot/features/trips/registration_dialog.dart';

void main() {
  for (final scale in [1.0, 1.5]) {
    testWidgets(
      'return-only editor separates guidance from floating name label at scale $scale',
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
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => RegistrationDialog(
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
          reason: 'The floating label must not paint over the return-only guidance.',
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
