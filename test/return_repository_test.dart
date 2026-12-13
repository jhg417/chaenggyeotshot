import 'dart:io';

import 'package:chaenggyeotshot/features/storage/storage_failure.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

import 'support/legacy_database.dart';

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory temp;
  late String file;
  dynamic repo;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('return-checklist-');
    file = '${temp.path}/v2.db';
    await createDepartureDatabase(databaseFactoryFfi, file);
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: file,
    );
  });
  tearDown(() async {
    await repo.close();
    if (!temp.absolute.path.startsWith(
      '${Directory.systemTemp.absolute.path}${Platform.pathSeparator}return-checklist-',
    )) {
      throw StateError('Unsafe path');
    }
    await temp.delete(recursive: true);
  });
  test(
    'v2 upgrade preserves every old value and departure check across reopening',
    () async {
      final db = await databaseFactoryFfi.openDatabase(file);
      expect(await db.getVersion(), tripDatabaseVersion);
      final items = await repo.listItems('alice', 41);
      expect(items.map((dynamic i) => i.id), [81, 82]);
      expect(items.first.name, '수건');
      expect(items.first.quantity, 2);
      expect(items.first.memo, '숙소용\n큰 수건');
      expect(items.first.departureChecked, isTrue);
      expect(items.last.departureChecked, isFalse);
      expect(
        items.every(
          (dynamic i) => !i.returnChecked && i.returnTarget && !i.isReturnOnly,
        ),
        isTrue,
      );
      await repo.setReturnChecked('alice', 41, 81, true);
      await repo.close();
      repo = await SqliteTripRepository.open(
        factory: databaseFactoryFfi,
        databasePath: file,
      );
      expect((await repo.listItems('alice', 41)).first.returnChecked, isTrue);
      expect(
        (await repo.listItems('alice', 41)).first.departureChecked,
        isTrue,
      );
      expect((await repo.listItems('bob', 42)).single.id, 83);
    },
  );
  test(
    'return checks targets edits and all summary metrics stay independent',
    () async {
      await repo.setReturnChecked('alice', 41, 82, true);
      await repo.setReturnTarget('alice', 41, 82, false);
      final only = await repo.addReturnItem('alice', 41, ' 기념품 ', 3, ' 메모 ');
      expect(only.isReturnOnly, isTrue);
      expect(only.departureChecked, isFalse);
      expect(only.returnChecked, isFalse);
      var summary = (await repo.listTrips('alice')).single;
      expect(
        [
          summary.itemCount,
          summary.departureItemCount,
          summary.completedCount,
          summary.returnItemCount,
          summary.returnCompletedCount,
        ],
        [3, 2, 1, 2, 0],
      );
      await repo.setReturnTarget('alice', 41, 82, true);
      await repo.setReturnChecked('alice', 41, only.id, true);
      await repo.setDepartureChecked('alice', 41, 81, false);
      final edited = await repo.updateItem(
        'alice',
        41,
        only.id,
        '새 기념품',
        5,
        '새 메모',
      );
      expect(edited.returnChecked, isTrue);
      expect(edited.isReturnOnly, isTrue);
      summary = await repo.updateTrip('alice', 41, '이름 수정');
      expect(
        [
          summary.itemCount,
          summary.departureItemCount,
          summary.completedCount,
          summary.returnItemCount,
          summary.returnCompletedCount,
        ],
        [3, 2, 0, 3, 2],
      );
      await repo.setReturnTarget('alice', 41, only.id, false);
      expect((await repo.listItems('alice', 41)).last.returnChecked, isTrue);
      await repo.deleteTrip('alice', 41);
      expect(await repo.listTrips('alice'), isEmpty);
      expect((await repo.listItems('bob', 42)).length, 1);
    },
  );
  test(
    'eligibility and owner trip item guards reject invalid writes',
    () async {
      final only = await repo.addReturnItem('alice', 41, '구입품', 1, '');
      await repo.setReturnTarget('alice', 41, 81, false);
      for (final action in <Future<dynamic> Function()>[
        () => repo.setDepartureChecked('alice', 41, only.id, true),
        () => repo.setReturnChecked('alice', 41, 81, true),
        () => repo.setReturnChecked('bob', 41, 82, true),
        () => repo.setReturnTarget('bob', 41, 82, true),
        () => repo.addReturnItem('bob', 41, '침범', 1, ''),
        () => repo.setReturnTarget('alice', 41, 83, false),
        () => repo.setReturnChecked('alice', 41, 999, true),
        () => repo.setReturnTarget('', 41, 82, false),
      ]) {
        await expectLater(action(), throwsA(isA<TripAccessException>()));
      }
      expect(
        (await repo.listItems('alice', 41)).first.departureChecked,
        isTrue,
      );
      await expectLater(
        repo.addReturnItem('alice', 41, ' ', 1, ''),
        throwsA(isA<RegistrationException>()),
      );
      await expectLater(
        repo.addReturnItem('alice', 41, '물품', 0, ''),
        throwsA(isA<RegistrationException>()),
      );
    },
  );
  test(
    'partial v3 DDL failure rolls back columns version and all v2 values',
    () async {
      final broken = '${temp.path}/broken.db';
      await createDepartureDatabase(databaseFactoryFfi, broken);
      var db = await databaseFactoryFfi.openDatabase(broken);
      await db.execute(
        'ALTER TABLE packing_items ADD COLUMN return_target INTEGER NOT NULL DEFAULT 1',
      );
      await db.close();
      await expectLater(
        SqliteTripRepository.open(
          factory: databaseFactoryFfi,
          databasePath: broken,
        ),
        throwsA(
          isA<StorageFailure>().having(
            (e) => e.cause,
            'safe cause',
            StorageFailureCause.incompatibleData,
          ),
        ),
      );
      db = await databaseFactoryFfi.openDatabase(broken);
      expect(await db.getVersion(), 2);
      expect(
        (await db.rawQuery('PRAGMA table_info(packing_items)'))
            .any((r) => r['name'] == 'return_checked'),
        isFalse,
      );
      expect(
        (await db.query(
          'packing_items',
          where: 'id=81',
        )).single['departure_checked'],
        1,
      );
      await db.close();
    },
  );
}
