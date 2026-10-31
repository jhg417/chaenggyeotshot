import '../photos/photo_models.dart';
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
    required bool Function() isCurrent,
  }) => files.run(() async {
    _ensureCurrent(isCurrent);
    // A prior commit wins even if its original trip/photo has since vanished.
    final receipt = await repository.findInspectionRecordByRequest(
      draft.ownerId,
      draft.tripId,
      draft.stage,
      requestKey,
    );
    _ensureCurrent(isCurrent);
    if (receipt != null) return receipt;
    if (!omitPhoto && draft.photo != null) {
      if (photoToken == null) {
        throw const PhotoFailure('기록 사진을 준비하지 못했어요. 다시 시도해주세요.');
      }
      await files.copy(draft.photo!, photoToken);
    }
    _ensureCurrent(isCurrent);
    return repository.saveInspectionRecordEvidence(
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
  });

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
