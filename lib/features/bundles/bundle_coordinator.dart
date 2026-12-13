import 'dart:async';

import 'package:flutter/foundation.dart';

import '../analysis/analysis_coordinator.dart';
import '../analysis/analysis_gateway.dart';
import '../analysis/analysis_image.dart';
import '../analysis/analysis_models.dart';
import '../analysis/analysis_activity.dart';
import '../analysis/discovery_models.dart';
import '../photos/photo_coordinator.dart';
import '../photos/photo_file_store.dart';
import '../photos/photo_models.dart';
import '../storage/storage_health.dart';
import '../trips/trip_models.dart';
import 'bundle_gateway.dart';
import 'bundle_models.dart';
import 'bundle_repository.dart';
import '../open_items/open_gateway.dart';
import '../open_items/open_models.dart';
import '../open_items/open_repository.dart';

part '../open_items/open_coordinator.dart';

/// Current bundle editing and analysis. Raw AI, aggregate, override and direct
/// checks are separate; no method here changes a completion checkbox.
class BundleCoordinator extends ChangeNotifier {
  BundleCoordinator({
    required this.ownerId,
    required this.repository,
    required this.photos,
    this.gateway,
    this.legacy,
    AnalysisImageSource? images,
    this.isSessionCurrent,
    this.timeout = const Duration(seconds: 40),
  }) : images = images ?? StoredAnalysisImageSource(photos.files) {
    legacy?.externalBusy = () => busy || draft != null || hasUnsavedResult;
    _ready = () async {
      await repository.interruptBundleAnalyses(ownerId);
      if (openEnabled) await _openRepository.interruptOpenAnalyses(ownerId);
    }();
    unawaited(_ready.catchError((Object _) {}));
  }
  final String ownerId;
  final BundleRepository repository;
  final PhotoCoordinator photos;
  final BundleAnalysisGateway? gateway;
  final AnalysisCoordinator? legacy;
  final AnalysisImageSource images;
  final bool Function()? isSessionCurrent;
  final Duration timeout;
  late final Future<void> _ready;
  final _overviews = <(int, ChecklistStage), BundleAnalysisOverview>{};
  final _loads = <(int, ChecklistStage), int>{};
  final _reviews = Map<BundleDiscoveryReview, int>.identity();
  final _openOverviews = <(int, ChecklistStage), OpenOverview>{};
  final _openReviews = Map<OpenReview, int>.identity();
  final _candidateCounts = <int, (String, String?, int)>{};
  int? pendingCandidateCount(int trip) {
    final current = _openOverviews[(trip, ChecklistStage.departure)];
    final cached = _candidateCounts[trip];
    return current != null &&
            cached != null &&
            cached.$1 == current.set.contextKey &&
            cached.$2 == current.discoveryRequestId
        ? cached.$3
        : null;
  }

  OpenRequest? _openRequest;
  OpenAnalysisResponse? _openResponse;
  final _leases = <String, VoidPhotoLease>{};
  final List<String> inputErrors = [];
  PendingPhotoSetRequest? draft;
  String? error;
  String phase = '';
  AnalysisActivity? _activity;
  final _notices = <(int, ChecklistStage), String>{};
  AnalysisActivity? activityFor(int trip, ChecklistStage stage) {
    final value = _activity;
    return current(_generation) &&
            value?.tripId == trip &&
            value?.stage == stage
        ? value
        : null;
  }

  String? noticeFor(int trip, ChecklistStage stage) => _notices[(trip, stage)];
  void _showActivity(
    int trip,
    ChecklistStage stage,
    AnalysisStep step, [
    Iterable<String> ids = const [],
  ]) {
    _notices.remove((trip, stage));
    _activity = AnalysisActivity(
      tripId: trip,
      stage: stage,
      step: step,
      photoIds: ids,
    );
    phase = _activity!.label;
  }

  bool _disposed = false, _busy = false, writing = false;
  int _generation = 0;
  BundleAnalysisRequest? _request;
  BundleAnalysisResponse? _response;
  int? _trip;
  bool transmissionAcknowledged = false;
  StorageHealth? get storageHealth => photos.files.storageHealth;
  bool get busy => _busy || writing;
  int get contextGeneration => _generation;
  bool get configured => gateway?.configured ?? false;
  bool get hasUnsavedResult => _response != null || _openResponse != null;
  BundleAnalysisOverview? overview(int trip, ChecklistStage stage) =>
      _overviews[(trip, stage)];
  bool current(int generation) =>
      !_disposed &&
      generation == _generation &&
      (isSessionCurrent?.call() ?? true);
  void _emit() {
    if (!_disposed) notifyListeners();
  }

  void _pin(String id) =>
      _leases.putIfAbsent(id, () => photos.files.pinIds([id]));
  void _release() {
    for (final release in _leases.values) {
      release();
    }
    _leases.clear();
  }

  Future<void> load(int trip, ChecklistStage stage) async {
    final key = (trip, stage), n = (_loads[(trip, stage)] ?? 0) + 1;
    _loads[key] = n;
    try {
      await _ready;
      if (_disposed) return;
      final value = await repository.getBundleAnalysis(ownerId, trip, stage);
      if (_disposed || _loads[key] != n) return;
      _overviews[key] = value;
      if (openEnabled) {
        final open = await _openRepository.getOpenAnalysis(
          ownerId,
          trip,
          stage,
        );
        if (_disposed || _loads[key] != n) return;
        _openOverviews[key] = open;
        if (stage == ChecklistStage.departure) {
          try {
            final review = await _openRepository.getOpenDiscoveryReview(
              ownerId,
              trip,
            );
            if (_disposed || _loads[key] != n) return;
            if (review == null &&
                (open.discoveryState == AnalysisRunState.pending ||
                    open.latestState == AnalysisRunState.pending)) {
              // Pending review guards are not evidence of an empty result.
              _candidateCounts.remove(trip);
            } else {
              _candidateCounts[trip] = (
                open.set.contextKey,
                open.discoveryRequestId,
                review?.response.candidates.length ?? 0,
              );
            }
          } catch (_) {
            if (!_disposed && _loads[key] == n) _candidateCounts.remove(trip);
          }
        }
      }
    } catch (failure) {
      if (!_disposed) {
        error =
            analysisStorageFailure(failure)?.message ??
            '사진 묶음을 불러오지 못했어요. 직접 점검은 계속할 수 있어요.';
      }
    }
    _emit();
  }

  Future<void> refreshTrip(int trip) async {
    for (final stage in ChecklistStage.values) {
      await load(trip, stage);
    }
    final request = _request;
    if (request != null && request.tripId == trip) {
      final value = overview(trip, request.stage);
      if (value == null ||
          value.set.contextKey != request.set.contextKey ||
          !_sameMappings(value.mappings, request.mappings)) {
        await cancelForTrip(trip);
      }
    }
  }

  bool _sameMappings(List<AnalysisMapping> a, List<AnalysisMapping> b) =>
      a.length == b.length &&
      List.generate(
        a.length,
        (i) =>
            a[i].itemId == b[i].itemId &&
            a[i].kind == b[i].kind &&
            a[i].revision == b[i].revision,
      ).every((v) => v);
  Future<void> _journal(PendingPhotoSetRequest next) async {
    final generation = _generation;
    storageHealth?.ensureAvailable();
    photos.trackBundleJournal(this, ownerId, next.editKey);
    await repository.savePendingPhotoSetRequest(
      next,
      isCurrent: () =>
          current(generation) && photos.bundleEditorCurrent(this, ownerId),
    );
    if (!current(generation)) throw const AnalysisFailure('SESSION_CHANGED');
    draft = next;
    _emit();
  }

  PendingPhotoSetRequest _draftWith(
    List<StagePhoto> members, {
    PendingPhotoSetState state = PendingPhotoSetState.ready,
    String? launch,
  }) {
    final d = draft!;
    return PendingPhotoSetRequest(
      expected: d.expected,
      editKey: d.editKey,
      startedAtUtcMs: d.startedAtUtcMs,
      state: state,
      launchToken: launch,
      photos: members,
    );
  }

  Future<void> edit(
    int trip,
    ChecklistStage stage, {
    PendingPhotoSetRequest? recovered,
  }) async {
    if (_disposed ||
        busy ||
        hasUnsavedResult ||
        legacy?.busy == true ||
        legacy?.writing == true ||
        legacy?.hasUnsavedResult == true ||
        !photos.claimBundleEditor(this, ownerId)) {
      throw const AnalysisFailure('BUSY');
    }
    final generation = ++_generation;
    _trip = trip;
    error = recovered == null ? null : photos.error;
    inputErrors.clear();
    if (recovered != null) inputErrors.addAll(photos.bundleRecoveryErrors);
    try {
      await photos.flushDeferredCancellations();
      final set = await repository.getPhotoSet(ownerId, trip, stage);
      if (!current(generation)) throw const AnalysisFailure('SESSION_CHANGED');
      if (recovered != null &&
          recovered.expected.contextKey != set.contextKey) {
        throw const AnalysisFailure('STALE_CONTEXT');
      }
      final next =
          recovered ??
          PendingPhotoSetRequest(
            expected: set,
            editKey: newPhotoToken(),
            startedAtUtcMs: DateTime.now().millisecondsSinceEpoch,
            state: PendingPhotoSetState.editing,
            photos: set.photos,
          );
      for (final p in next.photos) {
        _pin(p.id);
      }
      await _journal(next);
      photos.bundleRecovery = null;
    } catch (_) {
      _release();
      photos.releaseBundleEditor(this);
      rethrow;
    }
  }

  Future<void> pick(PhotoSource source, {int? replaceIndex}) async {
    final d = draft;
    if (d == null || busy || photos.external) return;
    final remaining = replaceIndex == null ? 3 - d.photos.length : 1;
    if (remaining < 1) {
      error = '사진은 단계마다 최대3장까지 사용할 수 있어요.';
      _emit();
      return;
    }
    final generation = _generation;
    writing = true;
    error = null;
    inputErrors.clear();
    _emit();
    try {
      // Prefix stores only picker source in the safe internal launch token.
      final launch =
          '${source == PhotoSource.camera ? 'ca' : 'ab'}${replaceIndex == null ? 0 : replaceIndex + 1}${newPhotoToken().substring(3)}';
      await _journal(
        _draftWith(
          d.photos,
          state: PendingPhotoSetState.awaitingPicker,
          launch: launch,
        ),
      );
      final selected = await photos.pickBundle(
        this,
        ownerId,
        source,
        remaining,
      );
      if (!current(generation)) return;
      if (selected.length > remaining) {
        error = '남은 칸은 $remaining개예요. 최대3장 안에서 다시 선택해주세요.';
        await _journal(_draftWith(d.photos));
        return;
      }
      final members = List<StagePhoto>.of(d.photos);
      for (var i = 0; i < selected.length; i++) {
        final id = newPhotoToken();
        _pin(id);
        try {
          final info = await photos.files.importPhoto(selected[i], id);
          if (!current(generation)) return;
          final file = photos.files.stagingFile(id);
          var duplicate = false;
          for (final existing in members) {
            if (existing.info.byteLength == info.byteLength &&
                await photos.files.sameBytes(
                  file,
                  photos.files.objectFile(existing.id),
                )) {
              duplicate = true;
              break;
            }
          }
          if (duplicate) {
            await photos.files.discard(id);
            error = '이미 포함된 사진이에요.';
            continue;
          }
          await photos.files.publish(id);
          final time = DateTime.now();
          final photo = StagePhoto(
            id: id,
            ownerId: ownerId,
            tripId: d.tripId,
            stage: d.stage,
            source: source,
            addedAtUtcMs: time.millisecondsSinceEpoch,
            utcOffsetMinutes: time.timeZoneOffset.inMinutes,
            info: info,
          );
          if (replaceIndex != null) {
            members[replaceIndex] = photo;
          } else {
            members.add(photo);
          }
          await _journal(
            _draftWith(
              members,
              state: PendingPhotoSetState.awaitingPicker,
              launch: launch,
            ),
          );
        } catch (e) {
          if (!current(generation)) return;
          inputErrors.add(
            '선택 사진 ${i + 1}: ${analysisStorageFailure(e)?.message ?? (e is PhotoFailure ? e.message : '사진을 준비하지 못했어요.')}',
          );
        }
      }
      if (current(generation)) await _journal(_draftWith(members));
    } catch (e) {
      if (current(generation)) {
        error =
            analysisStorageFailure(e)?.message ??
            (e is PhotoFailure ? e.message : '사진을 가져오지 못했어요. 초안은 유지돼요.');
      }
    } finally {
      if (current(generation)) {
        writing = false;
        _emit();
      }
    }
  }

  void excludeFailedInputs() {
    inputErrors.clear();
    _emit();
  }

  Future<void> remove(int index) async {
    if (draft == null || busy) return;
    final list = List<StagePhoto>.of(draft!.photos)..removeAt(index);
    await _saveDraftEdit(list);
  }

  Future<void> move(int index, int delta) async {
    if (draft == null || busy) return;
    final list = List<StagePhoto>.of(draft!.photos), next = index + delta;
    if (next < 0 || next >= list.length) return;
    final p = list.removeAt(index);
    list.insert(next, p);
    await _saveDraftEdit(list);
  }

  Future<void> _saveDraftEdit(List<StagePhoto> list) async {
    final generation = _generation;
    writing = true;
    error = null;
    _emit();
    try {
      await _journal(_draftWith(list));
    } catch (failure) {
      if (current(generation)) {
        error =
            analysisStorageFailure(failure)?.message ??
            '편집 내용을 저장하지 못했어요. 이전 초안을 유지했으니 다시 시도해주세요.';
      }
    } finally {
      if (current(generation)) {
        writing = false;
        _emit();
      }
    }
  }

  Future<void> confirm() async {
    final d = draft;
    if (d == null || busy || inputErrors.isNotEmpty) return;
    final generation = _generation;
    writing = true;
    error = null;
    _emit();
    try {
      await photos.serializePublication(() async {
        if (!current(generation) ||
            !photos.bundleEditorCurrent(this, ownerId)) {
          throw const AnalysisFailure('SESSION_CHANGED');
        }
        for (final p in d.photos) {
          await photos.files.validateStored(p);
        }
        storageHealth?.ensureAvailable();
        await repository.publishPhotoSet(
          d.expected,
          d.editKey,
          d.photos,
          isCurrent: () =>
              current(generation) && photos.bundleEditorCurrent(this, ownerId),
        );
        if (!current(generation)) return;
        photos.completeBundleJournal(this, d.editKey);
        draft = null;
        photos.releaseBundleEditor(this);
        _release();
      });
      if (!current(generation)) return;
      await legacy?.cancelForTrip(d.tripId);
      await refreshTrip(d.tripId);
    } catch (e) {
      if (current(generation)) {
        error =
            analysisStorageFailure(e)?.message ??
            '사진 묶음을 저장하지 못했어요. 초안과 이전 사진을 유지해요.';
      }
      rethrow;
    } finally {
      if (current(generation)) {
        writing = false;
        _emit();
      }
      await photos.cleanUnused();
    }
  }

  Future<void> cancelEdit({bool notify = true}) async {
    final d = draft;
    ++_generation;
    draft = null;
    writing = false;
    inputErrors.clear();
    photos.releaseBundleEditor(this);
    _release();
    if (notify) _emit();
    if (d != null) {
      await photos.cancelBundleJournal(ownerId, d.editKey);
    } else {
      // A journal may have committed before its acknowledgement failed.
      try {
        await photos.flushDeferredCancellations();
      } catch (_) {}
    }
    await photos.cleanUnused();
  }

  Future<bool> start(
    int trip,
    ChecklistStage stage,
    BundlePurpose purpose,
  ) async {
    if (_disposed ||
        busy ||
        draft != null ||
        hasUnsavedResult ||
        legacy?.busy == true ||
        legacy?.writing == true ||
        legacy?.hasUnsavedResult == true ||
        !transmissionAcknowledged) {
      return false;
    }
    if (!configured) {
      error = const AnalysisFailure('AI_NOT_CONFIGURED').message;
      _emit();
      return false;
    }
    final generation = ++_generation;
    _trip = trip;
    _busy = true;
    error = null;
    _reviews.clear();
    _showActivity(trip, stage, AnalysisStep.preparing);
    _emit();
    BundleAnalysisRequest? request;
    VoidPhotoLease? release;
    try {
      await _ready;
      if (!current(generation)) return false;
      storageHealth?.ensureAvailable();
      request = await repository.beginBundleAnalysis(
        ownerId,
        trip,
        stage,
        newPhotoToken(),
        purpose,
      );
      if (!current(generation)) return false;
      _request = request;
      release = photos.files.pinIds(request.set.photos.map((p) => p.id));
      final prepared = <Uint8List>[];
      for (final p in request.set.photos) {
        prepared.add(await images.prepare(p));
        if (!current(generation)) return false;
      }
      storageHealth?.ensureAvailable();
      _showActivity(
        trip,
        stage,
        AnalysisStep.waiting,
        request.set.photos.map((p) => p.id),
      );
      _emit();
      final result = await gateway!
          .analyzeBundle(
            ownerId: ownerId,
            kinds: request.kinds,
            images: prepared,
          )
          .timeout(timeout);
      prepared.clear();
      if (!current(generation)) return false;
      result.requireInput(request.set.slots, request.kinds);
      _response = result;
      _showActivity(
        trip,
        stage,
        AnalysisStep.saving,
        request.set.photos.map((p) => p.id),
      );
      _emit();
      storageHealth?.ensureAvailable();
      await repository.publishBundleAnalysis(
        request,
        result,
        isCurrent: () => current(generation),
      );
      if (!current(generation)) return false;
      _response = null;
      _request = null;
      await load(trip, stage);
      return current(generation);
    } catch (e) {
      if (!current(generation)) return false;
      _activity = null;
      phase = '';
      _emit();
      if (_response != null &&
          (e is! AnalysisFailure || analysisStorageFailure(e) != null)) {
        error =
            analysisStorageFailure(e)?.message ??
            const AnalysisFailure('RESULT_SAVE_FAILED').message;
      } else {
        _response = null;
        _request = null;
        final failure = e is AnalysisFailure
            ? e
            : AnalysisFailure(
                e is TimeoutException ? 'ANALYSIS_TIMEOUT' : 'NETWORK_ERROR',
              );
        error = analysisStorageFailure(e)?.message ?? failure.message;
        if (request != null) {
          await _finish(
            request,
            e is TimeoutException
                ? AnalysisRunState.interrupted
                : AnalysisRunState.failed,
            failure.code,
          );
        }
      }
      await load(trip, stage);
      return false;
    } finally {
      release?.call();
      if (current(generation)) {
        _busy = false;
        phase = '';
        _activity = null;
        _emit();
      } else if (request != null) {
        await _finish(request, AnalysisRunState.cancelled);
      }
    }
  }

  Future<void> _finish(
    BundleAnalysisRequest r,
    AnalysisRunState state, [
    String? code,
  ]) async {
    try {
      await repository.finishBundleAnalysis(
        ownerId,
        r.requestId,
        state,
        failureCode: code,
      );
    } catch (_) {}
  }

  Future<bool> retrySave() async {
    final r = _request, result = _response;
    if (r == null || result == null || busy || _disposed) return false;
    final generation = _generation;
    _busy = true;
    _showActivity(
      r.tripId,
      r.stage,
      AnalysisStep.saving,
      r.set.photos.map((p) => p.id),
    );
    _emit();
    try {
      storageHealth?.ensureAvailable();
      await repository.publishBundleAnalysis(
        r,
        result,
        isCurrent: () => current(generation),
      );
      if (!current(generation)) return false;
      _response = null;
      _request = null;
      error = null;
      await load(r.tripId, r.stage);
      return current(generation);
    } catch (e) {
      if (current(generation)) {
        error =
            analysisStorageFailure(e)?.message ??
            (e is AnalysisFailure
                ? e.message
                : const AnalysisFailure('RESULT_SAVE_FAILED').message);
        if (e is AnalysisFailure && analysisStorageFailure(e) == null) {
          _response = null;
          _request = null;
          await _finish(r, AnalysisRunState.discarded);
        }
      }
      return false;
    } finally {
      if (current(generation)) {
        _busy = false;
        _activity = null;
        phase = '';
        _emit();
      }
    }
  }

  Future<BundleDiscoveryReview?> prepareDiscovery(int trip) async {
    if (_disposed || busy || hasUnsavedResult) return null;
    final generation = _generation;
    _trip = trip;
    final review = await repository.getBundleDiscoveryReview(ownerId, trip);
    if (!current(generation)) return null;
    if (review != null) _reviews[review] = generation;
    return review;
  }

  Future<DiscoveryReceipt> applyDiscovery(
    BundleDiscoveryReview review,
    List<BundleDiscoveryChoice> choices,
  ) async {
    final generation = _reviews[review];
    bool valid() =>
        generation != null &&
        current(generation) &&
        _reviews[review] == generation;
    if (!valid()) throw const AnalysisFailure('SESSION_CHANGED');
    if (busy) throw const AnalysisFailure('BUSY');
    storageHealth?.ensureAvailable();
    writing = true;
    _emit();
    try {
      final receipt = await repository.applyBundleDiscovery(
        review,
        choices,
        isCurrent: valid,
      );
      if (!valid()) throw const AnalysisFailure('SESSION_CHANGED');
      await refreshTrip(review.request.tripId);
      return receipt;
    } finally {
      writing = false;
      _emit();
    }
  }

  Future<void> setVerdict(
    int trip,
    ChecklistStage stage,
    BundleItemResult result,
    AnalysisVerdict? value,
  ) async {
    if (busy || _disposed) throw const AnalysisFailure('BUSY');
    final generation = _generation;
    storageHealth?.ensureAvailable();
    writing = true;
    _emit();
    try {
      await repository.setBundleVerdict(
        ownerId,
        trip,
        stage,
        result,
        value,
        isCurrent: () => current(generation),
      );
      await load(trip, stage);
    } finally {
      writing = false;
      _emit();
    }
  }

  Future<void> cancelForTrip(int trip, {bool notify = true}) async {
    if (_disposed || _trip != trip) return;
    final r = _request;
    final free = _openRequest;
    final activity = _activity;
    if (activity != null && notify) {
      _notices[(activity.tripId, activity.stage)] = switch (activity.step) {
        AnalysisStep.preparing => '사진 준비를 중단했어요.',
        AnalysisStep.waiting => '결과 기다리기를 중단했어요. 이미 보낸 요청은 계속 처리될 수 있어요.',
        AnalysisStep.saving => '결과 저장 대기를 중단했어요. 저장 여부는 목록에서 확인해주세요.',
      };
    }
    _activity = null;
    final generation = ++_generation;
    _request = null;
    _response = null;
    _busy = false;
    _reviews.clear();
    _openReviews.clear();
    _openRequest = null;
    _openResponse = null;
    phase = '';
    if (draft?.tripId == trip) await cancelEdit(notify: notify);
    if (notify) _emit();
    if (r != null) await _finish(r, AnalysisRunState.cancelled);
    if (free != null) await _finishOpen(free, AnalysisRunState.cancelled);
    if (notify && current(generation) && (r != null || free != null)) {
      await load(trip, free?.stage ?? r!.stage);
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _activity = null;
    _notices.clear();
    ++_generation;
    final r = _request, d = draft;
    final free = _openRequest;
    _request = null;
    _response = null;
    draft = null;
    _reviews.clear();
    _openReviews.clear();
    _openRequest = null;
    _openResponse = null;
    _release();
    photos.releaseBundleEditor(this);
    legacy?.externalBusy = null;
    if (r != null) unawaited(_finish(r, AnalysisRunState.cancelled));
    if (free != null) unawaited(_finishOpen(free, AnalysisRunState.cancelled));
    if (d != null) {
      unawaited(
        photos
            .cancelBundleJournal(ownerId, d.editKey)
            .catchError((Object _) {}),
      );
    }
    super.dispose();
  }
}

BundleAnalysisGateway? bundleGateway(AnalysisGateway gateway) =>
    gateway is BundleAnalysisGateway ? gateway as BundleAnalysisGateway : null;
