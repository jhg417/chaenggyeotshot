import 'package:sqflite/sqflite.dart';

Future<void> createLegacyDatabase(DatabaseFactory factory, String file) async {
  final db = await factory.openDatabase(
    file,
    options: OpenDatabaseOptions(
      version: 1,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, version) async {
        await db.execute(
          'CREATE TABLE trips (id INTEGER PRIMARY KEY AUTOINCREMENT, owner_id TEXT NOT NULL CHECK(length(trim(owner_id)) > 0), name TEXT NOT NULL CHECK(length(trim(name)) > 0))',
        );
        await db.execute('CREATE INDEX trips_by_owner ON trips(owner_id, id)');
        await db.execute(
          "CREATE TABLE packing_items (id INTEGER PRIMARY KEY AUTOINCREMENT, trip_id INTEGER NOT NULL REFERENCES trips(id) ON DELETE RESTRICT, name TEXT NOT NULL CHECK(length(trim(name)) > 0), quantity INTEGER NOT NULL CHECK(typeof(quantity) = 'integer' AND quantity > 0), memo TEXT NOT NULL DEFAULT '')",
        );
        await db.execute(
          'CREATE INDEX items_by_trip ON packing_items(trip_id, id)',
        );
        await db.insert('trips', {
          'id': 41,
          'owner_id': 'alice',
          'name': '기존 제주 여행',
        });
        await db.insert('trips', {
          'id': 42,
          'owner_id': 'bob',
          'name': '다른 계정 여행',
        });
        await db.insert('packing_items', {
          'id': 81,
          'trip_id': 41,
          'name': '수건',
          'quantity': 2,
          'memo': '숙소용\n큰 수건',
        });
        await db.insert('packing_items', {
          'id': 82,
          'trip_id': 41,
          'name': '수건',
          'quantity': 1,
          'memo': '',
        });
        await db.insert('packing_items', {
          'id': 83,
          'trip_id': 42,
          'name': '여권',
          'quantity': 1,
          'memo': '기존 메모',
        });
      },
    ),
  );
  await db.close();
}

Future<void> createDepartureDatabase(
  DatabaseFactory factory,
  String file,
) async {
  await createLegacyDatabase(factory, file);
  final db = await factory.openDatabase(
    file,
    options: OpenDatabaseOptions(
      version: 2,
      onUpgrade: (db, oldVersion, newVersion) async {
        await db.execute(
          'ALTER TABLE packing_items ADD COLUMN departure_checked INTEGER NOT NULL DEFAULT 0 CHECK(departure_checked IN (0, 1))',
        );
        await db.update('packing_items', {
          'departure_checked': 1,
        }, where: 'id = 81');
      },
    ),
  );
  await db.close();
}

Future<void> createReturningDatabase(
  DatabaseFactory factory,
  String file,
) async {
  await createDepartureDatabase(factory, file);
  final db = await factory.openDatabase(
    file,
    options: OpenDatabaseOptions(
      version: 3,
      onUpgrade: (db, oldVersion, newVersion) async {
        await db.execute(
          'ALTER TABLE packing_items ADD COLUMN return_checked INTEGER NOT NULL DEFAULT 0 CHECK(return_checked IN (0, 1))',
        );
        await db.execute(
          'ALTER TABLE packing_items ADD COLUMN return_target INTEGER NOT NULL DEFAULT 1 CHECK(return_target IN (0, 1))',
        );
        await db.execute(
          'ALTER TABLE packing_items ADD COLUMN is_return_only INTEGER NOT NULL DEFAULT 0 CHECK(is_return_only IN (0, 1))',
        );
        await db.update('packing_items', {'return_checked': 1}, where: 'id=81');
        await db.update('packing_items', {'return_target': 0}, where: 'id=82');
        await db.insert('packing_items', {
          'id': 84,
          'trip_id': 41,
          'name': '기념품',
          'quantity': 3,
          'memo': '여행 중 구입',
          'is_return_only': 1,
          'return_checked': 1,
        });
      },
    ),
  );
  await db.close();
}
