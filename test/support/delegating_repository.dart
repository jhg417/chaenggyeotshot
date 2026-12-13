import 'package:chaenggyeotshot/features/records/inspection_record.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

class DelegatingRepository implements TripRepository {
  @override
  Future<PackingItem> setImportant(
    String ownerId,
    int tripId,
    int itemId,
    bool important, {
    required bool Function() isCurrent,
  }) => inner.setImportant(
    ownerId,
    tripId,
    itemId,
    important,
    isCurrent: isCurrent,
  );
  @override
  Future<InspectionRecordDetail> saveInspectionRecord(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    String requestKey,
  ) => inner.saveInspectionRecord(ownerId, tripId, stage, requestKey);
  @override
  Future<RecordPage> listInspectionRecords(
    String ownerId, {
    int? tripId,
    ChecklistStage? stage,
    RecordCursor? cursor,
    int limit = 30,
  }) => inner.listInspectionRecords(
    ownerId,
    tripId: tripId,
    stage: stage,
    cursor: cursor,
    limit: limit,
  );
  @override
  Future<InspectionRecordDetail> getInspectionRecord(
    String ownerId,
    int recordId,
  ) => inner.getInspectionRecord(ownerId, recordId);
  @override
  Future<void> deleteInspectionRecord(String ownerId, int recordId) =>
      inner.deleteInspectionRecord(ownerId, recordId);

  DelegatingRepository(this.inner);
  final TripRepository inner;
  @override
  Future<List<Trip>> listTrips(String ownerId) => inner.listTrips(ownerId);
  @override
  Future<Trip> createTrip(String ownerId, String name) =>
      inner.createTrip(ownerId, name);
  @override
  Future<List<PackingItem>> listItems(String ownerId, int tripId) =>
      inner.listItems(ownerId, tripId);
  @override
  Future<PackingItem> addItem(
    String ownerId,
    int tripId,
    String name,
    int quantity,
    String memo,
  ) => inner.addItem(ownerId, tripId, name, quantity, memo);
  @override
  Future<Trip> updateTrip(String ownerId, int tripId, String name) =>
      inner.updateTrip(ownerId, tripId, name);
  @override
  Future<void> deleteTrip(String ownerId, int tripId) =>
      inner.deleteTrip(ownerId, tripId);
  @override
  Future<PackingItem> updateItem(
    String ownerId,
    int tripId,
    int itemId,
    String name,
    int quantity,
    String memo,
  ) => inner.updateItem(ownerId, tripId, itemId, name, quantity, memo);
  @override
  Future<void> deleteItem(String ownerId, int tripId, int itemId) =>
      inner.deleteItem(ownerId, tripId, itemId);
  @override
  Future<PackingItem> setDepartureChecked(
    String ownerId,
    int tripId,
    int itemId,
    bool checked,
  ) => inner.setDepartureChecked(ownerId, tripId, itemId, checked);

  @override
  Future<PackingItem> addReturnItem(
    String ownerId,
    int tripId,
    String name,
    int quantity,
    String memo,
  ) => inner.addReturnItem(ownerId, tripId, name, quantity, memo);
  @override
  Future<PackingItem> setReturnChecked(
    String ownerId,
    int tripId,
    int itemId,
    bool checked,
  ) => inner.setReturnChecked(ownerId, tripId, itemId, checked);
  @override
  Future<PackingItem> setReturnTarget(
    String ownerId,
    int tripId,
    int itemId,
    bool target,
  ) => inner.setReturnTarget(ownerId, tripId, itemId, target);
}
