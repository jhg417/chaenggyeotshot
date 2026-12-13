import 'support/pre_importance_snapshot.dart';

import 'dart:io';

import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/records/inspection_record.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

import 'support/legacy_database.dart';

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory temp;
  late String file;
  dynamic repo;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('records-');
    file = '${temp.path}/v3.db';
    await createReturningDatabase(databaseFactoryFfi, file);
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: file,
    );
  });
  tearDown(() async {
    await repo.close();
    if (!temp.absolute.path.startsWith(
      '${Directory.systemTemp.absolute.path}${Platform.pathSeparator}records-',
    )) {
      throw StateError('Unsafe path');
    }
    await temp.delete(recursive: true);
  });
  Future<List<Object>> original() async {
    final db = await databaseFactoryFfi.openDatabase(file);
    return [
      beforePlanningRows(await db.query('trips', orderBy: 'id')),
      beforeImportanceRows(await db.query('packing_items', orderBy: 'id')),
    ];
  }

  test('v3 migration adds only empty history and preserves all original columns through reopen', () async {
    await repo.close();
    final baselineFile = '${temp.path}/baseline.db';
    await createReturningDatabase(databaseFactoryFfi, baselineFile);
    final baseline = await databaseFactoryFfi.openDatabase(baselineFile);
    final expected = [
      await baseline.query('trips', orderBy: 'id'),
      await baseline.query('packing_items', orderBy: 'id'),
    ];
    await baseline.close();
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: file,
    );
    expect(await original(), expected);
    final db = await databaseFactoryFfi.openDatabase(file);
    expect(await db.getVersion(), tripDatabaseVersion);
    expect((await repo.listInspectionRecords('alice')).records, isEmpty);
    await repo.close();
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: file,
    );
    expect(await original(), expected);
  });
  test('snapshots all rows but counts stage targets; edits deletion and trip deletion never rewrite history', () async {
    final before = await original();
    final departure = await repo.saveInspectionRecord(
      'alice',
      41,
      ChecklistStage.departure,
      'dep',
    );
    final returning = await repo.saveInspectionRecord(
      'alice',
      41,
      ChecklistStage.returning,
      'ret',
    );
    expect(
      [
        departure.summary.totalItemCount,
        departure.summary.targetCount,
        departure.summary.completedCount,
      ],
      [3, 2, 1],
    );
    expect(
      [returning.summary.targetCount, returning.summary.completedCount],
      [2, 2],
    );
    expect(returning.items.map((dynamic i) => i.id), [81, 82, 84]);
    expect(returning.items.last.memo, '여행 중 구입');
    expect(await original(), before);
    await repo.updateItem('alice', 41, 81, '수정 이름', 7, '새 메모');
    await repo.setReturnChecked('alice', 41, 81, false);
    await repo.setReturnTarget('alice', 41, 82, true);
    await repo.deleteItem('alice', 41, 84);
    await repo.updateTrip('alice', 41, '새 여행명');
    final saved = await repo.getInspectionRecord('alice', returning.summary.id);
    expect(saved.summary.tripName, '기존 제주 여행');
    expect(saved.items.first.name, '수건');
    expect(saved.items.first.quantity, 2);
    expect(saved.items.first.returnChecked, isTrue);
    expect(saved.items[1].returnTarget, isFalse);
    await repo.deleteTrip('alice', 41);
    final orphan = await repo.getInspectionRecord(
      'alice',
      returning.summary.id,
    );
    expect(orphan.summary.sourceTripExists, isFalse);
    expect(orphan.items.length, 3);
    final current = await original();
    await repo.deleteInspectionRecord('alice', departure.summary.id);
    expect(await original(), current);
    expect((await repo.listInspectionRecords('alice')).records.length, 1);
    await repo.close();
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: file,
    );
    expect(
      (await repo.getInspectionRecord(
        'alice',
        returning.summary.id,
      )).items.length,
      3,
    );
  });
  test('same request retries once; new keys append; mismatched scope owners and empty targets reject', () async {
    final saved = await repo.saveInspectionRecord(
      'alice',
      41,
      ChecklistStage.departure,
      'same',
    );
    await repo.setDepartureChecked('alice', 41, 82, true);
    expect(
      (await repo.saveInspectionRecord(
        'alice',
        41,
        ChecklistStage.departure,
        'same',
      )).summary.id,
      saved.summary.id,
    );
    expect(
      (await repo.saveInspectionRecord(
        'alice',
        41,
        ChecklistStage.departure,
        'new',
      )).summary.id,
      isNot(saved.summary.id),
    );
    for (final action in <Future<dynamic> Function()>[
      () => repo.saveInspectionRecord(
        'alice',
        41,
        ChecklistStage.returning,
        'same',
      ),
      () => repo.saveInspectionRecord(
        'alice',
        42,
        ChecklistStage.departure,
        'same',
      ),
      () => repo.saveInspectionRecord('bob', 41, ChecklistStage.departure, 'x'),
      () => repo.getInspectionRecord('bob', saved.summary.id),
      () => repo.deleteInspectionRecord('bob', saved.summary.id),
      () => repo.listInspectionRecords(''),
      () =>
          repo.saveInspectionRecord('alice', 41, ChecklistStage.departure, ' '),
    ]) {
      await expectLater(action(), throwsA(anything));
    }
    final empty = await repo.createTrip('alice', '빈 여행');
    await expectLater(
      repo.saveInspectionRecord(
        'alice',
        empty.id,
        ChecklistStage.departure,
        'empty',
      ),
      throwsA(isA<RegistrationException>()),
    );
    for (final item in await repo.listItems('alice', 41)) {
      await repo.setReturnTarget('alice', 41, item.id, false);
    }
    await expectLater(
      repo.saveInspectionRecord('alice', 41, ChecklistStage.returning, 'none'),
      throwsA(isA<RegistrationException>()),
    );
    expect((await repo.listInspectionRecords('alice')).records.length, 2);
  });
  test('child insert and parent delete failures roll whole records back without changing current data', () async {
    final db = await databaseFactoryFfi.openDatabase(file);
    final before = await original();
    await db.execute(
      "CREATE TRIGGER fail_item BEFORE INSERT ON inspection_record_items WHEN NEW.position = 1 BEGIN SELECT RAISE(ABORT,'test child failure'); END",
    );
    await expectLater(
      repo.saveInspectionRecord('alice', 41, ChecklistStage.departure, 'fail'),
      throwsA(
        isA<StorageFailure>().having(
          (e) => e.cause,
          'safe cause',
          StorageFailureCause.resultUnknown,
        ),
      ),
    );
    expect(await db.query('inspection_records'), isEmpty);
    expect(await db.query('inspection_record_items'), isEmpty);
    expect(await original(), before);
    expect(repo.storageHealth.isPaused, isTrue);
    await db.execute('DROP TRIGGER fail_item');
    await repo.recheckStorage();
    await repo.resumeStorage();
    final saved = await repo.saveInspectionRecord(
      'alice',
      41,
      ChecklistStage.departure,
      'ok',
    );
    await db.execute(
      "CREATE TRIGGER fail_parent BEFORE DELETE ON inspection_records BEGIN SELECT RAISE(ABORT,'test delete failure'); END",
    );
    await expectLater(
      repo.deleteInspectionRecord('alice', saved.summary.id),
      throwsA(
        isA<StorageFailure>().having(
          (e) => e.cause,
          'safe cause',
          StorageFailureCause.resultUnknown,
        ),
      ),
    );
    expect(repo.storageHealth.isPaused, isTrue);
    await db.execute('DROP TRIGGER fail_parent');
    await repo.recheckStorage();
    await repo.resumeStorage();
    expect(
      (await repo.getInspectionRecord('alice', saved.summary.id)).items.length,
      3,
    );
    expect(await original(), before);
  });
  test('pagination filters and same-time ordering never omit or duplicate snapshots', () async {
    final ids = <int>[];
    for (var i = 0; i < 105; i++) {
      ids.add(
        (await repo.saveInspectionRecord(
              'alice',
              41,
              ChecklistStage.departure,
              '$i',
            )).summary.id
            as int,
      );
    }
    final other = await repo.saveInspectionRecord(
      'bob',
      42,
      ChecklistStage.returning,
      'bob',
    );
    expect(other.summary.sourceTripId, 42);
    final db = await databaseFactoryFfi.openDatabase(file);
    await db.update(
      'inspection_records',
      {
        'saved_at_utc_ms': DateTime.utc(2025, 12, 31, 16).millisecondsSinceEpoch,
        'saved_offset_minutes': 540,
      },
      where: 'owner_id=?',
      whereArgs: ['alice'],
    );
    final first = await repo.listInspectionRecords('alice', limit: 30);
    expect(first.records.length, 30);
    expect(first.nextCursor, isNotNull);
    final loaded = [...first.records];
    var cursor = first.nextCursor;
    while (cursor != null) {
      final page = await repo.listInspectionRecords(
        'alice',
        cursor: cursor,
        limit: 30,
      );
      loaded.addAll(page.records);
      cursor = page.nextCursor;
    }
    expect(
      loaded.map((record) => record.id).toList(),
      ids.reversed.toList(),
    );
    expect(recordTime(loaded.first), '2026.01.01 01:00 (UTC+09:00)');
    expect(
      (await repo.listInspectionRecords(
        'alice',
        stage: ChecklistStage.returning,
      )).records,
      isEmpty,
    );
    expect(
      (await repo.listInspectionRecords('alice', tripId: 42)).records,
      isEmpty,
    );
  });
  test('partial v4 DDL failure rolls schema and version back and v1/v2 upgrade paths work', () async {
    final broken = '${temp.path}/broken.db';
    await createReturningDatabase(databaseFactoryFfi, broken);
    var db = await databaseFactoryFfi.openDatabase(broken);
    final oldRows = beforeImportanceRows(
      await db.query('packing_items', orderBy: 'id'),
    );
    await db.execute('CREATE TABLE inspection_record_items (occupied INTEGER)');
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
    expect(await db.getVersion(), 3);
    expect(
      await db.query(
        'sqlite_master',
        where: 'name=?',
        whereArgs: ['inspection_records'],
      ),
      isEmpty,
    );
    expect(
      beforeImportanceRows(await db.query('packing_items', orderBy: 'id')),
      oldRows,
    );
    await db.close();
    for (final version in [1, 2]) {
      final legacy = '${temp.path}/v$version.db';
      if (version == 1) {
        await createLegacyDatabase(databaseFactoryFfi, legacy);
      } else {
        await createDepartureDatabase(databaseFactoryFfi, legacy);
      }
      final migrated = await SqliteTripRepository.open(
        factory: databaseFactoryFfi,
        databasePath: legacy,
      );
      expect(
        (await migrated.listItems('alice', 41)).first.departureChecked,
        version == 2,
      );
      await migrated.close();
    }
  });
}
