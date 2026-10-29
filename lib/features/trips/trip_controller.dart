import 'package:flutter/foundation.dart';

import 'trip_models.dart';
import 'trip_repository.dart';

class TripController extends ChangeNotifier {
  TripController({required this.ownerId, required this.repository});
  final String ownerId;
  final TripRepository repository;
  List<Trip> trips = [];
  bool loading = false;
  String? error;
  bool _disposed = false;
  int _loadGeneration = 0;

  Future<void> load() async {
    if (_disposed) return;
    final generation = ++_loadGeneration;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final result = await repository.listTrips(ownerId);
      if (_disposed || generation != _loadGeneration) return;
      trips = result;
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

  Future<Trip> createTrip(String name) async {
    _requireSession();
    final trip = await repository.createTrip(ownerId, name);
    _requireSession();
    await load();
    _requireSession();
    return trip;
  }

  Future<List<PackingItem>> listItems(int tripId) async {
    _requireSession();
    final result = await repository.listItems(ownerId, tripId);
    _requireSession();
    return result;
  }

  Future<PackingItem> addItem(
    int tripId,
    String name,
    int quantity,
    String memo,
  ) async {
    _requireSession();
    final item = await repository.addItem(
      ownerId,
      tripId,
      name,
      quantity,
      memo,
    );
    _requireSession();
    await load();
    _requireSession();
    return item;
  }

  void _requireSession() {
    if (_disposed) throw const TripAccessException();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
