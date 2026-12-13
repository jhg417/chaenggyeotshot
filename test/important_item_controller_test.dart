import 'dart:async';

import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_detail_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/delegating_repository.dart';

class ImportantControlledRepository extends DelegatingRepository {
  ImportantControlledRepository(super.inner);
  Completer<void>? pending;
  bool fail = false,
      loseReply = false,
      failRead = false,
      loseBeforeCommit = false;
  Completer<List<PackingItem>>? pendingRead;
  int writes = 0;
  @override
  Future<List<PackingItem>> listItems(String ownerId, int tripId) {
    if (failRead) throw const StorageFailure(StorageFailureCause.access);
    final waiting = pendingRead;
    pendingRead = null;
    return waiting?.future ?? super.listItems(ownerId, tripId);
  }

  @override
  Future<PackingItem> setImportant(
    String ownerId,
    int tripId,
    int itemId,
    bool important, {
    required bool Function() isCurrent,
  }) async {
    writes++;
    await pending?.future;
    if (fail) throw const StorageFailure(StorageFailureCause.noSpace);
    if (loseBeforeCommit) {
      throw const StorageFailure(
        StorageFailureCause.resultUnknown,
        resultUncertain: true,
      );
    }
    final saved = await super.setImportant(
      ownerId,
      tripId,
      itemId,
      important,
      isCurrent: isCurrent,
    );
    if (loseReply) {
      throw const StorageFailure(
        StorageFailureCause.resultUnknown,
        resultUncertain: true,
      );
    }
    return saved;
  }
}

void main() {
  setUpAll(sqfliteFfiInit);
  late SqliteTripRepository db;
  late ImportantControlledRepository repo;
  late TripController session;
  late TripDetailController detail;
  late List<PackingItem> items;
  setUp(() async {
    db = await SqliteTripRepository.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    final trip = await db.createTrip('alice', '중요 물품');
    items = [
      for (final name in ['수건', '충전기', '여권'])
        await db.addItem('alice', trip.id, name, 1, ''),
    ];
    repo = ImportantControlledRepository(db);
    session = TripController(repository: repo, ownerId: 'alice');
    detail = TripDetailController(session: session, trip: trip);
    await detail.load();
  });
  tearDown(() async {
    detail.dispose();
    session.dispose();
    await db.close();
  });

  test('priority is a stage-specific stable view and canonical IDs counts stay unchanged', () async {
    await detail.setImportant(items[2].id, true);
    await detail.setImportant(items[1].id, true);
    expect(detail.visibleItems.map((i) => i.id), [
      items[1].id,
      items[2].id,
      items[0].id,
    ]);
    expect(detail.items.map((i) => i.id), items.map((i) => i.id));
    expect(detail.completedCount, 0);
    await detail.setChecked(items[1].id, true);
    expect(detail.visibleItems.map((i) => i.id), [
      items[2].id,
      items[0].id,
      items[1].id,
    ]);
    detail.filter(true);
    expect(detail.visibleItems.map((i) => i.id), [items[2].id, items[0].id]);
    detail.changeStage(ChecklistStage.returning);
    expect(detail.visibleItems.first.id, items[1].id);
    expect(detail.completedCount, 0);
    await detail.setReturnTarget(items[1].id, false);
    expect(detail.visibleItems.any((i) => i.id == items[1].id), isFalse);
    await detail.setReturnTarget(items[1].id, true);
    expect(detail.visibleItems.first.id, items[1].id);
    await detail.addItem('선물', 1, '');
    final returnOnly = detail.items.last;
    await detail.setImportant(returnOnly.id, true);
    detail.changeStage(ChecklistStage.departure);
    expect(detail.visibleItems.any((i) => i.id == returnOnly.id), isFalse);
  });

  test(
    'pending and failed star leave last value order and desired retry intact',
    () async {
      repo.pending = Completer<void>();
      final saving = detail.setImportant(items[2].id, true);
      expect(session.mutating, isTrue);
      expect(detail.visibleItems.first.id, items[0].id);
      await detail.setImportant(items[2].id, true);
      expect(repo.writes, 1);
      repo.fail = true;
      repo.pending!.complete();
      expect(await saving, isFalse);
      expect(detail.items.last.isImportant, isFalse);
      expect(detail.importantError(items[2].id), isNotNull);
      await detail.setImportant(items[2].id, false);
      expect(repo.writes, 1);
      repo.fail = false;
      expect(await detail.retryImportant(items[2].id), isTrue);
      expect(detail.visibleItems.first.id, items[2].id);
      expect(detail.importantError(items[2].id), isNull);
    },
  );

  test(
    'unknown committed write is resolved by read with no duplicate write',
    () async {
      repo.loseReply = true;
      expect(await detail.setImportant(items[1].id, true), isFalse);
      expect(detail.importantUnknown(items[1].id), isTrue);
      expect(detail.items[1].isImportant, isFalse);
      repo.failRead = true;
      expect(await detail.retryImportant(items[1].id), isFalse);
      expect(detail.importantUnknown(items[1].id), isTrue);
      repo.failRead = false;
      expect(await detail.retryImportant(items[1].id), isTrue);
      expect(repo.writes, 1);
      expect(detail.items[1].isImportant, isTrue);
    },
  );

  test('unknown uncommitted write retries the same desired value after successful read', () async {
    // A synthetic transport loses the reply before any commit.
    repo.loseBeforeCommit = true;
    await detail.setImportant(items[1].id, true);
    expect(detail.importantUnknown(items[1].id), isTrue);
    repo.loseBeforeCommit = false;
    expect(await detail.retryImportant(items[1].id), isTrue);
    expect(detail.items[1].isImportant, isTrue);
  });

  test(
    'dispose during a queued write prevents saving for the old account',
    () async {
      repo.pending = Completer<void>();
      final saving = detail.setImportant(items[1].id, true);
      session.dispose();
      repo.pending!.complete();
      expect(await saving, isFalse);
      expect(
        (await db.listItems('alice', detail.trip.id))[1].isImportant,
        isFalse,
      );
      session = TripController(repository: repo, ownerId: 'alice');
    },
  );

  test('late pre-save load cannot overwrite a saved star', () async {
    final old = List<PackingItem>.of(detail.items);
    final waiting = Completer<List<PackingItem>>();
    repo.pendingRead = waiting;
    final loading = detail.load();
    await detail.setImportant(items[1].id, true);
    waiting.complete(old);
    await loading;
    expect(detail.items[1].isImportant, isTrue);
  });
}
