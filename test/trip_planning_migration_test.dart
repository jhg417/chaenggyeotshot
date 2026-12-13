import 'dart:io';

import 'package:chaenggyeotshot/features/trips/trip_import_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/analysis_fixture.dart';
import 'support/open_v9_fixture.dart';
import 'support/pre_importance_snapshot.dart';
import 'trip_import_migration_test.dart' show tables, schema, seedOpenTables;

void main() {
  setUpAll(sqfliteFfiInit);

  test('civil day offsets and plan equality ignore time and timezone', () {
    final plan = TripPlan(
      destination: ' 서울 ',
      startDate: DateTime(2027, 1, 4, 1),
      endDate: DateTime.utc(2027, 1, 7),
    );
    expect(
      plan,
      TripPlan(
        destination: '서울',
        startDate: DateTime.utc(2027, 1, 4, 22),
        endDate: DateTime(2027, 1, 7, 18),
      ),
    );
    expect(plan.daysUntilStart(DateTime(2026, 12, 21, 22)), 14);
    expect(plan.daysUntilStart(DateTime(2027, 1, 4, 22)), 0);
    expect(plan.daysUntilEnd(DateTime(2027, 1, 8, 1)), -1);
    expect(const TripPlan().daysUntilStart(DateTime(2027)), isNull);
  });

  test(
    'v12 rows, sequence and unrelated schema survive the v13 upgrade',
    () async {
      final directory = await Directory.systemTemp.createTemp('planning-v12-');
      addTearDown(() => directory.delete(recursive: true));
      final file = '${directory.path}/isolated.db';
      await createAnalysisV5(file);
      final old = await databaseFactoryFfi.openDatabase(
        file,
        options: OpenDatabaseOptions(
          version: 12,
          onUpgrade: upgradeTripDatabase,
        ),
      );
      await seedAllV9Tables(old);
      await seedOpenTables(old);
      await old.update('packing_items', {'is_important': 1});
      final oldTables = await tables(old);
      final oldRows = {
        for (final table in oldTables) table: await old.query(table),
      };
      final oldSql = await schema(old);
      final oldSequence = await old.query('sqlite_sequence', orderBy: 'name');
      await old.close();

      final repository = await SqliteTripRepository.open(
        factory: databaseFactoryFfi,
        databasePath: file,
      );
      addTearDown(repository.close);
      final current = await databaseFactoryFfi.openDatabase(file);
      expect(await current.getVersion(), tripDatabaseVersion);
      expect(
        await tables(current),
        unorderedEquals([...oldTables, 'trip_covers', 'travel_chat_turns']),
      );
      const added = {
        'trips': {
          'destination': '',
          'start_date': null,
          'end_date': null,
          'weather_selection': null,
        },
        'packing_items': {'category': 'unclassified'},
        'open_analysis_subjects': {'suggested_category': null},
        'open_photo_findings': {'bounding_box': null},
      };
      for (final table in oldTables) {
        expect(await current.query(table), [
          for (final row in oldRows[table]!) {...row, ...?added[table]},
        ], reason: table);
      }
      expect(
        (await schema(current))
            .where(
              (row) =>
                  row['name'] != 'trip_covers' &&
                  row['tbl_name'] != 'travel_chat_turns',
            )
            .map(beforePlanningDdl),
        oldSql,
      );
      expect(
        await current.query('sqlite_sequence', orderBy: 'name'),
        oldSequence,
      );
      expect(await current.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect(
        (await repository.listTrips('alice')).single.plan,
        const TripPlan(),
      );
    },
  );

  test(
    'v14 retains the full destination and leaves city identity unknown',
    () async {
      final directory = await Directory.systemTemp.createTemp('weather-v14-');
      addTearDown(() => directory.delete(recursive: true));
      final file = '${directory.path}/isolated.db';
      await createAnalysisV5(file);
      final old = await databaseFactoryFfi.openDatabase(
        file,
        options: OpenDatabaseOptions(
          version: 14,
          onUpgrade: upgradeTripDatabase,
        ),
      );
      final id = await old.insert('trips', {
        'name': '서울 여행',
        'owner_id': 'planner',
        'destination': '서울특별시, 대한민국',
      });
      final before = (await old.query(
        'trips',
        where: 'id=?',
        whereArgs: [id],
      )).single;
      await old.close();
      final repository = await SqliteTripRepository.open(
        factory: databaseFactoryFfi,
        databasePath: file,
      );
      addTearDown(repository.close);
      final db = await databaseFactoryFfi.openDatabase(file);
      expect(await db.getVersion(), tripDatabaseVersion);
      expect((await db.query('trips', where: 'id=?', whereArgs: [id])).single, {
        ...before,
        'weather_selection': null,
      });
      final trip = (await repository.listTrips('planner')).single;
      expect(trip.plan.destination, before['destination']);
      expect(trip.plan.weatherPlace, isNull);
      expect(trip.plan.weatherDisconnected, isFalse);
    },
  );

  test(
    'planning, imports and categories persist without rewriting checks',
    () async {
      final repository = await SqliteTripRepository.open(
        factory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      addTearDown(repository.close);
      final plan = TripPlan(
        destination: ' 서울 ',
        startDate: DateTime(2027, 3, 11, 1),
        endDate: DateTime(2027, 3, 15, 18),
      );
      final source = await repository.createPlannedTrip('alice', '첫 여행', plan);
      final item = await repository.addCategorizedItem(
        'alice',
        source.id,
        '외투',
        2,
        '',
        PackingCategory.clothing,
        returnOnly: false,
      );
      await repository.setDepartureChecked('alice', source.id, item.id, true);
      final updated = await repository.updateCategorizedItem(
        'alice',
        source.id,
        item.id,
        '외투',
        2,
        '추운 날',
        PackingCategory.other,
      );
      expect(updated.departureChecked, isTrue);
      expect(updated.returnChecked, isFalse);
      expect(updated.category, PackingCategory.other);
      expect(
        (await repository.updateTrip('alice', source.id, '첫 여행 이름 변경')).plan,
        plan,
      );
      await expectLater(
        repository.updatePlannedTrip('bob', source.id, '권한 없음', plan),
        throwsA(isA<TripAccessException>()),
      );
      await expectLater(
        repository.updatePlannedTrip(
          'alice',
          source.id,
          '저장 실패',
          TripPlan(startDate: DateTime(2027, 2), endDate: DateTime(2027, 1)),
        ),
        throwsA(isA<RegistrationException>()),
      );
      final request = TripImportRequest(
        ownerId: 'alice',
        requestId: 'new-trip',
        name: '둘째 여행',
        sourceTripId: source.id,
        selectedItems: [updated],
        plan: plan,
      );
      final receipt = await repository.createTripFromImport(
        request,
        isCurrent: () => true,
      );
      expect(receipt.trip?.plan, plan);
      final imported = (await repository.listItems(
        'alice',
        receipt.trip!.id,
      )).single;
      expect(imported.departureChecked, isFalse);
      expect(imported.category, PackingCategory.unclassified);
      expect(
        (await repository.findTripImport(
          request,
          isCurrent: () => true,
        ))?.trip?.id,
        receipt.trip?.id,
      );
      final saved = (await repository.listTrips('alice')).first;
      expect(saved.id, source.id);
      expect(saved.name, '첫 여행 이름 변경');
      expect(saved.plan.destination, '서울');
      expect(saved.plan.startDateKey, '2027-03-11');
      var categoryCheck = 0;
      await expectLater(
        repository.updateCategorizedItem(
          'alice',
          source.id,
          item.id,
          '바뀌면 안 되는 이름',
          1,
          '',
          PackingCategory.documents,
          isCurrent: () => categoryCheck++ == 0,
        ),
        throwsA(isA<TripAccessException>()),
      );
      final originalItem = (await repository.listItems(
        'alice',
        source.id,
      )).single;
      expect(originalItem.category, PackingCategory.other);
      expect(originalItem.name, '외투');
      expect(originalItem.departureChecked, isTrue);
    },
  );

  test('interrupted v13 upgrade keeps the v12 schema', () async {
    final directory = await Directory.systemTemp.createTemp(
      'planning-rollback-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final file = '${directory.path}/isolated.db';
    await createAnalysisV5(file);
    final old = await databaseFactoryFfi.openDatabase(
      file,
      options: OpenDatabaseOptions(version: 12, onUpgrade: upgradeTripDatabase),
    );
    final oldSql = await schema(old);
    final before = await old.query('trips');
    await old.close();

    await expectLater(
      databaseFactoryFfi.openDatabase(
        file,
        options: OpenDatabaseOptions(
          version: 13,
          onUpgrade: (db, from, to) async {
            await upgradeTripDatabase(db, from, to);
            throw StateError('simulated rollback');
          },
        ),
      ),
      throwsA(isA<StateError>()),
    );
    final current = await databaseFactoryFfi.openDatabase(file);
    addTearDown(current.close);
    expect(await current.getVersion(), 12);
    expect(await schema(current), oldSql);
    expect(await current.query('trips'), before);
  });
}
