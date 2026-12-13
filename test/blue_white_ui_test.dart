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
  test(
    'silver citron surfaces keep readable text and identifiable controls',
    () {
      final theme = buildAppTheme();
      final colors = theme.colorScheme;
      expect(colors.primary, const Color(0xff314836));
      expect(theme.scaffoldBackgroundColor, const Color(0xfff3f4ed));
      expect(colors.surface, const Color(0xfff3f4ed));
      expect(contrast(citronInk, citronSignal), greaterThanOrEqualTo(4.5));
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
    },
  );

  testWidgets('24 photo items stay compact with independent actions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var checks = 0, evidence = 0, photos = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: ListView.builder(
            itemCount: 24,
            itemBuilder: (_, i) => ChecklistItemTile(
              key: ValueKey('row-$i'),
              item: PackingItem(
                id: i,
                tripId: 1,
                name: '칫솔 $i',
                quantity: 1,
                memo: '',
              ),
              stage: ChecklistStage.departure,
              onChanged: (_) => checks++,
              onEdit: () {},
              onDelete: () {},
              photoStatus: '사진: 재분석 필요',
              onPhotoEvidence: () => evidence++,
              photoThumbnails: [
                SizedBox.square(
                  dimension: 48,
                  child: IconButton(
                    tooltip: '사진 $i 열기',
                    icon: const Icon(Icons.photo),
                    onPressed: () => photos++,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final first = find.byKey(const ValueKey('row-0'));
    expect(tester.getSize(first).height, 52);
    final status = find.byKey(const Key('item-evidence-0'));
    expect(find.byIcon(Icons.info_outline), findsNothing);
    await tester.tap(find.byKey(const Key('item-menu-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('사진 근거 보기'));
    await tester.pumpAndSettle();
    expect([checks, evidence], [0, 1]);
    await tester.tap(find.text('사진: 재분석 필요').first);
    expect([checks, evidence], [0, 2]);
    await tester.tap(status);
    await tester.tap(find.byTooltip('사진 0 열기'));
    expect([checks, evidence, photos], [0, 3, 1]);
    await tester.tap(find.text('칫솔 0'));
    expect(checks, 1);
    await tester.scrollUntilVisible(find.text('칫솔 23'), 400);
    expect(find.text('칫솔 23').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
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
                  photoStatus: '사진: 재분석 필요',
                  onPhotoEvidence: () {},
                  photoThumbnails: List.generate(
                    3,
                    (index) => SizedBox.square(
                      dimension: 48,
                      child: IconButton(
                        tooltip: '근거 사진 ${index + 1}',
                        onPressed: () {},
                        icon: const Icon(Icons.image),
                      ),
                    ),
                  ),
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
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      await tester.ensureVisible(find.text('아주 긴 이름의 충전기'));
      await tester.tap(find.text('아주 긴 이름의 충전기'));
      await tester.pumpAndSettle();
      expect(toggles, 1);
      final lastPhoto = find.byTooltip('근거 사진 3');
      await tester.ensureVisible(lastPhoto);
      expect(lastPhoto.hitTestable(), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('item-menu-1')));
      await tester.tap(find.byKey(const Key('item-menu-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('수정'));
      await tester.pumpAndSettle();
      expect([toggles, edits], [1, 1]);
      expect(tester.takeException(), isNull);
    },
  );
}
