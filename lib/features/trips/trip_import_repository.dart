import 'trip_import_models.dart';

abstract interface class TripImportRepository {
  Future<TripImportSource> prepareTripImport(String ownerId, int tripId);
  Future<TripImportReceipt?> findTripImport(
    TripImportRequest request, {
    required bool Function() isCurrent,
  });
  Future<TripImportReceipt> createTripFromImport(
    TripImportRequest request, {
    required bool Function() isCurrent,
  });
}
