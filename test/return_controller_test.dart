import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_detail_controller.dart';

import 'support/delegating_repository.dart';

class ControlledReturnRepository extends DelegatingRepository {
  ControlledReturnRepository(super.inner);
  Completer<void>? pending;
  Completer<List<PackingItem>>? read;
  bool fail = false;
  @override
  Future<List<PackingItem>> listItems(String ownerId, int tripId) =>
      read?.future ?? super.listItems(ownerId, tripId);
  @override
  Future<PackingItem> setReturnChecked(
    String ownerId,
    int tripId,
    int itemId,
    bool checked,
  ) async {
    await pending?.future;
    if (fail) throw StateError('test failure');
    return super.setReturnChecked(ownerId, tripId, itemId, checked);
  }

  @override
  Future<PackingItem> setReturnTarget(
    String ownerId,
    int tripId,
    int itemId,
    bool target,
  ) async {
    await pending?.future;
    if (fail) throw StateError('test target failure');
    return super.setReturnTarget(ownerId, tripId, itemId, target);
  }
}

void main() {
  setUpAll(sqfliteFfiInit);
  late SqliteTripRepository db;
  late ControlledReturnRepository repo;
  late TripController session;
  dynamic detail;
  late PackingItem towel;
  setUp(() async {
    db = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final trip = await db.createTrip('alice', '여행');
    towel = await db.addItem('alice', trip.id, '수건', 3, '');
    await db.setDepartureChecked('alice', trip.id, towel.id, true);
    repo = ControlledReturnRepository(db);
    session = TripController(ownerId: 'alice', repository: repo);
    detail = TripDetailController(session: session, trip: trip);
    await detail.load();
  });
  tearDown(() async {
    detail.dispose();
    if (session.active) session.dispose();
    await db.close();
  });
  test('stage progress filters targets reentry and summaries use independent state', () async {
    detail.changeStage(ChecklistStage.returning);
    expect(detail.completedCount, 0);
    await detail.setChecked(towel.id, true);
    await detail.addItem('기념품', 2, '');
    final only = detail.items.last as PackingItem;
    expect(only.isReturnOnly, isTrue);
    detail.filter(true);
    expect(detail.visibleItems.map((dynamic i) => i.id), [only.id]);
    await detail.setReturnTarget(only.id, false);
    expect(detail.visibleItems, isEmpty);
    detail.changeStage(ChecklistStage.departure);
    expect(detail.onlyIncomplete, isFalse);
    expect(detail.targetItems.length, 1);
    expect(detail.completedCount, 1);
    final summary = session.trips.single;
    expect(
      [
        summary.itemCount,
        summary.departureItemCount,
        summary.completedCount,
        summary.returnItemCount,
        summary.returnCompletedCount,
      ],
      [2, 1, 1, 1, 1],
    );
    detail.changeStage(ChecklistStage.returning);
    await detail.load();
    expect(detail.completedCount, 1);
    await detail.setReturnTarget(only.id, true);
    await detail.updateItem(towel.id, '큰 수건', 5, '');
    expect(detail.items.first.departureChecked, isTrue);
    expect(detail.items.first.returnChecked, isTrue);
  });
  for (final fail in [false, true]) {
    test(
      'pending return check keeps view stage and committed state; failure=$fail',
      () async {
        detail.changeStage(ChecklistStage.returning);
        repo.pending = Completer<void>();
        repo.fail = fail;
        final saving = detail.setChecked(towel.id, true);
        detail.changeStage(ChecklistStage.departure);
        expect(detail.stage, ChecklistStage.returning);
        expect(detail.completedCount, 0);
        expect(await detail.setChecked(towel.id, true), isFalse);
        repo.pending!.complete();
        expect(await saving, !fail);
        expect(detail.completedCount, fail ? 0 : 1);
        expect(detail.items.first.departureChecked, isTrue);
        if (fail) expect(detail.saveError, isNotNull);
      },
    );
  }
  test(
    'failed target save leaves membership and return check intact then retries',
    () async {
      detail.changeStage(ChecklistStage.returning);
      await detail.setChecked(towel.id, true);
      repo.fail = true;
      await expectLater(
        detail.setReturnTarget(towel.id, false),
        throwsA(isA<StateError>()),
      );
      expect(detail.targetItems.length, 1);
      repo.fail = false;
      await detail.setReturnTarget(towel.id, false);
      expect(detail.progress, 0);
      await detail.setReturnTarget(towel.id, true);
      expect(detail.completedCount, 1);
    },
  );
  test(
    'stale read and disposed account cannot replace committed return state',
    () async {
      detail.changeStage(ChecklistStage.returning);
      final old = List<PackingItem>.from(detail.items);
      repo.read = Completer<List<PackingItem>>();
      final reading = detail.load();
      await detail.setChecked(towel.id, true);
      repo.read!.complete(old);
      await reading;
      expect(detail.completedCount, 1);
      repo.read = null;
      repo.pending = Completer<void>();
      final saving = detail.setChecked(towel.id, false);
      final before = session.trips.single;
      session.dispose();
      repo.pending!.complete();
      expect(await saving, isFalse);
      expect(session.trips.single, same(before));
      await expectLater(
        detail.addItem('침범', 1, ''),
        throwsA(isA<TripAccessException>()),
      );
    },
  );
}
