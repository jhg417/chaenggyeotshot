import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../trips/trip_models.dart';
import '../storage/storage_health.dart';
import 'analysis_gateway.dart';
import 'analysis_image.dart';
import 'analysis_models.dart';
import 'analysis_repository.dart';
import 'discovery_models.dart';
import 'discovery_repository.dart';

class AnalysisCoordinator extends ChangeNotifier {
  AnalysisCoordinator({
    required this.ownerId,
    required this.repository,
    required this.gateway,
    required this.images,
    StorageHealth? storageHealth,
    this.timeout = const Duration(seconds: 40),
  }) : storageHealth =
           storageHealth ??
           (images is StoredAnalysisImageSource
               ? images.files.storageHealth
               : null) {
    _ready = _initialize();
    // Keep a failed initializer observable to load/start without an unhandled future.
    unawaited(_ready.catchError((Object _) {}));
  }
  final String ownerId;
  final AnalysisRepository repository;
  final AnalysisGateway gateway;
  final AnalysisImageSource images;
  final Duration timeout;
  final StorageHealth? storageHealth;
  late final Future<void> _ready;
  final _overviews = <(int, ChecklistStage), AnalysisOverview>{};
  final _errors = <(int, ChecklistStage), String>{};
  final _loads = <(int, ChecklistStage), int>{};
  final _discoveries = <int, DiscoveryBatch>{};
  final _discoveryErrors = <int, String>{};
  final _discoveryLoads = <int, int>{};
  // Identity, rather than batch ID, binds an open review to this session.
  final _reviews = Map<DiscoveryReview, int>.identity();
  bool _disposed = false;
  int _generation = 0;
  bool _busy = false;
  bool _writing = false;
  int? _tripId;
  ChecklistStage? _stage;
  AnalysisRequest? _request;
  AnalysisResponse? _response;
  DiscoveryRequest? _discoveryRequest;
  AnalysisResponse? _discoveryResponse;
  bool _discoveryRunning = false;
  bool transmissionAcknowledged = false;
  bool Function()? externalBusy;
  bool get busy => _busy || (externalBusy?.call() ?? false);
  bool get writing => _writing;
  bool get configured => gateway.configured;
  bool get hasUnsavedResult => _response != null || _discoveryResponse != null;
  DepartureDiscoveryRepository? get _discoveryRepository =>
      repository is DepartureDiscoveryRepository
      ? repository as DepartureDiscoveryRepository
      : null;
  bool get discoverySupported => _discoveryRepository != null;
  DiscoveryBatch? discovery(int tripId) => _discoveries[tripId];
  String? discoveryErrorFor(int tripId) => _discoveryErrors[tripId];
  bool discoveringFor(int tripId) =>
      _busy && _discoveryRunning && _tripId == tripId;
  bool canRetryDiscoverySave(int tripId) =>
      !_busy && !_writing && _discoveryResponse != null && _tripId == tripId;
  AnalysisOverview? overview(int tripId, ChecklistStage stage) =>
      _overviews[(tripId, stage)];
  String? errorFor(int tripId, ChecklistStage stage) =>
      _errors[(tripId, stage)];
  bool runningFor(int tripId, ChecklistStage stage) =>
      _busy && !_discoveryRunning && _tripId == tripId && _stage == stage;
  bool canRetrySave(int tripId, ChecklistStage stage) =>
      !_busy && _response != null && _tripId == tripId && _stage == stage;
  bool _current(int generation) => !_disposed && generation == _generation;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _initialize() async {
    await repository.interruptAnalyses(ownerId);
    // A disposed A session must not interrupt requests from a newer A session
    // after a delayed first initialization step (including A → B → A).
    if (_disposed) return;
    await _discoveryRepository?.interruptDiscoveries(ownerId);
  }

  Future<void> load(int tripId, ChecklistStage stage) async {
    final key = (tripId, stage);
    final load = (_loads[key] ?? 0) + 1;
    _loads[key] = load;
    try {
      await _ready;
      if (_disposed) return;
      final result = await repository.getAnalysis(ownerId, tripId, stage);
      if (_disposed || _loads[key] != load) return;
      _overviews[key] = result;
      if (result.latestFailureCode != null &&
          result.latestState != AnalysisRunState.pending &&
          result.latestState != AnalysisRunState.succeeded) {
        _errors.putIfAbsent(
          key,
          () => AnalysisFailure(result.latestFailureCode!).message,
        );
      } else if (result.latestState == AnalysisRunState.interrupted) {
        _errors.putIfAbsent(
          key,
          () => const AnalysisFailure('INTERRUPTED').message,
        );
      }
    } catch (error) {
      if (!_disposed && _loads[key] == load) {
        _errors[key] =
            analysisStorageFailure(error)?.message ??
            '사진 분석 상태를 불러오지 못했어요. 수동 점검은 계속할 수 있어요.';
      }
    }
    if (stage == ChecklistStage.departure) await _loadDiscovery(tripId);
    _notify();
  }

  Future<void> refreshTrip(int tripId) async {
    for (final stage in ChecklistStage.values) {
      await load(tripId, stage);
    }
    final request = _request;
    if (request != null && request.tripId == tripId) {
      final current = overview(tripId, request.stage);
      if (current != null &&
          (current.photoId != request.photo.id ||
              !_sameMappings(current.mappings, request.mappings))) {
        await cancelForTrip(tripId);
      }
    }
    final discoveryRequest = _discoveryRequest;
    if (discoveryRequest != null &&
        discoveryRequest.tripId == tripId &&
        overview(tripId, ChecklistStage.departure)?.photoId !=
            discoveryRequest.photo.id) {
      await cancelForTrip(tripId);
    }
    final invalidReviews = _reviews.keys
        .where(
          (review) =>
              review.batch.request.tripId == tripId &&
              overview(tripId, ChecklistStage.departure)?.photoId !=
                  review.batch.request.photo.id,
        )
        .toList();
    for (final review in invalidReviews) {
      _reviews.remove(review);
    }
  }

  bool _sameMappings(
    List<AnalysisMapping> current,
    List<AnalysisMapping> expected,
  ) {
    final selected = current.where((m) => m.kind != null).toList();
    return selected.length == expected.length &&
        List.generate(
          selected.length,
          (i) =>
              selected[i].itemId == expected[i].itemId &&
              selected[i].kind == expected[i].kind &&
              selected[i].revision == expected[i].revision,
        ).every((value) => value);
  }

  Future<bool> start(int tripId, ChecklistStage stage) async {
    if (_disposed || busy || _writing || hasUnsavedResult) return false;
    final clock = Stopwatch()..start();
    _trace('request_begin', clock);
    final key = (tripId, stage);
    if (!configured) {
      _errors[key] = const AnalysisFailure('AI_NOT_CONFIGURED').message;
      _notify();
      return false;
    }
    final generation = ++_generation;
    _reviews.clear();
    _discoveryRunning = false;
    _tripId = tripId;
    _stage = stage;
    _busy = true;
    _errors.remove(key);
    _notify();
    AnalysisRequest? request;
    try {
      await _ready;
      if (!_current(generation)) return false;
      final random = Random.secure();
      final token = List.generate(
        24,
        (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      storageHealth?.ensureAvailable();
      request = await repository.beginAnalysis(ownerId, tripId, stage, token);
      if (!_current(generation)) {
        await _finish(request, AnalysisRunState.cancelled);
        return false;
      }
      _request = request;
      _trace('image_prepare_begin', clock);
      final image = await images.prepare(request.photo);
      _trace('image_prepare_end', clock);
      if (!_current(generation)) return false;
      storageHealth?.ensureAvailable();
      final response = await gateway
          .analyze(
            AnalysisInput(ownerId: ownerId, kinds: request.kinds, image: image),
          )
          .timeout(timeout);
      if (!_current(generation)) return false;
      _response = response;
      storageHealth?.ensureAvailable();
      await repository.publishAnalysis(
        request,
        response,
        isCurrent: () => _current(generation),
      );
      if (!_current(generation)) return false;
      _response = null;
      _request = null;
      await load(tripId, stage);
      return true;
    } catch (error) {
      if (!_current(generation)) return false;
      _trace(
        error is TimeoutException ? 'app_wait_timeout' : 'request_failed',
        clock,
      );
      if (_response != null &&
          (error is! AnalysisFailure ||
              analysisStorageFailure(error) != null)) {
        _errors[key] =
            analysisStorageFailure(error)?.message ??
            const AnalysisFailure('RESULT_SAVE_FAILED').message;
      } else {
        _response = null;
        final failure = error is AnalysisFailure
            ? error
            : AnalysisFailure(
                error is TimeoutException
                    ? 'ANALYSIS_TIMEOUT'
                    : 'NETWORK_ERROR',
              );
        _errors[key] =
            analysisStorageFailure(error)?.message ?? failure.message;
        if (request != null) {
          await _finish(
            request,
            error is TimeoutException || failure.code == 'NETWORK_ERROR'
                ? AnalysisRunState.interrupted
                : AnalysisRunState.failed,
            failureCode: failure.code,
          );
        }
        _request = null;
      }
      await load(tripId, stage);
      return false;
    } finally {
      _trace('request_end', clock);
      if (_current(generation)) {
        _busy = false;
        _notify();
      } else if (request != null) {
        await _finish(request, AnalysisRunState.cancelled);
      }
    }
  }

  Future<bool> retrySave() async {
    final request = _request;
    final response = _response;
    if (_disposed || _busy || _writing || request == null || response == null) {
      return false;
    }
    final generation = _generation;
    final key = (request.tripId, request.stage);
    _busy = true;
    _notify();
    try {
      storageHealth?.ensureAvailable();
      await repository.publishAnalysis(
        request,
        response,
        isCurrent: () => _current(generation),
      );
      if (!_current(generation)) return false;
      _response = null;
      _request = null;
      _errors.remove(key);
      await load(request.tripId, request.stage);
      return true;
    } catch (error) {
      if (_current(generation)) {
        _errors[key] =
            analysisStorageFailure(error)?.message ??
            (error is AnalysisFailure
                ? error.message
                : const AnalysisFailure('RESULT_SAVE_FAILED').message);
        if (error is AnalysisFailure && analysisStorageFailure(error) == null) {
          _response = null;
          _request = null;
          await _finish(request, AnalysisRunState.discarded);
        }
      }
      return false;
    } finally {
      if (_current(generation)) {
        _busy = false;
        _notify();
      }
    }
  }

  Future<void> _loadDiscovery(int tripId) async {
    final store = _discoveryRepository;
    if (store == null || _disposed) return;
    final generation = _generation;
    final load = (_discoveryLoads[tripId] ?? 0) + 1;
    _discoveryLoads[tripId] = load;
    try {
      await _ready;
      if (!_current(generation)) return;
      final review = await store.getDiscoveryReview(ownerId, tripId);
      if (!_current(generation) || _discoveryLoads[tripId] != load) return;
      if (review == null) {
        _discoveries.remove(tripId);
      } else {
        _discoveries[tripId] = review.batch;
      }
    } on AnalysisFailure catch (error) {
      // A newer pending request temporarily blocks review, retaining the old
      // valid batch until a replacement succeeds.
      if (_current(generation) &&
          _discoveryLoads[tripId] == load &&
          error.code != 'BUSY') {
        _discoveryErrors.putIfAbsent(tripId, () => error.message);
      }
    } catch (_) {
      if (_current(generation) && _discoveryLoads[tripId] == load) {
        _discoveryErrors.putIfAbsent(
          tripId,
          () => '추가 대기 결과를 불러오지 못했어요. 수동 점검은 계속할 수 있어요.',
        );
      }
    }
  }

  Future<bool> startDiscovery(int tripId) async {
    final store = _discoveryRepository;
    if (_disposed ||
        busy ||
        _writing ||
        hasUnsavedResult ||
        store == null ||
        !transmissionAcknowledged) {
      return false;
    }
    if (!configured) {
      _discoveryErrors[tripId] = const AnalysisFailure('AI_NOT_CONFIGURED')
          .message;
      _notify();
      return false;
    }
    final generation = ++_generation;
    _reviews.clear();
    _tripId = tripId;
    _stage = ChecklistStage.departure;
    _discoveryRunning = true;
    _busy = true;
    _discoveryErrors.remove(tripId);
    _notify();
    final clock = Stopwatch()..start();
    _trace('discovery_begin', clock);
    DiscoveryRequest? request;
    try {
      await _ready;
      if (!_current(generation)) return false;
      final random = Random.secure();
      final token = List.generate(
        24,
        (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      storageHealth?.ensureAvailable();
      request = await store.beginDiscovery(ownerId, tripId, token);
      if (!_current(generation)) return false;
      _discoveryRequest = request;
      _trace('image_prepare_begin', clock);
      final image = await images.prepare(request.photo);
      _trace('image_prepare_end', clock);
      if (!_current(generation)) return false;
      storageHealth?.ensureAvailable();
      final response = await gateway
          .analyze(
            AnalysisInput(ownerId: ownerId, kinds: request.kinds, image: image),
          )
          .timeout(timeout);
      if (!_current(generation)) return false;
      response.requireKinds(request.kinds);
      _discoveryResponse = response;
      storageHealth?.ensureAvailable();
      await store.publishDiscovery(
        request,
        response,
        isCurrent: () => _current(generation),
      );
      if (!_current(generation)) return false;
      _discoveryResponse = null;
      _discoveryRequest = null;
      await load(tripId, ChecklistStage.departure);
      return _current(generation);
    } catch (error) {
      if (!_current(generation)) return false;
      _trace(
        error is TimeoutException ? 'app_wait_timeout' : 'discovery_failed',
        clock,
      );
      if (_discoveryResponse != null &&
          (error is! AnalysisFailure ||
              analysisStorageFailure(error) != null)) {
        _discoveryErrors[tripId] =
            analysisStorageFailure(error)?.message ??
            const AnalysisFailure('RESULT_SAVE_FAILED').message;
      } else {
        _discoveryResponse = null;
        final failure = error is AnalysisFailure
            ? error
            : AnalysisFailure(
                error is TimeoutException
                    ? 'ANALYSIS_TIMEOUT'
                    : 'NETWORK_ERROR',
              );
        _discoveryErrors[tripId] =
            analysisStorageFailure(error)?.message ?? failure.message;
        if (request != null) {
          await _finishDiscovery(
            request,
            error is TimeoutException || failure.code == 'NETWORK_ERROR'
                ? DiscoveryState.interrupted
                : DiscoveryState.failed,
            failureCode: failure.code,
          );
        }
        if (!_current(generation)) return false;
        _discoveryRequest = null;
      }
      await load(tripId, ChecklistStage.departure);
      return false;
    } finally {
      _trace('discovery_end', clock);
      if (_current(generation)) {
        _busy = false;
        _discoveryRunning = false;
        _notify();
      } else if (request != null) {
        await _finishDiscovery(request, DiscoveryState.cancelled);
      }
    }
  }

  Future<bool> retryDiscoverySave() async {
    final store = _discoveryRepository;
    final request = _discoveryRequest;
    final response = _discoveryResponse;
    if (_disposed ||
        _busy ||
        _writing ||
        store == null ||
        request == null ||
        response == null) {
      return false;
    }
    final generation = _generation;
    _busy = true;
    _discoveryRunning = true;
    _notify();
    try {
      storageHealth?.ensureAvailable();
      await store.publishDiscovery(
        request,
        response,
        isCurrent: () => _current(generation),
      );
      if (!_current(generation)) return false;
      _discoveryResponse = null;
      _discoveryRequest = null;
      _discoveryErrors.remove(request.tripId);
      await load(request.tripId, ChecklistStage.departure);
      return _current(generation);
    } catch (error) {
      if (_current(generation)) {
        _discoveryErrors[request.tripId] =
            analysisStorageFailure(error)?.message ??
            (error is AnalysisFailure
                ? error.message
                : const AnalysisFailure('RESULT_SAVE_FAILED').message);
        if (error is AnalysisFailure && analysisStorageFailure(error) == null) {
          _discoveryResponse = null;
          _discoveryRequest = null;
          await _finishDiscovery(
            request,
            DiscoveryState.discarded,
            failureCode: error.code,
          );
        }
      }
      return false;
    } finally {
      if (_current(generation)) {
        _busy = false;
        _discoveryRunning = false;
        _notify();
      }
    }
  }

  Future<DiscoveryReview?> prepareDiscovery(int tripId) async {
    final store = _discoveryRepository;
    if (_disposed || _busy || _writing || hasUnsavedResult || store == null) {
      return null;
    }
    // Set the page scope before awaiting storage so page exit also invalidates
    // a preparation whose review object has not yet been returned.
    _tripId = tripId;
    _stage = ChecklistStage.departure;
    final generation = _generation;
    await _ready;
    if (!_current(generation)) return null;
    final review = await store.getDiscoveryReview(ownerId, tripId);
    if (!_current(generation) || _busy || _writing || hasUnsavedResult) {
      return null;
    }
    if (review == null) {
      _discoveries.remove(tripId);
      _notify();
      return null;
    }
    _tripId = tripId;
    _stage = ChecklistStage.departure;
    _discoveries[tripId] = review.batch;
    _reviews.removeWhere((old, _) => old.batch.request.tripId == tripId);
    _reviews[review] = generation;
    _notify();
    return review;
  }

  Future<DiscoveryReceipt> applyDiscovery(
    DiscoveryReview review,
    List<DiscoveryChoice> choices,
  ) async {
    if (_busy || _writing || hasUnsavedResult) {
      throw const AnalysisFailure('BUSY');
    }
    final generation = _reviews[review];
    final store = _discoveryRepository;
    bool isCurrent() =>
        generation != null &&
        _current(generation) &&
        _reviews[review] == generation;
    if (store == null || !isCurrent()) {
      throw const AnalysisFailure('SESSION_CHANGED');
    }
    // Validate synchronously before claiming the short local writing guard.
    discoveryPayloadKey(choices);
    _writing = true;
    _notify();
    try {
      final receipt = await store.applyDiscovery(
        review,
        choices,
        isCurrent: isCurrent,
      );
      if (!isCurrent()) throw const AnalysisFailure('SESSION_CHANGED');
      _discoveryErrors.remove(review.batch.request.tripId);
      await refreshTrip(review.batch.request.tripId);
      if (!isCurrent()) throw const AnalysisFailure('SESSION_CHANGED');
      return receipt;
    } on DiscoveryConflict catch (conflict) {
      if (!isCurrent()) throw const AnalysisFailure('SESSION_CHANGED');
      _reviews.remove(review);
      _reviews[conflict.review] = generation!;
      _discoveries[review.batch.request.tripId] = conflict.review.batch;
      rethrow;
    } finally {
      _writing = false;
      _notify();
    }
  }

  Future<void> _finishDiscovery(
    DiscoveryRequest request,
    DiscoveryState state, {
    String? failureCode,
  }) async {
    try {
      await _discoveryRepository?.finishDiscovery(
        ownerId,
        request.requestId,
        state,
        failureCode: failureCode,
      );
    } catch (_) {
      /* Memory generation guards remain authoritative until reconnect. */
    }
  }

  Future<void> _finish(
    AnalysisRequest request,
    AnalysisRunState state, {
    String? failureCode,
  }) async {
    try {
      await repository.finishAnalysis(
        ownerId,
        request.requestId,
        state,
        failureCode: failureCode,
      );
    } catch (_) {
      /* Memory guards remain authoritative until reconnect. */
    }
  }

  Future<void> cancelForTrip(int tripId, {bool notify = true}) async {
    if (_disposed) return;
    final reviewing = _reviews.keys.any(
      (review) => review.batch.request.tripId == tripId,
    );
    final active = _tripId == tripId && (_busy || hasUnsavedResult);
    final discoveryActive =
        active &&
        (_discoveryRunning ||
            _discoveryRequest != null ||
            _discoveryResponse != null);
    if (!active && !reviewing && _tripId != tripId) return;
    final request = _request;
    final discoveryRequest = _discoveryRequest;
    final stage = _stage;
    ++_generation;
    _reviews.clear();
    _busy = false;
    _response = null;
    _request = null;
    _discoveryRequest = null;
    _discoveryResponse = null;
    if (discoveryActive) {
      _discoveryErrors[tripId] = const AnalysisFailure('CANCELLED').message;
    } else if (stage != null && active) {
      _errors[(tripId, stage)] = const AnalysisFailure('CANCELLED').message;
    }
    _discoveryRunning = false;
    // Route disposal must invalidate immediately without rebuilding ancestors
    // while Flutter is unmounting their subtree.
    if (notify) _notify();
    if (request != null) await _finish(request, AnalysisRunState.cancelled);
    if (discoveryRequest != null) {
      await _finishDiscovery(discoveryRequest, DiscoveryState.cancelled);
    }
    if (notify && stage != null) await load(tripId, stage);
  }

  Future<void> setKind(int tripId, int itemId, AnalysisKind? kind) async {
    if (_disposed || _writing) throw const AnalysisFailure('BUSY');
    _writing = true;
    _notify();
    try {
      await repository.setAnalysisKind(ownerId, tripId, itemId, kind);
      if (_disposed) throw const AnalysisFailure('SESSION_CHANGED');
      await refreshTrip(tripId);
    } finally {
      _writing = false;
      _notify();
    }
  }

  Future<void> setVerdict(
    int tripId,
    ChecklistStage stage,
    AnalysisItemResult expected,
    AnalysisVerdict? verdict,
  ) async {
    if (_disposed ||
        _writing ||
        (_busy && _tripId == tripId && _stage == stage)) {
      throw const AnalysisFailure('BUSY');
    }
    _writing = true;
    _notify();
    try {
      await repository.setAnalysisVerdict(
        ownerId,
        tripId,
        stage,
        expected,
        verdict,
      );
      if (_disposed) throw const AnalysisFailure('SESSION_CHANGED');
      await load(tripId, stage);
    } finally {
      _writing = false;
      _notify();
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    ++_generation;
    final request = _request;
    final discoveryRequest = _discoveryRequest;
    _request = null;
    _response = null;
    _discoveryRequest = null;
    _discoveryResponse = null;
    _reviews.clear();
    _discoveries.clear();
    _discoveryErrors.clear();
    _overviews.clear();
    _errors.clear();
    if (request != null) {
      unawaited(_finish(request, AnalysisRunState.cancelled));
    }
    if (discoveryRequest != null) {
      unawaited(_finishDiscovery(discoveryRequest, DiscoveryState.cancelled));
    }
    super.dispose();
  }
}

// No UID, file path, item names, response body, token or exception text.
void _trace(String stage, Stopwatch clock) {
  if (kDebugMode) {
    debugPrint(
      '[AI_DIAG] coordinator $stage elapsed_ms=${clock.elapsedMilliseconds}',
    );
  }
}
