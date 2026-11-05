part of '../trips/trip_repository.dart';

class _PhotoStore {
  _PhotoStore(this.db);
  final Database db;

  static Future<void> create(DatabaseExecutor db) async {
    await db.execute('''CREATE TABLE stage_photos (
      photo_id TEXT PRIMARY KEY NOT NULL CHECK(length(photo_id)=48 AND photo_id NOT GLOB '*[^0-9a-f]*'),
      owner_id TEXT NOT NULL CHECK(length(trim(owner_id)) > 0),
      trip_id INTEGER NOT NULL REFERENCES trips(id) ON DELETE CASCADE,
      stage TEXT NOT NULL CHECK(stage IN ('departure','returning')),
      source TEXT NOT NULL CHECK(source IN ('camera','gallery')),
      added_at_utc_ms INTEGER NOT NULL,
      utc_offset_minutes INTEGER NOT NULL CHECK(utc_offset_minutes BETWEEN -840 AND 840),
      mime_type TEXT NOT NULL CHECK(mime_type IN ('image/jpeg','image/png','image/webp')),
      byte_length INTEGER NOT NULL CHECK(byte_length > 0 AND byte_length <= 20971520),
      width INTEGER NOT NULL CHECK(width > 0),
      height INTEGER NOT NULL CHECK(height > 0 AND width * height <= 50000000),
      UNIQUE(owner_id,trip_id,stage))''');
    await db.execute('''CREATE TABLE pending_photo_request (
      singleton_id INTEGER PRIMARY KEY CHECK(singleton_id=1),
      request_token TEXT NOT NULL UNIQUE CHECK(length(request_token)=48 AND request_token NOT GLOB '*[^0-9a-f]*'),
      owner_id TEXT NOT NULL CHECK(length(trim(owner_id)) > 0),
      trip_id INTEGER NOT NULL REFERENCES trips(id) ON DELETE CASCADE,
      stage TEXT NOT NULL CHECK(stage IN ('departure','returning')),
      source TEXT NOT NULL CHECK(source IN ('camera','gallery')),
      expected_photo_id TEXT CHECK(expected_photo_id IS NULL OR (length(expected_photo_id)=48 AND expected_photo_id NOT GLOB '*[^0-9a-f]*')),
      started_at_utc_ms INTEGER NOT NULL)''');
    await db.execute('CREATE INDEX photos_by_trip ON stage_photos(trip_id)');
  }

  Future<StagePhoto?> get(String ownerId, int tripId, ChecklistStage stage) =>
      db.transaction((txn) async {
        await SqliteTripRepository._checkTrip(txn, ownerId, tripId);
        return _current(txn, ownerId, tripId, stage);
      });

  Future<PendingPhotoRequest?> pending() => db.transaction((txn) async {
    final rows = await txn.query('pending_photo_request');
    if (rows.isEmpty) return null;
    final request = _requestFromRow(rows.single);
    await SqliteTripRepository._checkTrip(txn, request.ownerId, request.tripId);
    return request;
  });

  Future<void> begin(PendingPhotoRequest request) async {
    _validateRequest(request);
    await db.transaction((txn) async {
      await SqliteTripRepository._checkTrip(
        txn,
        request.ownerId,
        request.tripId,
      );
      await _checkExpected(txn, request);
      final existingPhoto = await txn.query(
        'stage_photos',
        columns: ['photo_id'],
        where: 'photo_id=?',
        whereArgs: [request.token],
      );
      if (existingPhoto.isNotEmpty) {
        throw const PhotoFailure('이미 사용한 사진 요청이에요. 다시 선택해주세요.');
      }
      final rows = await txn.query('pending_photo_request');
      if (rows.isNotEmpty) {
        if (_matchesRequest(rows.single, request)) return;
        throw const PhotoFailure('진행 중인 사진 입력을 먼저 마쳐주세요.');
      }
      await txn.insert('pending_photo_request', {
        'singleton_id': 1,
        ..._requestValues(request),
      });
    });
  }

  Future<void> cancel(String ownerId, String token) async {
    SqliteTripRepository._validateOwner(ownerId);
    _validateToken(token);
    await db.transaction((txn) async {
      final rows = await txn.query(
        'pending_photo_request',
        where: 'request_token=?',
        whereArgs: [token],
      );
      // An old cancellation never changes a committed photo or a newer request.
      if (rows.isEmpty) return;
      final request = _requestFromRow(rows.single);
      if (request.ownerId != ownerId) throw const TripAccessException();
      await SqliteTripRepository._checkTrip(txn, ownerId, request.tripId);
      await txn.delete(
        'pending_photo_request',
        where: 'request_token=? AND owner_id=?',
        whereArgs: [token, ownerId],
      );
    });
  }

  Future<StagePhoto> commit(
    PendingPhotoRequest request,
    StagePhoto photo,
  ) async {
    _validateRequest(request);
    _validatePhoto(photo);
    if (photo.id != request.token ||
        photo.ownerId != request.ownerId ||
        photo.tripId != request.tripId ||
        photo.stage != request.stage ||
        photo.source != request.source) {
      throw const PhotoFailure('사진 요청 정보가 달라졌어요. 다시 선택해주세요.');
    }
    return db.transaction((txn) async {
      await SqliteTripRepository._checkTrip(
        txn,
        request.ownerId,
        request.tripId,
      );
      final existing = await txn.query(
        'stage_photos',
        where: 'photo_id=?',
        whereArgs: [request.token],
      );
      if (existing.isNotEmpty) {
        final saved = _photoFromRow(existing.single);
        if (saved.ownerId != request.ownerId ||
            saved.tripId != request.tripId ||
            saved.stage != request.stage ||
            saved.source != request.source) {
          throw const PhotoFailure('다른 사진에 사용한 요청이에요. 다시 선택해주세요.');
        }
        // Successful retries return the committed value, leaving any newer
        // pending request untouched.
        return saved;
      }
      final pending = await txn.query('pending_photo_request');
      if (pending.isEmpty || !_matchesRequest(pending.single, request)) {
        throw const PhotoFailure('종료되었거나 변경된 사진 요청이에요. 다시 선택해주세요.');
      }
      await _checkExpected(txn, request);
      await txn.delete(
        'stage_photos',
        where: 'owner_id=? AND trip_id=? AND stage=?',
        whereArgs: [request.ownerId, request.tripId, request.stage.name],
      );
      await txn.insert('stage_photos', _photoValues(photo));
      SqliteTripRepository._requireChanged(
        await txn.delete(
          'pending_photo_request',
          where: 'owner_id=? AND request_token=?',
          whereArgs: [request.ownerId, request.token],
        ),
      );
      return photo;
    });
  }

  Future<Set<String>> protectedIds() => db.transaction((txn) async {
    final ids = <String>{};
    final photos = await txn.query('stage_photos');
    for (final row in photos) {
      final photo = _photoFromRow(row);
      await SqliteTripRepository._checkTrip(txn, photo.ownerId, photo.tripId);
      ids.add(photo.id);
    }
    final pending = await txn.query('pending_photo_request');
    for (final row in pending) {
      final request = _requestFromRow(row);
      await SqliteTripRepository._checkTrip(
        txn,
        request.ownerId,
        request.tripId,
      );
      ids.add(request.token);
    }
    return ids;
  });

  static Future<StagePhoto?> _current(
    DatabaseExecutor txn,
    String ownerId,
    int tripId,
    ChecklistStage stage,
  ) async {
    final rows = await txn.query(
      'stage_photos',
      where: 'owner_id=? AND trip_id=? AND stage=?',
      whereArgs: [ownerId, tripId, stage.name],
    );
    return rows.isEmpty ? null : _photoFromRow(rows.single);
  }

  static Future<void> _checkExpected(
    DatabaseExecutor txn,
    PendingPhotoRequest request,
  ) async {
    final current = await _current(
      txn,
      request.ownerId,
      request.tripId,
      request.stage,
    );
    if (current?.id != request.expectedPhotoId) {
      throw const PhotoFailure('사진 상태가 바뀌었어요. 다시 선택해주세요.');
    }
  }

  static Map<String, Object?> _requestValues(PendingPhotoRequest request) => {
    'request_token': request.token,
    'owner_id': request.ownerId,
    'trip_id': request.tripId,
    'stage': request.stage.name,
    'source': request.source.name,
    'expected_photo_id': request.expectedPhotoId,
    'started_at_utc_ms': request.startedAtUtcMs,
  };

  static bool _matchesRequest(
    Map<String, Object?> row,
    PendingPhotoRequest request,
  ) =>
      _requestValues(request).entries
          .every((entry) => row[entry.key] == entry.value);

  static Map<String, Object?> _photoValues(StagePhoto photo) => {
    'photo_id': photo.id,
    'owner_id': photo.ownerId,
    'trip_id': photo.tripId,
    'stage': photo.stage.name,
    'source': photo.source.name,
    'added_at_utc_ms': photo.addedAtUtcMs,
    'utc_offset_minutes': photo.utcOffsetMinutes,
    'mime_type': photo.info.mimeType,
    'byte_length': photo.info.byteLength,
    'width': photo.info.width,
    'height': photo.info.height,
  };

  static PendingPhotoRequest _requestFromRow(Map<String, Object?> row) =>
      _decodeStored(() {
        final request = PendingPhotoRequest(
          token: row['request_token'] as String,
          ownerId: row['owner_id'] as String,
          tripId: row['trip_id'] as int,
          stage: ChecklistStage.values.byName(row['stage'] as String),
          source: PhotoSource.values.byName(row['source'] as String),
          expectedPhotoId: row['expected_photo_id'] as String?,
          startedAtUtcMs: row['started_at_utc_ms'] as int,
        );
        _validateRequest(request);
        return request;
      });

  static StagePhoto _photoFromRow(Map<String, Object?> row) =>
      _decodeStored(() {
        final photo = StagePhoto(
          id: row['photo_id'] as String,
          ownerId: row['owner_id'] as String,
          tripId: row['trip_id'] as int,
          stage: ChecklistStage.values.byName(row['stage'] as String),
          source: PhotoSource.values.byName(row['source'] as String),
          addedAtUtcMs: row['added_at_utc_ms'] as int,
          utcOffsetMinutes: row['utc_offset_minutes'] as int,
          info: PhotoImageInfo(
            mimeType: row['mime_type'] as String,
            byteLength: row['byte_length'] as int,
            width: row['width'] as int,
            height: row['height'] as int,
          ),
        );
        _validatePhoto(photo);
        return photo;
      });

  static final _tokenPattern = RegExp(r'^[0-9a-f]{48}$');
  static void _validateToken(String token) {
    if (!_tokenPattern.hasMatch(token)) {
      throw const PhotoFailure('사진 요청 정보가 올바르지 않아요. 다시 선택해주세요.');
    }
  }

  static void _validateRequest(PendingPhotoRequest request) {
    SqliteTripRepository._validateOwner(request.ownerId);
    _validateToken(request.token);
    final expected = request.expectedPhotoId;
    if (expected != null) _validateToken(expected);
  }

  static void _validatePhoto(StagePhoto photo) {
    _validateToken(photo.id);
    final info = photo.info;
    if (!const {
          'image/jpeg',
          'image/png',
          'image/webp',
        }.contains(info.mimeType) ||
        info.byteLength <= 0 ||
        info.byteLength > 20971520 ||
        info.width <= 0 ||
        info.height <= 0 ||
        info.width * info.height > 50000000 ||
        photo.utcOffsetMinutes < -840 ||
        photo.utcOffsetMinutes > 840) {
      throw const PhotoFailure('사진 정보가 올바르지 않아요. 다시 선택해주세요.');
    }
  }
}
