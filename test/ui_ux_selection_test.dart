import 'package:chaenggyeotshot/features/trips/return_targets_dialog.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_create_dialog.dart';
import 'package:chaenggyeotshot/features/trips/trip_detail_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_import_picker.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);
  late SqliteTripRepository repository;
  late TripController controller;
  late Trip trip;
  setUp(() async {
    repository = await SqliteTripRepository.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    trip = await repository.createTrip('ui-fixture', '이전 여행');
    controller = TripController(ownerId: 'ui-fixture', repository: repository);
  });
  tearDown(() async {
    controller.dispose();
    await repository.close();
  });

  testWidgets('return targets distinguish duplicates without changing checks', (
    tester,
  ) async {
    final first = await repository.addItem(
      'ui-fixture',
      trip.id,
      '충전기',
      1,
      '책상',
    );
    final second = await repository.addItem(
      'ui-fixture',
      trip.id,
      '충전기',
      2,
      '침대',
    );
    final third = await repository.addItem('ui-fixture', trip.id, '수건', 1, '');
    final fourth = await repository.addItem('ui-fixture', trip.id, '수건', 1, '');
    await repository.setDepartureChecked('ui-fixture', trip.id, first.id, true);
    final detail = TripDetailController(session: controller, trip: trip);
    await detail.load();
    addTearDown(detail.dispose);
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
    // The visible subject and the accessible switch must refer to the same ID.
    Finder target(int id) => find.byKey(Key('return-target-$id'));
    for (final (id, subject) in [
      (first.id, '충전기 · 책상'),
      (second.id, '충전기 · 침대'),
      (third.id, '수건 · 항목 3'),
      (fourth.id, '수건 · 항목 4'),
    ]) {
      final row = find.byKey(ValueKey(id));
      await tester.ensureVisible(target(id));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: row, matching: find.text(subject)),
        findsOneWidget,
      );
      expect(tester.getSemantics(target(id)).label, '$subject 복귀 점검 대상');
      expect(tester.widget<Switch>(target(id)).value, isTrue);
    }
    await tester.ensureVisible(target(second.id));
    await tester.pumpAndSettle();
    await tester.tap(target(second.id));
    await tester.pumpAndSettle();
    final items = await repository.listItems('ui-fixture', trip.id);
    expect(items.map((i) => i.id), [first.id, second.id, third.id, fourth.id]);
    for (final item in items) {
      expect(item.departureChecked, item.id == first.id);
      expect(item.returnChecked, isFalse);
      expect(item.returnTarget, item.id != second.id);
      expect(tester.widget<Switch>(target(item.id)).value, item.returnTarget);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    semantics.dispose();
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'import selection action remains reachable with 30 rows $scale',
      (tester) async {
        for (var i = 0; i < 30; i++) {
          await repository.addItem('ui-fixture', trip.id, '준비물 $i', 1, '메모 $i');
        }
        final source = await repository.prepareTripImport(
          'ui-fixture',
          trip.id,
        );
        tester.view.physicalSize = const Size(320, 700);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: Scaffold(
              body: TripImportPicker(
                controller: controller,
                initialSelection: TripImportSelection(
                  source: source,
                  selectedItems: source.items,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final confirm = find.byKey(const Key('trip-import-use-selection'));
        expect(confirm.hitTestable(), findsOneWidget);
        expect(find.text('선택한 준비물 30개 가져오기').hitTestable(), findsOneWidget);
        await tester.scrollUntilVisible(
          find.byKey(Key('trip-import-item-${source.items.last.id}')),
          100,
          scrollable: find.descendant(
            of: find.byKey(const Key('trip-import-picker-scroll')),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.pumpAndSettle();
        expect(confirm.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('known empty trips hide import; failed lookup keeps its route', (
    tester,
  ) async {
    await repository.deleteTrip('ui-fixture', trip.id);
    await controller.load();
    Future<void> show() => tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: TripCreateDialog(
            controller: controller,
            onResumeStorage: () async {},
          ),
        ),
      ),
    );
    await show();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('trip-import-open')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.error = '조회 실패';
    await show();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('trip-import-open')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
