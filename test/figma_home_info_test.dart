import 'dart:async';

import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_models.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_widgets.dart';
import 'package:chaenggyeotshot/features/records/record_pages.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_import_picker.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'auth_ui_test.dart' show FakeAuth;

class _MenuAuth extends FakeAuth {
  Completer<void>? signOutGate;
  var signOutCalls = 0;

  @override
  Future<void> signOut() async {
    signOutCalls++;
    await signOutGate?.future;
    await super.signOut();
  }
}

void main() {
  setUpAll(sqfliteFfiInit);
  late SqliteTripRepository repository;
  late _MenuAuth auth;
  late Trip source;
  late PackingItem sourceItem;

  setUp(() async {
    repository = await SqliteTripRepository.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    source = await repository.createTrip('alice', '원본 여행');
    sourceItem = await repository.addItem('alice', source.id, '칫솔', 2, '파우치');
    await repository.setDepartureChecked(
      'alice',
      source.id,
      sourceItem.id,
      true,
    );
    auth = _MenuAuth()
      ..current = const AuthUser(id: 'alice', email: 'alice@example.test');
  });
  tearDown(() async {
    await auth.events.close();
    await repository.close();
  });

  Future<void> mount(WidgetTester t, {bool largeText = false}) async {
    final app = ChaenggyeotshotApp(auth: auth, repository: repository);
    await t.pumpWidget(
      largeText
          ? MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 700),
                textScaler: TextScaler.linear(2),
              ),
              child: app,
            )
          : app,
    );
    await t.pumpAndSettle();
  }

  Future<void> press(WidgetTester t, Finder finder) async {
    await t.ensureVisible(finder);
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  Future<void> openImport(WidgetTester t) async {
    await press(t, find.byKey(const Key('dashboard-switch-trip')));
    await press(t, find.byKey(const Key('create-trip')));
    await t.enterText(find.byKey(const Key('trip-name')), '새 여행');
    await press(t, find.byKey(const Key('trip-import-open')));
  }

  testWidgets(
    'identity is in account menu and records route and logout keep data',
    (t) async {
      await mount(t);
      expect(find.text('alice@example.test'), findsNothing);
      await press(t, find.byKey(const Key('open-records')));
      expect(find.byType(RecordListPage), findsOneWidget);
      await press(t, find.byKey(const Key('travel-home')));
      await press(t, find.byKey(const Key('account-menu')));
      expect(find.text('alice@example.test'), findsOneWidget);
      expect(auth.signOutCalls, 0);
      await press(t, find.text('로그아웃'));
      expect(auth.signOutCalls, 1);
      expect(find.text('로그인'), findsWidgets);
      expect(
        (await repository.listItems(
          'alice',
          source.id,
        )).single.departureChecked,
        isTrue,
      );
      expect((await repository.listTrips('alice')).single.id, source.id);
    },
  );

  testWidgets(
    'pending signout disables another account action until it finishes',
    (t) async {
      await mount(t);
      auth.signOutGate = Completer<void>();
      await press(t, find.byKey(const Key('account-menu')));
      await t.tap(find.text('로그아웃'));
      await t.pump(const Duration(milliseconds: 400));
      expect(
        t.widget<IconButton>(find.byKey(const Key('account-menu'))).onPressed,
        isNull,
      );
      expect(auth.signOutCalls, 1);
      auth.signOutGate!.complete();
      await t.pumpAndSettle();
      expect(find.text('로그인'), findsWidgets);
      expect(auth.signOutCalls, 1);
    },
  );

  testWidgets(
    'account replacement dismisses the old identity menu without logging out the new user',
    (t) async {
      await mount(t);
      await press(t, find.byKey(const Key('account-menu')));
      expect(find.text('alice@example.test'), findsOneWidget);
      auth.switchTo('bob');
      await t.pumpAndSettle();
      expect(find.text('alice@example.test'), findsNothing);
      expect(find.text('로그아웃'), findsNothing);
      await press(t, find.byKey(const Key('account-menu')));
      expect(find.text('bob@example.com'), findsOneWidget);
      expect(auth.signOutCalls, 0);
    },
  );

  for (final returnToOriginal in [false, true]) {
    testWidgets(
      'final review stale account menu cannot sign out after ${returnToOriginal ? 'A-B-A' : 'A-B'} before a frame',
      (t) async {
        await mount(t);
        await press(t, find.byKey(const Key('account-menu')));
        auth.switchTo('bob');
        if (returnToOriginal) auth.switchTo('alice');
        // Drain auth events without rebuilding the previous account's popup.
        await t.idle();
        expect(find.text('alice@example.test'), findsOneWidget);
        await t.tap(find.text('로그아웃'));
        await t.pumpAndSettle();
        expect(auth.signOutCalls, 0);
        expect(auth.current?.id, returnToOriginal ? 'alice' : 'bob');
        expect((await repository.listTrips('alice')).single.id, source.id);
      },
    );
  }

  testWidgets(
    'final review already open account menu cannot sign out during a new mutation',
    (t) async {
      await mount(t);
      await press(t, find.byKey(const Key('open-records')));
      final session = t
          .widget<RecordListPage>(find.byType(RecordListPage))
          .session;
      await press(t, find.byKey(const Key('travel-home')));
      await press(t, find.byKey(const Key('account-menu')));
      final gate = Completer<Trip>();
      final mutation = session.mutate<Trip>(() => gate.future, (_) {});
      expect(session.mutating, isTrue);
      // The popup still contains its formerly enabled action until a frame.
      await t.tap(find.text('로그아웃'));
      final calls = auth.signOutCalls;
      gate.complete(source);
      await mutation;
      await t.pumpAndSettle();
      expect(calls, 0);
      expect(auth.current?.id, 'alice');
      expect(
        (await repository.listItems(
          'alice',
          source.id,
        )).single.departureChecked,
        isTrue,
      );
    },
  );

  testWidgets(
    'account and history remain reachable at 320dp and text 200 percent',
    (t) async {
      t.view.physicalSize = const Size(320, 700);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await mount(t, largeText: true);
      expect(
        t.getSize(find.byKey(const Key('account-menu'))).width,
        greaterThanOrEqualTo(48),
      );
      await press(t, find.byKey(const Key('account-menu')));
      expect(find.text('alice@example.test'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await press(t, find.byKey(const Key('open-records')));
      expect(find.byType(RecordListPage), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'unique import source uses name and copies selection by its real ID',
    (t) async {
      await mount(t);
      await openImport(t);
      expect(find.text('여행 #${source.id}'), findsNothing);
      await press(t, find.byKey(Key('trip-import-source-${source.id}')));
      expect(
        find.descendant(
          of: find.byKey(const Key('trip-import-picker-dialog')),
          matching: find.text(source.name),
        ),
        findsOneWidget,
      );
      await press(t, find.byKey(Key('trip-import-item-${sourceItem.id}')));
      await press(t, find.byKey(const Key('trip-import-use-selection')));
      expect(find.text('원본: ${source.name}'), findsOneWidget);
      await press(t, find.byKey(const Key('trip-create-save')));
      final importedTrip = (await repository.listTrips('alice'))
          .firstWhere((x) => x.name == '새 여행');
      final copied = (await repository.listItems(
        'alice',
        importedTrip.id,
      )).single;
      expect(copied.name, sourceItem.name);
      expect(copied.quantity, 2);
      expect(copied.memo, '파우치');
      expect(copied.departureChecked, isFalse);
      expect(copied.returnChecked, isFalse);
      expect(copied.isImportant, isFalse);
      expect(
        (await repository.listItems(
          'alice',
          source.id,
        )).single.departureChecked,
        isTrue,
      );
    },
  );

  testWidgets(
    'duplicate trip names retain distinguishing numbers and select the correct source',
    (t) async {
      final other = await repository.createTrip('alice', source.name);
      final otherItem = await repository.addItem(
        'alice',
        other.id,
        '충전기',
        1,
        '검정',
      );
      await mount(t);
      await openImport(t);
      expect(find.text('여행 #${source.id}'), findsOneWidget);
      expect(find.text('여행 #${other.id}'), findsOneWidget);
      await press(t, find.byKey(Key('trip-import-source-${other.id}')));
      expect(find.text('${other.name} · 여행 #${other.id}'), findsOneWidget);
      expect(
        find.byKey(Key('trip-import-item-${sourceItem.id}')),
        findsNothing,
      );
      await press(t, find.byKey(Key('trip-import-item-${otherItem.id}')));
      await press(t, find.byKey(const Key('trip-import-use-selection')));
      expect(find.text('원본: ${other.name} · 여행 #${other.id}'), findsOneWidget);
    },
  );

  testWidgets('an unconfirmed source list retains its source number', (
    t,
  ) async {
    final controller = TripController(ownerId: 'alice', repository: repository);
    final snapshot = await repository.prepareTripImport('alice', source.id);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TripImportPicker(
            controller: controller,
            initialSelection: TripImportSelection(
              source: snapshot,
              selectedItems: snapshot.items,
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(controller.hasLoaded, isFalse);
    expect(find.text('${source.name} · 여행 #${source.id}'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets(
    'frozen reason and old verdict remain while model and time are optional detail',
    (t) async {
      const result = RecordAiResult(
        itemId: 1,
        state: RecordAiResultState.stale,
        origin: RecordResultOrigin.openComparison,
        comparisonName: '충전기',
        original: AnalysisVerdict.seen,
        override: AnalysisVerdict.uncertain,
        reason: '흰색 어댑터가 보여요',
        model: 'test-model',
        catalogVersion: 'internal-catalog',
        promptVersion: 'internal-prompt',
        schemaVersion: 3,
        completedAtUtcMs: 1234,
        userUpdatedAtUtcMs: 2345,
      );
      await t.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RecordAiResultView(result: result),
            ),
          ),
        ),
      );
      expect(find.textContaining('저장 당시'), findsOneWidget);
      await press(t, find.text('판정 상세'));
      expect(find.text('AI 분석 설명'), findsOneWidget);
      expect(find.text('흰색 어댑터가 보여요'), findsOneWidget);
      expect(find.text('사용자 수정: 판단 불확실'), findsOneWidget);
      expect(find.textContaining('internal-catalog'), findsNothing);
      expect(find.textContaining('internal-prompt'), findsNothing);
      expect(find.textContaining('test-model'), findsNothing);
      await press(t, find.text('분석 정보'));
      expect(find.text('설정 모델: test-model'), findsOneWidget);
      expect(find.textContaining('분석 완료 시각:'), findsOneWidget);
      expect(find.textContaining('수정 시각:'), findsOneWidget);
      expect(result.catalogVersion, 'internal-catalog');
      expect(result.original, AnalysisVerdict.seen);
    },
  );
}
