import 'package:flutter/foundation.dart';

import '../storage/storage_failure.dart';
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
  bool hasLoaded = false;
  bool get showingLastConfirmed => error != null && hasLoaded;
  bool mutating = false;
  String? error;
  bool _disposed = false;
  int _loadGeneration = 0;
  final _uncertainRenames = <int, ({String expected, String desired})>{};
  final _uncertainDeletes = <int>{};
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
      hasLoaded = true;
    } catch (failure) {
      if (_disposed || generation != _loadGeneration) return;
      error =
          '${StorageFailure.classify(failure).message}${hasLoaded ? ' 마지막 확인 상태예요.' : ' 여행 목록을 확인하지 못했어요.'}';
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

  Future<List<String>> listRegistrationEntries() async {
    ensureActive();
    final result = await repository.listTrips(ownerId);
    ensureActive();
    trips = List.unmodifiable(result);
    hasLoaded = true;
    error = null;
    notifyListeners();
    return result.map((trip) => trip.name).toList(growable: false);
  }

  Future<Trip> renameTrip(int tripId, String name) => mutate(() async {
    final desired = name.trim();
    final pending = _uncertainRenames[tripId];
    var expected =
        pending?.expected ??
        trips.where((t) => t.id == tripId).firstOrNull?.name;
    if (pending != null || expected == null) {
      final latest = await repository.listTrips(ownerId);
      ensureActive();
      final current = latest.where((t) => t.id == tripId).firstOrNull;
      if (current == null) {
        trips = List.unmodifiable(latest);
        notifyListeners();
        throw const RegistrationException(
          '이 여행은 현재 목록에 없어요. 입력은 유지했으니 목록을 확인해주세요.',
        );
      }
      if (pending != null) {
        if (current.name == desired) {
          _uncertainRenames.remove(tripId);
          return current;
        }
        if (current.name != pending.expected) {
          replaceTrip(current);
          _uncertainRenames[tripId] = (
            expected: current.name,
            desired: desired,
          );
          throw RegistrationException(
            '현재 저장된 여행 이름은 ‘${current.name}’이에요. 입력은 유지했어요. 내용을 확인한 뒤 다시 저장해주세요.',
          );
        }
      }
      expected = current.name;
    }
    try {
      final saved = await repository.updateTrip(ownerId, tripId, desired);
      _uncertainRenames.remove(tripId);
      return saved;
    } on StorageFailure catch (failure) {
      if (failure.resultUncertain ||
          failure.cause == StorageFailureCause.resultUnknown) {
        _uncertainRenames[tripId] = (expected: expected, desired: desired);
      }
      rethrow;
    }
  }, replaceTrip);

  Future<void> deleteTrip(int tripId) async {
    await mutate<void>(
      () async {
        if (_uncertainDeletes.contains(tripId)) {
          final latest = await repository.listTrips(ownerId);
          ensureActive();
          if (!latest.any((trip) => trip.id == tripId)) {
            _uncertainDeletes.remove(tripId);
            return;
          }
        }
        try {
          await repository.deleteTrip(ownerId, tripId);
          _uncertainDeletes.remove(tripId);
        } on StorageFailure catch (failure) {
          if (failure.resultUncertain ||
              failure.cause == StorageFailureCause.resultUnknown) {
            _uncertainDeletes.add(tripId);
          }
          rethrow;
        }
      },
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
