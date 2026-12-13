import 'dart:io';

import 'package:chaenggyeotshot/features/storage/storage_failure.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

import 'support/legacy_database.dart';

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory temporary;
  late String file;
  dynamic repository;
  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('checklist-');
    file = '${temporary.path}${Platform.pathSeparator}legacy.db';
    await createLegacyDatabase(databaseFactoryFfi, file);
    repository = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: file,
    );
  });
  tearDown(() async {
    await repository.close();
    if (!temporary.absolute.path.startsWith(
      '${Directory.systemTemp.absolute.path}${Platform.pathSeparator}checklist-',
    )) {
      throw StateError('Unexpected test path');
    }
    await temporary.delete(recursive: true);
  });

  test('v1 migration preserves IDs values owners relationships and new writes start unchecked', () async {
    final db = await databaseFactoryFfi.openDatabase(file);
    expect(await db.getVersion(), tripDatabaseVersion);
    final alice = (await repository.listTrips('alice')).single;
    expect(alice.id, 41);
    expect(alice.name, '기존 제주 여행');
    expect(alice.itemCount, 2);
    expect(alice.completedCount, 0);
    final items = await repository.listItems('alice', 41);
    expect(items.map((dynamic item) => item.id).toList(), [81, 82]);
    expect(items.first.quantity, 2);
    expect(items.first.memo, '숙소용\n큰 수건');
    expect(items.every((dynamic item) => !item.departureChecked), isTrue);
    expect((await repository.listItems('bob', 42)).single.id, 83);
    final added = await repository.addItem('alice', 41, '충전기', 3, '');
    expect(added.id, greaterThan(83));
    expect(added.departureChecked, isFalse);
  });

  test('checks persist reopen and edits preserve both checked and unchecked states', () async {
    await repository.setDepartureChecked('alice', 41, 81, true);
    await repository.setDepartureChecked('alice', 41, 81, true);
    await repository.updateItem('alice', 41, 81, ' 큰 수건 ', 4, ' 새 메모\n둘째 줄 ');
    await repository.updateItem('alice', 41, 82, '작은 수건', 3, '');
    await repository.updateTrip('alice', 41, ' 수정한 여행 ');
    await repository.close();
    repository = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: file,
    );
    final trips = await repository.listTrips('alice');
    expect(trips.single.name, '수정한 여행');
    expect(trips.single.completedCount, 1);
    final items = await repository.listItems('alice', 41);
    expect(items.first.departureChecked, isTrue);
    expect(items.first.name, '큰 수건');
    expect(items.first.quantity, 4);
    expect(items.first.memo, '새 메모\n둘째 줄');
    expect(items.last.departureChecked, isFalse);
    await repository.setDepartureChecked('alice', 41, 81, false);
    expect((await repository.listTrips('alice')).single.completedCount, 0);
  });

  test(
    'mutations reject other owners wrong trip IDs and missing items',
    () async {
      for (final action in <Future<dynamic> Function()>[
        () => repository.updateTrip('bob', 41, '침범'),
        () => repository.deleteTrip('bob', 41),
        () => repository.updateItem('bob', 41, 81, '침범', 1, ''),
        () => repository.deleteItem('alice', 41, 83),
        () => repository.setDepartureChecked('alice', 41, 83, true),
        () => repository.setDepartureChecked('alice', 41, 999, true),
      ]) {
        await expectLater(action(), throwsA(isA<TripAccessException>()));
      }
      expect((await repository.listItems('bob', 42)).single.name, '여권');
      expect((await repository.listItems('alice', 41)).length, 2);
    },
  );

  test('invalid edits never replace saved values', () async {
    await expectLater(
      repository.updateTrip('alice', 41, ' '),
      throwsA(isA<RegistrationException>()),
    );
    await expectLater(
      repository.updateItem('alice', 41, 81, ' ', 1, ''),
      throwsA(isA<RegistrationException>()),
    );
    await expectLater(
      repository.updateItem('alice', 41, 81, '수건', 0, ''),
      throwsA(isA<RegistrationException>()),
    );
    expect((await repository.listItems('alice', 41)).first.quantity, 2);
  });

  test('item and trip deletion affects only the selected records', () async {
    await repository.setDepartureChecked('alice', 41, 81, true);
    await repository.deleteItem('alice', 41, 82);
    expect((await repository.listTrips('alice')).single.itemCount, 1);
    expect((await repository.listTrips('alice')).single.completedCount, 1);
    await repository.deleteTrip('alice', 41);
    expect(await repository.listTrips('alice'), isEmpty);
    expect((await repository.listItems('bob', 42)).single.id, 83);
    final db = await databaseFactoryFfi.openDatabase(file);
    expect(
      await db.query('packing_items', where: 'trip_id = ?', whereArgs: [41]),
      isEmpty,
    );
  });

  test(
    'trip deletion rolls children back if deleting the parent fails',
    () async {
      final db = await databaseFactoryFfi.openDatabase(file);
      await db.execute(
        "CREATE TRIGGER fail_delete BEFORE DELETE ON trips WHEN OLD.id = 41 BEGIN SELECT RAISE(ABORT, 'test parent failure'); END",
      );
      await expectLater(
        repository.deleteTrip('alice', 41),
        throwsA(
          isA<StorageFailure>().having(
            (e) => e.cause,
            'safe cause',
            StorageFailureCause.resultUnknown,
          ),
        ),
      );
      expect(repository.storageHealth.isPaused, isTrue);
      await db.execute('DROP TRIGGER fail_delete');
      await repository.recheckStorage();
      await repository.resumeStorage();
      expect((await repository.listItems('alice', 41)).length, 2);
      expect((await repository.listTrips('alice')).single.id, 41);
    },
  );

  test(
    'upgrade exception rolls back the new column version and original data',
    () async {
      final rollbackFile =
          '${temporary.path}${Platform.pathSeparator}rollback.db';
      await createLegacyDatabase(databaseFactoryFfi, rollbackFile);
      await expectLater(
        databaseFactoryFfi.openDatabase(
          rollbackFile,
          options: OpenDatabaseOptions(
            version: 2,
            onUpgrade: (db, oldVersion, newVersion) async {
              await upgradeTripDatabase(db, oldVersion, newVersion);
              expect(
                (await db.rawQuery('PRAGMA table_info(packing_items)'))
                    .any((row) => row['name'] == 'departure_checked'),
                isTrue,
              );
              throw StateError('test migration failure after DDL');
            },
          ),
        ),
        throwsA(isA<StateError>()),
      );
      final original = await databaseFactoryFfi.openDatabase(
        rollbackFile,
        options: OpenDatabaseOptions(version: 1),
      );
      expect(await original.getVersion(), 1);
      expect(
        (await original.rawQuery('PRAGMA table_info(packing_items)'))
            .any((row) => row['name'] == 'departure_checked'),
        isFalse,
      );
      expect(
        (await original.query('packing_items')).first['memo'],
        '숙소용\n큰 수건',
      );
      await original.close();
    },
  );
}
