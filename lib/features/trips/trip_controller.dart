import 'package:flutter/foundation.dart';

import 'trip_models.dart';
import 'trip_repository.dart';

class TripController extends ChangeNotifier {
  TripController({
    required this.ownerId,
    required this.repository,
    this.onTripDeleted,
  });
  final String ownerId;
  final TripRepository repository;
  final Future<void> Function()? onTripDeleted;
  List<Trip> trips = [];
  bool loading = false;
  bool mutating = false;
  String? error;
  bool _disposed = false;
  int _loadGeneration = 0;
  bool get active => !_disposed;

  Future<void> load() async {
    if (_disposed || mutating) return;
    final generation = ++_loadGeneration;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final result = await repository.listTrips(ownerId);
      if (_disposed || generation != _loadGeneration) return;
      trips = List.unmodifiable(result);
    } catch (_) {
      if (_disposed || generation != _loadGeneration) return;
      error = '여행을 불러오지 못했어요. 다시 시도해주세요.';
    } finally {
      if (!_disposed && generation == _loadGeneration) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<T> mutate<T>(
    Future<T> Function() action,
    void Function(T) apply,
  ) async {
    ensureActive();
    if (mutating) throw const RegistrationException('저장 중이에요. 잠시 기다려주세요.');
    mutating = true;
    loading = false;
    error = null;
    ++_loadGeneration;
    notifyListeners();
    try {
      final result = await action();
      ensureActive();
      apply(result);
      return result;
    } finally {
      if (!_disposed) {
        mutating = false;
        notifyListeners();
      }
    }
  }

  void replaceTrip(Trip trip) {
    if (_disposed) return;
    trips = List.unmodifiable(
      [...trips.where((candidate) => candidate.id != trip.id), trip]
        ..sort((a, b) => a.id.compareTo(b.id)),
    );
    notifyListeners();
  }

  Future<Trip> createTrip(String name) =>
      mutate(() => repository.createTrip(ownerId, name), replaceTrip);

  Future<Trip> renameTrip(int tripId, String name) =>
      mutate(() => repository.updateTrip(ownerId, tripId, name), replaceTrip);

  Future<void> deleteTrip(int tripId) async {
    await mutate<void>(
      () => repository.deleteTrip(ownerId, tripId),
      (_) =>
          trips = List.unmodifiable(trips.where((trip) => trip.id != tripId)),
    );
    try {
      await onTripDeleted?.call();
    } catch (_) {}
  }

  Future<List<PackingItem>> listItems(int tripId) async {
    ensureActive();
    final result = await repository.listItems(ownerId, tripId);
    ensureActive();
    return result;
  }

  Future<PackingItem> addItem(
    int tripId,
    String name,
    int quantity,
    String memo,
  ) => mutate(() => repository.addItem(ownerId, tripId, name, quantity, memo), (
    _,
  ) {
    final trip = trips.where((trip) => trip.id == tripId).firstOrNull;
    if (trip != null) {
      replaceTrip(
        Trip(
          id: trip.id,
          name: trip.name,
          itemCount: trip.itemCount + 1,
          completedCount: trip.completedCount,
          departureItemCount: trip.departureItemCount + 1,
          returnItemCount: trip.returnItemCount + 1,
          returnCompletedCount: trip.returnCompletedCount,
        ),
      );
    }
  });

  void ensureActive() {
    if (_disposed) throw const TripAccessException();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
