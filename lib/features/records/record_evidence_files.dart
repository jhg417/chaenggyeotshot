import 'dart:io';

import 'package:image_picker/image_picker.dart';

import '../photos/photo_file_store.dart';
import '../photos/photo_models.dart';

/// Independent record copies, isolated from current-photo reclamation.
class RecordEvidenceFiles {
  RecordEvidenceFiles(this.source)
    : _copies = source.recordCopies(),
      _state = _states.putIfAbsent(source.storageKey, _RecordFileState.new);
  final PhotoFileStore source;
  final PhotoFileStore _copies;
  final _RecordFileState _state;
  static final _states = <String, _RecordFileState>{};

  File objectFile(String token) => _copies.objectFile(token);
  void protect(String token) {
    objectFile(token); // Reject arbitrary paths before recording a lease.
    _state.active.update(token, (count) => count + 1, ifAbsent: () => 1);
  }

  void release(String token) {
    final count = _state.active[token];
    if (count == null) return;
    if (count == 1) {
      _state.active.remove(token);
    } else {
      _state.active[token] = count - 1;
    }
  }

  /// Shared across UID workspaces, including operations still unwinding logout.
  Future<T> run<T>(Future<T> Function() action) => _state.run(action);

  Future<void> copy(StagePhoto photo, String token) async {
    source.storageHealth?.ensureAvailable();
    protect(token);
    try {
      final destination = _asCopy(photo, token);
      if (await objectFile(token).exists()) {
        await _copies.validateStored(destination);
        return;
      }
      if (await _copies.stagingFile(token).exists()) {
        // A previous publication failure can leave an already flushed copy.
        await _copies.publish(token);
        await _copies.validateStored(destination);
        return;
      }
      await source.withPinnedSource(photo, (original) async {
        final info = await _copies.importPhoto(XFile(original.path), token);
        if (!_sameInfo(info, photo.info)) {
          throw const PhotoFailure('기록 사진이 원본과 달라요. 다시 시도해주세요.');
        }
        await _copies.publish(token);
        await _copies.validateStored(destination);
      });
    } finally {
      release(token);
    }
  }

  Future<String> validatedPath(StagePhoto photo, String token) async {
    await _copies.validateStored(_asCopy(photo, token));
    return objectFile(token).path;
  }

  Future<void> cleanup(Set<String> referenced) =>
      run(() => _copies.cleanup({...referenced, ..._state.active.keys}));

  /// Load references while holding the same gate as record commit/deletion.
  /// A failed query is deliberately propagated before any deletion occurs.
  Future<void> cleanupReferenced(Future<Set<String>> Function() load) =>
      run(() async {
        if (!(source.storageHealth?.canCleanup ?? true)) return;
        final referenced = await load();
        if (!(source.storageHealth?.canCleanup ?? true)) return;
        // An unknown commit can now be safely reconciled against all UID refs.
        for (final tokens in _state.uncertain.values) {
          for (final token in tokens) {
            release(token);
          }
        }
        _state.uncertain.clear();
        await _copies.cleanup({...referenced, ..._state.active.keys});
      });

  void retainUncertain(String requestKey, Iterable<String> tokens) {
    final held = _state.uncertain.putIfAbsent(requestKey, () => <String>{});
    for (final token in tokens) {
      if (held.add(token)) protect(token);
    }
  }

  void resolveUncertain(String requestKey) {
    final held = _state.uncertain.remove(requestKey);
    if (held != null) {
      for (final token in held) {
        release(token);
      }
    }
  }
}

StagePhoto _asCopy(StagePhoto source, String token) => StagePhoto(
  id: token,
  ownerId: source.ownerId,
  tripId: source.tripId,
  stage: source.stage,
  source: source.source,
  addedAtUtcMs: source.addedAtUtcMs,
  utcOffsetMinutes: source.utcOffsetMinutes,
  info: source.info,
);
bool _sameInfo(PhotoImageInfo a, PhotoImageInfo b) =>
    a.mimeType == b.mimeType &&
    a.byteLength == b.byteLength &&
    a.width == b.width &&
    a.height == b.height;

class _RecordFileState {
  final active = <String, int>{};
  final uncertain = <String, Set<String>>{};
  Future<void> _tail = Future<void>.value();
  Future<T> run<T>(Future<T> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }
}
