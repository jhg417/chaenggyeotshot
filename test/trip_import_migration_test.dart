import 'support/pre_importance_snapshot.dart';

import 'dart:io';

import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/analysis_fixture.dart';
import 'support/open_v9_fixture.dart';

Future<List<String>> tables(Database db) async => (await db.rawQuery(
  "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
)).map((row) => row['name'] as String).toList();

Future<List<Map<String, Object?>>> schema(Database db) => db.rawQuery(
  'SELECT type,name,tbl_name,sql FROM sqlite_master ORDER BY name',
);

// SQL-valid synthetic v10 payloads exercise byte-for-byte migration retention.
// They are not AI responses or recognition-quality fixtures.
Future<void> seedOpenTables(Database db) async {
  await db.insert('open_item_profiles', {
    'item_id': 81,
    'owner_id': 'alice',
    'trip_id': 41,
    'comparison_name': '수건',
    'hint': '흰색',
    'profile_revision': 2,
    'departure_context_revision': 3,
    'return_context_revision': 4,
    'source': 'manual',
  });
  await db.insert('open_analysis_runs', {
    'id': 111,
    'owner_id': 'alice',
    'trip_id': 41,
    'stage': 'departure',
    'purpose': 'comparison',
    'request_id': 'synthetic-open',
    'input_key': 'input',
    'photo_context_key': 'photo',
    'full_context_key': 'full',
    'snapshot_json': '{}',
    'configured_model': 'synthetic',
    'prompt_version': 'test',
    'schema_version': 3,
    'aggregation_version': 'any_seen_v1',
    'state': 'succeeded',
    'requested_at_utc_ms': 100,
    'completed_at_utc_ms': 101,
  });
  await db.insert('open_analysis_subjects', {
    'analysis_id': 111,
    'subject_key': 'T1',
    'source_item_id': 81,
    'comparison_name': '수건',
    'hint': '흰색',
    'profile_revision': 2,
    'context_revision': 3,
    'indistinguishable': 0,
  });
  await db.insert('open_photo_findings', {
    'analysis_id': 111,
    'subject_key': 'T1',
    'slot': 'P1',
    'photo_id': 'd' * 48,
    'original_verdict': 'seen',
    'original_reason': '합성 근거',
  });
  await db.insert('open_analysis_item_results', {
    'analysis_id': 111,
    'source_item_id': 81,
    'subject_key': 'T1',
    'comparison_name': '수건',
    'hint': '흰색',
    'profile_revision': 2,
    'context_revision': 3,
    'original_verdict': 'seen',
    'user_verdict': 'uncertain',
    'user_updated_at_utc_ms': 102,
  });
  await db.insert('inspection_record_open_evidence', {
    'record_id': 7,
    'attachment_format': 3,
    'source_set_id': 'e' * 48,
    'photo_context_key': 'photo',
    'photo_count': 1,
    'saved_photo_count': 1,
    'set_confirmed_at_utc_ms': 100,
    'set_utc_offset_minutes': 540,
    'comparison_state': 'succeeded',
    'discovery_state': 'not_requested',
  });
  await db.insert('inspection_record_open_photos', {
    'record_id': 7,
    'position': 0,
    'slot': 'P1',
    'source_photo_id': 'd' * 48,
    'photo_source': 'gallery',
    'photo_added_at_utc_ms': 100,
    'photo_utc_offset_minutes': 540,
    'mime_type': 'image/png',
    'byte_length': 10,
    'width': 1,
    'height': 1,
    'photo_status': 'saved',
    'photo_token': '8' * 48,
  });
  await db.insert('inspection_record_open_items', {
    'record_id': 7,
    'source_item_id': 81,
    'result_state': 'result',
    'result_origin': 'openComparison',
    'snapshot_json': '{}',
  });
}

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory directory;
  late String file;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('trip-import-migration-');
    file = '${directory.path}/test.db';
  });
  tearDown(() async => directory.delete(recursive: true));

  test('latest storage creates the v11 import receipt table', () async {
    final repository = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: file,
    );
    try {
      final database = await databaseFactoryFfi.openDatabase(file);
      expect(await database.getVersion(), tripDatabaseVersion);
      expect(await database.query('trip_import_receipts'), isEmpty);
    } finally {
      await repository.close();
    }
  });

  test(
    'v10 preserves every old row DDL index sequence and synthetic photo byte',
    () async {
      await createAnalysisV5(file);
      var db = await databaseFactoryFfi.openDatabase(
        file,
        options: OpenDatabaseOptions(
          version: 10,
          onUpgrade: upgradeTripDatabase,
        ),
      );
      await db.execute('CREATE TABLE android_metadata(locale TEXT)');
      await db.insert('android_metadata', {'locale': 'ko_KR'});
      await seedAllV9Tables(db);
      await seedOpenTables(db);
      final oldTables = await tables(db);
      // The established count includes android_metadata: 30 app + 1 platform.
      expect(oldTables, hasLength(31));
      final before = {
        for (final table in oldTables) table: await db.query(table),
      };
      for (final table in oldTables) {
        expect(before[table], isNotEmpty, reason: table);
      }
      final ddl = await schema(db);
      final sequence = await db.query('sqlite_sequence', orderBy: 'name');
      final photo = File('${directory.path}/synthetic.png');
      final photoBytes = <int>[137, 80, 78, 71, 13, 10, 26, 10, 0, 1];
      await photo.writeAsBytes(photoBytes);
      await db.close();
      final repository = await SqliteTripRepository.open(
        factory: databaseFactoryFfi,
        databasePath: file,
      );
      try {
        db = await databaseFactoryFfi.openDatabase(file);
        expect(await db.getVersion(), tripDatabaseVersion);
        for (final table in oldTables) {
          expect(
            beforeImportanceRows(await db.query(table)),
            before[table],
            reason: table,
          );
        }
        expect(
          (await schema(db))
              .where((row) => ddl.any((old) => old['name'] == row['name']))
              .map(beforeImportanceDdl),
          ddl,
        );
        expect(await db.query('sqlite_sequence', orderBy: 'name'), sequence);
        expect(
          (await tables(db)).where((table) => !oldTables.contains(table)),
          ['travel_chat_turns', 'trip_covers', 'trip_import_receipts'],
        );
        expect(await db.query('trip_import_receipts'), isEmpty);
        expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
        expect(await photo.readAsBytes(), photoBytes);
      } finally {
        await repository.close();
      }
    },
  );

  test('v11 DDL conflict preserves v10 version all rows and schema', () async {
    await createAnalysisV5(file);
    var db = await databaseFactoryFfi.openDatabase(
      file,
      options: OpenDatabaseOptions(version: 10, onUpgrade: upgradeTripDatabase),
    );
    await db.execute('CREATE TABLE trip_import_receipts(occupied INTEGER)');
    final oldTables = await tables(db);
    final before = {
      for (final table in oldTables) table: await db.query(table),
    };
    final ddl = await schema(db);
    final sequence = await db.query('sqlite_sequence', orderBy: 'name');
    await db.close();
    await expectLater(
      SqliteTripRepository.open(
        factory: databaseFactoryFfi,
        databasePath: file,
      ),
      throwsA(isA<StorageFailure>()),
    );
    db = await databaseFactoryFfi.openDatabase(file);
    try {
      expect(await db.getVersion(), 10);
      expect(await schema(db), ddl);
      for (final table in oldTables) {
        expect(
          beforeImportanceRows(await db.query(table)),
          before[table],
          reason: table,
        );
      }
      expect(await db.query('sqlite_sequence', orderBy: 'name'), sequence);
    } finally {
      await db.close();
    }
  });
}
