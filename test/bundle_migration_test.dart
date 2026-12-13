import 'support/pre_importance_snapshot.dart';

import 'package:chaenggyeotshot/features/storage/storage_failure.dart';

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

import 'support/analysis_fixture.dart';

const newBundleTables = [
  'travel_chat_turns',
  'trip_import_receipts',
  'trip_covers',
  'photo_sets',
  'photo_set_members',
  'pending_photo_set_request',
  'bundle_analyses',
  'bundle_photo_findings',
  'bundle_analysis_items',
  'inspection_record_bundle_evidence',
  'inspection_record_bundle_photos',
  'inspection_record_bundle_items',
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
    temp = await Directory.systemTemp.createTemp('bundle-migration-');
    file = '${temp.path}/test.db';
    await createAnalysisV5(file);
  });
  tearDown(() async => temp.delete(recursive: true));
  Future<Database> v8() async => databaseFactoryFfi.openDatabase(
    file,
    options: OpenDatabaseOptions(
      version: 8,
      onUpgrade: upgradeTripDatabase,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys=ON'),
    ),
  );
  test('v8 upgrade adds empty tables and preserves original values DDL indices sequences', () async {
    var db = await v8();
    await db.execute('CREATE TABLE android_metadata (locale TEXT)');
    await db.insert('android_metadata', {'locale': 'ko_KR'});
    await db.insert('packing_item_ai_types', {
      'item_id': 81,
      'owner_id': 'alice',
      'trip_id': 41,
      'type_key': 'towel',
      'mapping_revision': 4,
    });
    await db.insert('ai_analyses', {
      'id': 71,
      'owner_id': 'alice',
      'trip_id': 41,
      'stage': 'departure',
      'photo_id': 'a' * 48,
      'request_id': 'old-analysis',
      'input_key': 'old',
      'catalog_version': 'trial-v1',
      'state': 'succeeded',
      'requested_at_utc_ms': 5,
      'completed_at_utc_ms': 6,
      'provider': 'firebase-google-ai',
      'configured_model': 'old-model',
      'prompt_version': 'v1',
      'schema_version': 1,
    });
    await db.insert('ai_analysis_items', {
      'analysis_id': 71,
      'source_item_id': 81,
      'type_key': 'towel',
      'mapping_revision': 4,
      'original_verdict': 'seen',
      'original_reason': '원래 근거',
      'user_verdict': 'uncertain',
      'user_updated_at_utc_ms': 7,
    });
    await db.insert('departure_discovery_batches', {
      'id': 91,
      'owner_id': 'alice',
      'trip_id': 41,
      'photo_id': 'a' * 48,
      'request_id': 'old-discovery',
      'catalog_version': 'trial-v1',
      'configured_model': 'old',
      'prompt_version': 'v1',
      'schema_version': 1,
      'state': 'applied',
      'requested_at_utc_ms': 5,
      'completed_at_utc_ms': 6,
      'applied_at_utc_ms': 7,
      'apply_payload_key': 'old-key',
    });
    await db.insert('departure_discovery_kinds', {
      'batch_id': 91,
      'type_key': 'towel',
      'original_verdict': 'seen',
      'original_reason': '발견 원래',
      'applied_item_id': 82,
      'applied_mapping_revision': 1,
    });
    await db.insert('inspection_record_ai_results', {
      'record_id': 7,
      'source_item_id': 81,
      'result_state': 'unmapped',
    });
    final tables = (await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
    )).map((r) => r['name'] as String).toList();
    expect(tables.length, 14);
    final before = {for (final table in tables) table: await db.query(table)};
    final ddl = await db.rawQuery(
      "SELECT type,name,tbl_name,sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY name",
    );
    final sequence = await db.query('sqlite_sequence', orderBy: 'name');
    await db.close();
    final repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: file,
    );
    try {
      db = await databaseFactoryFfi.openDatabase(file);
      expect(await db.getVersion(), tripDatabaseVersion);
      for (final table in tables) {
        expect(
          beforeImportanceRows(await db.query(table)),
          before[table],
          reason: table,
        );
      }
      final after = await db.rawQuery(
        "SELECT type,name,tbl_name,sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY name",
      );
      expect(
        after
            .where((r) => ddl.any((old) => old['name'] == r['name']))
            .map(beforeImportanceDdl)
            .toList(),
        ddl,
      );
      expect(await db.query('sqlite_sequence', orderBy: 'name'), sequence);
      final newTables =
          (await db.rawQuery(
                "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
              ))
              .map((r) => r['name'] as String)
              .where((n) => !tables.contains(n))
              .toList();
      expect(newTables, unorderedEquals(newBundleTables));
      for (final table in newBundleTables) {
        expect(await db.query(table), isEmpty, reason: table);
      }
    } finally {
      await repo.close();
    }
  });
  test('partial v9 DDL failure rolls back every addition and version without reset', () async {
    var db = await v8();
    await db.execute('CREATE TABLE bundle_analysis_items(occupied INTEGER)');
    final before = await db.rawQuery(
      'SELECT type,name,sql FROM sqlite_master ORDER BY name',
    );
    final rows = await db.query('packing_items');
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
      expect(await db.getVersion(), 8);
      expect(
        await db.rawQuery(
          'SELECT type,name,sql FROM sqlite_master ORDER BY name',
        ),
        before,
      );
      expect(await db.query('packing_items'), rows);
    } finally {
      await db.close();
    }
  });
}
