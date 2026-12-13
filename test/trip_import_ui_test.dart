import 'dart:async';

import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_create_dialog.dart';
import 'package:chaenggyeotshot/features/trips/trip_create_form_widgets.dart';
import 'package:chaenggyeotshot/features/trips/trip_import_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_import_repository.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'auth_ui_test.dart' show FakeAuth;
import 'support/delegating_repository.dart';

class _ControlledRepository extends DelegatingRepository
    implements TripImportRepository {
  _ControlledRepository(this.database) : super(database);
  final SqliteTripRepository database;
  Object? createFailure;
  Object? emptyCreateFailure;
  bool pauseEmptyFailure = false;
  bool loseResponse = false;
  Completer<void>? readGate;
  Completer<void>? createGate;
  Completer<void>? emptyCreateGate;
  Completer<void>? findGate;
  Completer<void>? listGate;
  int sourceReads = 0;
  int creates = 0;
  int emptyCreates = 0;
  int finds = 0;
  final requests = <TripImportRequest>[];

  @override
  Future<Trip> createTrip(String ownerId, String name) async {
    emptyCreates++;
    await emptyCreateGate?.future;
    if (emptyCreateFailure != null) {
      if (pauseEmptyFailure) {
        await database.storageHealth.reportFailure(
          StorageFailure.classify(emptyCreateFailure!, write: true),
        );
      }
      throw emptyCreateFailure!;
    }
    return super.createTrip(ownerId, name);
  }

  @override
  Future<List<Trip>> listTrips(String ownerId) async {
    await listGate?.future;
    return super.listTrips(ownerId);
  }

  @override
  Future<TripImportSource> prepareTripImport(String ownerId, int tripId) async {
    sourceReads++;
    await readGate?.future;
    return database.prepareTripImport(ownerId, tripId);
  }

  @override
  Future<TripImportReceipt> createTripFromImport(
    TripImportRequest request, {
    required bool Function() isCurrent,
  }) async {
    creates++;
    requests.add(request);
    await createGate?.future;
    if (createFailure != null) throw createFailure!;
    final result = await database.createTripFromImport(
      request,
      isCurrent: isCurrent,
    );
    if (loseResponse) {
      throw const StorageFailure(StorageFailureCause.resultUnknown);
    }
    return result;
  }

  @override
  Future<TripImportReceipt?> findTripImport(
    TripImportRequest request, {
    required bool Function() isCurrent,
  }) async {
    finds++;
    await findGate?.future;
    return database.findTripImport(request, isCurrent: isCurrent);
  }
}

Future<NavigatorState> _cover(WidgetTester t) async {
  final navigator = Navigator.of(
    t.element(find.byType(TripCreateDialog, skipOffstage: false)),
  );
  unawaited(
    navigator.push<void>(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('임시 복구 화면')),
      ),
    ),
  );
  await t.pump(const Duration(milliseconds: 400));
  return navigator;
}

Future<void> _uncover(WidgetTester t, NavigatorState navigator) async {
  expect(find.text('임시 복구 화면'), findsOneWidget);
  navigator.pop();
  await t.pump(const Duration(milliseconds: 400));
}

Future<void> _press(WidgetTester t, Finder finder) async {
  await t.ensureVisible(finder);
  await t.tap(finder);
  await t.pumpAndSettle();
}

Future<void> _openCreate(
  WidgetTester t,
  TripController controller, {
  bool Function()? isSessionCurrent,
  void Function(Trip?)? onClosed,
  Future<void> Function()? onResumeStorage,
}) async {
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              final result = await Navigator.of(context).push(
                tripFormDialogRoute<Trip>(
                  context,
                  builder: (_) => TripCreateDialog(
                    controller: controller,
                    onResumeStorage: onResumeStorage ?? () async {},
                    isSessionCurrent: isSessionCurrent,
                  ),
                ),
              );
              onClosed?.call(result);
            },
            child: const Text('생성 창 열기'),
          ),
        ),
      ),
    ),
  );
  await _press(t, find.text('생성 창 열기'));
  await t.enterText(find.byKey(const Key('trip-name')), '새 여행');
  await t.pumpAndSettle();
}

Future<void> _selectItems(WidgetTester t, int tripId, List<int> itemIds) async {
  await _press(t, find.byKey(const Key('trip-import-open')));
  await _press(t, find.byKey(Key('trip-import-source-$tripId')));
  for (final id in itemIds) {
    await _press(t, find.byKey(Key('trip-import-item-$id')));
  }
  await _press(t, find.byKey(const Key('trip-import-use-selection')));
}

void main() {
  setUpAll(sqfliteFfiInit);
  late SqliteTripRepository database;
  late _ControlledRepository repository;
  late TripController controller;
  late Trip source;
  late PackingItem first;
  late PackingItem second;
  setUp(() async {
    database = await SqliteTripRepository.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    source = await database.createTrip('alice', '지난 여행');
    first = await database.addItem('alice', source.id, '수건', 2, '욕실용\n흰색');
    second = await database.addReturnItem('alice', source.id, '수건', 3, '');
    repository = _ControlledRepository(database);
    controller = TripController(ownerId: 'alice', repository: repository);
  });
  tearDown(() async {
    if (controller.active) controller.dispose();
    await database.close();
  });

  testWidgets(
    'sheet handle dismisses a draft and restores the same create form',
    (t) async {
      await _openCreate(t, controller);
      final name = find.byKey(const Key('trip-name'));
      final field = t.widget<TextFormField>(name);
      final originalController = field.controller;
      await _press(t, find.byKey(const Key('trip-import-open')));
      final sheet = find.byType(BottomSheet);
      expect(sheet, findsOneWidget);
      expect(name.hitTestable(), findsNothing);
      await _press(t, find.byKey(Key('trip-import-source-${source.id}')));
      await _press(t, find.byKey(Key('trip-import-item-${first.id}')));
      final bounds = t.getRect(sheet);
      final grip = bounds.topCenter + const Offset(0, 22);
      await t.dragFrom(grip, const Offset(0, 25));
      await t.pumpAndSettle();
      expect(sheet, findsOneWidget);
      expect(find.text('1/2개 선택'), findsOneWidget);
      await t.dragFrom(grip, const Offset(0, 260));
      await t.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(
        t.widget<TextFormField>(name).controller,
        same(originalController),
      );
      expect(t.widget<TextFormField>(name).controller!.text, '새 여행');
      expect(find.text('1/2개 선택'), findsNothing);
    },
  );

  testWidgets(
    'quick system back reverses the content transition in the same sheet',
    (t) async {
      await _openCreate(t, controller);
      await _press(t, find.byKey(const Key('trip-import-open')));
      final sheet = find.byType(BottomSheet);
      final initialSheet = t.element(sheet);
      final sourceRow = find.byKey(Key('trip-import-source-${source.id}'));
      await t.tap(sourceRow);
      await t.pump();
      await t.pump(const Duration(milliseconds: 80));
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(t.element(sheet), same(initialSheet));
      expect(sourceRow.hitTestable(), findsOneWidget);
      expect(find.byKey(const Key('trip-name')).hitTestable(), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'item picker combines selection and keeps the main action accessible',
    (t) async {
      await _openCreate(t, controller);
      await _press(t, find.byKey(const Key('trip-import-open')));
      await _press(t, find.byKey(Key('trip-import-source-${source.id}')));
      final dialog = find.byKey(const Key('trip-import-picker-dialog'));
      final master = find.byKey(const Key('trip-import-select-all'));
      final confirm = find.byKey(const Key('trip-import-use-selection'));
      final item = find.byKey(Key('trip-import-item-${first.id}'));
      bool? masterValue() => t.widget<CheckboxListTile>(master).value;
      expect(t.widget<CheckboxListTile>(master).tristate, isTrue);
      expect(masterValue(), isFalse);
      expect(t.getSize(dialog).height, lessThan(455));
      expect(t.getSize(item).height, greaterThanOrEqualTo(48));
      expect(
        find.descendant(of: item, matching: find.text('수건')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: item, matching: find.text('2개')),
        findsOneWidget,
      );
      expect(t.widget<FilledButton>(confirm).onPressed, isNull);
      expect(find.text('0/2개 선택'), findsOneWidget);

      await _press(t, item);
      expect(masterValue(), isNull);
      expect(find.text('1/2개 선택'), findsOneWidget);
      expect(find.text('선택한 준비물 1개 가져오기'), findsOneWidget);
      await _press(t, master);
      expect(masterValue(), isTrue);
      expect(find.text('2/2개 선택'), findsOneWidget);
      await _press(t, master);
      expect(masterValue(), isFalse);
      expect(t.widget<FilledButton>(confirm).onPressed, isNull);

      await t.tap(item);
      await t.pump(const Duration(milliseconds: 30));
      await t.tap(item);
      await t.pump(const Duration(milliseconds: 30));
      await _press(t, item);
      expect(find.text('1/2개 선택'), findsOneWidget);
      await _press(t, confirm);
      expect(find.text('가져올 준비물 1개'), findsOneWidget);
      expect(await database.listTrips('alice'), hasLength(1));
      expect(await database.listItems('alice', source.id), hasLength(2));
    },
  );

  testWidgets(
    'source list filters empty trips and returns to the same dialog',
    (t) async {
      final empty = await database.createTrip('alice', '준비물 없는 여행');
      final dated = await database.createPlannedTrip(
        'alice',
        '출발과 복귀 날짜가 있는 이전 여행의 긴 이름',
        TripPlan(
          startDate: DateTime(2026, 5, 2),
          endDate: DateTime(2026, 5, 8),
        ),
        isCurrent: () => true,
      );
      final onlyReturn = await database.addReturnItem(
        'alice',
        dated.id,
        '우산',
        1,
        '',
      );
      await _openCreate(t, controller);
      await _press(t, find.byKey(const Key('trip-import-open')));
      final picker = find.byKey(const Key('trip-import-picker-dialog'));
      final route = ModalRoute.of(t.element(picker));
      final sourceTile = find.byKey(Key('trip-import-source-${source.id}'));
      final datedTile = find.byKey(Key('trip-import-source-${dated.id}'));
      expect(find.text('준비물을 가져올 여행을 선택하세요.'), findsOneWidget);
      expect(find.byKey(Key('trip-import-source-${empty.id}')), findsNothing);
      expect(
        find.descendant(of: datedTile, matching: find.text('05.02 – 05.08')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: datedTile, matching: find.text('1개')),
        findsOneWidget,
      );
      expect(t.getTopLeft(datedTile).dy, lessThan(t.getTopLeft(sourceTile).dy));
      expect(t.getSize(picker).height, lessThan(360));
      await _press(t, datedTile);
      expect(ModalRoute.of(t.element(picker)), same(route));
      expect(
        find.byKey(Key('trip-import-item-${onlyReturn.id}')),
        findsOneWidget,
      );
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(ModalRoute.of(t.element(picker)), same(route));
      expect(datedTile, findsOneWidget);
      await _press(t, find.byKey(const Key('trip-import-close')));
      expect(find.text('새 여행'), findsOneWidget);
      expect(await database.listTrips('alice'), hasLength(3));
    },
  );

  testWidgets('empty source list is distinct from a failed read', (t) async {
    await database.deleteTrip('alice', source.id);
    await database.createTrip('alice', '빈 여행');
    await _openCreate(t, controller);
    await _press(t, find.byKey(const Key('trip-import-open')));
    expect(find.text('가져올 준비물이 있는 여행이 없어요.'), findsOneWidget);
    expect(find.byKey(const Key('trip-import-read-retry')), findsNothing);
    await _press(t, find.byKey(const Key('trip-import-close')));
    expect(find.text('새 여행'), findsOneWidget);
  });

  testWidgets(
    'final review failed source list refresh retains cached source identifiers until verified',
    (t) async {
      await _openCreate(t, controller);
      await _press(t, find.byKey(const Key('trip-import-open')));
      await _press(t, find.byKey(Key('trip-import-source-${source.id}')));
      repository.listGate = Completer<void>();
      await t.tap(find.byKey(const Key('trip-import-change-source')));
      await t.pump();
      final pendingLabel = find.text('여행 #${source.id}').evaluate().isNotEmpty;
      repository.listGate!.completeError(
        StateError('synthetic list read failed'),
      );
      await t.pumpAndSettle();
      expect(pendingLabel, isTrue);
      expect(find.text('여행 #${source.id}'), findsOneWidget);
      expect(find.text('가져올 준비물이 있는 여행이 없어요.'), findsNothing);
      repository.listGate = null;
      await _press(t, find.byKey(const Key('trip-import-read-retry')));
      expect(
        find.byKey(Key('trip-import-source-${source.id}')),
        findsOneWidget,
      );
      expect(find.text('여행 #${source.id}'), findsNothing);
      expect((await database.listItems('alice', source.id)).map((i) => i.id), [
        first.id,
        second.id,
      ]);
    },
  );
  testWidgets('new trip exposes optional import before any write', (t) async {
    final auth = FakeAuth()
      ..current = const AuthUser(id: 'alice', email: 'alice@example.com');
    addTearDown(auth.events.close);
    await t.pumpWidget(ChaenggyeotshotApp(auth: auth, repository: database));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('dashboard-switch-trip')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('create-trip')));
    await t.pumpAndSettle();
    expect(find.text('이전 여행에서 가져오기'), findsOneWidget);
    expect(find.byKey(const Key('trip-name')), findsOneWidget);
    expect(await database.listTrips('alice'), hasLength(1));
  });

  testWidgets('only selected source rows create a new independent trip', (
    t,
  ) async {
    Trip? opened;
    await _openCreate(t, controller, onClosed: (trip) => opened = trip);
    await _selectItems(t, source.id, [second.id]);
    expect(await database.listTrips('alice'), hasLength(1));
    await _press(t, find.byKey(const Key('trip-create-save')));
    expect(opened?.name, '새 여행');
    final items = await database.listItems('alice', opened!.id);
    expect(items, hasLength(1));
    expect(items.single.quantity, 3);
    expect(items.single.isReturnOnly, isFalse);
    expect(items.single.returnChecked, isFalse);
    expect(items.single.departureChecked, isFalse);
    expect(find.byType(TripCreateDialog), findsNothing);
  });

  testWidgets(
    'editing then cancelling keeps the previous confirmed selection',
    (t) async {
      await _openCreate(t, controller);
      await _selectItems(t, source.id, [first.id]);
      await _press(t, find.byKey(const Key('trip-import-edit-selection')));
      await _press(t, find.byKey(Key('trip-import-item-${second.id}')));
      await _press(t, find.byKey(const Key('trip-import-close')));
      expect(find.text('가져올 준비물 1개'), findsOneWidget);
      expect(find.text('새 여행'), findsOneWidget);
      await _press(t, find.byKey(const Key('trip-create-save')));
      expect(repository.requests.single.selectedItems.map((item) => item.id), [
        first.id,
      ]);
    },
  );

  testWidgets('zero selection and cancellation do not create any trip', (
    t,
  ) async {
    await _openCreate(t, controller);
    await _press(t, find.byKey(const Key('trip-import-open')));
    await _press(t, find.byKey(Key('trip-import-source-${source.id}')));
    expect(
      t
          .widget<FilledButton>(
            find.byKey(const Key('trip-import-use-selection')),
          )
          .onPressed,
      isNull,
    );
    expect(
      t
          .widget<CheckboxListTile>(
            find.byKey(Key('trip-import-item-${first.id}')),
          )
          .value,
      isFalse,
    );
    await _press(t, find.byKey(const Key('trip-import-close')));
    await _press(t, find.byKey(const Key('trip-create-close')));
    expect(await database.listTrips('alice'), hasLength(1));
    expect(repository.creates, 0);
  });

  testWidgets(
    'clearing an import preserves the existing empty trip create route',
    (t) async {
      Trip? opened;
      await _openCreate(t, controller, onClosed: (trip) => opened = trip);
      await _selectItems(t, source.id, [first.id]);
      await _press(t, find.byKey(const Key('trip-import-clear-selection')));
      expect(find.widgetWithText(FilledButton, '여행 만들기'), findsOneWidget);
      await _press(t, find.byKey(const Key('trip-create-save')));
      expect(opened, isNotNull);
      expect(await database.listItems('alice', opened!.id), isEmpty);
      expect(repository.creates, 0);
    },
  );

  testWidgets(
    'empty create unknown result still requires list check and duplicate acknowledgement',
    (t) async {
      repository.emptyCreateFailure = const StorageFailure(
        StorageFailureCause.resultUnknown,
      );
      await _openCreate(t, controller);
      await _press(t, find.byKey(const Key('trip-create-save')));
      expect(
        t
            .widget<FilledButton>(find.byKey(const Key('trip-create-save')))
            .onPressed,
        isNull,
      );
      expect(find.byKey(const Key('trip-import-open')), findsNothing);
      await _press(t, find.byKey(const Key('registration-check-list')));
      expect(find.text('• 지난 여행'), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(find.byKey(const Key('trip-create-save')))
            .onPressed,
        isNull,
      );
      await _press(t, find.byType(Checkbox));
      repository.emptyCreateFailure = null;
      await _press(t, find.byKey(const Key('trip-create-save')));
      expect((await database.listTrips('alice')).last.name, '새 여행');
    },
  );

  testWidgets(
    'empty unknown create resumes protected storage before checking the list',
    (t) async {
      repository
        ..emptyCreateFailure = const StorageFailure(
          StorageFailureCause.resultUnknown,
        )
        ..pauseEmptyFailure = true;
      var resumed = 0;
      await _openCreate(
        t,
        controller,
        onResumeStorage: () async {
          resumed++;
          await database.recheckStorage();
          await database.resumeStorage();
        },
      );
      await _press(t, find.byKey(const Key('trip-create-save')));
      expect(database.storageHealth.isPaused, isTrue);
      expect(find.text('새 여행'), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(find.byKey(const Key('trip-create-save')))
            .onPressed,
        isNull,
      );
      await _press(t, find.byKey(const Key('registration-check-list')));
      expect(resumed, 1);
      expect(database.storageHealth.canWrite, isTrue);
      expect(find.text('• 지난 여행'), findsOneWidget);
      expect(find.text('새 여행'), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(find.byKey(const Key('trip-create-save')))
            .onPressed,
        isNull,
      );
      await _press(t, find.byType(Checkbox));
      repository.emptyCreateFailure = null;
      await _press(t, find.byKey(const Key('trip-create-save')));
      expect((await database.listTrips('alice')).last.name, '새 여행');
      expect(await database.listTrips('alice'), hasLength(2));
    },
  );

  testWidgets(
    'failed empty-create storage inspection preserves input and locks duplicate retry',
    (t) async {
      repository
        ..emptyCreateFailure = const StorageFailure(
          StorageFailureCause.resultUnknown,
        )
        ..pauseEmptyFailure = true;
      var inspectionFails = true;
      await _openCreate(
        t,
        controller,
        onResumeStorage: () async {
          if (inspectionFails) {
            throw const StorageFailure(StorageFailureCause.access);
          }
          await database.recheckStorage();
          await database.resumeStorage();
        },
      );
      await _press(t, find.byKey(const Key('trip-create-save')));
      await _press(t, find.byKey(const Key('registration-check-list')));
      expect(database.storageHealth.isPaused, isTrue);
      expect(find.text('새 여행'), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing);
      expect(
        t
            .widget<FilledButton>(find.byKey(const Key('trip-create-save')))
            .onPressed,
        isNull,
      );
      inspectionFails = false;
      await _press(t, find.byKey(const Key('registration-check-list')));
      expect(find.text('• 지난 여행'), findsOneWidget);
      expect(find.byType(Checkbox), findsOneWidget);
      expect(await database.listTrips('alice'), hasLength(1));
    },
  );

  testWidgets('source emptied after listing stays on the travel step', (
    t,
  ) async {
    final other = await database.createTrip('alice', '지난 여행');
    final item = await database.addItem('alice', other.id, '장갑', 1, '');
    await _openCreate(t, controller);
    await _press(t, find.byKey(const Key('trip-import-open')));
    final row = find.byKey(Key('trip-import-source-${other.id}'));
    expect(row, findsOneWidget);
    expect(find.text('여행 #${other.id}'), findsOneWidget);
    await database.deleteItem('alice', other.id, item.id);
    await _press(t, row);
    expect(row, findsNothing);
    expect(find.text('이 여행에는 가져올 준비물이 없어요.'), findsOneWidget);
    expect(find.byKey(const Key('trip-import-use-selection')), findsNothing);
    expect(await database.listTrips('alice'), hasLength(2));
  });

  testWidgets(
    'long source list keeps its position and ignores rapid repeat taps',
    (t) async {
      for (var i = 0; i < 18; i++) {
        final trip = await database.createTrip('alice', '이전 여행 ${i + 1}');
        await database.addItem('alice', trip.id, '책', 1, '');
      }
      await _openCreate(t, controller);
      await _press(t, find.byKey(const Key('trip-import-open')));
      final list = find.byKey(
        const PageStorageKey('trip-import-source-scroll'),
      );
      final scrollable = find.descendant(
        of: list,
        matching: find.byType(Scrollable),
      );
      await t.drag(list, const Offset(0, -380));
      await t.pumpAndSettle();
      final position = t.state<ScrollableState>(scrollable).position.pixels;
      expect(position, greaterThan(100));
      final visible = find.byKey(Key('trip-import-source-${source.id + 10}'));
      expect(visible.hitTestable(), findsOneWidget);
      repository.readGate = Completer<void>();
      await t.tap(visible);
      await t.tap(visible);
      await t.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(repository.sourceReads, 1);
      repository.readGate!.complete();
      await t.pumpAndSettle();
      expect(
        find.byKey(const Key('trip-import-use-selection')),
        findsOneWidget,
      );
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(
        t.state<ScrollableState>(scrollable).position.pixels,
        closeTo(position, 1),
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'source replacement requires explicit confirmation with selected count',
    (t) async {
      final other = await database.createTrip('alice', '다른 여행');
      await database.addItem('alice', other.id, '충전기', 1, '');
      await _openCreate(t, controller);
      await _selectItems(t, source.id, [first.id]);
      await _press(t, find.byKey(const Key('trip-import-edit-selection')));
      await _press(t, find.byKey(const Key('trip-import-change-source')));
      expect(find.textContaining('선택한 준비물 1개를 해제'), findsOneWidget);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      await _press(t, find.text('취소').last);
      expect(
        t
            .widget<CheckboxListTile>(
              find.byKey(Key('trip-import-item-${first.id}')),
            )
            .value,
        isTrue,
      );
      await _press(t, find.byKey(const Key('trip-import-change-source')));
      await _press(
        t,
        find.byKey(const Key('trip-import-confirm-source-change')),
      );
      expect(find.byKey(Key('trip-import-source-${other.id}')), findsOneWidget);
      expect(find.byKey(Key('trip-import-item-${first.id}')), findsNothing);
    },
  );

  testWidgets(
    'stale source reload keeps unchanged selected rows and unselects edits',
    (t) async {
      await _openCreate(t, controller);
      await _selectItems(t, source.id, [first.id, second.id]);
      await database.updateItem('alice', source.id, second.id, '바뀐 수건', 4, '');
      await _press(t, find.byKey(const Key('trip-create-save')));
      expect(find.text('새 여행'), findsOneWidget);
      expect(await database.listTrips('alice'), hasLength(1));
      await _press(t, find.byKey(const Key('trip-import-refresh-selection')));
      expect(
        t
            .widget<CheckboxListTile>(
              find.byKey(Key('trip-import-item-${first.id}')),
            )
            .value,
        isTrue,
      );
      expect(
        t
            .widget<CheckboxListTile>(
              find.byKey(Key('trip-import-item-${second.id}')),
            )
            .value,
        isFalse,
      );
      expect(find.textContaining('내용이 바뀐 1개'), findsOneWidget);
      await _press(t, find.byKey(const Key('trip-import-use-selection')));
      expect(find.text('가져올 준비물 1개'), findsOneWidget);
    },
  );

  testWidgets(
    'lost commit response locks the draft and confirms the saved trip once',
    (t) async {
      Trip? opened;
      repository.loseResponse = true;
      await _openCreate(t, controller, onClosed: (trip) => opened = trip);
      await _selectItems(t, source.id, [first.id]);
      await _press(t, find.byKey(const Key('trip-create-save')));
      expect(
        t.widget<TextFormField>(find.byKey(const Key('trip-name'))).enabled,
        isFalse,
      );
      expect(
        t
            .widget<FilledButton>(find.byKey(const Key('trip-create-save')))
            .onPressed,
        isNull,
      );
      expect(opened, isNull);
      await _press(t, find.byKey(const Key('trip-import-check-result')));
      expect(opened?.name, '새 여행');
      expect(repository.creates, 1);
      expect(repository.finds, 1);
      expect(await database.listTrips('alice'), hasLength(2));
    },
  );

  testWidgets(
    'missing receipt enables a manual retry with the original request key',
    (t) async {
      repository.createFailure = const StorageFailure(
        StorageFailureCause.resultUnknown,
      );
      await _openCreate(t, controller);
      await _selectItems(t, source.id, [first.id]);
      await _press(t, find.byKey(const Key('trip-create-save')));
      await _press(t, find.byKey(const Key('trip-import-check-result')));
      expect(find.text('같은 요청으로 다시 저장'), findsOneWidget);
      expect(
        t.widget<TextFormField>(find.byKey(const Key('trip-name'))).enabled,
        isFalse,
      );
      repository.createFailure = null;
      await _press(t, find.byKey(const Key('trip-create-save')));
      expect(repository.creates, 2);
      expect(
        repository.requests[0].requestId,
        repository.requests[1].requestId,
      );
      expect(await database.listTrips('alice'), hasLength(2));
    },
  );

  testWidgets(
    'deleted destination receipt returns to the list without recreating it',
    (t) async {
      repository.loseResponse = true;
      await _openCreate(t, controller);
      await _selectItems(t, source.id, [first.id]);
      await _press(t, find.byKey(const Key('trip-create-save')));
      final saved = (await database.listTrips('alice')).last;
      await database.deleteTrip('alice', saved.id);
      await _press(t, find.byKey(const Key('trip-import-check-result')));
      expect(find.textContaining('이미 삭제되었어요'), findsOneWidget);
      await _press(t, find.text('여행 목록으로'));
      expect(find.byType(TripCreateDialog), findsNothing);
      expect(repository.creates, 1);
      expect(await database.listTrips('alice'), hasLength(1));
    },
  );

  testWidgets('known storage failure preserves editable input and selection', (
    t,
  ) async {
    repository.createFailure = const StorageFailure(
      StorageFailureCause.noSpace,
    );
    await _openCreate(t, controller);
    await _selectItems(t, source.id, [first.id]);
    await _press(t, find.byKey(const Key('trip-create-save')));
    expect(find.textContaining('저장 공간이 부족'), findsOneWidget);
    expect(find.text('가져올 준비물 1개'), findsOneWidget);
    expect(
      t.widget<TextFormField>(find.byKey(const Key('trip-name'))).enabled,
      isTrue,
    );
    await t.enterText(find.byKey(const Key('trip-name')), '고친 이름');
    repository.createFailure = null;
    await _press(t, find.byKey(const Key('trip-create-save')));
    expect((await database.listTrips('alice')).last.name, '고친 이름');
  });

  testWidgets('cancelled picker ignores its late source read', (t) async {
    await _openCreate(t, controller);
    await _press(t, find.byKey(const Key('trip-import-open')));
    repository.readGate = Completer<void>();
    await t.tap(find.byKey(Key('trip-import-source-${source.id}')));
    await t.pump();
    await t.tap(find.byKey(const Key('trip-import-close')));
    await t.pumpAndSettle();
    repository.readGate!.complete();
    await t.pumpAndSettle();
    expect(find.text('새 여행'), findsOneWidget);
    expect(find.text('이전 여행에서 가져오기'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'source read failure offers explicit storage inspection before retry',
    (t) async {
      await _openCreate(
        t,
        controller,
        onResumeStorage: () async {
          await database.recheckStorage();
          await database.resumeStorage();
        },
      );
      await database.storageHealth.reportFailure(
        const StorageFailure(StorageFailureCause.access),
      );
      await _press(t, find.byKey(const Key('trip-import-open')));
      expect(find.textContaining('저장 자료에 접근하지 못했어요'), findsOneWidget);
      expect(find.text('가져올 준비물이 있는 여행이 없어요.'), findsNothing);
      await _press(t, find.byKey(const Key('trip-import-read-retry')));
      expect(
        find.byKey(Key('trip-import-source-${source.id}')),
        findsOneWidget,
      );
      expect(database.storageHealth.canWrite, isTrue);
    },
  );

  testWidgets(
    'invalidated session prevents a pending create from opening or storing',
    (t) async {
      var current = true;
      Trip? opened;
      await _openCreate(
        t,
        controller,
        isSessionCurrent: () => current,
        onClosed: (trip) => opened = trip,
      );
      await _selectItems(t, source.id, [first.id]);
      repository.createGate = Completer<void>();
      await t.tap(find.byKey(const Key('trip-create-save')));
      await t.pump();
      current = false;
      controller.dispose();
      repository.createGate!.complete();
      await t.pump(const Duration(milliseconds: 200));
      expect(opened, isNull);
      expect(await database.listTrips('alice'), hasLength(1));
      expect(t.takeException(), isNull);
      await t.pumpWidget(const MaterialApp(home: SizedBox()));
    },
  );

  testWidgets(
    '320px text two and keyboard keeps final actions reachable beyond 20 rows',
    (t) async {
      await t.binding.setSurfaceSize(const Size(320, 568));
      t.platformDispatcher.textScaleFactorTestValue = 2;
      t.view.viewInsets = const FakeViewPadding(bottom: 250);
      addTearDown(() async {
        await t.binding.setSurfaceSize(null);
        t.platformDispatcher.clearTextScaleFactorTestValue();
        t.view.resetViewInsets();
      });
      for (var index = 0; index < 21; index++) {
        await database.addItem(
          'alice',
          source.id,
          '아주 긴 준비물 이름 $index',
          1,
          '여러 줄\n긴 메모',
        );
      }
      await _openCreate(t, controller);
      await _press(t, find.byKey(const Key('trip-import-open')));
      await _press(t, find.byKey(Key('trip-import-source-${source.id}')));
      await _press(t, find.byKey(const Key('trip-import-select-all')));
      expect(find.text('23/23개 선택'), findsOneWidget);
      await _press(t, find.byKey(const Key('trip-import-use-selection')));
      expect(find.text('가져올 준비물 23개'), findsOneWidget);
      await t.ensureVisible(find.byKey(const Key('trip-create-save')));
      expect(
        find.byKey(const Key('trip-create-save')).hitTestable(),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'covered empty save keeps its committed trip and resumes without another create',
    (t) async {
      Trip? opened;
      repository.emptyCreateGate = Completer<void>();
      await _openCreate(t, controller, onClosed: (trip) => opened = trip);
      await t.tap(find.byKey(const Key('trip-create-save')));
      await t.pump();
      final navigator = await _cover(t);
      repository.emptyCreateGate!.complete();
      await t.pumpAndSettle();
      expect(opened, isNull);
      expect(find.text('임시 복구 화면'), findsOneWidget);
      expect(await database.listTrips('alice'), hasLength(2));
      await _uncover(t, navigator);
      expect(find.text('저장한 여행 열기'), findsOneWidget);
      expect(
        t.widget<TextFormField>(find.byKey(const Key('trip-name'))).enabled,
        isFalse,
      );
      await _press(t, find.text('저장한 여행 열기'));
      expect(opened?.id, (await database.listTrips('alice')).last.id);
      expect(repository.emptyCreates, 1);
      expect(await database.listTrips('alice'), hasLength(2));
    },
  );

  testWidgets(
    'covered import save preserves its result without closing the covering route',
    (t) async {
      Trip? opened;
      await _openCreate(t, controller, onClosed: (trip) => opened = trip);
      await _selectItems(t, source.id, [first.id]);
      repository.createGate = Completer<void>();
      await t.tap(find.byKey(const Key('trip-create-save')));
      await t.pump();
      final navigator = await _cover(t);
      repository.createGate!.complete();
      await t.pumpAndSettle();
      expect(opened, isNull);
      expect(await database.listTrips('alice'), hasLength(2));
      await _uncover(t, navigator);
      await _press(t, find.text('저장한 여행 열기'));
      expect(opened?.id, (await database.listTrips('alice')).last.id);
      expect(repository.creates, 1);
    },
  );

  testWidgets('covered saved-result lookup resumes with the same saved trip', (
    t,
  ) async {
    Trip? opened;
    repository.loseResponse = true;
    await _openCreate(t, controller, onClosed: (trip) => opened = trip);
    await _selectItems(t, source.id, [first.id]);
    await _press(t, find.byKey(const Key('trip-create-save')));
    final savedId = (await database.listTrips('alice')).last.id;
    repository.findGate = Completer<void>();
    await t.tap(find.byKey(const Key('trip-import-check-result')));
    await t.pump();
    final navigator = await _cover(t);
    repository.findGate!.complete();
    await t.pumpAndSettle();
    expect(opened, isNull);
    await _uncover(t, navigator);
    await _press(t, find.text('저장한 여행 열기'));
    expect(opened?.id, savedId);
    expect(repository.creates, 1);
    expect(await database.listTrips('alice'), hasLength(2));
  });

  testWidgets(
    'covered source read releases its own loading and keeps the loaded rows',
    (t) async {
      await _openCreate(t, controller);
      await _press(t, find.byKey(const Key('trip-import-open')));
      repository.readGate = Completer<void>();
      await t.tap(find.byKey(Key('trip-import-source-${source.id}')));
      await t.pump();
      final navigator = await _cover(t);
      repository.readGate!.complete();
      await t.pumpAndSettle();
      await _uncover(t, navigator);
      expect(find.byKey(Key('trip-import-item-${first.id}')), findsOneWidget);
      await _press(t, find.byKey(Key('trip-import-item-${first.id}')));
      await _press(t, find.byKey(const Key('trip-import-use-selection')));
      expect(find.text('가져올 준비물 1개'), findsOneWidget);
      expect(repository.creates, 0);
    },
  );

  testWidgets(
    'covered empty-create list lookup finishes and preserves manual duplicate acknowledgement',
    (t) async {
      repository.emptyCreateFailure = const StorageFailure(
        StorageFailureCause.resultUnknown,
      );
      await _openCreate(t, controller);
      await _press(t, find.byKey(const Key('trip-create-save')));
      repository.listGate = Completer<void>();
      await t.tap(find.byKey(const Key('registration-check-list')));
      await t.pump();
      final navigator = await _cover(t);
      repository.listGate!.complete();
      await t.pumpAndSettle();
      await _uncover(t, navigator);
      expect(find.text('• 지난 여행'), findsOneWidget);
      expect(find.byType(Checkbox), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(find.byKey(const Key('trip-create-save')))
            .onPressed,
        isNull,
      );
      await _press(t, find.byType(Checkbox));
      repository.emptyCreateFailure = null;
      await _press(t, find.byKey(const Key('trip-create-save')));
      expect(await database.listTrips('alice'), hasLength(2));
    },
  );

  testWidgets(
    'covered trip-list read finishes before returning to source selection',
    (t) async {
      await _openCreate(t, controller);
      repository.listGate = Completer<void>();
      await t.tap(find.byKey(const Key('trip-import-open')));
      await t.pump();
      final navigator = await _cover(t);
      repository.listGate!.complete();
      await t.pumpAndSettle();
      await _uncover(t, navigator);
      await _press(t, find.byKey(Key('trip-import-source-${source.id}')));
      expect(find.byKey(Key('trip-import-item-${first.id}')), findsOneWidget);
      expect(await database.listTrips('alice'), hasLength(1));
    },
  );

  testWidgets(
    'removing the original create route invalidates pending import even under a cover',
    (t) async {
      Trip? opened;
      await _openCreate(t, controller, onClosed: (trip) => opened = trip);
      await _selectItems(t, source.id, [first.id]);
      final originalRoute = ModalRoute.of(
        t.element(find.byType(TripCreateDialog)),
      )!;
      repository.createGate = Completer<void>();
      await t.tap(find.byKey(const Key('trip-create-save')));
      await t.pump();
      final navigator = await _cover(t);
      navigator.removeRoute(originalRoute);
      await t.pump();
      repository.createGate!.complete();
      await t.pumpAndSettle();
      expect(find.text('임시 복구 화면'), findsOneWidget);
      expect(opened, isNull);
      expect(controller.active, isTrue);
      expect(await database.listTrips('alice'), hasLength(1));
      expect(t.takeException(), isNull);
    },
  );
}
