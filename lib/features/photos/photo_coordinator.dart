import 'dart:async';

import 'package:flutter/foundation.dart';

import '../trips/trip_controller.dart';
import '../trips/trip_models.dart';
import 'photo_file_store.dart';
import 'photo_gateway.dart';
import 'photo_models.dart';
import 'photo_repository.dart';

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
  bool get busy =>
      recovering || _selecting || importing || committing || request != null;

  Future<T> _lock<T>(Future<T> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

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
    // Query all accounts before touching app-owned objects.
    await files.cleanup(await repository.protectedPhotoIds());
  }

  /// Called on every resolved auth change, before the account Navigator builds.
  Future<void> setOwner(String? owner) async {
    if (_ownerKnown && owner == _owner) return;
    _ownerKnown = true;
    _owner = owner;
    final generation = ++_generation;
    final previous = request;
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
        if (previous != null) {
          await repository.cancelPhotoRequest(previous.ownerId, previous.token);
          await files.discard(previous.token);
        }
        if (!_recoveryChecked) {
          _recoveryChecked = true;
          final pending = await repository.getPendingPhotoRequest();
          try {
            final lost = await gateway.recover();
            if (pending != null) {
              final age =
                  _now().millisecondsSinceEpoch - pending.startedAtUtcMs;
              final eligible =
                  lost != null &&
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
                if (current?.id == pending.expectedPhotoId) {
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

  Future<bool> pick(
    TripController session,
    Trip trip,
    ChecklistStage stage,
    PhotoSource source,
  ) async {
    if (!ready ||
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
        if (!_valid(generation, session.ownerId) || !session.active) {
          return null;
        }
        final current = await repository.getPhoto(
          session.ownerId,
          trip.id,
          stage,
        );
        final next = PendingPhotoRequest(
          token: newPhotoToken(),
          ownerId: session.ownerId,
          tripId: trip.id,
          stage: stage,
          source: source,
          expectedPhotoId: current?.id,
          startedAtUtcMs: _now().millisecondsSinceEpoch,
        );
        await repository.beginPhotoRequest(next);
        if (!_valid(generation, session.ownerId) || !session.active) {
          await repository.cancelPhotoRequest(next.ownerId, next.token);
          return null;
        }
        request = next;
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
        await cancel();
        if (_owner == session.ownerId) {
          error = failure is PhotoFailure
              ? failure.message
              : '사진을 가져오지 못했어요. 다시 선택해주세요.';
        }
      } else if (_valid(generation, session.ownerId)) {
        error = '사진을 시작하지 못했어요. 다시 시도해주세요.';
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
        error = '사진을 저장하지 못했어요. 기존 사진은 유지돼요. 다시 시도하거나 취소해주세요.';
      }
      if (failure is PhotoFailure) rethrow;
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
    ++_generation;
    request = null;
    candidate = null;
    recovered = false;
    importing = false;
    _selecting = false;
    revision++;
    _emit();
    if (pending == null) return;
    await _lock(() async {
      await repository.cancelPhotoRequest(pending.ownerId, pending.token);
      await files.discard(pending.token);
      try {
        await _clean();
      } catch (_) {}
    });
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
