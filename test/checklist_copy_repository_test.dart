import 'dart:io';

import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  const requestKey = 'copy-0123456789abcdef0123456789abcdef';
  const items = [(name: '충전기', quantity: 2), (name: '충전기', quantity: 1)];
  late Directory directory;
  late SqliteTripRepository repository;
  late Database db;
  late TripController controller;
  late String databasePath;

  Future<void> open() async {
    repository = await SqliteTripRepository.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: databasePath,
    );
    db = await databaseFactoryFfiNoIsolate.openDatabase(databasePath);
    controller = TripController(ownerId: 'recipient', repository: repository);
  }

  setUpAll(sqfliteFfiInit);
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('checklist-copy-');
    databasePath = '${directory.path}/copy.db';
    await open();
  });
  tearDown(() async {
    controller.dispose();
    await repository.close();
    await directory.delete(recursive: true);
  });

  Future<Trip> save({
    String owner = 'recipient',
    String key = requestKey,
    String name = '여행 준비물',
    List<({String name, int quantity})> rows = items,
    bool Function()? current,
  }) => repository.createChecklistCopy(
    owner,
    name: name,
    items: rows,
    requestKey: key,
    isCurrent: current ?? () => true,
  );

  test(
    'controller copies names and quantities into independent personal rows',
    () async {
      final first = await repository.createTrip('sender', '여행 준비물');
      final original = await repository.addReturnItem(
        'sender',
        first.id,
        '충전기',
        2,
        '개인 메모',
      );
      await repository.setReturnChecked('sender', first.id, original.id, true);
      expect(controller.canCopyChecklist, isTrue);
      final input = items.toList();
      final pending = controller.createChecklistCopy(
        name: first.name,
        requestKey: requestKey,
        items: input,
      );
      input.clear();
      final copy = await pending;
      expect(controller.trips.single.id, copy.id);
      expect(copy.id, isNot(first.id));
      final rows = await repository.listItems('recipient', copy.id);
      expect(rows.map((i) => (name: i.name, quantity: i.quantity)), items);
      expect(rows.map((i) => i.id).toSet(), hasLength(2));
      for (final row in rows) {
        expect(row.id, isNot(original.id));
        expect(row.memo, isEmpty);
        expect(
          row.departureChecked ||
              row.returnChecked ||
              row.isReturnOnly ||
              row.isImportant,
          isFalse,
        );
        expect(row.returnTarget, isTrue);
        expect(row.category, PackingCategory.unclassified);
      }
      await repository.updateItem(
        'sender',
        first.id,
        original.id,
        '원본 변경',
        9,
        '원본 메모',
      );
      expect(
        (await repository.listItems('recipient', copy.id)).first.quantity,
        2,
      );
      await repository.updateItem(
        'recipient',
        copy.id,
        rows.first.id,
        '개인 변경',
        6,
        '내 메모',
      );
      final senderItem = (await repository.listItems(
        'sender',
        first.id,
      )).single;
      expect(
        (senderItem.name, senderItem.quantity, senderItem.returnChecked),
        ('원본 변경', 9, true),
      );
      await expectLater(
        repository.listItems('sender', copy.id),
        throwsA(isA<TripAccessException>()),
      );
      for (final table in [
        'inspection_records',
        'stage_photos',
        'trip_covers',
        'open_analysis_runs',
        'travel_chat_turns',
      ]) {
        expect(await db.query(table), isEmpty, reason: table);
      }
    },
  );

  test('retry is scoped by recipient and snapshot, preserving later edits even after restart', () async {
    final trips = await Future.wait([save(), save()]);
    expect(trips.first.id, trips.last.id);
    final other = await save(owner: 'other');
    expect(other.id, isNot(trips.first.id));
    await repository.updateTrip('recipient', trips.first.id, '변경한 이름');
    final row = (await repository.listItems('recipient', trips.first.id)).first;
    await repository.setDepartureChecked(
      'recipient',
      trips.first.id,
      row.id,
      true,
    );
    controller.dispose();
    await repository.close();
    await open();
    final existing = await save();
    expect(
      (existing.id, existing.name, existing.completedCount),
      (trips.first.id, '변경한 이름', 1),
    );
    await expectLater(
      save(rows: items.reversed.toList()),
      throwsA(isA<RegistrationException>()),
    );
    await expectLater(
      save(name: '다른 제목'),
      throwsA(isA<RegistrationException>()),
    );
    expect(await repository.listTrips('recipient'), hasLength(1));
    await repository.deleteTrip('recipient', existing.id);
    await expectLater(save(), throwsA(isA<RegistrationException>()));
    expect(await repository.listTrips('recipient'), isEmpty);
    final receipt = (await db.query(
      'trip_import_receipts',
      where: 'owner_id=?',
      whereArgs: ['recipient'],
    )).single;
    expect(receipt['state'], 'deleted');
    expect(receipt['request_payload'], isNull);
    expect((await save(owner: 'other')).id, other.id);
  });

  test('receipt, trip and items roll back together after loss of session or row failure', () async {
    var calls = 0;
    await expectLater(
      save(current: () => ++calls < 2),
      throwsA(isA<TripAccessException>()),
    );
    await db.execute(
      "CREATE TRIGGER fail_copy BEFORE INSERT ON packing_items WHEN NEW.quantity=1 BEGIN SELECT RAISE(ABORT,'test'); END",
    );
    await expectLater(save(), throwsA(isA<StorageFailure>()));
    for (final table in ['trips', 'packing_items', 'trip_import_receipts']) {
      expect(await db.query(table), isEmpty, reason: table);
    }
  });

  test('invalid snapshots make no changes and storage protection requires explicit recovery', () async {
    await expectLater(save(owner: ''), throwsA(isA<TripAccessException>()));
    for (final attempt in [
      () => save(key: 'wrong'),
      () => save(name: ' '),
      () => save(rows: []),
      () => save(rows: [(name: ' ', quantity: 1)]),
      () => save(rows: [(name: '항목', quantity: 0)]),
      () => save(rows: List.filled(101, items.first)),
    ]) {
      await expectLater(attempt(), throwsA(isA<RegistrationException>()));
    }
    expect(await db.query('trips'), isEmpty);
    await repository.storageHealth.reportFailure(
      const StorageFailure(StorageFailureCause.resultUnknown),
    );
    await expectLater(save(), throwsA(isA<StorageFailure>()));
    await repository.recheckStorage();
    await expectLater(save(), throwsA(isA<StorageFailure>()));
    await repository.resumeStorage();
    expect((await save()).itemCount, 2);
    await repository.recheckStorage();
    expect(repository.storageHealth.readyToResume, isTrue);
  });

  test('storage check rejects a malformed saved copy receipt', () async {
    await save();
    await db.update('trip_import_receipts', {
      'request_payload': '["여행","checklist-copy-v1",[["항목",0]]]',
    });
    await expectLater(
      repository.recheckStorage(),
      throwsA(isA<StorageFailure>()),
    );
  });
}
