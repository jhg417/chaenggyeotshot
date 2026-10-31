import '../trips/trip_models.dart';
import 'photo_models.dart';

abstract interface class PhotoRepository {
  Future<StagePhoto?> getPhoto(
    String ownerId,
    int tripId,
    ChecklistStage stage,
  );
  Future<PendingPhotoRequest?> getPendingPhotoRequest();
  Future<void> beginPhotoRequest(PendingPhotoRequest request);
  Future<void> cancelPhotoRequest(String ownerId, String token);
  Future<StagePhoto> commitPhoto(PendingPhotoRequest request, StagePhoto photo);
  Future<Set<String>> protectedPhotoIds();
}
