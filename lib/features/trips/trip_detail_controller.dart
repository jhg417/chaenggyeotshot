import 'package:flutter/foundation.dart';

import 'trip_controller.dart';
import 'trip_models.dart';
import 'trip_repository.dart';
import 'return_review_models.dart';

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
  int _returnReviewGeneration = 0;
  ReturnCheckReview? _returnReview;
  bool get _active => !_disposed && session.active;
  ChecklistStage stage = ChecklistStage.departure;
  bool get returning => stage == ChecklistStage.returning;
  List<PackingItem> get targetItems =>
      items.where((item) => item.isTargetFor(stage)).toList(growable: false);
  int get completedCount =>
      targetItems.where((item) => item.isCheckedFor(stage)).length;
  double get progress =>
      targetItems.isEmpty ? 0 : completedCount / targetItems.length;
  List<PackingItem> get visibleItems => targetItems
      .where((item) => !onlyIncomplete || !item.isCheckedFor(stage))
      .toList(growable: false);

  void changeStage(ChecklistStage selected) {
    if (!_active || session.mutating || deleted || stage == selected) return;
    invalidateReturnReviews();
    stage = selected;
    onlyIncomplete = false;
    saveError = null;
    notifyListeners();
  }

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

  void invalidateReturnReviews() {
    ++_returnReviewGeneration;
    _returnReview = null;
  }

  ReturnCheckReviewRepository get _returnReviewRepository {
    final repository = session.repository;
    if (repository is! ReturnCheckReviewRepository) {
      throw const RegistrationException(
        '복귀 체크를 한 번에 저장할 수 없어요. 개별 체크를 이용해주세요.',
      );
    }
    return repository as ReturnCheckReviewRepository;
  }

  Future<ReturnCheckReview> prepareReturnReview() async {
    session.ensureActive();
    if (!_active || deleted || !returning) {
      throw const ReturnReviewStaleException();
    }
    if (!hasLoaded) throw const RegistrationException('준비물 목록을 먼저 불러와주세요.');
    if (session.mutating) {
      throw const RegistrationException('저장 중이에요. 잠시 기다려주세요.');
    }
    invalidateReturnReviews();
    final generation = _returnReviewGeneration;
    final review = await _returnReviewRepository.prepareReturnReview(
      session.ownerId,
      trip.id,
    );
    if (!_active ||
        deleted ||
        !returning ||
        session.mutating ||
        generation != _returnReviewGeneration) {
      throw const ReturnReviewStaleException();
    }
    _returnReview = review;
    return review;
  }

  Future<void> applyReturnReview(
    ReturnCheckReview review,
    Map<int, bool> choices,
  ) async {
    final generation = _returnReviewGeneration;
    bool current() =>
        _active &&
        !deleted &&
        returning &&
        identical(_returnReview, review) &&
        generation == _returnReviewGeneration &&
        review.ownerId == session.ownerId &&
        review.tripId == trip.id;
    if (!current()) throw const ReturnReviewStaleException();
    final selected = Map<int, bool>.unmodifiable(choices);
    await _write(
      () => _returnReviewRepository.applyReturnReview(
        review,
        selected,
        isCurrent: current,
      ),
      (saved) {
        if (!current()) throw const ReturnReviewStaleException();
        _applyItems(saved);
      },
    );
  }

  void _applyItems(List<PackingItem> updated) {
    items = List.unmodifiable(updated);
    trip = Trip(
      id: trip.id,
      name: trip.name,
      itemCount: items.length,
      completedCount: items
          .where((item) => !item.isReturnOnly && item.departureChecked)
          .length,
      departureItemCount: items.where((item) => !item.isReturnOnly).length,
      returnItemCount: items.where((item) => item.returnTarget).length,
      returnCompletedCount: items
          .where((item) => item.returnTarget && item.returnChecked)
          .length,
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
    final selected = stage;
    try {
      await _write(
        () =>
            (selected == ChecklistStage.departure
            ? session.repository.setDepartureChecked
            : session.repository.setReturnChecked)(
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
    final selected = stage;
    await _write(
      () =>
          (selected == ChecklistStage.departure
          ? session.repository.addItem
          : session.repository.addReturnItem)(
            session.ownerId,
            trip.id,
            name,
            quantity,
            memo,
          ),
      (saved) => _applyItems([...items, saved]),
    );
  }

  Future<void> setReturnTarget(int itemId, bool target) async {
    await _write(
      () => session.repository.setReturnTarget(
        session.ownerId,
        trip.id,
        itemId,
        target,
      ),
      (saved) => _applyItems(
        items.map((item) => item.id == saved.id ? saved : item).toList(),
      ),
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
    invalidateReturnReviews();
    _disposed = true;
    ++_generation;
    super.dispose();
  }
}
