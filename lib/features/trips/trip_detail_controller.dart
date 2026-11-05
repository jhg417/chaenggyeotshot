import 'package:flutter/foundation.dart';

import '../storage/storage_failure.dart';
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
  bool get showingLastConfirmed => loadError != null && hasLoaded;
  bool _disposed = false;
  int _generation = 0;
  int _returnReviewGeneration = 0;
  ReturnCheckReview? _returnReview;
  bool _returnReviewOutcomeUnknown = false;
  Map<int, bool>? _unknownReturnChoices;
  final _uncertainEdits =
      <int, ({PackingItem expected, String name, int quantity, String memo})>{};
  final _uncertainDeletes = <int>{};
  bool _uncertainTripDelete = false;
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
    } catch (failure) {
      if (_active && generation == _generation) {
        loadError =
            '${StorageFailure.classify(failure).message}${hasLoaded ? ' 마지막 확인 상태예요.' : ' 준비물 목록을 확인하지 못했어요.'}';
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

  Future<List<String>> listRegistrationEntries() async {
    session.ensureActive();
    final result = await session.listItems(trip.id);
    if (!_active || deleted) throw const TripAccessException();
    _applyItems(result);
    hasLoaded = true;
    loadError = null;
    notifyListeners();
    return result
        .map((item) => '${item.name} · ${item.quantity}개')
        .toList(growable: false);
  }

  void invalidateReturnReviews() {
    ++_returnReviewGeneration;
    _returnReview = null;
    _returnReviewOutcomeUnknown = false;
    _unknownReturnChoices = null;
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
    if (_returnReviewOutcomeUnknown &&
        !mapEquals(selected, _unknownReturnChoices)) {
      throw const ReturnReviewStaleException();
    }
    try {
      await _write(
        () async {
          if (_returnReviewOutcomeUnknown) {
            final fresh = await _returnReviewRepository.prepareReturnReview(
              session.ownerId,
              trip.id,
            );
            if (!current() ||
                fresh.fingerprint != review.fingerprint ||
                selected.length != review.items.length ||
                !review.items.every((item) => selected.containsKey(item.id)) ||
                fresh.items.length != review.items.length) {
              throw const ReturnReviewStaleException();
            }
            final changed = review.items
                .where((item) => selected[item.id] != item.returnChecked)
                .toList(growable: false);
            final currentById = {for (final item in fresh.items) item.id: item};
            if (!review.items.every(
              (item) => currentById.containsKey(item.id),
            )) {
              throw const ReturnReviewStaleException();
            }
            final committed = changed
                .where(
                  (item) =>
                      currentById[item.id]!.returnChecked == selected[item.id],
                )
                .length;
            if (committed == changed.length) {
              final saved = await session.listItems(trip.id);
              if (!current()) throw const ReturnReviewStaleException();
              return saved;
            }
            if (committed != 0) throw const ReturnReviewStaleException();
          }
          return _returnReviewRepository.applyReturnReview(
            review,
            selected,
            isCurrent: current,
          );
        },
        (saved) {
          if (!current()) throw const ReturnReviewStaleException();
          _returnReviewOutcomeUnknown = false;
          _unknownReturnChoices = null;
          _applyItems(saved);
        },
      );
    } on StorageFailure catch (failure) {
      if (current() &&
          (failure.resultUncertain ||
              failure.cause == StorageFailureCause.resultUnknown)) {
        _returnReviewOutcomeUnknown = true;
        _unknownReturnChoices = selected;
      }
      rethrow;
    }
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
    } catch (failure) {
      if (_active) {
        saveError =
            '${StorageFailure.classify(failure, write: true).message} 마지막 저장 확인한 체크를 표시해요.';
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
    List<PackingItem>? latest;
    await _write(
      () async {
        final pending = _uncertainEdits[itemId];
        var expected =
            pending?.expected ??
            items.where((item) => item.id == itemId).firstOrNull;
        if (expected == null) throw const TripAccessException();
        if (pending != null) {
          latest = await session.listItems(trip.id);
          if (!_active || deleted) throw const TripAccessException();
          final current = latest!
              .where((item) => item.id == itemId)
              .firstOrNull;
          if (current == null) {
            _applyItems(latest!);
            throw const RegistrationException(
              '이 준비물은 현재 목록에 없어요. 입력은 유지했으니 목록을 확인해주세요.',
            );
          }
          if (_sameEditable(current, name.trim(), quantity, memo.trim())) {
            _uncertainEdits.remove(itemId);
            return current;
          }
          if (!_sameEditable(
            current,
            expected.name,
            expected.quantity,
            expected.memo,
          )) {
            _applyItems(latest!);
            _uncertainEdits[itemId] = (
              expected: current,
              name: name.trim(),
              quantity: quantity,
              memo: memo.trim(),
            );
            throw RegistrationException(
              '현재 저장값은 ‘${current.name}’ · ${current.quantity}개 · ${current.memo.isEmpty ? '메모 없음' : current.memo}이에요. 입력은 유지했어요. 확인한 뒤 다시 저장해주세요.',
            );
          }
          expected = current;
        }
        try {
          final saved = await session.repository.updateItem(
            session.ownerId,
            trip.id,
            itemId,
            name,
            quantity,
            memo,
          );
          _uncertainEdits.remove(itemId);
          return saved;
        } on StorageFailure catch (failure) {
          if (failure.resultUncertain ||
              failure.cause == StorageFailureCause.resultUnknown) {
            _uncertainEdits[itemId] = (
              expected: expected,
              name: name.trim(),
              quantity: quantity,
              memo: memo.trim(),
            );
          }
          rethrow;
        }
      },
      (saved) => _applyItems(
        (latest ?? items)
            .map((item) => item.id == saved.id ? saved : item)
            .toList(),
      ),
    );
  }

  bool _sameEditable(
    PackingItem item,
    String name,
    int quantity,
    String memo,
  ) => item.name == name && item.quantity == quantity && item.memo == memo;

  Future<void> deleteItem(int itemId) => _write<void>(() async {
    if (_uncertainDeletes.contains(itemId)) {
      final latest = await session.listItems(trip.id);
      if (!_active || deleted) throw const TripAccessException();
      if (!latest.any((item) => item.id == itemId)) {
        _applyItems(latest);
        _uncertainDeletes.remove(itemId);
        return;
      }
    }
    try {
      await session.repository.deleteItem(session.ownerId, trip.id, itemId);
      _uncertainDeletes.remove(itemId);
    } on StorageFailure catch (failure) {
      if (failure.resultUncertain ||
          failure.cause == StorageFailureCause.resultUnknown) {
        _uncertainDeletes.add(itemId);
      }
      rethrow;
    }
  }, (_) => _applyItems(items.where((item) => item.id != itemId).toList()));

  Future<void> rename(String name) async {
    session.ensureActive();
    if (!_active || deleted) throw const TripAccessException();
    if (!hasLoaded) throw const RegistrationException('준비물 목록을 먼저 불러와주세요.');
    ++_generation;
    loading = false;
    try {
      final saved = await session.renameTrip(trip.id, name);
      if (!_active) return;
      trip = saved;
      loadError = null;
      saveError = null;
    } finally {
      if (_active) {
        trip = session.trips.where((t) => t.id == trip.id).firstOrNull ?? trip;
        notifyListeners();
      }
    }
  }

  Future<void> deleteTrip() => _write<void>(
    () async {
      if (_uncertainTripDelete) {
        final latest = await session.repository.listTrips(session.ownerId);
        session.ensureActive();
        if (!_active || deleted) throw const TripAccessException();
        if (!latest.any((value) => value.id == trip.id)) {
          _uncertainTripDelete = false;
          return;
        }
      }
      try {
        await session.repository.deleteTrip(session.ownerId, trip.id);
        _uncertainTripDelete = false;
      } on StorageFailure catch (failure) {
        if (failure.resultUncertain ||
            failure.cause == StorageFailureCause.resultUnknown) {
          _uncertainTripDelete = true;
        }
        rethrow;
      }
    },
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
