import 'support/pre_importance_snapshot.dart';

import 'package:chaenggyeotshot/features/storage/storage_failure.dart';

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

import 'support/legacy_database.dart';

void main() {
  setUpAll(sqfliteFfiInit);
  test(
    'v7 upgrade preserves old rows and adds legacy evidence without backfill',
    () async {
      final temp = await Directory.systemTemp.createTemp('record-evidence-');
      final file = '${temp.path}/old.db';
      await createReturningDatabase(databaseFactoryFfi, file);
      final legacy = await databaseFactoryFfi.openDatabase(
        file,
        options: OpenDatabaseOptions(
          version: 7,
          onUpgrade: upgradeTripDatabase,
        ),
      );
      await legacy.insert('inspection_records', {
        'id': 17,
        'owner_id': 'alice',
        'source_trip_id': 41,
        'trip_name': '당시 이름',
        'stage': 'departure',
        'saved_at_utc_ms': 1,
        'saved_offset_minutes': 540,
        'total_item_count': 1,
        'target_count': 1,
        'completed_count': 0,
        'request_key': 'historical',
      });
      await legacy.insert('inspection_record_items', {
        'record_id': 17,
        'position': 0,
        'source_item_id': 81,
        'name': '당시 수건',
        'quantity': 1,
        'memo': '',
        'departure_checked': 0,
        'return_checked': 0,
        'return_target': 1,
        'is_return_only': 0,
      });
      final tables = (await legacy.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
      )).map((r) => r['name'] as String).toList();
      final before = <String, Object?>{};
      for (final table in tables) {
        before[table] = await legacy.query(table);
      }
      final schema = await legacy.rawQuery(
        "SELECT type,name,tbl_name,sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY name",
      );
      final sequence = await legacy.query('sqlite_sequence');
      await legacy.close();
      final repo = await SqliteTripRepository.open(
        factory: databaseFactoryFfi,
        databasePath: file,
      );
      try {
        final db = await databaseFactoryFfi.openDatabase(file);
        expect(await db.getVersion(), tripDatabaseVersion);
        for (final table in tables) {
          expect(
            beforeImportanceRows(await db.query(table)),
            before[table],
            reason: table,
          );
        }
        expect(
          (await db.rawQuery(
                "SELECT type,name,tbl_name,sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY name",
              ))
              .where((r) => schema.any((old) => old['name'] == r['name']))
              .map(beforeImportanceDdl)
              .toList(),
          schema,
        );
        expect(await db.query('sqlite_sequence'), sequence);
        expect(await db.query('inspection_record_evidence'), [
          containsPair('evidence_format', 0),
        ]);
        expect(await db.query('inspection_record_ai_results'), isEmpty);
        expect(
          (await repo.getInspectionRecord('alice', 17)).items.single.name,
          '당시 수건',
        );
      } finally {
        await repo.close();
        await temp.delete(recursive: true);
      }
    },
  );

  test(
    'v8 partial ddl failure rolls back schema version and old record rows',
    () async {
      final temp = await Directory.systemTemp.createTemp('record-evidence-');
      final file = '${temp.path}/conflict.db';
      await createReturningDatabase(databaseFactoryFfi, file);
      var db = await databaseFactoryFfi.openDatabase(
        file,
        options: OpenDatabaseOptions(
          version: 7,
          onUpgrade: upgradeTripDatabase,
        ),
      );
      await db.execute(
        'CREATE TABLE inspection_record_ai_results (occupied INTEGER)',
      );
      final ddl = await db.rawQuery(
        'SELECT type,name,sql FROM sqlite_master ORDER BY name',
      );
      final oldItems = await db.query('packing_items');
      await db.close();
      try {
        await expectLater(
          SqliteTripRepository.open(
            factory: databaseFactoryFfi,
            databasePath: file,
          ),
          throwsA(
            isA<StorageFailure>().having(
              (failure) => failure.cause,
              'safe cause',
              StorageFailureCause.incompatibleData,
            ),
          ),
        );
        db = await databaseFactoryFfi.openDatabase(file);
        expect(await db.getVersion(), 7);
        expect(
          await db.rawQuery(
            'SELECT type,name,sql FROM sqlite_master ORDER BY name',
          ),
          ddl,
        );
        expect(await db.query('packing_items'), oldItems);
      } finally {
        await db.close();
        await temp.delete(recursive: true);
      }
    },
  );
}
