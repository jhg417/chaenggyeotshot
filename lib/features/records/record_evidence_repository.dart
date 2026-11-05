import '../trips/trip_models.dart';
import 'inspection_record.dart';
import 'record_evidence_models.dart';

abstract interface class RecordEvidenceRepository {
  Future<InspectionRecordDetail?> findInspectionRecordByRequest(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    String requestKey,
  );
  Future<RecordEvidenceDraft> prepareRecordEvidence(
    String ownerId,
    int tripId,
    ChecklistStage stage,
  );
  Future<InspectionRecordDetail> saveInspectionRecordEvidence(
    RecordEvidenceDraft draft,
    String requestKey, {
    String? photoToken,
    RecordPhotoStatus? photoStatus,
    required bool Function() isCurrent,
  });
  Future<Set<String>> allRecordPhotoTokens();
  Future<String?> deleteInspectionRecordWithEvidence(
    String ownerId,
    int recordId, {
    bool Function()? isCurrent,
  });
}

abstract interface class BundleRecordEvidenceRepository {
  Future<InspectionRecordDetail> saveBundleRecordEvidence(
    RecordEvidenceDraft draft,
    String requestKey, {
    required Map<int, String> photoTokens,
    required Set<int> omittedPositions,
    required bool Function() isCurrent,
  });
}
