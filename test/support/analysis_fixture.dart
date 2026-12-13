import 'pre_importance_snapshot.dart';

import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'legacy_database.dart';

const originalTables = [
  'trips',
  'packing_items',
  'inspection_records',
  'inspection_record_items',
  'stage_photos',
  'pending_photo_request',
];

Future<List<Object>> originalValues(Database db) async => [
  for (final table in originalTables)
    beforeImportanceRows(
      await db.rawQuery('SELECT * FROM $table ORDER BY 1,2'),
    ),
];

Future<void> createAnalysisV5(
  String file, {
  DatabaseFactory? factory,
  int photoByteLength = 10,
}) async {
  final selectedFactory = factory ?? databaseFactoryFfi;
  await createReturningDatabase(selectedFactory, file);
  final db = await selectedFactory.openDatabase(
    file,
    options: OpenDatabaseOptions(
      version: 5,
      onUpgrade: upgradeTripDatabase,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys=ON'),
    ),
  );
  await db.insert('inspection_records', {
    'id': 7,
    'owner_id': 'alice',
    'source_trip_id': 41,
    'trip_name': '기존 제주 여행',
    'stage': 'departure',
    'saved_at_utc_ms': 1000,
    'saved_offset_minutes': 540,
    'snapshot_format': 1,
    'total_item_count': 3,
    'target_count': 2,
    'completed_count': 1,
    'request_key': 'old-record',
  });
  final rows = await db.query(
    'packing_items',
    where: 'trip_id=41',
    orderBy: 'id',
  );
  for (final (position, row) in rows.indexed) {
    final values = Map<String, Object?>.from(row)
      ..remove('id')
      ..remove('trip_id');
    await db.insert('inspection_record_items', {
      'record_id': 7,
      'position': position,
      'source_item_id': row['id'],
      ...values,
    });
  }
  for (final (id, stage) in [('a', 'departure'), ('b', 'returning')]) {
    await db.insert('stage_photos', {
      'photo_id': id * 48,
      'owner_id': 'alice',
      'trip_id': 41,
      'stage': stage,
      'source': 'gallery',
      'added_at_utc_ms': 1000,
      'utc_offset_minutes': 540,
      'mime_type': 'image/png',
      'byte_length': photoByteLength,
      'width': 1,
      'height': 1,
    });
  }
  await db.insert('pending_photo_request', {
    'singleton_id': 1,
    'request_token': 'c' * 48,
    'owner_id': 'bob',
    'trip_id': 42,
    'stage': 'departure',
    'source': 'camera',
    'started_at_utc_ms': 1000,
  });
  await db.close();
}
