import '../analysis/analysis_models.dart';
import '../photos/photo_models.dart';
import '../trips/trip_models.dart';
import '../storage/storage_failure.dart';

enum RecordPhotoStatus {
  legacy,
  saved,
  none,
  omittedByUser,
  omittedUnavailable,
}

enum RecordAiResultState { result, unmapped, unanalyzed, stale }

enum RecordResultOrigin {
  legacySingle,
  legacyBundle,
  openDiscovery,
  openComparison,
  unanalyzed,
}

class RecordEvidenceChanged implements Exception {
  const RecordEvidenceChanged();
}

class RecordEvidenceSessionChanged implements Exception {
  const RecordEvidenceSessionChanged();
}

class RecordEvidenceSummary {
  const RecordEvidenceSummary({
    required this.format,
    required this.photoStatus,
    this.resultCount = 0,
    this.photoCount = 0,
    this.savedPhotoCount = 0,
  });
  final int format;
  final RecordPhotoStatus photoStatus;
  final int resultCount;
  final int photoCount, savedPhotoCount;
}

class RecordPhotoFinding {
  const RecordPhotoFinding({
    required this.slot,
    required this.photoId,
    required this.kindKey,
    required this.verdict,
    required this.reason,
  });
  final String slot, photoId, kindKey, reason;
  final AnalysisVerdict verdict;
}

class RecordBundleItemEvidence {
  RecordBundleItemEvidence({
    required this.aggregationVersion,
    required List<RecordPhotoFinding> findings,
  }) : findings = List.unmodifiable(findings);
  final String aggregationVersion;
  final List<RecordPhotoFinding> findings;
}

class RecordBundlePhoto {
  const RecordBundlePhoto({
    required this.photo,
    required this.status,
    this.token,
  });
  final StagePhoto photo;
  final RecordPhotoStatus status;
  final String? token;
}

class RecordBundleAttachment {
  RecordBundleAttachment({
    required this.setId,
    required this.confirmedAtUtcMs,
    required this.utcOffsetMinutes,
    required List<RecordBundlePhoto> photos,
  }) : photos = List.unmodifiable(photos);
  final String setId;
  final int confirmedAtUtcMs, utcOffsetMinutes;
  final List<RecordBundlePhoto> photos;
  int get savedCount =>
      photos.where((p) => p.status == RecordPhotoStatus.saved).length;
}

class RecordBundleCopyFailure extends PhotoFailure {
  RecordBundleCopyFailure(
    Set<int> slots, {
    Map<int, StorageFailure> failures = const {},
  }) : failedPositions = Set.unmodifiable(slots),
       failures = Map.unmodifiable(failures),
       super(
         failures.isEmpty
             ? '일부 기록 사진을 보관하지 못했어요. 문제 사진을 확인해주세요.'
             : failures.values.first.message,
         storageFailure: failures.isEmpty ? null : failures.values.first,
       );
  final Set<int> failedPositions;
  final Map<int, StorageFailure> failures;
}

class RecordAiResult {
  const RecordAiResult({
    required this.itemId,
    required this.state,
    this.kindKey,
    this.kindLabel,
    this.mappingRevision,
    this.source,
    this.sourceLocalId,
    this.original,
    this.reason,
    this.override,
    this.userUpdatedAtUtcMs,
    this.completedAtUtcMs,
    this.model,
    this.catalogVersion,
    this.promptVersion,
    this.schemaVersion,
    this.bundle,
    this.origin,
    this.comparisonName,
    this.originalName,
    this.comparisonHint,
    this.subjectKey,
    this.photoContextKey,
    this.contextRevision,
    this.indistinguishable = false,
  });
  final int itemId;
  final RecordAiResultState state;
  final String? kindKey,
      kindLabel,
      reason,
      model,
      catalogVersion,
      promptVersion;
  final int? mappingRevision,
      sourceLocalId,
      userUpdatedAtUtcMs,
      completedAtUtcMs,
      schemaVersion;
  final AnalysisResultSource? source;
  final AnalysisVerdict? original, override;
  final RecordBundleItemEvidence? bundle;
  final RecordResultOrigin? origin;
  final String? comparisonName,
      originalName,
      comparisonHint,
      subjectKey,
      photoContextKey;
  final int? contextRevision;
  final bool indistinguishable;
  AnalysisVerdict? get effective => override ?? original;
}

class RecordEvidence {
  RecordEvidence({
    required this.format,
    required this.photoStatus,
    this.photoToken,
    this.photo,
    this.comparisonState = 'not_requested',
    this.discoveryState = 'not_requested',
    this.comparisonFailureCode,
    this.discoveryFailureCode,
    this.catalogChanged = false,
    Map<int, RecordAiResult> results = const {},
    this.bundle,
  }) : results = Map.unmodifiable(results);
  final int format;
  final RecordPhotoStatus photoStatus;
  final String? photoToken;
  final StagePhoto? photo;
  final String comparisonState, discoveryState;
  final String? comparisonFailureCode, discoveryFailureCode;
  final bool catalogChanged;
  final Map<int, RecordAiResult> results;
  final RecordBundleAttachment? bundle;
  int get resultCount =>
      results.values.where((r) => r.state == RecordAiResultState.result).length;
  int get staleCount =>
      results.values.where((r) => r.state == RecordAiResultState.stale).length;
  int get unmappedCount => results.values
      .where((r) => r.state == RecordAiResultState.unmapped)
      .length;
  int get unanalyzedCount => results.values
      .where((r) => r.state == RecordAiResultState.unanalyzed)
      .length;
}

class RecordEvidenceDraft {
  RecordEvidenceDraft({
    required this.ownerId,
    required this.tripId,
    required this.stage,
    required this.tripName,
    required List<PackingItem> items,
    required this.photo,
    required this.evidence,
    required this.fingerprint,
  }) : items = List.unmodifiable(items);
  final String ownerId, tripName, fingerprint;
  final int tripId;
  final ChecklistStage stage;
  final List<PackingItem> items;
  final StagePhoto? photo;
  final RecordEvidence evidence;
  List<StagePhoto> get photos =>
      evidence.bundle?.photos.map((p) => p.photo).toList(growable: false) ??
      (photo == null ? const [] : [photo!]);
  List<PackingItem> get targets =>
      items.where((i) => i.isTargetFor(stage)).toList(growable: false);
  int get completedCount => targets.where((i) => i.isCheckedFor(stage)).length;
}
