import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import 'trip_models.dart';

class RegistrationException implements Exception {
  const RegistrationException(this.message);
  final String message;
}

class TripAccessException implements Exception {
  const TripAccessException();
}

abstract interface class TripRepository {
  Future<List<Trip>> listTrips(String ownerId);
  Future<Trip> createTrip(String ownerId, String name);
  Future<List<PackingItem>> listItems(String ownerId, int tripId);
  Future<PackingItem> addItem(
    String ownerId,
    int tripId,
    String name,
    int quantity,
    String memo,
  );
}

class SqliteTripRepository implements TripRepository {
  SqliteTripRepository._(this._database);
  final Database _database;
  static Future<SqliteTripRepository> open({
    DatabaseFactory? factory,
    String? databasePath,
  }) async {
    final selectedFactory = factory ?? databaseFactory;
    final file =
        databasePath ??
        path.join(
          await selectedFactory.getDatabasesPath(),
          'chaenggyeotshot.db',
        );
    final db = await selectedFactory.openDatabase(
      file,
      options: OpenDatabaseOptions(
        version: 1,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, version) async {
          await db.execute(
            'CREATE TABLE trips (id INTEGER PRIMARY KEY AUTOINCREMENT, owner_id TEXT NOT NULL CHECK(length(trim(owner_id)) > 0), name TEXT NOT NULL CHECK(length(trim(name)) > 0))',
          );
          await db.execute(
            'CREATE INDEX trips_by_owner ON trips(owner_id, id)',
          );
          await db.execute(
            "CREATE TABLE packing_items (id INTEGER PRIMARY KEY AUTOINCREMENT, trip_id INTEGER NOT NULL REFERENCES trips(id) ON DELETE RESTRICT, name TEXT NOT NULL CHECK(length(trim(name)) > 0), quantity INTEGER NOT NULL CHECK(typeof(quantity) = 'integer' AND quantity > 0), memo TEXT NOT NULL DEFAULT '')",
          );
          await db.execute(
            'CREATE INDEX items_by_trip ON packing_items(trip_id, id)',
          );
        },
      ),
    );
    return SqliteTripRepository._(db);
  }

  Future<void> close() => _database.close();
  @override
  Future<List<Trip>> listTrips(String ownerId) async {
    _validateOwner(ownerId);
    final rows = await _database.rawQuery(
      'SELECT t.id, t.name, COUNT(p.id) AS item_count FROM trips t LEFT JOIN packing_items p ON p.trip_id = t.id WHERE t.owner_id = ? GROUP BY t.id, t.name ORDER BY t.id',
      [ownerId],
    );
    return rows
        .map(
          (row) => Trip(
            id: row['id'] as int,
            name: row['name'] as String,
            itemCount: row['item_count'] as int,
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<Trip> createTrip(String ownerId, String name) async {
    _validateOwner(ownerId);
    final normalized = _name(name, '여행');
    final id = await _database.insert('trips', {
      'owner_id': ownerId,
      'name': normalized,
    });
    return Trip(id: id, name: normalized);
  }

  @override
  Future<List<PackingItem>> listItems(String ownerId, int tripId) =>
      _database.transaction((txn) async {
        await _checkTrip(txn, ownerId, tripId);
        final rows = await txn.query(
          'packing_items',
          where: 'trip_id = ?',
          whereArgs: [tripId],
          orderBy: 'id',
        );
        return rows
            .map(
              (row) => PackingItem(
                id: row['id'] as int,
                tripId: tripId,
                name: row['name'] as String,
                quantity: row['quantity'] as int,
                memo: row['memo'] as String,
              ),
            )
            .toList(growable: false);
      });
  @override
  Future<PackingItem> addItem(
    String ownerId,
    int tripId,
    String name,
    int quantity,
    String memo,
  ) async {
    final normalized = _name(name, '물품');
    if (quantity < 1) {
      throw const RegistrationException('수량은 1 이상의 정수로 입력해주세요.');
    }
    return _database.transaction((txn) async {
      await _checkTrip(txn, ownerId, tripId);
      final normalizedMemo = memo.trim();
      final id = await txn.insert('packing_items', {
        'trip_id': tripId,
        'name': normalized,
        'quantity': quantity,
        'memo': normalizedMemo,
      });
      return PackingItem(
        id: id,
        tripId: tripId,
        name: normalized,
        quantity: quantity,
        memo: normalizedMemo,
      );
    });
  }

  static void _validateOwner(String ownerId) {
    if (ownerId.trim().isEmpty) throw const TripAccessException();
  }

  static String _name(String value, String label) {
    final name = value.trim();
    if (name.isEmpty) throw RegistrationException('$label 이름을 입력해주세요.');
    return name;
  }

  static Future<void> _checkTrip(
    DatabaseExecutor db,
    String ownerId,
    int tripId,
  ) async {
    _validateOwner(ownerId);
    final rows = await db.query(
      'trips',
      columns: ['id'],
      where: 'id = ? AND owner_id = ?',
      whereArgs: [tripId, ownerId],
      limit: 1,
    );
    if (rows.isEmpty) throw const TripAccessException();
  }
}
