import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

class DelayedRepository implements TripRepository {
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
