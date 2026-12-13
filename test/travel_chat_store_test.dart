import 'dart:io';
import 'dart:typed_data';

import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/storage/storage_health.dart';
import 'package:chaenggyeotshot/features/storage/storage_marker.dart';
import 'package:chaenggyeotshot/features/travel_assistant/travel_assistant_gateway.dart';
import 'package:chaenggyeotshot/features/travel_assistant/travel_chat_store.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/analysis_fixture.dart';
import 'support/legacy_database.dart';
import 'support/open_v9_fixture.dart';
import 'trip_import_migration_test.dart' show schema, seedOpenTables, tables;

void main() {
  setUpAll(sqfliteFfiInit);

  late String file;
  setUp(() async {
    final directory = await Directory.systemTemp.createTemp('travel-chat-');
    addTearDown(() => directory.delete(recursive: true));
    file = '${directory.path}/isolated.db';
  });

  Future<SqliteTripRepository> open() => SqliteTripRepository.open(
    factory: databaseFactoryFfi,
    databasePath: file,
  );

  const umbrella = TravelChatTurn(
    id: 'first',
    question: '우산이 필요해?',
    advice: TravelAssistantAdvice('챙기세요.', [
      TravelAssistantSuggestion('접이식 우산', '가방에 넣기 편해요.'),
    ]),
  );
  const followup = TravelChatTurn(
    id: 'second',
    question: '접이식도 괜찮아?',
    advice: TravelAssistantAdvice('네, 접이식도 괜찮아요.', []),
  );

  test(
    'interrupted v15 startup needs a full check and explicit resume',
    () async {
      await createReturningDatabase(databaseFactoryFfi, file);
      final old = await databaseFactoryFfi.openDatabase(
        file,
        options: OpenDatabaseOptions(
          version: 15,
          onUpgrade: upgradeTripDatabase,
        ),
      );
      await old.execute('CREATE TABLE android_metadata(locale TEXT)');
      await old.insert('android_metadata', {'locale': 'ko_KR'});
      final tablesBefore = await tables(old);
      final rows = {
        for (final table in tablesBefore) table: await old.query(table),
      };
      await old.close();
      final markerFile = '$file.recovery.json';
      final store = FileStorageMarkerStore(markerFile);
      await store.write(
        const StorageMarker(
          expectExisting: true,
          initialized: true,
          checkRequired: true,
        ),
      );
      await File('$markerFile.pending').writeAsString('interrupted');
      final health = StorageHealth(markerStore: store);
      Future<SqliteTripRepository> start({bool check = false}) =>
          SqliteTripRepository.open(
            factory: databaseFactoryFfi,
            databasePath: file,
            storageHealth: health,
            recoveryCheck: check,
          );
      await expectLater(start(), throwsA(isA<StorageFailure>()));
      final stillOld = await databaseFactoryFfi.openDatabase(file);
      expect(await stillOld.getVersion(), 15);
      await stillOld.close();
      final recovered = await start(check: true);
      addTearDown(recovered.close);
      expect(health.readyToResume, isTrue);
      expect(health.canWrite, isFalse);
      final upgraded = await databaseFactoryFfi.openDatabase(file);
      expect(await upgraded.getVersion(), 16);
      for (final entry in rows.entries) {
        expect(await upgraded.query(entry.key), entry.value, reason: entry.key);
      }
      await recovered.resumeStorage();
      expect(health.canWrite, isTrue);
      await recovered.saveChat('alice', 41, umbrella, () => true);
      expect((await recovered.loadChat('alice', 41)).single.id, umbrella.id);
    },
  );

  test('v15 migration adds only an empty chat table and its index', () async {
    await createAnalysisV5(file);
    final old = await databaseFactoryFfi.openDatabase(
      file,
      options: OpenDatabaseOptions(version: 15, onUpgrade: upgradeTripDatabase),
    );
    await seedAllV9Tables(old);
    await seedOpenTables(old);
    await old.insert('trip_covers', {
      'trip_id': 41,
      'image': Uint8List.fromList([1, 2, 3]),
      'credit': '합성 표지',
    });
    final oldTables = await tables(old);
    final before = {
      for (final table in [...oldTables, 'sqlite_sequence'])
        table: await old.query(table),
    };
    final ddl = await schema(old);
    await old.close();

    final repository = await open();
    addTearDown(repository.close);
    final current = await databaseFactoryFfi.openDatabase(file);
    expect(await current.getVersion(), 16);
    expect(
      await tables(current),
      unorderedEquals([...oldTables, 'travel_chat_turns']),
    );
    expect(
      (await schema(current))
          .where((row) => row['tbl_name'] != 'travel_chat_turns'),
      ddl,
    );
    for (final entry in before.entries) {
      expect(await current.query(entry.key), entry.value, reason: entry.key);
    }
    expect(await repository.loadChat('alice', 41), isEmpty);
    expect(await current.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test(
    'committed turns survive close, stay ordered and belong to the trip',
    () async {
      var repository = await open();
      addTearDown(() => repository.close());
      final a = await repository.createTrip('alice', '같은 이름');
      final b = await repository.createTrip('alice', '같은 이름');
      final other = await repository.createTrip('bob', '같은 이름');
      await Future.wait([
        repository.saveChat('alice', a.id, umbrella, () => true),
        repository.saveChat('alice', a.id, umbrella, () => true),
      ]);
      await repository.saveChat('alice', a.id, followup, () => true);
      await repository.saveChat('alice', a.id, umbrella, () => true);
      await repository.saveChat('bob', other.id, umbrella, () => true);
      await repository.close();
      repository = await open();

      final turns = await repository.loadChat('alice', a.id);
      expect(turns.map((t) => t.id), ['first', 'second']);
      expect(turns.last.advice.answer, followup.advice.answer);
      expect(turns.first.question, umbrella.question);
      expect(turns.first.advice.suggestions.single.name, '접이식 우산');
      expect(turns.first.advice.suggestions.single.reason, '가방에 넣기 편해요.');
      expect(await repository.loadChat('alice', b.id), isEmpty);
      await expectLater(
        repository.loadChat('bob', a.id),
        throwsA(isA<TripAccessException>()),
      );
      await expectLater(
        repository.saveChat('bob', a.id, umbrella, () => true),
        throwsA(isA<TripAccessException>()),
      );
      var checks = 0;
      await expectLater(
        repository.saveChat('alice', b.id, umbrella, () => ++checks == 1),
        throwsA(isA<TripAccessException>()),
      );
      expect(await repository.loadChat('alice', b.id), isEmpty);
      await expectLater(
        repository.saveChat(
          'alice',
          a.id,
          const TravelChatTurn(
            id: 'first',
            question: '다른 질문',
            advice: TravelAssistantAdvice('다른 답변', []),
          ),
          () => true,
        ),
        throwsA(isA<RegistrationException>()),
      );
      expect(
        (await repository.loadChat('alice', a.id)).first.question,
        umbrella.question,
      );
      await repository.deleteTrip('alice', a.id);
      final db = await databaseFactoryFfi.openDatabase(file);
      expect(
        await db.query(
          'travel_chat_turns',
          where: 'trip_id=?',
          whereArgs: [a.id],
        ),
        isEmpty,
      );
      expect(
        (await repository.loadChat('bob', other.id)).single.id,
        umbrella.id,
      );
    },
  );

  test(
    'unreadable stored advice stays protected during a full recheck',
    () async {
      final repository = await open();
      addTearDown(repository.close);
      final trip = await repository.createTrip('alice', '여행');
      await repository.saveChat('alice', trip.id, umbrella, () => true);
      final db = await databaseFactoryFfi.openDatabase(file);
      await db.update('travel_chat_turns', {'advice_json': '{"invalid":true}'});
      final incompatible = throwsA(
        isA<StorageFailure>().having(
          (error) => error.cause,
          'cause',
          StorageFailureCause.incompatibleData,
        ),
      );
      await expectLater(repository.loadChat('alice', trip.id), incompatible);
      await expectLater(repository.recheckStorage(), incompatible);
      await expectLater(
        repository.saveChat('alice', trip.id, followup, () => true),
        incompatible,
      );
      expect(
        (await db.query('travel_chat_turns')).single['advice_json'],
        '{"invalid":true}',
      );
    },
  );
}
