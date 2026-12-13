import 'package:chaenggyeotshot/features/records/inspection_record.dart';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

class DelayedRepository implements TripRepository {
  @override
  Future<PackingItem> setImportant(
    String ownerId,
    int tripId,
    int itemId,
    bool important, {
    required bool Function() isCurrent,
  }) => throw UnimplementedError();
  @override
  Future<InspectionRecordDetail> saveInspectionRecord(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    String requestKey,
  ) => throw UnimplementedError();
  @override
  Future<RecordPage> listInspectionRecords(
    String ownerId, {
    int? tripId,
    ChecklistStage? stage,
    RecordCursor? cursor,
    int limit = 30,
  }) => throw UnimplementedError();
  @override
  Future<InspectionRecordDetail> getInspectionRecord(
    String ownerId,
    int recordId,
  ) => throw UnimplementedError();
  @override
  Future<void> deleteInspectionRecord(String ownerId, int recordId) =>
      throw UnimplementedError();

  @override
  Future<Trip> updateTrip(String ownerId, int tripId, String name) =>
      throw UnimplementedError();
  @override
  Future<void> deleteTrip(String ownerId, int tripId) =>
      throw UnimplementedError();
  @override
  Future<PackingItem> updateItem(
    String ownerId,
    int tripId,
    int itemId,
    String name,
    int quantity,
    String memo,
  ) => throw UnimplementedError();
  @override
  Future<void> deleteItem(String ownerId, int tripId, int itemId) =>
      throw UnimplementedError();
  @override
  Future<PackingItem> setDepartureChecked(
    String ownerId,
    int tripId,
    int itemId,
    bool checked,
  ) => throw UnimplementedError();
  @override
  Future<PackingItem> addReturnItem(
    String ownerId,
    int tripId,
    String name,
    int quantity,
    String memo,
  ) => throw UnimplementedError();
  @override
  Future<PackingItem> setReturnChecked(
    String ownerId,
    int tripId,
    int itemId,
    bool checked,
  ) => throw UnimplementedError();
  @override
  Future<PackingItem> setReturnTarget(
    String ownerId,
    int tripId,
    int itemId,
    bool target,
  ) => throw UnimplementedError();
  final load = Completer<List<Trip>>();
  String? writeOwner;
  @override
  Future<List<Trip>> listTrips(String ownerId) => load.future;
  @override
  Future<Trip> createTrip(String ownerId, String name) async {
    writeOwner = ownerId;
    return Trip(id: 1, name: name);
  }

  @override
  Future<List<PackingItem>> listItems(String ownerId, int tripId) async => [];
  @override
  Future<PackingItem> addItem(
    String ownerId,
    int tripId,
    String name,
    int quantity,
    String memo,
  ) async => throw UnimplementedError();
}

void main() {
  test(
    'a disposed old session ignores late loads and rejects new writes',
    () async {
      final repository = DelayedRepository();
      final controller = TripController(
        ownerId: 'alice',
        repository: repository,
      );
      final loading = controller.load();
      controller.dispose();
      repository.load.complete([const Trip(id: 1, name: 'Alice private')]);
      await loading;
      expect(controller.trips, isEmpty);
      await expectLater(
        controller.createTrip('새 여행'),
        throwsA(isA<TripAccessException>()),
      );
      expect(repository.writeOwner, isNull);
    },
  );
}
