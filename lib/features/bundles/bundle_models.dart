import 'dart:convert';

import '../analysis/analysis_models.dart';
import '../analysis/discovery_models.dart';
import '../photos/photo_models.dart';
import '../trips/trip_models.dart';

const bundlePromptVersion = 'packing-presence-bundle-v2';
const bundleAggregationVersion = 'any_seen_v1';

enum BundlePurpose { comparison, discovery }

enum PendingPhotoSetState { editing, awaitingPicker, ready }

class BundlePhotoSet {
  BundlePhotoSet({
    required this.ownerId,
    required this.tripId,
    required this.stage,
    this.setId,
    this.legacyPhoto,
    required List<StagePhoto> photos,
    this.confirmedAtUtcMs,
    this.utcOffsetMinutes,
  }) : photos = List.unmodifiable(photos);
  final String ownerId;
  final int tripId;
  final ChecklistStage stage;
  final String? setId;
  final StagePhoto? legacyPhoto;
  final List<StagePhoto> photos;
  final int? confirmedAtUtcMs;
  final int? utcOffsetMinutes;
  bool get isLegacy => setId == null;
  String get contextKey => jsonEncode([
    ownerId,
    tripId,
    stage.name,
    setId,
    legacyPhoto?.id,
    [for (final p in photos) p.id],
  ]);
  List<String> get slots =>
      List.unmodifiable([for (var i = 0; i < photos.length; i++) 'P${i + 1}']);
}

class PendingPhotoSetRequest {
  PendingPhotoSetRequest({
    required this.expected,
    required this.editKey,
    required this.startedAtUtcMs,
    required this.state,
    this.launchToken,
    required List<StagePhoto> photos,
  }) : photos = List.unmodifiable(photos);
  final BundlePhotoSet expected;
  final String editKey;
  final int startedAtUtcMs;
  final PendingPhotoSetState state;
  final String? launchToken;
  final List<StagePhoto> photos;
  String get ownerId => expected.ownerId;
  int get tripId => expected.tripId;
  ChecklistStage get stage => expected.stage;
}

class BundleAnalysisResponse {
  BundleAnalysisResponse(
    Map<String, Map<AnalysisKind, AnalysisFinding>> findings, {
    this.modelVersion,
    this.responseId,
  }) : photoFindings = Map.unmodifiable(
         findings.map(
           (slot, rows) => MapEntry(
             slot,
             Map<AnalysisKind, AnalysisFinding>.unmodifiable(rows),
           ),
         ),
       );
  final Map<String, Map<AnalysisKind, AnalysisFinding>> photoFindings;
  final String? modelVersion;
  final String? responseId;
  void requireInput(List<String> slots, List<AnalysisKind> kinds) {
    if (slots.isEmpty ||
        slots.length > 3 ||
        slots.toSet().length != slots.length ||
        !slots.asMap().entries.every((e) => e.value == 'P${e.key + 1}') ||
        kinds.isEmpty ||
        kinds.length > 6 ||
        kinds.toSet().length != kinds.length ||
        photoFindings.length != slots.length ||
        !photoFindings.keys.every(slots.contains)) {
      throw const AnalysisFailure('INVALID_AI_RESPONSE');
    }
    for (final rows in photoFindings.values) {
      AnalysisResponse(rows).requireKinds(kinds);
    }
  }

  AnalysisVerdict aggregate(AnalysisKind kind) {
    final values = photoFindings.values.map((r) => r[kind]?.verdict).toList();
    if (values.isEmpty || values.contains(null)) {
      throw const AnalysisFailure('INVALID_AI_RESPONSE');
    }
    if (values.contains(AnalysisVerdict.seen)) return AnalysisVerdict.seen;
    if (values.contains(AnalysisVerdict.uncertain)) {
      return AnalysisVerdict.uncertain;
    }
    return AnalysisVerdict.notSeen;
  }
}

BundleAnalysisResponse parseBundleAnalysisResponse(
  String text,
  List<String> slots,
  List<AnalysisKind> kinds,
) {
  try {
    if (utf8.encode(text).length > 32768) throw const FormatException();
    final data = jsonDecode(text);
    if (data is! Map<String, dynamic> ||
        data.length != 2 ||
        data['schemaVersion'] is! int ||
        data['schemaVersion'] != 2 ||
        data['photos'] is! List) {
      throw const FormatException();
    }
    final result = <String, Map<AnalysisKind, AnalysisFinding>>{};
    for (final photo in data['photos'] as List) {
      if (photo is! Map<String, dynamic> ||
          photo.length != 2 ||
          photo['slot'] is! String ||
          photo['results'] is! List ||
          result.containsKey(photo['slot'])) {
        throw const FormatException();
      }
      final rows = <AnalysisKind, AnalysisFinding>{};
      for (final row in photo['results'] as List) {
        if (row is! Map<String, dynamic> ||
            row.length != 3 ||
            row['kind'] is! String ||
            row['verdict'] is! String ||
            row['reason'] is! String) {
          throw const FormatException();
        }
        final kind = AnalysisKind.fromKey(row['kind']);
        if (kind == null || rows.containsKey(kind)) {
          throw const FormatException();
        }
        rows[kind] = AnalysisFinding(
          AnalysisVerdict.fromKey(row['verdict']),
          (row['reason'] as String).trim(),
        );
      }
      result[photo['slot'] as String] = rows;
    }
    final response = BundleAnalysisResponse(result);
    response.requireInput(slots, kinds);
    return response;
  } catch (_) {
    throw const AnalysisFailure('INVALID_AI_RESPONSE');
  }
}

class BundleAnalysisRequest {
  BundleAnalysisRequest({
    required this.id,
    required this.set,
    required this.requestId,
    required this.inputKey,
    required this.purpose,
    required List<AnalysisMapping> mappings,
    required List<AnalysisKind> kinds,
    this.catalogVersion = analysisCatalogVersion,
    this.model = analysisModel,
  }) : mappings = List.unmodifiable(mappings),
       kinds = List.unmodifiable(kinds);
  final int id;
  final BundlePhotoSet set;
  final String requestId, inputKey;
  final BundlePurpose purpose;
  final List<AnalysisMapping> mappings;
  final List<AnalysisKind> kinds;
  final String catalogVersion, model;
  String get ownerId => set.ownerId;
  int get tripId => set.tripId;
  ChecklistStage get stage => set.stage;
}

class BundlePhotoFinding {
  const BundlePhotoFinding({
    required this.slot,
    required this.photoId,
    required this.kind,
    required this.finding,
  });
  final String slot, photoId;
  final AnalysisKind kind;
  final AnalysisFinding finding;
}

class BundleItemResult {
  BundleItemResult({
    required this.analysisId,
    required this.itemId,
    required this.setId,
    required this.purpose,
    required this.kind,
    required this.revision,
    required this.original,
    this.override,
    this.userUpdatedAtUtcMs,
    required this.completedAtUtcMs,
    required this.model,
    required this.catalogVersion,
    required this.promptVersion,
    this.aggregationVersion = bundleAggregationVersion,
    required List<BundlePhotoFinding> findings,
  }) : findings = List.unmodifiable(findings);
  final int analysisId, itemId, revision, completedAtUtcMs;
  final String setId;
  final BundlePurpose purpose;
  final AnalysisKind kind;
  final AnalysisVerdict original;
  final AnalysisVerdict? override;
  final int? userUpdatedAtUtcMs;
  final String model, catalogVersion, promptVersion, aggregationVersion;
  final List<BundlePhotoFinding> findings;
  AnalysisVerdict get effective => override ?? original;
}

class BundleAnalysisOverview {
  BundleAnalysisOverview({
    required this.set,
    required List<AnalysisMapping> mappings,
    required Map<int, BundleItemResult> results,
    this.latestState,
    this.latestRequestId,
    this.latestFailureCode,
    this.discoveryState,
    this.discoveryRequestId,
  }) : mappings = List.unmodifiable(mappings),
       results = Map.unmodifiable(results);
  final BundlePhotoSet set;
  final List<AnalysisMapping> mappings;
  final Map<int, BundleItemResult> results;
  final AnalysisRunState? latestState, discoveryState;
  final String? latestRequestId, latestFailureCode, discoveryRequestId;
  List<AnalysisKind> get kinds =>
      orderedKinds(mappings.map((m) => m.kind).whereType<AnalysisKind>());
}

class BundleDiscoveryReview {
  BundleDiscoveryReview({
    required this.request,
    required this.response,
    required List<DiscoveryExistingItem> existingItems,
  }) : existingItems = List.unmodifiable(existingItems);
  final BundleAnalysisRequest request;
  final BundleAnalysisResponse response;
  final List<DiscoveryExistingItem> existingItems;
  List<DiscoveryExistingItem> conflictsFor(AnalysisKind kind, String name) =>
      existingItems
          .where((e) => e.kind == kind || e.name.trim() == name.trim())
          .toList(growable: false);
}

class BundleDiscoveryChoice extends DiscoveryChoice {
  const BundleDiscoveryChoice({
    required super.kind,
    required super.name,
    super.quantity = 1,
    super.memo = '',
    super.selected = true,
    super.allowDuplicate = false,
    required this.quantityConfirmed,
  });
  final bool quantityConfirmed;
}
