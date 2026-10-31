import 'package:chaenggyeotshot/features/trips/checklist_widgets.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double contrast(Color foreground, Color background) {
  final a = foreground.computeLuminance();
  final b = background.computeLuminance();
  return ((a > b ? a : b) + .05) / ((a < b ? a : b) + .05);
}

void main() {
  test('blue white surfaces keep readable text and identifiable controls', () {
    final theme = buildAppTheme();
    final colors = theme.colorScheme;
    expect(colors.primary, const Color(0xff345fc6));
    expect(theme.scaffoldBackgroundColor, const Color(0xfff7f9fc));
    expect(colors.surface, Colors.white);
    expect(
      contrast(colors.onSurface, colors.surface),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      contrast(colors.onSurfaceVariant, colors.surface),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      contrast(colors.primary, colors.primaryContainer),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      contrast(colors.primary, colors.onPrimary),
      greaterThanOrEqualTo(4.5),
    );
  });

  testWidgets(
    'summary and rows use a compact plain list with accessible actions',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      var toggles = 0;
      var edits = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: ListView(
              children: [
                const ChecklistSummary(
                  stage: ChecklistStage.departure,
                  total: 2,
                  completed: 1,
                  progress: .5,
                ),
                ChecklistItemTile(
                  item: const PackingItem(
                    id: 1,
                    tripId: 1,
                    name: '아주 긴 이름의 충전기',
                    quantity: 999,
                    memo: '메모 첫 줄\n메모 둘째 줄',
                  ),
                  stage: ChecklistStage.departure,
                  onChanged: (_) => toggles++,
                  onEdit: () => edits++,
                  onDelete: () {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Card), findsNothing);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .minHeight,
        lessThanOrEqualTo(5),
      );
      await tester.ensureVisible(find.text('아주 긴 이름의 충전기'));
      await tester.tap(find.text('아주 긴 이름의 충전기'));
      await tester.pumpAndSettle();
      expect(toggles, 1);
      await tester.tap(find.byKey(const Key('item-menu-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('수정'));
      await tester.pumpAndSettle();
      expect([toggles, edits], [1, 1]);
      expect(tester.takeException(), isNull);
    },
  );
}
