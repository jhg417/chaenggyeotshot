import '../trips/trip_models.dart';
import '../storage/storage_failure.dart';

enum PhotoSource { camera, gallery }

class PhotoImageInfo {
  const PhotoImageInfo({
    required this.mimeType,
    required this.byteLength,
    required this.width,
    required this.height,
  });

  final String mimeType;
  final int byteLength;
  final int width;
  final int height;
}

class PendingPhotoRequest {
  const PendingPhotoRequest({
    required this.token,
    required this.ownerId,
    required this.tripId,
    required this.stage,
    required this.source,
    this.expectedPhotoId,
    required this.startedAtUtcMs,
  });

  final String token;
  final String ownerId;
  final int tripId;
  final ChecklistStage stage;
  final PhotoSource source;
  final String? expectedPhotoId;
  final int startedAtUtcMs;
}

class StagePhoto {
  const StagePhoto({
    required this.id,
    required this.ownerId,
    required this.tripId,
    required this.stage,
    required this.source,
    required this.addedAtUtcMs,
    required this.utcOffsetMinutes,
    required this.info,
  });

  final String id;
  final String ownerId;
  final int tripId;
  final ChecklistStage stage;
  final PhotoSource source;
  final int addedAtUtcMs;
  final int utcOffsetMinutes;
  final PhotoImageInfo info;
}

class PhotoFailure implements Exception {
  const PhotoFailure(this.message, {this.storageFailure});
  final String message;
  final StorageFailure? storageFailure;
}
