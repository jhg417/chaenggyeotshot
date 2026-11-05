import 'dart:async';

import 'package:flutter/foundation.dart';

import '../trips/trip_controller.dart';
import '../trips/trip_models.dart';
import '../storage/storage_failure.dart';
import 'photo_file_store.dart';
import 'photo_gateway.dart';
import 'photo_models.dart';
import 'photo_repository.dart';
import '../bundles/bundle_repository.dart';
import '../bundles/bundle_models.dart';

import 'package:image_picker/image_picker.dart';

/// Owns the single external photo request and serializes file/DB publication.
class PhotoCoordinator extends ChangeNotifier {
  PhotoCoordinator({
    required this.repository,
    required this.files,
    required this.gateway,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;
  final PhotoRepository repository;
  final PhotoFileStore files;
  final PhotoGateway gateway;
  final DateTime Function() _now;
  Future<void> _tail = Future<void>.value();
  String? _owner;
  bool _ownerKnown = false;
  bool _recoveryChecked = false;
  bool _disposed = false;
  int _generation = 0;
  bool _selecting = false;
  bool ready = false;
  bool recovering = false;
  bool recovered = false;
  int? _externalGeneration;
  bool get external => _externalGeneration != null;
  bool importing = false;
  bool committing = false;
  int revision = 0;
  PendingPhotoRequest? request;
  PhotoImageInfo? candidate;
  String? error;
  PendingPhotoSetRequest? bundleRecovery;
  final List<String> bundleRecoveryErrors = [];
  Object? _bundleEditor;
  (Object, String, String)? _bundleJournal;
  final _cancelledPhotos = <(String, String)>{};
  final _cancelledBundles = <(String, String)>{};
  bool get bundleEditing => _bundleEditor != null;
  bool claimBundleEditor(Object editor, String owner) {
    if (!ready ||
        busy ||
        external ||
        _owner != owner ||
        _bundleEditor != null) {
      return false;
    }
    _bundleEditor = editor;
    return true;
  }

  void releaseBundleEditor(Object editor) {
    if (!identical(_bundleEditor, editor)) return;
    _bundleEditor = null;
    final journal = _bundleJournal;
    if (journal != null && identical(journal.$1, editor)) {
      _cancelledBundles.add((journal.$2, journal.$3));
      _bundleJournal = null;
    }
  }

  // Remember the exact journal before persistence: an acknowledgement can fail
  // after commit, or the account can change before draft becomes visible.
  void trackBundleJournal(Object editor, String owner, String editKey) {
    if (bundleEditorCurrent(editor, owner)) {
      _bundleJournal = (editor, owner, editKey);
    }
  }

  void completeBundleJournal(Object editor, String editKey) {
    final journal = _bundleJournal;
    if (journal != null &&
        identical(journal.$1, editor) &&
        journal.$3 == editKey) {
      _bundleJournal = null;
    }
  }

  /// Only exact cancellations are replayed after explicit recovery, never a
  /// cancelled picker, photo publication or analysis request.
  Future<void> _drainCancellations() async {
    files.storageHealth?.ensureAvailable();
    for (final entry in _cancelledPhotos.toList()) {
      await repository.cancelPhotoRequest(entry.$1, entry.$2);
      _cancelledPhotos.remove(entry);
      await files.discard(entry.$2);
    }
    final bundles = repository;
    if (bundles is BundleRepository) {
      for (final entry in _cancelledBundles.toList()) {
        await (bundles as BundleRepository).cancelPendingPhotoSetRequest(
          entry.$1,
          entry.$2,
        );
        _cancelledBundles.remove(entry);
      }
    }
  }

  Future<void> flushDeferredCancellations() {
    // Preserve the existing editor/cleanup lock order when nothing was
    // cancelled: editing and preparing files need not wait for reclamation.
    if (_cancelledPhotos.isEmpty && _cancelledBundles.isEmpty) {
      return Future<void>.value();
    }
    return _lock(_drainCancellations);
  }

  Future<void> cancelBundleJournal(String owner, String editKey) async {
    _cancelledBundles.add((owner, editKey));
    await _tryCancelDeferred();
  }

  Future<void> _tryCancelDeferred() async {
    if (!(files.storageHealth?.canWrite ?? true)) return;
    try {
      await flushDeferredCancellations();
    } catch (_) {
      // Preserve the exact keys for the next explicit picker/editor attempt.
      // A cancelled modal and a disposed account must still be able to close.
    }
  }

  bool bundleEditorCurrent(Object editor, String owner) =>
      !_disposed && _owner == owner && identical(_bundleEditor, editor);
  Future<List<XFile>> pickBundle(
    Object editor,
    String owner,
    PhotoSource source,
    int remaining,
  ) async {
    if (!bundleEditorCurrent(editor, owner) || external || remaining < 1) {
      throw const PhotoFailure('사진 선택을 마친 뒤 다시 시도해주세요.');
    }
    final generation = _generation;
    _externalGeneration = generation;
    _emit();
    try {
      final result = source == PhotoSource.gallery
          ? await gateway.selectMany(remaining)
          : [?await gateway.pick(source)];
      if (!bundleEditorCurrent(editor, owner) || generation != _generation) {
        return [];
      }
      return result;
    } finally {
      if (_externalGeneration == generation) _externalGeneration = null;
      _emit();
    }
  }

  bool get busy =>
      recovering || _selecting || importing || committing || request != null;

  Future<T> _lock<T>(Future<T> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  /// Shares cleanup's reference-snapshot boundary with bundle publication and
  /// lease release. The action must not call cleanUnused or acquire the source
  /// copy gate: cleanup can already be waiting for a record copy to finish.
  Future<T> serializePublication<T>(Future<T> Function() action) =>
      _lock(() async {
        files.storageHealth?.ensureAvailable();
        return action();
      });

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  bool _valid(int generation, String owner) =>
      !_disposed && generation == _generation && owner == _owner;
  bool _matches(PendingPhotoRequest pending) =>
      !_disposed &&
      request?.token == pending.token &&
      _owner == pending.ownerId;

  Future<void> _clean() async {
    if (!(files.storageHealth?.canCleanup ?? true)) return;
    // Query all accounts before touching app-owned objects.
    final protected = await repository.protectedPhotoIds();
    if (!(files.storageHealth?.canCleanup ?? true)) return;
    await files.cleanup(protected);
  }

  /// Called on every resolved auth change, before the account Navigator builds.
  Future<void> setOwner(String? owner) async {
    if (_ownerKnown && owner == _owner) return;
    _ownerKnown = true;
    _owner = owner;
    final generation = ++_generation;
    final previous = request;
    final previousBundleRecovery = bundleRecovery;
    final editor = _bundleEditor;
    if (editor != null) releaseBundleEditor(editor);
    if (previous != null) {
      _cancelledPhotos.add((previous.ownerId, previous.token));
    }
    if (previousBundleRecovery != null) {
      _cancelledBundles.add((
        previousBundleRecovery.ownerId,
        previousBundleRecovery.editKey,
      ));
    }
    bundleRecovery = null;
    bundleRecoveryErrors.clear();
    request = null;
    candidate = null;
    error = null;
    recovered = false;
    importing = false;
    _selecting = false;
    ready = false;
    recovering = true;
    revision++;
    _emit();
    try {
      await _lock(() async {
        await _drainCancellations();
        if (!_recoveryChecked) {
          _recoveryChecked = true;
          final pending = await repository.getPendingPhotoRequest();
          final bundles = repository is BundleRepository
              ? repository as BundleRepository
              : null;
          final bundlePending = await bundles?.getPendingPhotoSetRequest();
          try {
            final lostList = await gateway.recoverList();
            if (bundlePending != null) {
              await _recoverBundle(
                bundles!,
                bundlePending,
                pending == null,
                owner,
                generation,
                lostList,
              );
            }
            final lost = lostList.length == 1 ? lostList.single : null;
            if (pending != null) {
              final age =
                  _now().millisecondsSinceEpoch - pending.startedAtUtcMs;
              final eligible =
                  lost != null &&
                  bundlePending == null &&
                  owner != null &&
                  _valid(generation, owner) &&
                  owner == pending.ownerId &&
                  age >= 0 &&
                  age <= const Duration(hours: 24).inMilliseconds;
              if (eligible) {
                final current = await repository.getPhoto(
                  owner,
                  pending.tripId,
                  pending.stage,
                );
                final legacyCurrent =
                    bundles == null ||
                    (await bundles.getPhotoSet(
                      owner,
                      pending.tripId,
                      pending.stage,
                    )).isLegacy;
                if (legacyCurrent && current?.id == pending.expectedPhotoId) {
                  final info = await files.importPhoto(lost, pending.token);
                  if (_valid(generation, owner)) {
                    request = pending;
                    candidate = info;
                    recovered = true;
                  }
                }
              }
              if (request?.token != pending.token) {
                await repository.cancelPhotoRequest(
                  pending.ownerId,
                  pending.token,
                );
                await files.discard(pending.token);
              }
            }
          } catch (_) {
            if (bundlePending != null) {
              try {
                await _recoverBundle(
                  bundles!,
                  bundlePending,
                  pending == null,
                  owner,
                  generation,
                  [],
                );
              } catch (_) {}
            }
            if (pending != null) {
              await repository.cancelPhotoRequest(
                pending.ownerId,
                pending.token,
              );
              await files.discard(pending.token);
            }
            if (generation == _generation) {
              error = '사진 입력을 복구하지 못했어요. 다시 선택해주세요.';
            }
          }
        }
        await _clean();
      });
    } catch (_) {
      if (generation == _generation) {
        error = '사진을 준비하지 못했어요. 사진 없이 점검을 계속할 수 있어요.';
      }
    } finally {
      if (!_disposed && generation == _generation) {
        ready = true;
        recovering = false;
        _emit();
      }
    }
  }

  Future<void> _recoverBundle(
    BundleRepository store,
    PendingPhotoSetRequest pending,
    bool exclusive,
    String? owner,
    int generation,
    List<XFile> lost,
  ) async {
    final age = _now().millisecondsSinceEpoch - pending.startedAtUtcMs;
    BundlePhotoSet? set;
    if (exclusive &&
        owner == pending.ownerId &&
        owner != null &&
        _valid(generation, owner) &&
        age >= 0 &&
        age <= const Duration(hours: 24).inMilliseconds) {
      set = await store.getPhotoSet(owner, pending.tripId, pending.stage);
    }
    if (set?.contextKey != pending.expected.contextKey) {
      await store.cancelPendingPhotoSetRequest(
        pending.ownerId,
        pending.editKey,
      );
      if (!exclusive) error = '이전 사진 입력이 겹쳤어요. 다시 선택해주세요.';
      return;
    }
    final members = List<StagePhoto>.of(pending.photos);
    for (final p in members) {
      await files.validateStored(p);
    }
    final releases = <VoidPhotoLease>[files.pinIds(members.map((p) => p.id))];
    try {
      if (pending.state == PendingPhotoSetState.awaitingPicker &&
          lost.isNotEmpty) {
        final encoded = pending.launchToken?.substring(2, 3);
        final replace = encoded == null ? 0 : int.tryParse(encoded) ?? 0;
        if (lost.length > (replace > 0 ? 1 : 3 - members.length) ||
            replace > members.length) {
          bundleRecoveryErrors.add('남은 칸보다 많은 사진이 복구됐어요. 그 선택을 다시 해주세요.');
        } else {
          for (var i = 0; i < lost.length; i++) {
            final id = newPhotoToken();
            releases.add(files.pinIds([id]));
            try {
              final info = await files.importPhoto(lost[i], id);
              if (!_valid(generation, owner!)) return;
              var duplicate = false;
              for (final p in members) {
                if (p.info.byteLength == info.byteLength &&
                    await files.sameBytes(
                      files.stagingFile(id),
                      files.objectFile(p.id),
                    )) {
                  duplicate = true;
                  break;
                }
              }
              if (duplicate) {
                await files.discard(id);
                error = '이미 포함된 사진은 복구 목록에서 제외했어요.';
                continue;
              }
              await files.publish(id);
              final now = _now();
              final photo = StagePhoto(
                id: id,
                ownerId: owner,
                tripId: pending.tripId,
                stage: pending.stage,
                source: pending.launchToken?.startsWith('ca') == true
                    ? PhotoSource.camera
                    : PhotoSource.gallery,
                addedAtUtcMs: now.millisecondsSinceEpoch,
                utcOffsetMinutes: now.timeZoneOffset.inMinutes,
                info: info,
              );
              if (replace > 0) {
                members[replace - 1] = photo;
              } else {
                members.add(photo);
              }
            } catch (e) {
              bundleRecoveryErrors.add(
                '복구 사진 ${i + 1}: ${e is PhotoFailure ? e.message : '다시 선택해주세요.'}',
              );
            }
          }
        }
      } else if (pending.state == PendingPhotoSetState.awaitingPicker) {
        error = '중단된 선택은 다시 해주세요. 이전 편집 사진은 유지돼요.';
      }
      if (!_valid(generation, owner!)) return;
      final ready = PendingPhotoSetRequest(
        expected: pending.expected,
        editKey: pending.editKey,
        startedAtUtcMs: pending.startedAtUtcMs,
        state: PendingPhotoSetState.ready,
        photos: members,
      );
      await store.savePendingPhotoSetRequest(
        ready,
        isCurrent: () => _valid(generation, owner),
      );
      if (_valid(generation, owner)) bundleRecovery = ready;
    } finally {
      for (final release in releases) {
        release();
      }
      // Auth can change after the journal commit but before its acknowledgement
      // makes this recovery visible in memory. Cancel that exact old request.
      if (!_valid(generation, owner!)) {
        await store.cancelPendingPhotoSetRequest(
          pending.ownerId,
          pending.editKey,
        );
      }
    }
  }

  Future<bool> pick(
    TripController session,
    Trip trip,
    ChecklistStage stage,
    PhotoSource source,
  ) async {
    if (!ready ||
        bundleEditing ||
        busy ||
        external ||
        !session.active ||
        _owner != session.ownerId) {
      return false;
    }
    final generation = ++_generation;
    _selecting = true;
    error = null;
    _emit();
    PendingPhotoRequest? pending;
    try {
      pending = await _lock(() async {
        files.storageHealth?.ensureAvailable();
        await _drainCancellations();
        if (!_valid(generation, session.ownerId) || !session.active) {
          return null;
        }
        final current = await repository.getPhoto(
          session.ownerId,
          trip.id,
          stage,
        );
        if (repository is BundleRepository) {
          final store = repository as BundleRepository;
          if (await store.getPendingPhotoSetRequest() != null ||
              !(await store.getPhotoSet(
                session.ownerId,
                trip.id,
                stage,
              )).isLegacy) {
            throw const PhotoFailure('사진 묶음 편집에서 사진을 추가해주세요.');
          }
        }
        final next = PendingPhotoRequest(
          token: newPhotoToken(),
          ownerId: session.ownerId,
          tripId: trip.id,
          stage: stage,
          source: source,
          expectedPhotoId: current?.id,
          startedAtUtcMs: _now().millisecondsSinceEpoch,
        );
        // Keep the exact key before persistence: begin can commit and lose its
        // acknowledgement before either request field adopts this journal.
        final cancellation = (next.ownerId, next.token);
        _cancelledPhotos.add(cancellation);
        await repository.beginPhotoRequest(next);
        if (!_valid(generation, session.ownerId) || !session.active) {
          await repository.cancelPhotoRequest(next.ownerId, next.token);
          _cancelledPhotos.remove(cancellation);
          return null;
        }
        request = next;
        _cancelledPhotos.remove(cancellation);
        return next;
      });
      if (pending == null) return false;
      _externalGeneration = generation;
      _emit();
      final selected = await gateway.pick(source);
      if (_externalGeneration == generation) _externalGeneration = null;
      if (!_valid(generation, session.ownerId) ||
          !_matches(pending) ||
          !session.active) {
        return false;
      }
      if (selected == null) {
        await cancel();
        return false;
      }
      importing = true;
      _emit();
      final info = await _lock(
        () => files.importPhoto(selected, pending!.token),
      );
      if (!_valid(generation, session.ownerId) ||
          !_matches(pending) ||
          !session.active) {
        return false;
      }
      candidate = info;
      return true;
    } catch (failure) {
      if (pending != null && _matches(pending)) {
        if (!(files.storageHealth?.isPaused ?? false)) await cancel();
        if (_owner == session.ownerId) {
          error = failure is StorageFailure
              ? failure.message
              : failure is PhotoFailure
              ? failure.message
              : '사진을 가져오지 못했어요. 다시 선택해주세요.';
        }
      } else if (_valid(generation, session.ownerId)) {
        error = failure is StorageFailure
            ? failure.message
            : '사진을 시작하지 못했어요. 다시 시도해주세요.';
      }
      return false;
    } finally {
      if (_externalGeneration == generation) _externalGeneration = null;
      if (generation == _generation) {
        importing = false;
        _selecting = false;
      }
      _emit();
    }
  }

  Future<StagePhoto> confirm(TripController session) async {
    final pending = request;
    final info = candidate;
    if (pending == null ||
        info == null ||
        committing ||
        !session.active ||
        pending.ownerId != session.ownerId ||
        !_matches(pending)) {
      throw const PhotoFailure('현재 사진을 다시 선택해주세요.');
    }
    committing = true;
    error = null;
    _emit();
    try {
      return await session.mutate(
        () => _lock(() async {
          if (!_matches(pending) || !session.active) {
            throw const PhotoFailure('사진 입력이 취소되었어요.');
          }
          await files.publish(pending.token);
          files.storageHealth?.ensureAvailable();
          if (!_matches(pending) || !session.active) {
            throw const PhotoFailure('사진 입력이 취소되었어요.');
          }
          final time = _now();
          return repository.commitPhoto(
            pending,
            StagePhoto(
              id: pending.token,
              ownerId: pending.ownerId,
              tripId: pending.tripId,
              stage: pending.stage,
              source: pending.source,
              addedAtUtcMs: time.millisecondsSinceEpoch,
              utcOffsetMinutes: time.timeZoneOffset.inMinutes,
              info: info,
            ),
          );
        }),
        (saved) {
          if (_matches(pending)) {
            request = null;
            candidate = null;
            recovered = false;
            revision++;
          }
        },
      );
    } catch (failure) {
      if (_matches(pending)) {
        error = failure is StorageFailure
            ? failure.message
            : failure is PhotoFailure
            ? failure.message
            : '사진을 저장하지 못했어요. 기존 사진은 유지돼요. 다시 시도하거나 취소해주세요.';
      }
      if (failure is PhotoFailure) rethrow;
      if (failure is StorageFailure) {
        throw PhotoFailure(failure.message, storageFailure: failure);
      }
      throw const PhotoFailure('사진을 저장하지 못했어요. 다시 시도해주세요.');
    } finally {
      committing = false;
      // Cleanup is best effort and can never turn a successful commit into failure.
      try {
        await _lock(_clean);
      } catch (_) {}
      _emit();
    }
  }

  Future<void> cancel([String? token]) async {
    if (token != null && request?.token != token) return;
    if (committing) return;
    final pending = request;
    if (pending != null) _cancelledPhotos.add((pending.ownerId, pending.token));
    ++_generation;
    request = null;
    candidate = null;
    recovered = false;
    importing = false;
    _selecting = false;
    revision++;
    _emit();
    if (pending == null) return;
    await _tryCancelDeferred();
    await cleanUnused();
  }

  Future<void> cleanUnused() async {
    if (busy) return;
    try {
      await _lock(_clean);
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    ++_generation;
    super.dispose();
  }
}
