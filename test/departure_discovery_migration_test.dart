import 'support/pre_importance_snapshot.dart';

import 'package:chaenggyeotshot/features/storage/storage_failure.dart';

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

import 'support/analysis_fixture.dart';
import 'support/legacy_database.dart';

Future<Map<String, List<Map<String, Object?>>>> values(Database db) async {
  final tables = await db.query(
    'sqlite_master',
    columns: ['name'],
    where: "type='table' AND name NOT LIKE 'sqlite_%'",
    orderBy: 'name',
  );
  return {
    for (final row in tables)
      row['name'] as String: await db.rawQuery(
        'SELECT * FROM ${row['name']} ORDER BY 1,2',
      ),
  };
}

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('discovery-migration-');
  });
  tearDown(() async {
    await dir.delete(recursive: true);
  });
  Future<void> fixture(String file, int version) async {
    if (version == 1) {
      await createLegacyDatabase(databaseFactoryFfi, file);
      return;
    }
    if (version == 2) {
      await createDepartureDatabase(databaseFactoryFfi, file);
      return;
    }
    if (version == 3) {
      await createReturningDatabase(databaseFactoryFfi, file);
      return;
    }
    if (version == 4) {
      await createReturningDatabase(databaseFactoryFfi, file);
      final db = await databaseFactoryFfi.openDatabase(
        file,
        options: OpenDatabaseOptions(
          version: 4,
          onUpgrade: upgradeTripDatabase,
        ),
      );
      await db.close();
      return;
    }
    await createAnalysisV5(file);
    if (version == 5) return;
    final db = await databaseFactoryFfi.openDatabase(
      file,
      options: OpenDatabaseOptions(version: 6, onUpgrade: upgradeTripDatabase),
    );
    await db.insert('packing_item_ai_types', {
      'item_id': 81,
      'owner_id': 'alice',
      'trip_id': 41,
      'type_key': 'towel',
      'mapping_revision': 3,
    });
    await db.insert('ai_analyses', {
      'id': 71,
      'owner_id': 'alice',
      'trip_id': 41,
      'stage': 'departure',
      'photo_id': 'a' * 48,
      'request_id': 'legacy-success',
      'input_key': 'legacy-input',
      'catalog_version': 'trial-v1',
      'state': 'succeeded',
      'requested_at_utc_ms': 11,
      'completed_at_utc_ms': 12,
      'provider': 'firebase-google-ai',
      'configured_model': 'legacy-model',
      'prompt_version': 'packing-presence-v1',
      'schema_version': 1,
    });
    await db.insert('ai_analysis_items', {
      'analysis_id': 71,
      'source_item_id': 81,
      'type_key': 'towel',
      'mapping_revision': 3,
      'original_verdict': 'uncertain',
      'original_reason': '기존 근거',
      'user_verdict': 'seen',
      'user_updated_at_utc_ms': 13,
    });
    await db.close();
  }

  for (final version in [1, 2, 3, 4, 5, 6]) {
    test(
      'v$version to v7 keeps every existing column ddl index sequence and foreign keys',
      () async {
        final file = '${dir.path}/v$version.db';
        await fixture(file, version);
        var db = await databaseFactoryFfi.openDatabase(file);
        final before = await values(db);
        final ddl = await db.rawQuery(
          "SELECT type,name,sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY name",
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
          for (final entry in before.entries) {
            final after = await db.rawQuery(
              'SELECT * FROM ${entry.key} ORDER BY 1,2',
            );
            expect(after.length, entry.value.length);
            for (var i = 0; i < entry.value.length; i++) {
              for (final field in entry.value[i].entries) {
                expect(
                  after[i][field.key],
                  field.value,
                  reason: 'v$version ${entry.key} row$i ${field.key}',
                );
              }
            }
          }
          for (final row in ddl) {
            final after = (await db.query(
              'sqlite_master',
              columns: ['type', 'name', 'sql'],
              where: 'name=?',
              whereArgs: [row['name']],
            )).single;
            // v1/v2 legitimately gain the already approved checklist columns.
            if (version < 3 && row['name'] == 'packing_items') {
              continue;
            }
            expect(beforeImportanceDdl(after), row);
          }
          expect(
            await db.query(
              'sqlite_sequence',
              where: "name IN ('trips','packing_items','inspection_records','ai_analyses')",
              orderBy: 'name',
            ),
            sequence,
          );
          expect(await db.query('departure_discovery_batches'), isEmpty);
          expect(await db.query('departure_discovery_kinds'), isEmpty);
          expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
        } finally {
          await repo.close();
        }
      },
    );
  }
  test(
    'v6 partial discovery ddl failure rolls back both new schema and version',
    () async {
      final file = '${dir.path}/broken.db';
      await fixture(file, 6);
      var db = await databaseFactoryFfi.openDatabase(file);
      await db.execute(
        'CREATE TABLE departure_discovery_kinds (occupied INTEGER, extra INTEGER)',
      );
      final before = await values(db);
      final ddl = await db.rawQuery(
        "SELECT type,name,sql FROM sqlite_master ORDER BY name",
      );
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
        expect(await db.getVersion(), 6);
        expect(await values(db), before);
        expect(
          await db.rawQuery(
            "SELECT type,name,sql FROM sqlite_master ORDER BY name",
          ),
          ddl,
        );
      } finally {
        await db.close();
      }
    },
  );
}
