import 'package:chaenggyeotshot/features/open_items/open_preparation_layout.dart';
import 'package:chaenggyeotshot/features/trips/return_targets_dialog.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_detail_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);
  late SqliteTripRepository repo;
  late TripController session;
  late TripDetailController detail;
  setUp(() async {
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    final trip = await repo.createTrip('ux-fixture', '검토용 가상 여행');
    await repo.addItem('ux-fixture', trip.id, '휴대전화 충전기', 1, '가상 메모');
    session = TripController(ownerId: 'ux-fixture', repository: repo);
    detail = TripDetailController(session: session, trip: trip);
    await detail.load();
  });
  tearDown(() async {
    detail.dispose();
    session.dispose();
    await repo.close();
  });
  for (final (name, size, scale) in [
    ('normal', const Size(400, 850), 1.0),
    ('small_large_text', const Size(320, 640), 2.0),
    ('landscape_large_text', const Size(640, 320), 2.0),
  ]) {
    testWidgets('return targets layout $name', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => pushOpenPreparation<void>(
                  context,
                  ReturnTargetsDialog(
                    controller: detail,
                    onEdit: (_) async {},
                    onDelete: (_) async {},
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('복귀 점검에 포함됨'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byKey(const Key('return-targets-close')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('return-targets-close')).hitTestable(),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets('each return target switch announces its item name and purpose', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: ReturnTargetsDialog(
            controller: detail,
            onEdit: (_) async {},
            onDelete: (_) async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('휴대전화 충전기 복귀 점검 대상'), findsOneWidget);
    expect(find.byTooltip('휴대전화 충전기 물품 메뉴'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    semantics.dispose();
  });
  testWidgets(
    'large text and keyboard can reach the last of over 100 targets',
    (tester) async {
      for (var i = 0; i < 105; i++) {
        await repo.addItem('ux-fixture', 1, '가상 준비물 $i', 1, '');
      }
      await detail.load();
      final last = detail.items.last;
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => pushOpenPreparation<void>(
                  context,
                  ReturnTargetsDialog(
                    controller: detail,
                    onEdit: (_) async {},
                    onDelete: (_) async {},
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(Key('return-target-${last.id}')));
      final toggle = find.byKey(Key('return-target-${last.id}'));
      final change = tester.widget<Switch>(toggle).onChanged!;
      change(false);
      change(true);
      await tester.pumpAndSettle();
      expect(
        (await repo.listItems('ux-fixture', 1)).last.returnTarget,
        isFalse,
      );
      expect(tester.widget<Switch>(toggle).value, isFalse);
      expect(find.text('복귀 대상 제외'), findsOneWidget);
      final note = find.textContaining('다시 포함하면 기존 체크가 유지돼요');
      await tester.ensureVisible(note);
      await tester.pumpAndSettle();
      expect(note.hitTestable(), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('return-targets-close')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('return-targets-close')).hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('return-targets-close')));
      await tester.pumpAndSettle();
      expect(find.byType(ReturnTargetsDialog), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
