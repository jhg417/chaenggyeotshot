import 'package:flutter/foundation.dart';

import '../auth/auth_gateway.dart';
import '../storage/storage_failure.dart';
import 'trip_cover_data.dart';
import 'trip_import_models.dart';
import 'trip_import_repository.dart';
import 'trip_models.dart';
import 'trip_repository.dart';

class TripController extends ChangeNotifier {
  TripController({
    required this.ownerId,
    required this.repository,
    this.onTripDeleted,
    this.isSessionCurrent,
  });
  final String ownerId;
  final TripRepository repository;
  final Future<void> Function()? onTripDeleted;
  final bool Function()? isSessionCurrent;
  List<Trip> trips = [];
  bool loading = false;
  bool hasLoaded = false;
  bool get showingLastConfirmed => error != null && hasLoaded;
  bool mutating = false;
  String? error;
  bool _disposed = false;
  int _loadGeneration = 0;
  final _uncertainRenames = <int, Trip>{};
  final _coverRevisions = <int, int>{};
  int coverRevision(int tripId) => _coverRevisions[tripId] ?? 0;
  // Share bytes between the carousel and headers only within this login.
  final _covers = <int, Future<TripCoverData?>>{};

  Future<TripCoverData?>? loadCover(int tripId) {
    final storage = repository;
    if (!active || storage is! SqliteTripRepository) return null;
    final cached = _covers.remove(tripId);
    if (cached != null) return _covers[tripId] = cached;
    if (_covers.length >= 8) _covers.remove(_covers.keys.first);
    final revision = coverRevision(tripId);
    late final Future<TripCoverData?> request;
    request = storage
        .readCover(ownerId, tripId)
        .then(
          (cover) {
            if (!active || revision != coverRevision(tripId)) return null;
            if (!identical(_covers[tripId], request)) return cover;
            if (cover == null) {
              _covers.remove(tripId);
            } else {
              _covers[tripId] = SynchronousFuture<TripCoverData?>(cover);
            }
            return cover;
          },
          onError: (Object error, StackTrace stack) {
            if (identical(_covers[tripId], request)) _covers.remove(tripId);
            Error.throwWithStackTrace(error, stack);
          },
        );
    return _covers[tripId] = request;
  }

  final _uncertainDeletes = <int>{};
  bool get active => !_disposed && isSessionCurrent?.call() != false;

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
      // Keep actionable storage and account failures separate from a retry.
      final message = switch (failure) {
        AuthFailure() => '계정 정보를 확인하고 다시 로그인해 주세요.',
        TripAccessException() => '여행에 접근할 수 없어요. 로그인한 계정을 확인해 주세요.',
        StorageFailure(
          cause: StorageFailureCause.databaseCorrupt ||
              StorageFailureCause.incompatibleData,
        ) =>
          '저장된 여행 정보를 확인해야 해요. 자료 상태를 먼저 확인해 주세요.',
        StorageFailure() => failure.message,
        StateError() => '여행 정보를 다시 불러와 주세요.',
        _ => StorageFailure.classify(failure).message,
      };
      error = hasLoaded && trips.isNotEmpty ? '$message 마지막 확인 상태예요.' : message;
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

  bool get canPlanTrips => repository is TripPlanningRepository;

  Future<Trip> createTrip(String name, {TripPlan plan = const TripPlan()}) {
    final storage = repository;
    return mutate(() {
      if (plan.isEmpty && plan.newCover == null) {
        return storage.createTrip(ownerId, name);
      }
      if (storage is! TripPlanningRepository) {
        throw const RegistrationException('이 저장소에서는 여행 일정을 저장할 수 없어요.');
      }
      return (storage as TripPlanningRepository).createPlannedTrip(
        ownerId,
        name,
        plan,
        isCurrent: () => active,
      );
    }, replaceTrip);
  }

  bool get canImportTrips => repository is TripImportRepository;

  bool get canCopyChecklist => repository is ChecklistCopyRepository;

  Future<Trip> createChecklistCopy({
    required String name,
    required List<({String name, int quantity})> items,
    required String requestKey,
  }) => mutate(() {
    final storage = repository;
    if (storage is! ChecklistCopyRepository) {
      throw const RegistrationException('이 저장소에서는 공유 목록을 복사할 수 없어요.');
    }
    return (storage as ChecklistCopyRepository).createChecklistCopy(
      ownerId,
      name: name,
      items: items,
      requestKey: requestKey,
      isCurrent: () => active,
    );
  }, replaceTrip);

  TripImportRepository get _importRepository {
    ensureActive();
    final storage = repository;
    if (storage is! TripImportRepository) {
      throw const RegistrationException('이 저장소에서 준비물 가져오기를 사용할 수 없어요.');
    }
    return storage as TripImportRepository;
  }

  Future<List<Trip>> listImportTrips() async {
    ensureActive();
    final result = await repository.listTrips(ownerId);
    ensureActive();
    return List.unmodifiable(result);
  }

  Future<TripImportSource> prepareTripImport(int tripId) async {
    final source = await _importRepository.prepareTripImport(ownerId, tripId);
    ensureActive();
    return source;
  }

  void _ensureImportCurrent(
    TripImportRequest request,
    bool Function() isCurrent,
  ) {
    ensureActive();
    if (request.ownerId != ownerId || !isCurrent()) {
      throw const TripAccessException();
    }
  }

  Future<TripImportReceipt> createTripFromImport(
    TripImportRequest request, {
    required bool Function() isCurrent,
  }) async {
    _ensureImportCurrent(request, isCurrent);
    return mutate(
      () => _importRepository.createTripFromImport(
        request,
        isCurrent: () => active && isCurrent(),
      ),
      (receipt) {
        _ensureImportCurrent(request, isCurrent);
        final trip = receipt.trip;
        if (trip != null) replaceTrip(trip);
      },
    );
  }

  Future<TripImportReceipt?> findTripImport(
    TripImportRequest request, {
    required bool Function() isCurrent,
  }) async {
    _ensureImportCurrent(request, isCurrent);
    if (mutating) throw const RegistrationException('저장 결과를 확인하고 있어요.');
    final generation = _loadGeneration;
    final receipt = await _importRepository.findTripImport(
      request,
      isCurrent: () => active && isCurrent(),
    );
    _ensureImportCurrent(request, isCurrent);
    final trip = receipt?.trip;
    if (trip != null && generation == _loadGeneration) replaceTrip(trip);
    return receipt;
  }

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

  Future<Trip> renameTrip(int tripId, String name, {TripPlan? plan}) => mutate(
    () async {
      final desired = name.trim();
      final pending = _uncertainRenames[tripId];
      var expected = pending ?? trips.where((t) => t.id == tripId).firstOrNull;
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
          // A gallery-to-gallery change can have identical metadata. Repeat the
          // atomic replacement on retry instead of inferring success from the name.
          final coverWrite =
              plan?.newCover != null || plan?.removeCover == true;
          if (!coverWrite &&
              current.name == desired &&
              (plan == null || current.plan == plan)) {
            _uncertainRenames.remove(tripId);
            return current;
          }
          if ((current.name != pending.name ||
                  (plan != null && current.plan != pending.plan)) &&
              !(coverWrite &&
                  current.name == desired &&
                  current.plan == plan)) {
            replaceTrip(current);
            _uncertainRenames[tripId] = current;
            throw RegistrationException(
              plan == null
                  ? '현재 저장된 여행 이름은 ‘${current.name}’이에요. 입력은 유지했어요. 내용을 확인한 뒤 다시 저장해주세요.'
                  : '현재 저장된 여행 정보가 변경됐어요. 입력은 유지했어요. 내용을 확인한 뒤 다시 저장해주세요.',
            );
          }
        }
        expected = current;
      }
      try {
        final storage = repository;
        if (plan != null && storage is! TripPlanningRepository) {
          throw const RegistrationException('이 저장소에서는 여행 일정을 저장할 수 없어요.');
        }
        final saved = plan != null && storage is TripPlanningRepository
            ? await (storage as TripPlanningRepository).updatePlannedTrip(
                ownerId,
                tripId,
                desired,
                plan,
                isCurrent: () => active,
              )
            : await storage.updateTrip(ownerId, tripId, desired);
        _uncertainRenames.remove(tripId);
        return saved;
      } on StorageFailure catch (failure) {
        if (failure.resultUncertain ||
            failure.cause == StorageFailureCause.resultUnknown) {
          _uncertainRenames[tripId] = expected;
        }
        rethrow;
      }
    },
    (saved) {
      if (plan?.newCover != null || plan?.removeCover == true) {
        _coverRevisions[tripId] = coverRevision(tripId) + 1;
        _covers.remove(tripId);
        if (plan?.newCover case final cover?) {
          if (_covers.length >= 8) _covers.remove(_covers.keys.first);
          // The edit committed these exact bytes. Let the card and its
          // backdrop reuse the decoded preview as the editor closes.
          _covers[tripId] = SynchronousFuture(
            TripCoverData(cover.bytes, credit: cover.credit),
          );
        }
      }
      replaceTrip(saved);
    },
  );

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
      (_) {
        _covers.remove(tripId);
        trips = List.unmodifiable(trips.where((trip) => trip.id != tripId));
      },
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
    String memo, {
    bool rejectDuplicate = false,
  }) => mutate(
    () async {
      if (rejectDuplicate) {
        final existing = await listItems(tripId);
        if (existing.any(
          (item) => item.name.trim().toLowerCase() == name.trim().toLowerCase(),
        )) {
          throw const RegistrationException('같은 이름의 준비물이 이미 목록에 있어요.');
        }
      }
      return repository.addItem(ownerId, tripId, name, quantity, memo);
    },
    (_) {
      final trip = trips.where((trip) => trip.id == tripId).firstOrNull;
      if (trip != null) {
        replaceTrip(
          Trip(
            id: trip.id,
            name: trip.name,
            plan: trip.plan,
            coverCredit: trip.coverCredit,
            itemCount: trip.itemCount + 1,
            completedCount: trip.completedCount,
            departureItemCount: trip.departureItemCount + 1,
            returnItemCount: trip.returnItemCount + 1,
            returnCompletedCount: trip.returnCompletedCount,
          ),
        );
      }
    },
  );

  void ensureActive() {
    if (!active) throw const TripAccessException();
  }

  @override
  void dispose() {
    _disposed = true;
    _covers.clear();
    super.dispose();
  }
}
