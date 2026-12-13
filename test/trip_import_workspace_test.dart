import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/trips/trip_import_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_import_repository.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'dart:async';

import 'auth_ui_test.dart' show FakeAuth;
import 'support/delegating_repository.dart';

class _DelayedImport extends DelegatingRepository
    implements TripImportRepository {
  _DelayedImport(super.inner);
  final pending = Completer<void>();
  bool started = false;
  TripImportRepository get imports => inner as TripImportRepository;
  @override
  Future<TripImportSource> prepareTripImport(String ownerId, int tripId) =>
      imports.prepareTripImport(ownerId, tripId);
  @override
  Future<TripImportReceipt?> findTripImport(
    TripImportRequest request, {
    required bool Function() isCurrent,
  }) => imports.findTripImport(request, isCurrent: isCurrent);
  @override
  Future<TripImportReceipt> createTripFromImport(
    TripImportRequest request, {
    required bool Function() isCurrent,
  }) async {
    started = true;
    await pending.future;
    return imports.createTripFromImport(request, isCurrent: isCurrent);
  }
}

Future<void> _until(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 300; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 20));
    if (done()) return;
  }
  fail('The trip import screen did not reach the expected state');
}

void main() {
  setUpAll(sqfliteFfiInit);
  late SqliteTripRepository repository;
  late FakeAuth auth;
  late Trip source;
  late PackingItem first;
  late PackingItem returnOnly;

  setUp(() async {
    repository = await SqliteTripRepository.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    auth = FakeAuth()
      ..current = const AuthUser(id: 'alice', email: 'a@example.test');
    source = await repository.createTrip('alice', '지난 여행');
    first = await repository.addItem('alice', source.id, '수건', 2, '욕실\n선반');
    returnOnly = await repository.addReturnItem(
      'alice',
      source.id,
      '기념품',
      1,
      '시장',
    );
    await repository.setDepartureChecked('alice', source.id, first.id, true);
    await repository.setReturnChecked('alice', source.id, first.id, true);
    await repository.setReturnTarget('alice', source.id, first.id, false);
  });

  tearDown(() async {
    await auth.events.close();
    await repository.close();
  });

  Future<void> openCreate(
    WidgetTester tester, {
    TripRepository? storage,
  }) async {
    await tester.pumpWidget(
      ChaenggyeotshotApp(auth: auth, repository: storage ?? repository),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dashboard-switch-trip')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('create-trip')));
    await tester.pumpAndSettle();
  }

  Future<void> chooseAll(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('trip-import-open')));
    await tester.pumpAndSettle();
    final sourceTile = find.byKey(Key('trip-import-source-${source.id}'));
    await _until(tester, () => sourceTile.evaluate().isNotEmpty);
    await tester.tap(sourceTile);
    await _until(
      tester,
      () =>
          find.byKey(const Key('trip-import-select-all')).evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('trip-import-select-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('trip-import-use-selection')));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'real new-trip entry offers import and cancel keeps the source data',
    (tester) async {
      final before = await repository.listItems('alice', source.id);
      await openCreate(tester);
      expect(find.text('이전 여행에서 가져오기'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('trip-name')), '다음 여행');
      await tester.tap(find.byKey(const Key('trip-create-close')));
      await tester.pumpAndSettle();
      expect(await repository.listTrips('alice'), hasLength(1));
      final after = await repository.listItems('alice', source.id);
      expect(
        after.map(
          (i) => (
            i.id,
            i.name,
            i.quantity,
            i.memo,
            i.departureChecked,
            i.returnChecked,
          ),
        ),
        before.map(
          (i) => (
            i.id,
            i.name,
            i.quantity,
            i.memo,
            i.departureChecked,
            i.returnChecked,
          ),
        ),
      );
      expect(after.last.id, returnOnly.id);
      expect(after.last.isReturnOnly, isTrue);
    },
  );

  testWidgets(
    'selected source items create an independent trip through the real entry',
    (tester) async {
      final original = await repository.listItems('alice', source.id);
      final record = await repository.saveInspectionRecord(
        'alice',
        source.id,
        ChecklistStage.departure,
        'original-record',
      );
      await openCreate(tester);
      await tester.enterText(find.byKey(const Key('trip-name')), '다음 여행');
      await chooseAll(tester);
      await tester.ensureVisible(find.byKey(const Key('trip-create-save')));
      await tester.tap(find.byKey(const Key('trip-create-save')));
      await _until(
        tester,
        () => find.byKey(const Key('stage-departure')).evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();
      expect(find.text('다음 여행'), findsOneWidget);
      final created = (await repository.listTrips('alice'))
          .singleWhere((trip) => trip.id != source.id);
      expect(
        (
          created.itemCount,
          created.completedCount,
          created.returnCompletedCount,
        ),
        (2, 0, 0),
      );
      final items = await repository.listItems('alice', created.id);
      expect(
        items.map((i) => (i.name, i.quantity, i.memo)),
        original.map((i) => (i.name, i.quantity, i.memo)),
      );
      for (final item in items) {
        expect(original.any((old) => old.id == item.id), isFalse);
        expect(
          (
            item.departureChecked,
            item.returnChecked,
            item.returnTarget,
            item.isReturnOnly,
          ),
          (false, false, true, false),
        );
      }
      expect(
        (await repository.getInspectionRecord(
          'alice',
          record.summary.id,
        )).summary.id,
        record.summary.id,
      );
      final after = await repository.listItems('alice', source.id);
      expect(after.first.departureChecked, isTrue);
      expect(after.first.returnChecked, isTrue);
      expect(after.first.returnTarget, isFalse);
      expect(after.last.isReturnOnly, isTrue);
      await tester.tap(find.byTooltip('뒤로'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('travel-dashboard')), findsOneWidget);
      await tester.tap(find.byKey(const Key('travel-library')));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('trip-card-${source.id}')), findsOneWidget);
      expect(find.byKey(ValueKey('trip-card-${created.id}')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'auth generation invalidates a delayed import before it can commit',
    (tester) async {
      final delayed = _DelayedImport(repository);
      await openCreate(tester, storage: delayed);
      await tester.enterText(find.byKey(const Key('trip-name')), '이전 계정의 초안');
      await chooseAll(tester);
      await tester.tap(find.byKey(const Key('trip-create-save')));
      await tester.pump();
      expect(delayed.started, isTrue);
      auth.switchTo('bob');
      auth.switchTo('alice');
      await tester.pumpAndSettle();
      delayed.pending.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('travel-dashboard')), findsOneWidget);
      expect(find.text('이전 계정의 초안'), findsNothing);
      expect(await repository.listTrips('alice'), hasLength(1));
      expect(await repository.listTrips('bob'), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
