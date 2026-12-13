import 'support/pre_importance_snapshot.dart';

import 'package:chaenggyeotshot/features/storage/storage_failure.dart';

import 'dart:io';

import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

import 'support/analysis_fixture.dart';
import 'support/open_v9_fixture.dart';

const openTables = [
  'open_item_profiles',
  'open_analysis_runs',
  'open_analysis_subjects',
  'open_photo_findings',
  'open_analysis_item_results',
  'inspection_record_open_evidence',
  'inspection_record_open_photos',
  'inspection_record_open_items',
];
void main() {
  setUpAll(sqfliteFfiInit);
  late Directory temp;
  late String file;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('open-migration-');
    file = '${temp.path}/test.db';
    await createAnalysisV5(file);
  });
  tearDown(() async {
    await temp.delete(recursive: true);
  });
  Future<Database> v9() => databaseFactoryFfi.openDatabase(
    file,
    options: OpenDatabaseOptions(
      version: 9,
      onUpgrade: upgradeTripDatabase,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys=ON'),
    ),
  );
  test('v9 preserves every old table row schema index and sequence and adds empty tables', () async {
    var db = await v9();
    await db.execute('CREATE TABLE android_metadata(locale TEXT)');
    await db.insert('android_metadata', {'locale': 'ko_KR'});
    await seedAllV9Tables(db);
    final tables = (await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
    )).map((e) => e['name'] as String).toList();
    expect(tables.length, 23);
    final rows = {for (final t in tables) t: await db.query(t)};
    for (final t in tables) {
      expect(rows[t], isNotEmpty, reason: 'fixture fills $t');
    }
    final ddl = await db.rawQuery(
      "SELECT type,name,tbl_name,sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY name",
    );
    final seq = await db.query('sqlite_sequence', orderBy: 'name');
    await db.close();
    final repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: file,
    );
    try {
      db = await databaseFactoryFfi.openDatabase(file);
      expect(await db.getVersion(), tripDatabaseVersion);
      for (final t in tables) {
        expect(beforeImportanceRows(await db.query(t)), rows[t], reason: t);
      }
      final after = await db.rawQuery(
        "SELECT type,name,tbl_name,sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY name",
      );
      expect(
        after
            .where((e) => ddl.any((r) => r['name'] == e['name']))
            .map(beforeImportanceDdl)
            .toList(),
        ddl,
      );
      expect(await db.query('sqlite_sequence', orderBy: 'name'), seq);
      final added = (await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
      )).map((e) => e['name'] as String).where((t) => !tables.contains(t));
      expect(
        added,
        unorderedEquals([
          ...openTables,
          'trip_import_receipts',
          'trip_covers',
          'travel_chat_turns',
        ]),
      );
      for (final t in openTables) {
        expect(await db.query(t), isEmpty);
      }
      expect(
        (await repo.getAnalysis(
          'alice',
          41,
          ChecklistStage.departure,
        )).results[81]!.effective,
        AnalysisVerdict.uncertain,
      );
      expect(
        (await repo.getBundleAnalysis(
          'alice',
          41,
          ChecklistStage.departure,
        )).results[81]!.effective,
        AnalysisVerdict.uncertain,
      );
      expect((await repo.getInspectionRecord('alice', 7)).evidence!.format, 1);
      expect((await repo.getInspectionRecord('alice', 8)).evidence!.format, 2);
      expect(
        (await repo.getOpenAnalysis(
          'alice',
          41,
          ChecklistStage.departure,
        )).profiles,
        isEmpty,
      );
      for (final t in openTables) {
        expect(
          await db.query(t),
          isEmpty,
          reason: 'legacy reads must not backfill',
        );
      }
    } finally {
      await repo.close();
    }
  });
  test(
    'v10 partial DDL failure rolls back all additions and preserves v9',
    () async {
      var db = await v9();
      await db.execute(
        'CREATE TABLE open_analysis_item_results(occupied INTEGER)',
      );
      final schema = await db.rawQuery(
        'SELECT type,name,sql FROM sqlite_master ORDER BY name',
      );
      final items = await db.query('packing_items');
      await db.close();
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
      try {
        expect(await db.getVersion(), 9);
        expect(
          await db.rawQuery(
            'SELECT type,name,sql FROM sqlite_master ORDER BY name',
          ),
          schema,
        );
        expect(await db.query('packing_items'), items);
      } finally {
        await db.close();
      }
    },
  );
}
