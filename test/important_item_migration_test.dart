import 'dart:io';

import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/analysis_fixture.dart';
import 'support/open_v9_fixture.dart';
import 'support/pre_importance_snapshot.dart';
import 'trip_import_migration_test.dart' show tables, schema, seedOpenTables;

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory directory;
  late String file;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('important-migration-');
    file = '${directory.path}/test.db';
    await createAnalysisV5(file);
  });
  tearDown(() async => directory.delete(recursive: true));

  test(
    'v11 to v12 preserves every old value schema sequence and photo byte',
    () async {
      var db = await databaseFactoryFfi.openDatabase(
        file,
        options: OpenDatabaseOptions(
          version: 11,
          onUpgrade: upgradeTripDatabase,
        ),
      );
      await seedAllV9Tables(db);
      await seedOpenTables(db);
      await db.insert('trip_import_receipts', {
        'owner_id': 'alice',
        'request_id': 'old-deleted',
        'request_payload': null,
        'created_trip_id': 99,
        'state': 'deleted',
      });
      await db.execute('CREATE TABLE android_metadata(locale TEXT)');
      await db.insert('android_metadata', {'locale': 'ko_KR'});
      final originalTables = await tables(db);
      expect(originalTables, hasLength(32));
      final rows = {
        for (final table in originalTables) table: await db.query(table),
      };
      final ddl = await schema(db);
      final seq = await db.query('sqlite_sequence', orderBy: 'name');
      final photo = File('${directory.path}/synthetic.png');
      final bytes = [137, 80, 78, 71, 13, 10, 26, 10, 1, 2, 3];
      await photo.writeAsBytes(bytes);
      await db.close();
      final repository = await SqliteTripRepository.open(
        factory: databaseFactoryFfi,
        databasePath: file,
      );
      try {
        db = await databaseFactoryFfi.openDatabase(file);
        expect(await db.getVersion(), tripDatabaseVersion);
        expect(
          await tables(db),
          unorderedEquals([
            ...originalTables,
            'trip_covers',
            'travel_chat_turns',
          ]),
        );
        for (final table in originalTables) {
          final current = beforePlanningRows(await db.query(table));
          if (table == 'packing_items') {
            expect(current.every((row) => row['is_important'] == 0), isTrue);
            expect(
              current.map((row) => Map.of(row)..remove('is_important')),
              rows[table],
            );
          } else {
            expect(current, rows[table], reason: table);
          }
        }
        expect(
          (await schema(db))
              .where(
                (row) =>
                    row['name'] != 'packing_items' &&
                    row['tbl_name'] != 'travel_chat_turns' &&
                    row['name'] != 'trip_covers',
              )
              .map(beforePlanningDdl),
          ddl.where((row) => row['name'] != 'packing_items'),
        );
        expect(await db.query('sqlite_sequence', orderBy: 'name'), seq);
        expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
        expect(await photo.readAsBytes(), bytes);
      } finally {
        await repository.close();
      }
    },
  );

  test(
    'v12 upgrade transaction rolls back the column and version on failure',
    () async {
      var db = await databaseFactoryFfi.openDatabase(
        file,
        options: OpenDatabaseOptions(
          version: 11,
          onUpgrade: upgradeTripDatabase,
        ),
      );
      final before = await schema(db), rows = await db.query('packing_items');
      await db.close();
      await expectLater(
        databaseFactoryFfi.openDatabase(
          file,
          options: OpenDatabaseOptions(
            version: 12,
            onUpgrade: (db, oldVersion, newVersion) async {
              await upgradeTripDatabase(db, oldVersion, newVersion);
              throw StateError('synthetic failure after ALTER');
            },
          ),
        ),
        throwsA(isA<StateError>()),
      );
      db = await databaseFactoryFfi.openDatabase(file);
      expect(await db.getVersion(), 11);
      expect(await schema(db), before);
      expect(await db.query('packing_items'), rows);
      await db.close();
    },
  );

  test('a v12 schema missing the importance CHECK is protected', () async {
    var db = await databaseFactoryFfi.openDatabase(
      file,
      options: OpenDatabaseOptions(version: 11, onUpgrade: upgradeTripDatabase),
    );
    await db.execute(
      'ALTER TABLE packing_items ADD COLUMN is_important INTEGER NOT NULL DEFAULT 0',
    );
    await db.setVersion(12);
    await db.close();
    await expectLater(
      SqliteTripRepository.open(
        factory: databaseFactoryFfi,
        databasePath: file,
      ),
      throwsA(isA<StorageFailure>()),
    );
  });
}
