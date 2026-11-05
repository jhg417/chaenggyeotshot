import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/storage/storage_health.dart';
import 'package:chaenggyeotshot/features/storage/storage_marker.dart';

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('storage-recovery-');
  });
  tearDown(() async => dir.delete(recursive: true));
  test(
    'previously initialized missing DB never creates a new database',
    () async {
      final file = '${dir.path}/saved.db';
      final health = StorageHealth(
        markerStore: FileStorageMarkerStore('$file.marker'),
      );
      final repo = await SqliteTripRepository.open(
        factory: databaseFactoryFfi,
        databasePath: file,
        storageHealth: health,
      );
      await repo.createTrip('a', '기존');
      await repo.close();
      await File(file).delete();
      await expectLater(
        SqliteTripRepository.open(
          factory: databaseFactoryFfi,
          databasePath: file,
          storageHealth: StorageHealth(
            markerStore: FileStorageMarkerStore('$file.marker'),
          ),
        ),
        throwsA(isA<StorageFailure>()),
      );
      expect(await File(file).exists(), false);
    },
  );
  test(
    'zero byte and unsupported existing database remain untouched',
    () async {
      final file = '${dir.path}/bad.db';
      await File(file).writeAsBytes([]);
      await expectLater(
        SqliteTripRepository.open(
          factory: databaseFactoryFfi,
          databasePath: file,
          storageHealth: StorageHealth(
            markerStore: FileStorageMarkerStore('$file.recovery.json'),
          ),
        ),
        throwsA(isA<StorageFailure>()),
      );
      expect(await File(file).length(), 0);
      await File(file).delete();
      final db = await databaseFactoryFfi.openDatabase(file);
      await db.setVersion(99);
      await db.close();
      final bytes = await File(file).readAsBytes();
      await expectLater(
        SqliteTripRepository.open(
          factory: databaseFactoryFfi,
          databasePath: file,
          storageHealth: StorageHealth(
            markerStore: FileStorageMarkerStore('$file.recovery.json'),
          ),
        ),
        throwsA(isA<StorageFailure>()),
      );
      expect(await File(file).readAsBytes(), bytes);
    },
  );
  test('interrupted marker requires full explicit check and resume preserving data', () async {
    final file = '${dir.path}/saved.db';
    var repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: file,
      storageHealth: StorageHealth(
        markerStore: FileStorageMarkerStore('$file.recovery.json'),
      ),
    );
    final trip = await repo.createTrip('a', '기존');
    await repo.addItem('a', trip.id, '물품', 1, '');
    await repo.storageHealth.reportFailure(
      const StorageFailure(StorageFailureCause.resultUnknown),
    );
    await repo.close();
    await expectLater(
      SqliteTripRepository.open(
        factory: databaseFactoryFfi,
        databasePath: file,
        storageHealth: StorageHealth(
          markerStore: FileStorageMarkerStore('$file.recovery.json'),
        ),
      ),
      throwsA(isA<StorageFailure>()),
    );
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: file,
      storageHealth: StorageHealth(
        markerStore: FileStorageMarkerStore('$file.recovery.json'),
      ),
      recoveryCheck: true,
    );
    expect(repo.storageHealth.readyToResume, true);
    expect(repo.storageHealth.isPaused, true);
    await repo.resumeStorage();
    expect((await repo.listTrips('a')).single.name, '기존');
    expect((await repo.listItems('a', trip.id)).single.name, '물품');
    await repo.close();
  });
  test(
    'read-only recheck preserves all table values DDL indexes and sequence',
    () async {
      final file = '${dir.path}/all.db';
      final repo = await SqliteTripRepository.open(
        factory: databaseFactoryFfi,
        databasePath: file,
      );
      final trip = await repo.createTrip('a', '이름');
      final item = await repo.addItem('a', trip.id, '여권', 2, '메모');
      await repo.setDepartureChecked('a', trip.id, item.id, true);
      await repo.saveInspectionRecord(
        'a',
        trip.id,
        ChecklistStage.departure,
        'snapshot',
      );
      final db = await databaseFactoryFfi.openDatabase(file);
      Future<List<Object?>> snapshot() async {
        final schema = await db.rawQuery(
          "SELECT type,name,tbl_name,sql FROM sqlite_master ORDER BY type,name",
        );
        final tables = await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' ORDER BY name",
        );
        return [
          schema,
          for (final table in tables) await db.query(table['name'] as String),
        ];
      }

      final before = await snapshot();
      await repo.storageHealth.reportFailure(
        const StorageFailure(StorageFailureCause.resultUnknown),
      );
      await repo.recheckStorage();
      await repo.resumeStorage();
      expect(await snapshot(), before);
      expect(
        (await repo.listItems('a', trip.id)).single.departureChecked,
        true,
      );
      await repo.close();
    },
  );
  test(
    'unsupported saved payload leaves protection until valid explicit check',
    () async {
      final file = '${dir.path}/payload.db';
      final repo = await SqliteTripRepository.open(
        factory: databaseFactoryFfi,
        databasePath: file,
      );
      final trip = await repo.createTrip('a', '여행');
      await repo.addItem('a', trip.id, '여권', 1, '');
      await repo.saveInspectionRecord(
        'a',
        trip.id,
        ChecklistStage.departure,
        'r',
      );
      final db = await databaseFactoryFfi.openDatabase(file);
      await db.execute("PRAGMA ignore_check_constraints=ON");
      await db.execute(
        "UPDATE inspection_record_evidence SET catalog_changed=1 WHERE record_id=1",
      );
      await db.execute("PRAGMA ignore_check_constraints=OFF");
      await repo.storageHealth.reportFailure(
        const StorageFailure(StorageFailureCause.resultUnknown),
      );
      await expectLater(repo.recheckStorage(), throwsA(isA<StorageFailure>()));
      expect(repo.storageHealth.readyToResume, false);
      expect(repo.storageHealth.canCleanup, false);
      await repo.close();
    },
  );

  test(
    'persisted photo decoding inside a write is protected, not benign input',
    () async {
      final file = '${dir.path}/write-decode.db';
      final repo = await SqliteTripRepository.open(
        factory: databaseFactoryFfi,
        databasePath: file,
      );
      final trip = await repo.createTrip('a', '여행');
      final db = await databaseFactoryFfi.openDatabase(file);
      await db.execute('PRAGMA ignore_check_constraints=ON');
      await db.insert('stage_photos', {
        'photo_id': 'a' * 48,
        'owner_id': 'a',
        'trip_id': trip.id,
        'stage': 'departure',
        'source': 'gallery',
        'added_at_utc_ms': 1,
        'utc_offset_minutes': 0,
        'mime_type': 'image/png',
        'byte_length': 1,
        'width': 0,
        'height': 1,
      });
      await db.execute('PRAGMA ignore_check_constraints=OFF');
      await expectLater(
        repo.beginAnalysis('a', trip.id, ChecklistStage.departure, 'decode'),
        throwsA(
          isA<StorageFailure>().having(
            (e) => e.cause,
            'cause',
            StorageFailureCause.incompatibleData,
          ),
        ),
      );
      expect(repo.storageHealth.isPaused, true);
      expect((await db.query('ai_analyses')), isEmpty);
      await repo.close();
    },
  );
  for (final defect in [
    'foreign key',
    'delete action',
    'unique',
    'check',
    'index',
  ]) {
    test(
      'same names with altered $defect semantics stay protected without repair',
      () async {
        final file = '${dir.path}/semantic.db';
        final repo = await SqliteTripRepository.open(
          factory: databaseFactoryFfi,
          databasePath: file,
        );
        await repo.close();
        var db = await databaseFactoryFfi.openDatabase(file);
        final original =
            (await db.rawQuery(
                  "SELECT sql FROM sqlite_master WHERE name='stage_photos'",
                )).single['sql']
                as String;
        if (defect == 'index') {
          await db.execute('DROP INDEX photos_by_trip');
          await db.execute(
            'CREATE INDEX photos_by_trip ON stage_photos(owner_id)',
          );
        } else {
          var changed = original;
          if (defect == 'foreign key') {
            changed = changed.replaceFirst(
              ' REFERENCES trips(id) ON DELETE CASCADE',
              '',
            );
          }
          if (defect == 'delete action') {
            changed = changed.replaceFirst(
              'ON DELETE CASCADE',
              'ON DELETE RESTRICT',
            );
          }
          if (defect == 'unique') {
            changed = changed.replaceFirst(
              ',\n      UNIQUE(owner_id,trip_id,stage)',
              '',
            );
          }
          if (defect == 'check') {
            changed = changed.replaceFirst(
              'byte_length > 0',
              'byte_length >= 0',
            );
          }
          expect(changed, isNot(original));
          await db.execute('DROP TABLE stage_photos');
          await db.execute(changed);
          await db.execute(
            'CREATE INDEX photos_by_trip ON stage_photos(trip_id)',
          );
        }
        final before = await db.rawQuery(
          'SELECT type,name,tbl_name,sql FROM sqlite_master ORDER BY type,name',
        );
        await db.close();
        await expectLater(
          SqliteTripRepository.open(
            factory: databaseFactoryFfi,
            databasePath: file,
          ),
          throwsA(
            isA<StorageFailure>().having(
              (e) => e.cause,
              'cause',
              StorageFailureCause.incompatibleData,
            ),
          ),
        );
        db = await databaseFactoryFfi.openDatabase(file);
        expect(
          await db.rawQuery(
            'SELECT type,name,tbl_name,sql FROM sqlite_master ORDER BY type,name',
          ),
          before,
        );
        await db.close();
      },
    );
  }
  for (final invalid in [true, false]) {
    test(
      'historical schema1 payload validates with absent live photo and item invalid=$invalid',
      () async {
        final file = '${dir.path}/history.db';
        final repo = await SqliteTripRepository.open(
          factory: databaseFactoryFfi,
          databasePath: file,
        );
        final trip = await repo.createTrip('a', '과거');
        final db = await databaseFactoryFfi.openDatabase(file);
        final run = await db.insert('ai_analyses', {
          'owner_id': 'a',
          'trip_id': trip.id,
          'stage': 'departure',
          'photo_id': 'f' * 48,
          'request_id': 'past',
          'input_key': 'opaque-legacy-key',
          'catalog_version': 'trial-v1',
          'state': 'succeeded',
          'requested_at_utc_ms': 1,
          'completed_at_utc_ms': 2,
          'provider': 'firebase-google-ai',
          'configured_model': 'past-model',
          'prompt_version': 'v1',
          'schema_version': 1,
        });
        await db.insert('ai_analysis_items', {
          'analysis_id': run,
          'source_item_id': 999,
          'type_key': 'towel',
          'mapping_revision': 1,
          'original_verdict': 'seen',
          'original_reason': invalid ? null : '과거 사진의 근거',
        });
        final before = await db.query('ai_analysis_items');
        await repo.storageHealth.reportFailure(
          const StorageFailure(StorageFailureCause.resultUnknown),
        );
        if (invalid) {
          await expectLater(
            repo.recheckStorage(),
            throwsA(
              isA<StorageFailure>().having(
                (e) => e.cause,
                'cause',
                StorageFailureCause.incompatibleData,
              ),
            ),
          );
          expect(repo.storageHealth.readyToResume, false);
        } else {
          await repo.recheckStorage();
          await repo.resumeStorage();
          expect(repo.storageHealth.canWrite, true);
        }
        expect(await db.query('ai_analysis_items'), before);
        await repo.close();
      },
    );
  }

  for (final invalid in [true, false]) {
    test(
      'historical schema1 discovery validates absent live links invalid=$invalid',
      () async {
        final file = '${dir.path}/discovery-history.db';
        final repo = await SqliteTripRepository.open(
          factory: databaseFactoryFfi,
          databasePath: file,
        );
        final trip = await repo.createTrip('a', '과거');
        final db = await databaseFactoryFfi.openDatabase(file);
        final batch = await db.insert('departure_discovery_batches', {
          'owner_id': 'a',
          'trip_id': trip.id,
          'photo_id': 'f' * 48,
          'request_id': 'past-discovery',
          'catalog_version': 'trial-v1',
          'configured_model': 'past-model',
          'prompt_version': 'v1',
          'schema_version': 1,
          'state': 'applied',
          'requested_at_utc_ms': 1,
          'completed_at_utc_ms': invalid ? 'invalid timestamp' : 2,
          'applied_at_utc_ms': 3,
          'apply_payload_key': 'opaque-old-receipt',
        });
        await db.insert('departure_discovery_kinds', {
          'batch_id': batch,
          'type_key': 'towel',
          'original_verdict': 'seen',
          'original_reason': '과거 사진의 근거',
          'applied_item_id': 999,
          'applied_mapping_revision': 1,
        });
        final before = await db.query('departure_discovery_batches');
        await repo.storageHealth.reportFailure(
          const StorageFailure(StorageFailureCause.resultUnknown),
        );
        if (invalid) {
          await expectLater(
            repo.recheckStorage(),
            throwsA(
              isA<StorageFailure>().having(
                (e) => e.cause,
                'cause',
                StorageFailureCause.incompatibleData,
              ),
            ),
          );
          expect(repo.storageHealth.readyToResume, false);
        } else {
          await repo.recheckStorage();
          await repo.resumeStorage();
          expect(repo.storageHealth.canWrite, true);
        }
        expect(await db.query('departure_discovery_batches'), before);
        await repo.close();
      },
    );
  }
}
