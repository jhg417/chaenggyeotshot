import '../analysis/analysis_models.dart';
import '../photos/photo_models.dart';
import '../trips/trip_models.dart';

enum RecordPhotoStatus {
  legacy,
  saved,
  none,
  omittedByUser,
  omittedUnavailable,
}

enum RecordAiResultState { result, unmapped, unanalyzed }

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
  });
  final int format;
  final RecordPhotoStatus photoStatus;
  final int resultCount;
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
  }) : results = Map.unmodifiable(results);
  final int format;
  final RecordPhotoStatus photoStatus;
  final String? photoToken;
  final StagePhoto? photo;
  final String comparisonState, discoveryState;
  final String? comparisonFailureCode, discoveryFailureCode;
  final bool catalogChanged;
  final Map<int, RecordAiResult> results;
  int get resultCount =>
      results.values.where((r) => r.state == RecordAiResultState.result).length;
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
  List<PackingItem> get targets =>
      items.where((i) => i.isTargetFor(stage)).toList(growable: false);
  int get completedCount => targets.where((i) => i.isCheckedFor(stage)).length;
}
