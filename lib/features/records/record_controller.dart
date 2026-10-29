import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../trips/trip_controller.dart';
import '../trips/trip_models.dart';
import '../trips/trip_repository.dart';
import 'inspection_record.dart';

class RecordSaveAttempt {
  RecordSaveAttempt({
    required this.session,
    required this.tripId,
    required this.stage,
  }) : requestKey = base64UrlEncode(
         List.generate(24, (_) => Random.secure().nextInt(256)),
       );
  final TripController session;
  final int tripId;
  final ChecklistStage stage;
  final String requestKey;
  Future<InspectionRecordDetail> save() => session.mutate(
    () => session.repository.saveInspectionRecord(
      session.ownerId,
      tripId,
      stage,
      requestKey,
    ),
    (_) {},
  );
}

class RecordController extends ChangeNotifier {
  RecordController({required this.session, this.tripId});
  final TripController session;
  final int? tripId;
  ChecklistStage? stage;
  List<InspectionRecordSummary> records = [];
  RecordCursor? nextCursor;
  bool loading = false, loadingMore = false;
  String? error;
  bool _disposed = false;
  int _generation = 0;
  bool get _active => !_disposed && session.active;
  Future<void> changeStage(ChecklistStage? selected) async {
    if (!_active || session.mutating || stage == selected) return;
    stage = selected;
    records = [];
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
    } catch (_) {
      if (_active && generation == _generation) {
        error = '기록을 불러오지 못했어요. 다시 시도해주세요.';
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
    nextCursor = null;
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
          session.repository.deleteInspectionRecord(session.ownerId, recordId),
      (_) {
        if (!_active) return;
        records = List.unmodifiable(
          records.where((record) => record.id != recordId),
        );
        nextCursor = null;
        error = null;
        notifyListeners();
      },
    );
    if (_active) unawaited(load());
  }

  @override
  void dispose() {
    _disposed = true;
    ++_generation;
    super.dispose();
  }
}

class RecordDetailController extends ChangeNotifier {
  RecordDetailController({required this.session, required this.recordId});
  final TripController session;
  final int recordId;
  InspectionRecordDetail? record;
  bool loading = false, deleted = false;
  String? error;
  bool _disposed = false;
  int _generation = 0;
  bool get _active => !_disposed && session.active;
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
    } catch (_) {
      if (_active && generation == _generation) {
        error = '기록을 불러오지 못했어요. 다시 시도해주세요.';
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
