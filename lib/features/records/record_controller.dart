import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../storage/storage_failure.dart';
import '../trips/trip_controller.dart';
import '../trips/trip_models.dart';
import '../trips/trip_repository.dart';
import '../photos/photo_file_store.dart';
import 'inspection_record.dart';
import 'record_evidence_coordinator.dart';
import 'record_evidence_models.dart';

class RecordSaveAttempt {
  RecordSaveAttempt({
    required this.session,
    required this.tripId,
    required this.stage,
    this.evidence,
  }) : requestKey = base64UrlEncode(
         List.generate(24, (_) => Random.secure().nextInt(256)),
       );
  final TripController session;
  final int tripId;
  final ChecklistStage stage;
  final String requestKey;
  final RecordEvidenceCoordinator? evidence;
  RecordEvidenceDraft? draft;
  String? _photoToken;
  final _bundlePhotoTokens = <int, String>{};
  Set<int> _failedPositions = {};
  Set<int> get failedPhotoPositions => Set.unmodifiable(_failedPositions);
  bool _disposed = false;
  int _generation = 0;
  bool get _active =>
      !_disposed && session.active && (evidence?.active ?? true);
  void _ensureCurrent(int generation) {
    if (!_active || generation != _generation) {
      throw const RecordEvidenceSessionChanged();
    }
  }

  Future<RecordEvidenceDraft?> prepare() async {
    final service = evidence;
    if (service == null) return null;
    final generation = _generation;
    _ensureCurrent(generation);
    final receipt = await service.repository.findInspectionRecordByRequest(
      session.ownerId,
      tripId,
      stage,
      requestKey,
    );
    _ensureCurrent(generation);
    if (receipt != null) return draft;
    final prepared = await service.repository.prepareRecordEvidence(
      session.ownerId,
      tripId,
      stage,
    );
    _ensureCurrent(generation);
    draft = prepared;
    return prepared;
  }

  Future<RecordEvidenceDraft?> refresh() async {
    ++_generation;
    draft = null;
    _releasePhoto();
    return prepare();
  }

  Future<InspectionRecordDetail> save({bool omitPhoto = false}) =>
      _save(omitPhoto);

  Future<InspectionRecordDetail> _save(bool omitPhoto) => session.mutate(
    () async {
      final generation = _generation;
      _ensureCurrent(generation);
      final service = evidence;
      if (service == null) {
        return session.repository.saveInspectionRecord(
          session.ownerId,
          tripId,
          stage,
          requestKey,
        );
      }
      // Lookup always precedes fresh preparation, including explicit omission.
      final receipt = await service.repository.findInspectionRecordByRequest(
        session.ownerId,
        tripId,
        stage,
        requestKey,
      );
      _ensureCurrent(generation);
      if (receipt != null) {
        _releasePhoto();
        return receipt;
      }
      if (draft == null) await prepare();
      _ensureCurrent(generation);
      final prepared = draft!;
      final bundle = prepared.evidence.bundle;
      final omitted = omitPhoto ? Set<int>.from(_failedPositions) : <int>{};
      if (bundle != null) {
        if (omitPhoto && omitted.isEmpty && bundle.photos.isNotEmpty) {
          throw const RegistrationException('제외할 문제 사진을 먼저 확인해주세요.');
        }
        for (var position = 0; position < bundle.photos.length; position++) {
          if (omitted.contains(position) ||
              _bundlePhotoTokens.containsKey(position)) {
            continue;
          }
          final token = newPhotoToken();
          _bundlePhotoTokens[position] = token;
          service.files.protect(token);
        }
      }
      if (!omitPhoto && prepared.photo != null && _photoToken == null) {
        _photoToken = newPhotoToken();
        service.files.protect(_photoToken!);
      }
      late final InspectionRecordDetail result;
      try {
        result = await service.save(
          prepared,
          requestKey,
          photoToken: _photoToken,
          omitPhoto: omitPhoto,
          photoTokens: {
            for (final entry in _bundlePhotoTokens.entries)
              if (!omitted.contains(entry.key)) entry.key: entry.value,
          },
          omittedPositions: omitted,
          isCurrent: () => _active && generation == _generation,
        );
      } on RecordBundleCopyFailure catch (failure) {
        _failedPositions = {...omitted, ...failure.failedPositions};
        rethrow;
      }
      _ensureCurrent(generation);
      _releasePhoto();
      unawaited(service.cleanup());
      return result;
    },
    (_) {},
  );

  void _releasePhoto() {
    for (final token in _bundlePhotoTokens.values) {
      evidence?.files.release(token);
    }
    _bundlePhotoTokens.clear();
    _failedPositions = {};
    final token = _photoToken;
    _photoToken = null;
    if (token != null) evidence?.files.release(token);
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    ++_generation;
    draft = null;
    _releasePhoto();
    final service = evidence;
    if (service != null) unawaited(service.cleanup());
  }
}

class RecordController extends ChangeNotifier {
  RecordController({required this.session, this.tripId, this.evidence});
  final TripController session;
  final RecordEvidenceCoordinator? evidence;
  int? tripId;
  ChecklistStage? stage;
  List<InspectionRecordSummary> records = [];
  RecordCursor? nextCursor;
  bool loading = false, loadingMore = false;
  bool hasLoaded = false;
  bool get showingLastConfirmed => error != null && hasLoaded;
  String? error;
  bool _disposed = false;
  int _generation = 0;
  bool get _active =>
      !_disposed && session.active && (evidence?.active ?? true);
  Future<void> changeStage(ChecklistStage? selected) async {
    if (!_active || session.mutating || stage == selected) return;
    stage = selected;
    await _reloadFilter();
  }

  Future<void> changeTrip(int? selected) async {
    if (!_active || session.mutating || tripId == selected) return;
    tripId = selected;
    await _reloadFilter();
  }

  Future<void> _reloadFilter() async {
    // Keep verified rows that still match while the new page is being read.
    records = List.unmodifiable(
      records.where(
        (record) =>
            (tripId == null || record.sourceTripId == tripId) &&
            (stage == null || record.stage == stage),
      ),
    );
    hasLoaded = records.isNotEmpty;
    nextCursor = null;
    await load();
  }

  Future<void> load() => _read(false);
  Future<void> loadMore() => _read(true);
  Future<void> _read(bool more) async {
    if (!_active ||
        session.mutating ||
        (more && (loading || loadingMore || nextCursor == null))) {
      return;
    }
    final generation = ++_generation;
    final cursor = more ? nextCursor : null;
    loading = !more;
    loadingMore = more;
    error = null;
    notifyListeners();
    try {
      final page = await session.repository.listInspectionRecords(
        session.ownerId,
        tripId: tripId,
        stage: stage,
        cursor: cursor,
      );
      if (!_active || generation != _generation) return;
      records = List.unmodifiable(
        more ? [...records, ...page.records] : page.records,
      );
      nextCursor = page.nextCursor;
      hasLoaded = true;
    } catch (failure) {
      if (_active && generation == _generation) {
        error =
            '${StorageFailure.classify(failure).message}${hasLoaded ? ' 마지막 확인 상태예요.' : ' 기록 목록을 확인하지 못했어요.'}';
      }
    } finally {
      if (_active && generation == _generation) {
        loading = false;
        loadingMore = false;
        notifyListeners();
      }
    }
  }

  void removeCommitted(int recordId) {
    if (!_active) return;
    ++_generation;
    loading = false;
    loadingMore = false;
    records = List.unmodifiable(
      records.where((record) => record.id != recordId),
    );
    error = null;
    notifyListeners();
  }

  Future<void> delete(int recordId) async {
    if (!_active) throw const TripAccessException();
    ++_generation;
    loading = false;
    loadingMore = false;
    await session.mutate(
      () =>
          evidence?.delete(
            session.ownerId,
            recordId,
            isCurrent: () => _active,
          ) ??
          session.repository.deleteInspectionRecord(session.ownerId, recordId),
      (_) {
        if (!_active) return;
        records = List.unmodifiable(
          records.where((record) => record.id != recordId),
        );
        error = null;
        notifyListeners();
      },
    );
  }

  @override
  void dispose() {
    _disposed = true;
    ++_generation;
    super.dispose();
  }
}

class RecordDetailController extends ChangeNotifier {
  RecordDetailController({
    required this.session,
    required this.recordId,
    this.evidence,
  });
  final TripController session;
  final RecordEvidenceCoordinator? evidence;
  final int recordId;
  InspectionRecordDetail? record;
  bool loading = false, deleted = false;
  String? error;
  bool _disposed = false;
  int _generation = 0;
  bool get _active =>
      !_disposed && session.active && (evidence?.active ?? true);
  Future<void> load() async {
    if (!_active || deleted || session.mutating) return;
    final generation = ++_generation;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final result = await session.repository.getInspectionRecord(
        session.ownerId,
        recordId,
      );
      if (!_active || generation != _generation || deleted) return;
      record = result;
    } catch (failure) {
      if (_active && generation == _generation) {
        error =
            '${StorageFailure.classify(failure).message}${record != null ? ' 마지막 확인 상태예요.' : ' 기록을 확인하지 못했어요.'}';
      }
    } finally {
      if (_active && generation == _generation) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> delete() async {
    if (!_active || deleted) throw const TripAccessException();
    ++_generation;
    loading = false;
    await session.mutate(
      () =>
          evidence?.delete(
            session.ownerId,
            recordId,
            isCurrent: () => _active,
          ) ??
          session.repository.deleteInspectionRecord(session.ownerId, recordId),
      (_) {
        if (!_active) return;
        deleted = true;
        record = null;
        error = null;
        notifyListeners();
      },
    );
  }

  @override
  void dispose() {
    _disposed = true;
    ++_generation;
    super.dispose();
  }
}
