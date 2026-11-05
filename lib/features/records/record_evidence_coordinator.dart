import '../photos/photo_models.dart';
import '../storage/storage_failure.dart';
import 'inspection_record.dart';
import 'record_evidence_files.dart';
import 'record_evidence_models.dart';
import 'record_evidence_repository.dart';

/// Serializes record publication and reclamation across account workspaces.
/// File I/O finishes before the repository opens its commit transaction.
class RecordEvidenceCoordinator {
  RecordEvidenceCoordinator({
    required this.repository,
    required this.files,
    this.isSessionCurrent,
  });
  final RecordEvidenceRepository repository;
  final RecordEvidenceFiles files;
  final bool Function()? isSessionCurrent;
  bool _disposed = false;
  bool get active => !_disposed && (isSessionCurrent?.call() ?? true);

  void _ensureCurrent(bool Function() isCurrent) {
    if (!active || !isCurrent()) {
      throw const RecordEvidenceSessionChanged();
    }
  }

  Future<InspectionRecordDetail> save(
    RecordEvidenceDraft draft,
    String requestKey, {
    String? photoToken,
    bool omitPhoto = false,
    Map<int, String> photoTokens = const {},
    Set<int> omittedPositions = const {},
    required bool Function() isCurrent,
  }) {
    // Receipt keys are scoped to an owner, trip and stage in SQLite as well.
    final leaseKey =
        '${draft.ownerId.length}:${draft.ownerId}:${draft.tripId}:${draft.stage.name}:$requestKey';
    final frozenTokens = Map<int, String>.unmodifiable(photoTokens);
    final frozenOmissions = Set<int>.unmodifiable(omittedPositions);
    return files.run(() async {
      _ensureCurrent(isCurrent);
      // A prior commit wins even if its original trip/photo has since vanished.
      final receipt = await repository.findInspectionRecordByRequest(
        draft.ownerId,
        draft.tripId,
        draft.stage,
        requestKey,
      );
      _ensureCurrent(isCurrent);
      if (receipt != null) {
        files.resolveUncertain(leaseKey);
        return receipt;
      }
      files.source.storageHealth?.ensureAvailable();
      final bundle = draft.evidence.bundle;
      if (bundle != null) {
        final store = repository;
        if (store is! BundleRecordEvidenceRepository) {
          throw const RecordEvidenceChanged();
        }
        final positions = Set<int>.from(
          Iterable.generate(bundle.photos.length),
        );
        if (!frozenOmissions.every(positions.contains) ||
            frozenTokens.keys.any(
              (p) => !positions.contains(p) || frozenOmissions.contains(p),
            ) ||
            frozenTokens.length != positions.length - frozenOmissions.length ||
            frozenTokens.values.toSet().length != frozenTokens.length) {
          throw const PhotoFailure('기록 사진의 보관 상태를 확인해주세요.');
        }
        final failed = <int>{};
        final failures = <int, StorageFailure>{};
        for (final (position, p) in bundle.photos.indexed) {
          if (frozenOmissions.contains(position)) continue;
          _ensureCurrent(isCurrent);
          try {
            await files.copy(p.photo, frozenTokens[position]!);
          } on PhotoFailure catch (error) {
            failed.add(position);
            if (error.storageFailure != null) {
              failures[position] = error.storageFailure!;
            }
          } on StorageFailure catch (error) {
            failed.add(position);
            failures[position] = error;
          }
        }
        _ensureCurrent(isCurrent);
        if (failed.isNotEmpty) {
          throw RecordBundleCopyFailure(failed, failures: failures);
        }
        files.source.storageHealth?.ensureAvailable();
        try {
          final saved = await (store as BundleRecordEvidenceRepository)
              .saveBundleRecordEvidence(
                draft,
                requestKey,
                photoTokens: frozenTokens,
                omittedPositions: frozenOmissions,
                isCurrent: () => active && isCurrent(),
              );
          files.resolveUncertain(leaseKey);
          return saved;
        } catch (_) {
          files.retainUncertain(leaseKey, frozenTokens.values);
          rethrow;
        }
      }
      if (!omitPhoto && draft.photo != null) {
        if (photoToken == null) {
          throw const PhotoFailure('기록 사진을 준비하지 못했어요. 다시 시도해주세요.');
        }
        await files.copy(draft.photo!, photoToken);
      }
      _ensureCurrent(isCurrent);
      files.source.storageHealth?.ensureAvailable();
      try {
        final saved = await repository.saveInspectionRecordEvidence(
          draft,
          requestKey,
          photoToken: omitPhoto ? null : photoToken,
          photoStatus: draft.photo == null
              ? RecordPhotoStatus.none
              : omitPhoto
              ? RecordPhotoStatus.omittedByUser
              : RecordPhotoStatus.saved,
          isCurrent: () => active && isCurrent(),
        );
        files.resolveUncertain(leaseKey);
        return saved;
      } catch (_) {
        if (!omitPhoto && photoToken != null) {
          files.retainUncertain(leaseKey, [photoToken]);
        }
        rethrow;
      }
    });
  }

  Future<String> bundlePhotoPath(RecordBundlePhoto photo) async {
    if (!active ||
        photo.status != RecordPhotoStatus.saved ||
        photo.token == null) {
      throw const PhotoFailure('기록 사진을 열 수 없어요.');
    }
    final path = await files.validatedPath(photo.photo, photo.token!);
    if (!active) throw const RecordEvidenceSessionChanged();
    return path;
  }

  Future<String> photoPath(RecordEvidence evidence) async {
    if (!active ||
        evidence.photoStatus != RecordPhotoStatus.saved ||
        evidence.photo == null ||
        evidence.photoToken == null) {
      throw const PhotoFailure('기록 사진을 열 수 없어요.');
    }
    final result = await files.validatedPath(
      evidence.photo!,
      evidence.photoToken!,
    );
    if (!active) throw const RecordEvidenceSessionChanged();
    return result;
  }

  Future<void> cleanup() async {
    try {
      await files.cleanupReferenced(repository.allRecordPhotoTokens);
    } catch (_) {
      // A failed all-UID reference query is never an empty reference set.
      // Reclamation is best effort and cannot undo a committed record.
    }
  }

  Future<void> delete(
    String ownerId,
    int recordId, {
    bool Function()? isCurrent,
  }) async {
    bool current() => active && (isCurrent?.call() ?? true);
    await files.run(() async {
      _ensureCurrent(current);
      await repository.deleteInspectionRecordWithEvidence(
        ownerId,
        recordId,
        isCurrent: current,
      );
    });
    await cleanup();
  }

  void dispose() {
    _disposed = true;
  }
}
