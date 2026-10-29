import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_detail_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

import 'support/delegating_repository.dart';

class ControlledRepository extends DelegatingRepository {
  ControlledRepository(super.inner);
  Completer<void>? pendingWrite;
  Completer<List<PackingItem>>? pendingRead;
  bool failWrite = false;
  bool failReads = false;
  @override
  Future<List<PackingItem>> listItems(String ownerId, int tripId) {
    if (failReads) throw StateError('read unavailable');
    return pendingRead?.future ?? super.listItems(ownerId, tripId);
  }

  @override
  Future<List<Trip>> listTrips(String ownerId) {
    if (failReads) throw StateError('read unavailable');
    return super.listTrips(ownerId);
  }

  @override
  Future<PackingItem> setDepartureChecked(
    String ownerId,
    int tripId,
    int itemId,
    bool checked,
  ) async {
    await pendingWrite?.future;
    if (failWrite) throw StateError('write unavailable');
    return super.setDepartureChecked(ownerId, tripId, itemId, checked);
  }
}

void main() {
  setUpAll(sqfliteFfiInit);
  late SqliteTripRepository database;
  late ControlledRepository repository;
  late TripController session;
  late TripDetailController detail;
  late Trip trip;
  late PackingItem first;
  bool disposed = false;
  setUp(() async {
    disposed = false;
    database = await SqliteTripRepository.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    repository = ControlledRepository(database);
    trip = await database.createTrip('alice', '제주 여행');
    first = await database.addItem('alice', trip.id, '수건', 3, '');
    await database.addItem('alice', trip.id, '충전기', 1, '');
    session = TripController(ownerId: 'alice', repository: repository);
    await session.load();
    detail = TripDetailController(session: session, trip: session.trips.single);
    await detail.load();
  });
  tearDown(() async {
    if (!disposed) {
      detail.dispose();
      session.dispose();
    }
    await database.close();
  });

  test(
    'progress counts rows and filter uses committed checks across edits',
    () async {
      expect(detail.items.length, 2);
      expect(await detail.setChecked(first.id, true), isTrue);
      expect(detail.progress, 0.5);
      expect(session.trips.single.completedCount, 1);
      detail.filter(true);
      expect(detail.visibleItems.single.name, '충전기');
      await detail.updateItem(first.id, '큰 수건', 5, '새 메모');
      expect(detail.items.first.departureChecked, isTrue);
      expect(detail.progress, 0.5);
      await detail.rename('이름 수정');
      expect(session.trips.single.name, '이름 수정');
      expect(detail.trip.name, '이름 수정');
      await detail.deleteItem(detail.visibleItems.single.id);
      expect(detail.progress, 1);
      expect(detail.visibleItems, isEmpty);
      await detail.deleteItem(first.id);
      expect(detail.progress, 0);
      expect(session.trips.single.itemCount, 0);
    },
  );

  test('pending check is not displayed or filtered before save and duplicates are blocked', () async {
    repository.pendingWrite = Completer<void>();
    detail.filter(true);
    final saving = detail.setChecked(first.id, true);
    await Future<void>.value();
    expect(session.mutating, isTrue);
    expect(detail.items.first.departureChecked, isFalse);
    expect(detail.visibleItems.length, 2);
    expect(await detail.setChecked(first.id, false), isFalse);
    repository.pendingWrite!.complete();
    expect(await saving, isTrue);
    expect(detail.visibleItems.length, 1);
    expect(session.mutating, isFalse);
  });

  test(
    'failed check retains old value and progress with retry feedback',
    () async {
      repository.failWrite = true;
      expect(await detail.setChecked(first.id, true), isFalse);
      expect(detail.items.first.departureChecked, isFalse);
      expect(detail.progress, 0);
      expect(detail.saveError, isNotNull);
      repository.failWrite = false;
      expect(await detail.setChecked(first.id, true), isTrue);
      expect(detail.saveError, isNull);
    },
  );

  test(
    'old read cannot overwrite a check committed while the read was pending',
    () async {
      final oldItems = await database.listItems('alice', trip.id);
      repository.pendingRead = Completer<List<PackingItem>>();
      final loading = detail.load();
      expect(await detail.setChecked(first.id, true), isTrue);
      repository.pendingRead!.complete(oldItems);
      await loading;
      expect(detail.items.first.departureChecked, isTrue);
      expect(detail.loading, isFalse);
    },
  );

  test('successful writes do not depend on a second read succeeding', () async {
    repository.failReads = true;
    expect(await detail.setChecked(first.id, true), isTrue);
    await detail.addItem('여권', 1, '');
    expect(detail.items.length, 3);
    expect(session.trips.single.itemCount, 3);
    expect(detail.completedCount, 1);
  });

  test(
    'late old-session write never notifies a disposed detail or a new owner',
    () async {
      repository.pendingWrite = Completer<void>();
      final saving = detail.setChecked(first.id, true);
      await Future<void>.value();
      detail.dispose();
      session.dispose();
      disposed = true;
      repository.pendingWrite!.complete();
      expect(await saving, isFalse);
      expect(await database.listTrips('bob'), isEmpty);
    },
  );

  test('deleting a trip removes its root summary after commit', () async {
    await detail.deleteTrip();
    expect(detail.deleted, isTrue);
    expect(session.trips, isEmpty);
    expect(await database.listTrips('alice'), isEmpty);
  });
}
