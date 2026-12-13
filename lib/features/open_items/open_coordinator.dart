part of '../bundles/bundle_coordinator.dart';

/// Free-item requests share the existing photo editor, busy lock, session
/// generation and unsaved-response boundary. They never change direct checks.
extension OpenBundleActions on BundleCoordinator {
  bool get openEnabled =>
      repository is OpenRepository && gateway is OpenAnalysisGateway;
  OpenRepository get _openRepository => repository as OpenRepository;
  OpenOverview? openOverview(int trip, ChecklistStage stage) =>
      _openOverviews[(trip, stage)];

  Future<bool> startOpen(
    int trip,
    ChecklistStage stage,
    BundlePurpose purpose, {
    List<int>? itemIds,
    OpenOverview? expected,
  }) async {
    if (!openEnabled ||
        _disposed ||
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
    _showActivity(trip, stage, AnalysisStep.preparing);
    _openReviews.clear();
    _emit();
    OpenRequest? request;
    VoidPhotoLease? release;
    try {
      await _ready;
      if (!current(generation)) return false;
      storageHealth?.ensureAvailable();
      request = await _openRepository.beginOpenAnalysis(
        ownerId,
        trip,
        stage,
        newPhotoToken(),
        purpose,
        itemIds: itemIds,
        expectedProfiles: expected?.profiles,
        expectedPhotoContextKey: expected?.set.contextKey,
      );
      if (!current(generation)) return false;
      _openRequest = request;
      release = photos.files.pinIds(request.set.photos.map((p) => p.id));
      final prepared = <Uint8List>[];
      for (final photo in request.set.photos) {
        prepared.add(await images.prepare(photo));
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
      final response = await (gateway as OpenAnalysisGateway)
          .analyzeOpen(
            ownerId: ownerId,
            purpose: purpose,
            subjects: request.subjects,
            images: prepared,
          )
          .timeout(timeout);
      prepared.clear();
      if (!current(generation)) return false;
      response.requireInput(request.set.slots, request.subjects);
      _openResponse = response;
      _showActivity(
        trip,
        stage,
        AnalysisStep.saving,
        request.set.photos.map((p) => p.id),
      );
      _emit();
      storageHealth?.ensureAvailable();
      await _openRepository.publishOpenAnalysis(
        request,
        response,
        isCurrent: () => current(generation),
      );
      if (!current(generation)) return false;
      _openResponse = null;
      _openRequest = null;
      await load(trip, stage);
      return current(generation);
    } catch (e) {
      if (!current(generation)) return false;
      _activity = null;
      phase = '';
      _emit();
      if (_openResponse != null &&
          (e is! AnalysisFailure || analysisStorageFailure(e) != null)) {
        error =
            analysisStorageFailure(e)?.message ??
            const AnalysisFailure('RESULT_SAVE_FAILED').message;
      } else {
        _openResponse = null;
        _openRequest = null;
        final failure = e is AnalysisFailure
            ? e
            : AnalysisFailure(
                e is TimeoutException ? 'ANALYSIS_TIMEOUT' : 'NETWORK_ERROR',
              );
        error = analysisStorageFailure(e)?.message ?? failure.message;
        if (request != null) {
          await _finishOpen(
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
        await _finishOpen(request, AnalysisRunState.cancelled);
      }
    }
  }

  Future<void> _finishOpen(
    OpenRequest request,
    AnalysisRunState state, [
    String? code,
  ]) async {
    try {
      await _openRepository.finishOpenAnalysis(
        ownerId,
        request.requestId,
        state,
        failureCode: code,
      );
    } catch (_) {}
  }

  bool hasUnsavedOpenResultFor(int trip, ChecklistStage stage) =>
      _openResponse != null &&
      _openRequest?.tripId == trip &&
      _openRequest?.stage == stage;

  BundlePurpose? unsavedOpenPurposeFor(int trip, ChecklistStage stage) =>
      hasUnsavedOpenResultFor(trip, stage) ? _openRequest?.purpose : null;

  Future<bool> retryOpenSave() async {
    final request = _openRequest, response = _openResponse;
    if (request == null || response == null || busy || _disposed) return false;
    final generation = _generation;
    _busy = true;
    _showActivity(
      request.tripId,
      request.stage,
      AnalysisStep.saving,
      request.set.photos.map((p) => p.id),
    );
    _emit();
    try {
      storageHealth?.ensureAvailable();
      await _openRepository.publishOpenAnalysis(
        request,
        response,
        isCurrent: () => current(generation),
      );
      if (!current(generation)) return false;
      _openRequest = null;
      _openResponse = null;
      error = null;
      await load(request.tripId, request.stage);
      return current(generation);
    } catch (e) {
      if (current(generation)) {
        error =
            analysisStorageFailure(e)?.message ??
            (e is AnalysisFailure
                ? e.message
                : const AnalysisFailure('RESULT_SAVE_FAILED').message);
        if (e is AnalysisFailure && analysisStorageFailure(e) == null) {
          _openRequest = null;
          _openResponse = null;
          await _finishOpen(request, AnalysisRunState.discarded);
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

  Future<OpenReview?> prepareOpenDiscovery(int trip) async {
    if (_disposed || busy || hasUnsavedResult) return null;
    final generation = _generation;
    _trip = trip;
    final review = await _openRepository.getOpenDiscoveryReview(ownerId, trip);
    if (!current(generation)) return null;
    if (review != null) _openReviews[review] = generation;
    return review;
  }

  Future<OpenReceipt> applyOpenDiscovery(
    OpenReview review,
    List<OpenChoice> choices,
  ) async {
    final generation = _openReviews[review];
    bool valid() =>
        generation != null &&
        current(generation) &&
        _openReviews[review] == generation;
    if (!valid()) throw const AnalysisFailure('SESSION_CHANGED');
    if (busy || hasUnsavedResult) throw const AnalysisFailure('BUSY');
    storageHealth?.ensureAvailable();
    writing = true;
    _emit();
    try {
      final receipt = await _openRepository.applyOpenDiscovery(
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

  Future<void> saveOpenProfile(
    int trip,
    int itemId,
    String name, {
    String hint = '',
  }) async {
    if (_disposed ||
        busy ||
        hasUnsavedResult ||
        draft != null ||
        legacy?.busy == true ||
        legacy?.writing == true) {
      throw const AnalysisFailure('BUSY');
    }
    final generation = _generation;
    _trip = trip;
    storageHealth?.ensureAvailable();
    writing = true;
    _emit();
    try {
      await _openRepository.saveOpenProfile(
        ownerId,
        trip,
        itemId,
        name,
        hint: hint,
        isCurrent: () => current(generation),
      );
      if (!current(generation)) throw const AnalysisFailure('SESSION_CHANGED');
      await refreshTrip(trip);
    } finally {
      writing = false;
      _emit();
    }
  }

  Future<void> setOpenVerdict(
    int trip,
    ChecklistStage stage,
    OpenResult expected,
    AnalysisVerdict? verdict,
  ) async {
    if (_disposed || busy || hasUnsavedResult) {
      throw const AnalysisFailure('BUSY');
    }
    final generation = _generation;
    _trip = trip;
    storageHealth?.ensureAvailable();
    writing = true;
    _emit();
    try {
      await _openRepository.setOpenVerdict(
        ownerId,
        trip,
        stage,
        expected,
        verdict,
        isCurrent: () => current(generation),
      );
      if (current(generation)) await load(trip, stage);
    } finally {
      writing = false;
      _emit();
    }
  }
}
