import 'package:flutter/foundation.dart';

import 'trip_controller.dart';
import 'trip_models.dart';
import 'trip_repository.dart';

class TripDetailController extends ChangeNotifier {
  TripDetailController({required this.session, required this.trip});
  final TripController session;
  Trip trip;
  List<PackingItem> items = [];
  bool loading = false;
  bool hasLoaded = false;
  bool onlyIncomplete = false;
  bool deleted = false;
  String? loadError;
  String? saveError;
  bool _disposed = false;
  int _generation = 0;
  bool get _active => !_disposed && session.active;
  int get completedCount => items.where((item) => item.departureChecked).length;
  double get progress => items.isEmpty ? 0 : completedCount / items.length;
  List<PackingItem> get visibleItems => onlyIncomplete
      ? items.where((item) => !item.departureChecked).toList(growable: false)
      : items;

  Future<void> load() async {
    if (!_active || session.mutating || deleted) return;
    final generation = ++_generation;
    loading = true;
    loadError = null;
    notifyListeners();
    try {
      final result = await session.listItems(trip.id);
      if (!_active || generation != _generation) return;
      hasLoaded = true;
      saveError = null;
      _applyItems(result);
    } catch (_) {
      if (_active && generation == _generation) {
        loadError = '준비물을 불러오지 못했어요. 다시 시도해주세요.';
      }
    } finally {
      if (_active && generation == _generation) {
        loading = false;
        notifyListeners();
      }
    }
  }

  void filter(bool incomplete) {
    if (!_active) return;
    onlyIncomplete = incomplete;
    notifyListeners();
  }

  void _applyItems(List<PackingItem> updated) {
    items = List.unmodifiable(updated);
    trip = Trip(
      id: trip.id,
      name: trip.name,
      itemCount: items.length,
      completedCount: completedCount,
    );
    session.replaceTrip(trip);
  }

  Future<T> _write<T>(Future<T> Function() action, void Function(T) apply) {
    session.ensureActive();
    if (!_active || deleted) throw const TripAccessException();
    if (!hasLoaded) throw const RegistrationException('준비물 목록을 먼저 불러와주세요.');
    if (session.mutating) {
      throw const RegistrationException('저장 중이에요. 잠시 기다려주세요.');
    }
    ++_generation;
    loading = false;
    return session.mutate(action, (result) {
      if (!_active) return;
      apply(result);
      loadError = null;
      saveError = null;
      notifyListeners();
    });
  }

  Future<bool> setChecked(int itemId, bool checked) async {
    if (!_active || session.mutating || deleted) return false;
    try {
      await _write(
        () => session.repository.setDepartureChecked(
          session.ownerId,
          trip.id,
          itemId,
          checked,
        ),
        (saved) => _applyItems(
          items.map((item) => item.id == saved.id ? saved : item).toList(),
        ),
      );
      return true;
    } catch (_) {
      if (_active) {
        saveError = '체크를 저장하지 못했어요. 다시 눌러주세요.';
        notifyListeners();
      }
      return false;
    }
  }

  Future<void> addItem(String name, int quantity, String memo) async {
    await _write(
      () => session.repository.addItem(
        session.ownerId,
        trip.id,
        name,
        quantity,
        memo,
      ),
      (saved) => _applyItems([...items, saved]),
    );
  }

  Future<void> updateItem(
    int itemId,
    String name,
    int quantity,
    String memo,
  ) async {
    await _write(
      () => session.repository.updateItem(
        session.ownerId,
        trip.id,
        itemId,
        name,
        quantity,
        memo,
      ),
      (saved) => _applyItems(
        items.map((item) => item.id == saved.id ? saved : item).toList(),
      ),
    );
  }

  Future<void> deleteItem(int itemId) => _write<void>(
    () => session.repository.deleteItem(session.ownerId, trip.id, itemId),
    (_) => _applyItems(items.where((item) => item.id != itemId).toList()),
  );

  Future<void> rename(String name) async {
    await _write(
      () => session.repository.updateTrip(session.ownerId, trip.id, name),
      (saved) {
        trip = saved;
        session.replaceTrip(saved);
      },
    );
  }

  Future<void> deleteTrip() => _write<void>(
    () => session.repository.deleteTrip(session.ownerId, trip.id),
    (_) {
      deleted = true;
      session.trips = List.unmodifiable(
        session.trips.where((candidate) => candidate.id != trip.id),
      );
    },
  );

  @override
  void dispose() {
    _disposed = true;
    ++_generation;
    super.dispose();
  }
}
