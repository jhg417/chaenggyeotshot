import 'dart:io';

import 'package:chaenggyeotshot/features/trips/trip_import_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory directory;
  late SqliteTripRepository repository;
  late Database db;
  late Trip source;
  late List<PackingItem> items;
  setUpAll(sqfliteFfiInit);
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('trip-import-');
    final file = '${directory.path}/test.db';
    repository = await SqliteTripRepository.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: file,
    );
    db = await databaseFactoryFfiNoIsolate.openDatabase(file);
    source = await repository.createTrip('a', '원본');
    items = [
      await repository.addItem('a', source.id, '충전기', 2, '첫 줄\n둘째 줄'),
      await repository.addReturnItem('a', source.id, '충전기', 3, '선물'),
      await repository.addItem('a', source.id, '수건', 1, ''),
    ];
  });
  tearDown(() async {
    await repository.close();
    await directory.delete(recursive: true);
  });
  TripImportRequest request({
    String key = 'request-1',
    List<PackingItem>? selected,
    String owner = 'a',
    String name = ' 새 여행 ',
  }) => TripImportRequest(
    ownerId: owner,
    requestId: key,
    name: name,
    sourceTripId: source.id,
    selectedItems: selected ?? items.take(2).toList(),
  );
  Future<TripImportReceipt> create(
    TripImportRequest value, {
    bool Function()? current,
  }) async => await repository.createTripFromImport(
    value,
    isCurrent: current ?? () => true,
  );

  test(
    'copies only selected values in ID order with independent defaults',
    () async {
      await repository.setDepartureChecked(
        'a',
        source.id,
        items.first.id,
        true,
      );
      await repository.setReturnChecked('a', source.id, items.first.id, true);
      await repository.setReturnTarget('a', source.id, items.first.id, false);
      final before = await db.query(
        'packing_items',
        where: 'trip_id=?',
        whereArgs: [source.id],
      );
      final receipt = await create(
        request(selected: items.take(2).toList().reversed.toList()),
      );
      final copied = await repository.listItems('a', receipt.trip!.id);
      expect(receipt.trip!.name, '새 여행');
      expect(
        copied.map((i) => [i.name, i.quantity, i.memo]),
        items.take(2).map((i) => [i.name, i.quantity, i.memo]),
      );
      expect(
        copied.every(
          (i) =>
              !i.departureChecked &&
              !i.returnChecked &&
              i.returnTarget &&
              !i.isReturnOnly &&
              !items.any((o) => o.id == i.id),
        ),
        isTrue,
      );
      expect(
        await db.query(
          'packing_items',
          where: 'trip_id=?',
          whereArgs: [source.id],
        ),
        before,
      );
    },
  );

  test('snapshot is immutable and owner access is checked', () async {
    final snapshot = await repository.prepareTripImport('a', source.id);
    expect(snapshot.items, hasLength(3));
    expect(() => snapshot.items.clear(), throwsUnsupportedError);
    await expectLater(
      repository.prepareTripImport('b', source.id),
      throwsA(isA<TripAccessException>()),
    );
    await expectLater(
      create(request(owner: 'b')),
      throwsA(isA<TripAccessException>()),
    );
    expect(await repository.listTrips('b'), isEmpty);
  });

  test(
    'selected content changes reject while unrelated and check changes allow',
    () async {
      final frozen = request();
      await repository.updateItem(
        'a',
        source.id,
        items.last.id,
        '다른 항목',
        4,
        '',
      );
      await repository.setReturnTarget('a', source.id, items.first.id, false);
      await repository.updateTrip('a', source.id, '이름 변경');
      await create(frozen);
      await repository.updateItem(
        'a',
        source.id,
        items.first.id,
        '바뀜',
        2,
        items.first.memo,
      );
      await expectLater(
        create(request(key: 'other')),
        throwsA(isA<TripImportStaleException>()),
      );
      expect(await repository.listTrips('a'), hasLength(2));
    },
  );

  test(
    'deleted source or selected item rejects without creating destination',
    () async {
      await repository.deleteItem('a', source.id, items.first.id);
      await expectLater(
        create(request()),
        throwsA(isA<TripImportStaleException>()),
      );
      await repository.deleteTrip('a', source.id);
      await expectLater(
        create(request()),
        throwsA(isA<TripImportStaleException>()),
      );
      expect(await repository.listTrips('a'), isEmpty);
    },
  );

  test('receipt is first, concurrent retries return current destination and do not duplicate', () async {
    final frozen = request();
    final result = await Future.wait([create(frozen), create(frozen)]);
    expect(result.first.trip!.id, result.last.trip!.id);
    final destination = result.first.trip!;
    await repository.deleteTrip('a', source.id);
    await repository.updateTrip('a', destination.id, '현재 이름');
    final copied = await repository.listItems('a', destination.id);
    await repository.deleteItem('a', destination.id, copied.first.id);
    expect((await create(frozen)).trip!.name, '현재 이름');
    expect((await create(frozen)).trip!.itemCount, 1);
    await expectLater(
      create(request(name: '다른 이름')),
      throwsA(isA<RegistrationException>()),
    );
    expect(await repository.listTrips('a'), hasLength(1));
  });

  test('deleted destination keeps tombstone and clears payload', () async {
    final frozen = request();
    final saved = await create(frozen);
    await repository.deleteTrip('a', saved.trip!.id);
    final row = (await db.query('trip_import_receipts')).single;
    expect(row['state'], 'deleted');
    expect(row['request_payload'], isNull);
    expect((await create(frozen)).isDeleted, isTrue);
    expect(
      ((await repository.findTripImport(
        frozen,
        isCurrent: () => true,
      ))!).isDeleted,
      isTrue,
    );
    expect(await repository.listTrips('a'), hasLength(1));
  });

  test(
    'empty and duplicate selections reject but over twenty is allowed',
    () async {
      await expectLater(
        create(request(selected: [])),
        throwsA(isA<RegistrationException>()),
      );
      await expectLater(
        create(request(selected: [items.first, items.first])),
        throwsA(isA<RegistrationException>()),
      );
      final many = <PackingItem>[...items];
      for (var n = 0; n < 20; n++) {
        many.add(await repository.addItem('a', source.id, '항목', n + 1, ''));
      }
      expect((await create(request(selected: many))).trip!.itemCount, 23);
    },
  );

  test(
    'invalidated session at start and commit rolls back every inserted row',
    () async {
      await expectLater(
        create(request(), current: () => false),
        throwsA(isA<TripAccessException>()),
      );
      var checks = 0;
      await expectLater(
        create(request(), current: () => ++checks < 2),
        throwsA(isA<TripAccessException>()),
      );
      expect(await repository.listTrips('a'), hasLength(1));
      expect(await db.query('trip_import_receipts'), isEmpty);
    },
  );

  test('second insert failure rolls back trip items and receipt', () async {
    await db.execute(
      "CREATE TRIGGER fail_import BEFORE INSERT ON packing_items WHEN NEW.trip_id<>${source.id} AND NEW.quantity=3 BEGIN SELECT RAISE(ABORT,'synthetic failure'); END",
    );
    await expectLater(create(request()), throwsA(isA<StorageFailure>()));
    expect(await db.query('trips'), hasLength(1));
    expect(await db.query('packing_items'), hasLength(3));
    expect(await db.query('trip_import_receipts'), isEmpty);
  });

  test('recheck validates stored receipt payload', () async {
    await create(request());
    await db.update('trip_import_receipts', {'request_payload': '[]'});
    await expectLater(
      repository.recheckStorage(),
      throwsA(isA<StorageFailure>()),
    );
  });

  test('recheck rejects a receipt attached to another owner', () async {
    final saved = await create(request());
    await db.update(
      'trips',
      {'owner_id': 'b'},
      where: 'id=?',
      whereArgs: [saved.trip!.id],
    );
    await expectLater(
      repository.recheckStorage(),
      throwsA(isA<StorageFailure>()),
    );
  });

  test(
    'storage protection blocks import until explicit check and resume',
    () async {
      final frozen = request();
      await repository.storageHealth.reportFailure(
        const StorageFailure(StorageFailureCause.resultUnknown),
      );
      await expectLater(create(frozen), throwsA(isA<StorageFailure>()));
      expect(await db.query('trips'), hasLength(1));
      await repository.recheckStorage();
      await expectLater(create(frozen), throwsA(isA<StorageFailure>()));
      await repository.resumeStorage();
      expect((await create(frozen)).trip!.itemCount, 2);
    },
  );

  test(
    'request input is frozen and payload excludes checks and selection order',
    () {
      final selected = items.take(2).toList().reversed.toList();
      final frozen = request(selected: selected);
      final payload = frozen.payload;
      selected.clear();
      expect(frozen.selectedItems, hasLength(2));
      expect(frozen.payload, payload);
      expect(frozen.payload, request().payload);
      expect(() => frozen.selectedItems.clear(), throwsUnsupportedError);
    },
  );

  test(
    'receipt lookup is guarded and returns null before any commit',
    () async {
      expect(
        await repository.findTripImport(request(), isCurrent: () => true),
        isNull,
      );
      await expectLater(
        repository.findTripImport(request(), isCurrent: () => false),
        throwsA(isA<TripAccessException>()),
      );
      expect(await db.query('trips'), hasLength(1));
    },
  );

  test(
    'copy edits checks record and deletion leave every original row unchanged',
    () async {
      await repository.setDepartureChecked(
        'a',
        source.id,
        items.first.id,
        true,
      );
      await repository.saveInspectionRecord(
        'a',
        source.id,
        ChecklistStage.departure,
        'original-record',
      );
      final originalTrip = await db.query(
        'trips',
        where: 'id=?',
        whereArgs: [source.id],
      );
      final originalItems = await db.query(
        'packing_items',
        where: 'trip_id=?',
        whereArgs: [source.id],
        orderBy: 'id',
      );
      final originalRecords = await db.query('inspection_records');
      final originalRecordItems = await db.query('inspection_record_items');
      final destination = (await create(request())).trip!;
      final copied = await repository.listItems('a', destination.id);
      for (final table in [
        'stage_photos',
        'photo_sets',
        'packing_item_ai_types',
        'open_item_profiles',
        'ai_analyses',
        'open_analysis_runs',
        'bundle_analyses',
      ]) {
        expect(await db.query(table), isEmpty, reason: 'no imported $table');
      }
      await repository.updateItem(
        'a',
        destination.id,
        copied.first.id,
        '수정',
        8,
        '복사본 메모',
      );
      await repository.setDepartureChecked(
        'a',
        destination.id,
        copied.first.id,
        true,
      );
      await repository.setReturnChecked(
        'a',
        destination.id,
        copied.first.id,
        true,
      );
      await repository.saveInspectionRecord(
        'a',
        destination.id,
        ChecklistStage.returning,
        'copy-record',
      );
      await repository.deleteTrip('a', destination.id);
      expect(
        await db.query('trips', where: 'id=?', whereArgs: [source.id]),
        originalTrip,
      );
      expect(
        await db.query(
          'packing_items',
          where: 'trip_id=?',
          whereArgs: [source.id],
          orderBy: 'id',
        ),
        originalItems,
      );
      expect(
        await db.query(
          'inspection_records',
          where: 'source_trip_id=?',
          whereArgs: [source.id],
        ),
        originalRecords,
      );
      final recordIds = originalRecords.map((row) => row['id']).toSet();
      expect(
        (await db.query('inspection_record_items'))
            .where((row) => recordIds.contains(row['record_id'])),
        originalRecordItems,
      );
    },
  );
}
