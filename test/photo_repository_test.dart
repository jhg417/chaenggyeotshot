import 'support/pre_importance_snapshot.dart';

import 'dart:io';

import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/photos/photo_repository.dart';
import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/legacy_database.dart';

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory temp;
  late String file;
  SqliteTripRepository? repo;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('photo-repository-');
    file = '${temp.path}/photos.db';
  });
  tearDown(() async {
    await repo?.close();
    repo = null;
    if (!temp.absolute.path.startsWith(
      '${Directory.systemTemp.absolute.path}${Platform.pathSeparator}photo-repository-',
    )) {
      throw StateError('Unsafe test directory');
    }
    await temp.delete(recursive: true);
  });
  PhotoRepository photos() => repo! as PhotoRepository;
  Future<Database> open() async {
    await createV4(file);
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: file,
    );
    return databaseFactoryFfi.openDatabase(file);
  }

  test(
    'v3 upgrade preserves every original value and adds empty photo tables',
    () async {
      await createReturningDatabase(databaseFactoryFfi, file);
      var db = await databaseFactoryFfi.openDatabase(file);
      final before = [
        beforePlanningRows(await db.query('trips', orderBy: 'id')),
        beforeImportanceRows(await db.query('packing_items', orderBy: 'id')),
      ];
      await db.close();
      repo = await SqliteTripRepository.open(
        factory: databaseFactoryFfi,
        databasePath: file,
      );
      db = await databaseFactoryFfi.openDatabase(file);
      expect(await db.getVersion(), tripDatabaseVersion);
      expect([
        beforePlanningRows(await db.query('trips', orderBy: 'id')),
        beforeImportanceRows(await db.query('packing_items', orderBy: 'id')),
      ], before);
      expect(await db.query('stage_photos'), isEmpty);
      expect(await db.query('pending_photo_request'), isEmpty);
    },
  );

  test(
    'v1 and v2 upgrade in sequence without losing original values',
    () async {
      for (final version in [1, 2]) {
        final legacy = '${temp.path}/v$version.db';
        if (version == 1) {
          await createLegacyDatabase(databaseFactoryFfi, legacy);
        } else {
          await createDepartureDatabase(databaseFactoryFfi, legacy);
        }
        final beforeDb = await databaseFactoryFfi.openDatabase(legacy);
        final before = await beforeDb.query('packing_items', orderBy: 'id');
        await beforeDb.close();
        final migrated = await SqliteTripRepository.open(
          factory: databaseFactoryFfi,
          databasePath: legacy,
        );
        try {
          final db = await databaseFactoryFfi.openDatabase(legacy);
          expect(await db.getVersion(), tripDatabaseVersion);
          final after = beforeImportanceRows(
            await db.query('packing_items', orderBy: 'id'),
          );
          for (var i = 0; i < before.length; i++) {
            for (final field in before[i].entries) {
              expect(after[i][field.key], field.value);
            }
            expect(after[i]['return_checked'], 0);
            expect(after[i]['return_target'], 1);
            expect(after[i]['is_return_only'], 0);
          }
          expect(await db.query('stage_photos'), isEmpty);
        } finally {
          await migrated.close();
        }
      }
    },
  );

  test(
    'v4 partial photo DDL failure rolls all new tables and version back',
    () async {
      await createV4(file);
      var db = await databaseFactoryFfi.openDatabase(file);
      final before = await fourTables(db);
      await db.execute('CREATE TABLE pending_photo_request (occupied INTEGER)');
      await db.close();
      await expectLater(
        () async => repo = await SqliteTripRepository.open(
          factory: databaseFactoryFfi,
          databasePath: file,
        ),
        throwsA(
          isA<StorageFailure>().having(
            (failure) => failure.cause,
            'cause',
            StorageFailureCause.incompatibleData,
          ),
        ),
      );
      db = await databaseFactoryFfi.openDatabase(file);
      expect(await db.getVersion(), 4);
      expect(await fourTables(db), before);
      expect(
        await db.query(
          'sqlite_master',
          where: 'name=?',
          whereArgs: ['stage_photos'],
        ),
        isEmpty,
      );
      await db.close();
    },
  );

  test(
    'v4 upgrade preserves all four tables including saved manual snapshots',
    () async {
      await createV4(file);
      var db = await databaseFactoryFfi.openDatabase(file);
      final before = await fourTables(db);
      await db.close();
      repo = await SqliteTripRepository.open(
        factory: databaseFactoryFfi,
        databasePath: file,
      );
      db = await databaseFactoryFfi.openDatabase(file);
      expect(await db.getVersion(), tripDatabaseVersion);
      expect(await fourTables(db), before);
      expect(await db.query('stage_photos'), isEmpty);
      expect(await db.query('pending_photo_request'), isEmpty);
      await repo!.close();
      repo = await SqliteTripRepository.open(
        factory: databaseFactoryFfi,
        databasePath: file,
      );
      db = await databaseFactoryFfi.openDatabase(file);
      expect(await fourTables(db), before);
    },
  );

  final savedSnapshot = Platform.environment['PHOTO_MIGRATION_SNAPSHOT'];
  test(
    'saved user v4 snapshot keeps all four table values through v5',
    () async {
      await File(savedSnapshot!).copy(file);
      var db = await databaseFactoryFfi.openDatabase(file);
      expect(await db.getVersion(), 4);
      final before = await fourTables(db);
      await db.close();
      repo = await SqliteTripRepository.open(
        factory: databaseFactoryFfi,
        databasePath: file,
      );
      db = await databaseFactoryFfi.openDatabase(file);
      expect(await db.getVersion(), tripDatabaseVersion);
      expect(await fourTables(db), before);
    },
    skip: savedSnapshot == null
        ? 'Set PHOTO_MIGRATION_SNAPSHOT to a preserved v4 copy'
        : false,
  );

  test(
    'pending lifecycle is global, owner scoped and survives restart',
    () async {
      await open();
      expect(
        await photos().getPhoto('alice', 41, ChecklistStage.departure),
        isNull,
      );
      expect(await photos().getPendingPhotoRequest(), isNull);
      expect(await photos().protectedPhotoIds(), isEmpty);
      final a = request('a');
      await photos().beginPhotoRequest(a);
      await photos().beginPhotoRequest(a);
      await expectLater(
        photos().beginPhotoRequest(request('b', owner: 'bob', trip: 42)),
        throwsA(isA<PhotoFailure>()),
      );
      await expectLater(
        photos().cancelPhotoRequest('bob', a.token),
        throwsA(isA<TripAccessException>()),
      );
      await repo!.close();
      repo = await SqliteTripRepository.open(
        factory: databaseFactoryFfi,
        databasePath: file,
      );
      final saved = (await photos().getPendingPhotoRequest())!;
      expect(
        [
          saved.token,
          saved.ownerId,
          saved.tripId,
          saved.stage,
          saved.source,
          saved.expectedPhotoId,
          saved.startedAtUtcMs,
        ],
        [
          a.token,
          'alice',
          41,
          ChecklistStage.departure,
          PhotoSource.camera,
          null,
          1000,
        ],
      );
      expect(await photos().protectedPhotoIds(), {a.token});
      await photos().cancelPhotoRequest('alice', a.token);
      expect(await photos().getPendingPhotoRequest(), isNull);
      expect(await photos().protectedPhotoIds(), isEmpty);
      await expectLater(
        photos().commitPhoto(a, photo(a)),
        throwsA(isA<PhotoFailure>()),
      );
      final b = request('b');
      await photos().beginPhotoRequest(b);
      await photos().cancelPhotoRequest('alice', a.token);
      expect((await photos().getPendingPhotoRequest())!.token, b.token);
    },
  );

  test(
    'photos replace only one stage and preserve all four existing tables',
    () async {
      final db = await open();
      final before = await fourTables(db);
      final dep = request('a');
      await photos().beginPhotoRequest(dep);
      await photos().commitPhoto(dep, photo(dep));
      final ret = request('b', stage: ChecklistStage.returning);
      await photos().beginPhotoRequest(ret);
      await photos().commitPhoto(ret, photo(ret));
      final replacement = request(
        'c',
        expected: dep.token,
        source: PhotoSource.gallery,
      );
      await photos().beginPhotoRequest(replacement);
      final saved = await photos().commitPhoto(replacement, photo(replacement));
      expect(
        [
          saved.id,
          saved.source,
          saved.addedAtUtcMs,
          saved.utcOffsetMinutes,
          saved.info.mimeType,
          saved.info.byteLength,
          saved.info.width,
          saved.info.height,
        ],
        [
          replacement.token,
          PhotoSource.gallery,
          2000,
          540,
          'image/png',
          100,
          10,
          20,
        ],
      );
      expect(
        (await photos().getPhoto('alice', 41, ChecklistStage.returning))!.id,
        ret.token,
      );
      expect(await fourTables(db), before);
      expect(await photos().protectedPhotoIds(), {
        ret.token,
        replacement.token,
      });
      await repo!.close();
      repo = await SqliteTripRepository.open(
        factory: databaseFactoryFfi,
        databasePath: file,
      );
      expect(
        (await photos().getPhoto('alice', 41, ChecklistStage.departure))!.id,
        replacement.token,
      );
    },
  );

  test('every metadata access validates owner and ignores another account pending token', () async {
    await open();
    for (final owner in ['bob', '']) {
      await expectLater(
        photos().getPhoto(owner, 41, ChecklistStage.departure),
        throwsA(isA<TripAccessException>()),
      );
      final invalidOwner = request('a', owner: owner);
      await expectLater(
        photos().beginPhotoRequest(invalidOwner),
        throwsA(isA<TripAccessException>()),
      );
    }
    final bob = request('b', owner: 'bob', trip: 42);
    await photos().beginPhotoRequest(bob);
    await photos().cancelPhotoRequest('alice', token('a'));
    expect((await photos().getPendingPhotoRequest())!.ownerId, 'bob');
    await expectLater(
      photos().commitPhoto(request('b'), photo(request('b'))),
      throwsA(anything),
    );
    expect((await photos().getPendingPhotoRequest())!.ownerId, 'bob');
    await photos().commitPhoto(bob, photo(bob));
    expect(await photos().protectedPhotoIds(), {bob.token});
  });

  test(
    'pending full context and candidate metadata must match the bound request',
    () async {
      final db = await open();
      final a = request('a');
      await photos().beginPhotoRequest(a);
      final variants = [
        request('b'),
        request('a', owner: 'bob', trip: 42),
        request('a', stage: ChecklistStage.returning),
        request('a', source: PhotoSource.gallery),
        request('a', started: 1001),
        request('a', expected: token('f')),
      ];
      for (final changed in variants) {
        await expectLater(
          photos().commitPhoto(changed, photo(changed)),
          throwsA(anything),
        );
      }
      for (final changed in [
        photo(request('b')),
        photo(request('a', owner: 'bob', trip: 42)),
        photo(request('a', stage: ChecklistStage.returning)),
        photo(request('a', source: PhotoSource.gallery)),
      ]) {
        await expectLater(
          photos().commitPhoto(a, changed),
          throwsA(isA<PhotoFailure>()),
        );
      }
      expect(await db.query('stage_photos'), isEmpty);
      expect((await photos().getPendingPhotoRequest())!.token, a.token);
    },
  );

  test(
    'compare and swap checks current photo on both begin and commit',
    () async {
      final db = await open();
      final a = request('a');
      await expectLater(
        photos().beginPhotoRequest(request('b', expected: token('f'))),
        throwsA(isA<PhotoFailure>()),
      );
      await photos().beginPhotoRequest(a);
      await photos().commitPhoto(a, photo(a));
      await expectLater(
        photos().beginPhotoRequest(request('b')),
        throwsA(isA<PhotoFailure>()),
      );
      final b = request('b', expected: a.token);
      await photos().beginPhotoRequest(b);
      await db.update(
        'stage_photos',
        {'photo_id': token('c')},
        where: 'photo_id=?',
        whereArgs: [a.token],
      );
      await expectLater(
        photos().commitPhoto(b, photo(b)),
        throwsA(isA<PhotoFailure>()),
      );
      expect(
        (await photos().getPhoto('alice', 41, ChecklistStage.departure))!.id,
        token('c'),
      );
      expect((await photos().getPendingPhotoRequest())!.token, b.token);
    },
  );

  test(
    'failed pending deletion rolls replacement back and retry is idempotent',
    () async {
      final db = await open();
      final a = request('a');
      await photos().beginPhotoRequest(a);
      await photos().commitPhoto(a, photo(a));
      final b = request('b', expected: a.token);
      await photos().beginPhotoRequest(b);
      await db.execute(
        "CREATE TRIGGER fail_pending BEFORE DELETE ON pending_photo_request BEGIN SELECT RAISE(ABORT,'test pending failure'); END",
      );
      await expectLater(
        photos().commitPhoto(b, photo(b)),
        throwsA(
          isA<StorageFailure>().having(
            (failure) => failure.cause,
            'cause',
            StorageFailureCause.resultUnknown,
          ),
        ),
      );
      expect(repo!.storageHealth.isPaused, isTrue);
      await db.execute('DROP TRIGGER fail_pending');
      await repo!.recheckStorage();
      await repo!.resumeStorage();
      expect(
        (await photos().getPhoto('alice', 41, ChecklistStage.departure))!.id,
        a.token,
      );
      expect((await photos().getPendingPhotoRequest())!.token, b.token);
      await photos().commitPhoto(b, photo(b));
      await photos().cancelPhotoRequest('alice', b.token);
      expect(
        (await photos().getPhoto('alice', 41, ChecklistStage.departure))!.id,
        b.token,
      );
      final c = request('c', expected: b.token);
      await photos().beginPhotoRequest(c);
      final retried = await photos().commitPhoto(b, photo(b));
      expect(retried.id, b.token);
      expect((await photos().getPendingPhotoRequest())!.token, c.token);
      expect(await photos().protectedPhotoIds(), {b.token, c.token});
      await photos().cancelPhotoRequest('alice', c.token);
      await expectLater(
        photos().beginPhotoRequest(request('b', expected: b.token)),
        throwsA(isA<PhotoFailure>()),
      );
    },
  );

  test(
    'trip deletion cascades only its photos and pending while history survives',
    () async {
      final db = await open();
      final oldRecords = [
        await db.query('inspection_records'),
        await db.query('inspection_record_items'),
      ];
      final alice = request('a');
      await photos().beginPhotoRequest(alice);
      await photos().commitPhoto(alice, photo(alice));
      final bob = request('b', owner: 'bob', trip: 42);
      await photos().beginPhotoRequest(bob);
      await photos().commitPhoto(bob, photo(bob));
      await photos().beginPhotoRequest(request('c', expected: alice.token));
      await repo!.deleteTrip('alice', 41);
      expect(await photos().getPendingPhotoRequest(), isNull);
      expect(await photos().protectedPhotoIds(), {bob.token});
      expect([
        await db.query('inspection_records'),
        await db.query('inspection_record_items'),
      ], oldRecords);
      expect(
        (await photos().getPhoto('bob', 42, ChecklistStage.departure))!.id,
        bob.token,
      );
      await expectLater(
        photos().commitPhoto(alice, photo(alice)),
        throwsA(isA<TripAccessException>()),
      );
    },
  );

  test(
    'unsafe tokens and invalid image bounds cannot enter metadata',
    () async {
      await open();
      for (final unsafe in [
        '',
        '../escape',
        'a' * 47,
        'A' * 48,
        'g' * 48,
        '${'a' * 48}\n',
      ]) {
        final a = request('a', exactToken: unsafe);
        await expectLater(
          photos().beginPhotoRequest(a),
          throwsA(isA<PhotoFailure>()),
        );
        await expectLater(
          photos().cancelPhotoRequest('alice', unsafe),
          throwsA(isA<PhotoFailure>()),
        );
      }
      final a = request('a');
      await photos().beginPhotoRequest(a);
      for (final info in [
        const PhotoImageInfo(
          mimeType: 'image/gif',
          byteLength: 100,
          width: 10,
          height: 20,
        ),
        const PhotoImageInfo(
          mimeType: 'image/png',
          byteLength: 0,
          width: 10,
          height: 20,
        ),
        const PhotoImageInfo(
          mimeType: 'image/png',
          byteLength: 20971521,
          width: 10,
          height: 20,
        ),
        const PhotoImageInfo(
          mimeType: 'image/png',
          byteLength: 100,
          width: 0,
          height: 20,
        ),
        const PhotoImageInfo(
          mimeType: 'image/png',
          byteLength: 100,
          width: 10000,
          height: 5001,
        ),
      ]) {
        await expectLater(
          photos().commitPhoto(a, photo(a, info: info)),
          throwsA(isA<PhotoFailure>()),
        );
      }
      await expectLater(
        photos().commitPhoto(a, photo(a, offset: 841)),
        throwsA(isA<PhotoFailure>()),
      );
      expect(
        await photos().getPhoto('alice', 41, ChecklistStage.departure),
        isNull,
      );
      expect((await photos().getPendingPhotoRequest())!.token, a.token);
    },
  );
}

String token(String character) => character * 48;

PendingPhotoRequest request(
  String letter, {
  String owner = 'alice',
  int trip = 41,
  ChecklistStage stage = ChecklistStage.departure,
  PhotoSource source = PhotoSource.camera,
  String? expected,
  int started = 1000,
  String? exactToken,
}) => PendingPhotoRequest(
  token: exactToken ?? token(letter),
  ownerId: owner,
  tripId: trip,
  stage: stage,
  source: source,
  expectedPhotoId: expected,
  startedAtUtcMs: started,
);

StagePhoto photo(
  PendingPhotoRequest request, {
  PhotoImageInfo? info,
  int offset = 540,
}) => StagePhoto(
  id: request.token,
  ownerId: request.ownerId,
  tripId: request.tripId,
  stage: request.stage,
  source: request.source,
  addedAtUtcMs: 2000,
  utcOffsetMinutes: offset,
  info:
      info ??
      const PhotoImageInfo(
        mimeType: 'image/png',
        byteLength: 100,
        width: 10,
        height: 20,
      ),
);

Future<List<Object>> fourTables(Database db) async => [
  beforePlanningRows(await db.query('trips', orderBy: 'id')),
  beforeImportanceRows(await db.query('packing_items', orderBy: 'id')),
  await db.query('inspection_records', orderBy: 'id'),
  await db.query('inspection_record_items', orderBy: 'record_id,position'),
];

Future<void> createV4(String file) async {
  await createReturningDatabase(databaseFactoryFfi, file);
  final db = await databaseFactoryFfi.openDatabase(
    file,
    options: OpenDatabaseOptions(version: 4, onUpgrade: upgradeTripDatabase),
  );
  for (final (id, stage) in [(7, 'departure'), (8, 'returning')]) {
    await db.insert('inspection_records', {
      'id': id,
      'owner_id': 'alice',
      'source_trip_id': 41,
      'trip_name': '기존 제주 여행',
      'stage': stage,
      'saved_at_utc_ms': 1700000000000 + id,
      'saved_offset_minutes': 540,
      'snapshot_format': 1,
      'total_item_count': 3,
      'target_count': 2,
      'completed_count': id == 7 ? 1 : 2,
      'request_key': 'saved-$id',
    });
    final items = await db.query(
      'packing_items',
      where: 'trip_id=41',
      orderBy: 'id',
    );
    for (final (position, item) in items.indexed) {
      final values = Map<String, Object?>.from(item)
        ..remove('id')
        ..remove('trip_id');
      await db.insert('inspection_record_items', {
        'record_id': id,
        'position': position,
        'source_item_id': item['id'],
        ...values,
      });
    }
  }
  await db.close();
}
