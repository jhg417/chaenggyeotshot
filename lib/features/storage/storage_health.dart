import 'dart:async';

import 'package:flutter/foundation.dart';

import 'storage_failure.dart';
import 'storage_marker.dart';

class StorageHealth extends ChangeNotifier {
  StorageHealth({StorageMarkerStore? markerStore})
    : markerStore = markerStore ?? MemoryStorageMarkerStore();
  final StorageMarkerStore markerStore;
  StorageMarker _marker = const StorageMarker();
  bool _markerJobRunning = false;
  final _markerJobs = <void Function()>[];
  bool _loaded = false,
      _checking = false,
      _ready = false,
      _confirmed = false,
      _committedInGeneration = false;
  StorageFailure? _failure;
  int _active = 0, _generation = 0;
  Completer<void>? _idle;
  StorageFailure? get failure => _failure;
  bool get isPaused => _failure != null;
  bool get isChecking => _checking;
  bool get readyToResume => _ready;
  bool get confirmedSavePaused => _confirmed;
  bool get canWrite => !isPaused && !_checking;
  bool get canCleanup => canWrite;
  int get generation => _generation;
  int get activeOperations => _active;
  StorageMarker get marker => _marker;
  Future<T> _locked<T>(Future<T> Function() action) {
    final completed = Completer<T>();
    final caller = Zone.current;
    Future<void> execute() async {
      try {
        completed.complete(await action());
      } catch (error, stack) {
        completed.completeError(error, stack);
      } finally {
        _markerJobRunning = false;
        if (_markerJobs.isNotEmpty) _markerJobs.removeAt(0)();
      }
    }

    void start() {
      _markerJobRunning = true;
      // No asynchronous tail from another caller/error zone is retained.
      caller.run(() {
        unawaited(execute());
      });
    }

    if (_markerJobRunning) {
      _markerJobs.add(start);
    } else {
      start();
    }
    return completed.future;
  }

  Future<void> load() => _locked(() async {
    if (_loaded) return;
    try {
      _marker = await markerStore.read() ?? const StorageMarker();
      if (_marker.checkRequired) {
        _failure = StorageFailure(
          _marker.cause ?? StorageFailureCause.resultUnknown,
        );
      }
      _loaded = true;
    } catch (e) {
      _loaded = true;
      _failure = StorageFailure.classify(e);
      // An unreadable marker is evidence of prior storage, never first install.
      _marker = StorageMarker(
        expectExisting: true,
        checkRequired: true,
        cause: _failure!.cause,
      );
      notifyListeners();
      throw _failure!;
    }
  });
  void ensureAvailable() {
    if (!canWrite) {
      throw _failure ?? const StorageFailure(StorageFailureCause.resultUnknown);
    }
  }

  Future<void> configureDatabase({required bool exists}) => _locked(() async {
    _marker = StorageMarker(
      expectExisting: _marker.expectExisting || exists,
      initialized: _marker.initialized,
      checkRequired: _marker.checkRequired,
      cause: _marker.cause,
    );
  });
  Future<void> markInitialized() => _locked(() async {
    _marker = StorageMarker(
      expectExisting: true,
      initialized: true,
      checkRequired: _marker.checkRequired,
      cause: _marker.cause,
    );
  });
  Future<T> run<T>(
    Future<T> Function() work, {
    bool write = false,
    bool Function(Object)? isBenign,
  }) async {
    await load();
    await _locked(() async {
      ensureAvailable();
      try {
        if (_active == 0) {
          _marker = StorageMarker(
            expectExisting: _marker.expectExisting,
            initialized: _marker.initialized,
            checkRequired: true,
          );
          await markerStore.write(_marker);
          _generation++;
          _committedInGeneration = false;
          _idle = Completer<void>();
        }
        _active++;
      } catch (e) {
        _failure = StorageFailure.classify(e);
        _ready = false;
        notifyListeners();
        throw _failure!;
      }
    });
    var succeeded = false;
    try {
      final value = await work();
      succeeded = true;
      return value;
    } catch (e) {
      if (isBenign?.call(e) != true) {
        final safe = StorageFailure.classify(e, write: write);
        if (safe.protectsDatabase) await reportFailure(safe);
        throw safe;
      }
      rethrow;
    } finally {
      await _locked(() async {
        if (succeeded && write) _committedInGeneration = true;
        _active--;
        if (_active == 0) {
          if (_failure == null) {
            try {
              final healthy = StorageMarker(
                expectExisting: _marker.expectExisting,
                initialized: _marker.initialized,
              );
              await markerStore.write(healthy);
              _marker = healthy;
            } catch (e) {
              _failure = StorageFailure.classify(e);
              _confirmed = _committedInGeneration;
              notifyListeners();
            }
          }
          _idle?.complete();
          _idle = null;
        }
        // Healthy reads/writes do not change the public protection state.
      });
    }
  }

  Future<void> reportFailure(StorageFailure failure) => _locked(() async {
    if (!failure.protectsDatabase) return;
    final existing = _failure;
    if (existing != null &&
        (existing.cause == StorageFailureCause.databaseCorrupt ||
            existing.cause == StorageFailureCause.incompatibleData)) {
      failure = existing;
    }
    _failure = failure;
    _ready = false;
    _generation++;
    _marker = StorageMarker(
      expectExisting: _marker.expectExisting,
      initialized: _marker.initialized,
      checkRequired: true,
      cause: failure.cause,
    );
    try {
      await markerStore.write(_marker);
    } catch (_) {
      /* retain preceding interrupted marker */
    }
    notifyListeners();
  });
  Future<void> recheck(Future<void> Function() check) async {
    await load();
    await _locked(() async {
      _checking = true;
      _ready = false;
      notifyListeners();
    });
    try {
      // Do not hold marker lock while waiting for an existing DB transaction.
      await _idle?.future;
      await _locked(() async {
        _marker = StorageMarker(
          expectExisting: _marker.expectExisting,
          initialized: _marker.initialized,
          checkRequired: true,
          cause: _failure?.cause,
        );
        await markerStore.write(_marker);
        _failure ??= const StorageFailure(StorageFailureCause.resultUnknown);
      });
      final checkedGeneration = await _locked(() async => _generation);
      await check();
      await _locked(() async {
        if (_generation != checkedGeneration) {
          throw _failure ??
              const StorageFailure(StorageFailureCause.resultUnknown);
        }
        _ready = true;
        _generation++;
      });
    } catch (e) {
      await reportFailure(StorageFailure.classify(e));
      rethrow;
    } finally {
      await _locked(() async {
        _checking = false;
        notifyListeners();
      });
    }
  }

  Future<void> resume() => _locked(() async {
    if (!_ready || _checking || _active != 0) {
      throw _failure ?? const StorageFailure(StorageFailureCause.resultUnknown);
    }
    final healthy = StorageMarker(
      expectExisting: _marker.expectExisting,
      initialized: _marker.initialized,
    );
    try {
      await markerStore.write(healthy);
    } catch (e) {
      _failure = StorageFailure.classify(e);
      notifyListeners();
      throw _failure!;
    }
    _marker = healthy;
    _failure = null;
    _ready = false;
    _confirmed = false;
    _generation++;
    notifyListeners();
  });
}
