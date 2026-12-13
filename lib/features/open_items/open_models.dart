import 'dart:convert';

import '../analysis/analysis_models.dart';
import '../bundles/bundle_models.dart';
import '../photos/photo_evidence_box.dart';
import '../trips/trip_models.dart';

const openPromptVersion = 'packing-open-v4';
const openAggregationVersion = 'item_reference_v1';
const openMaximumSubjects = 20;

String normalizeOpenText(String value) =>
    value.trim().replaceAll(RegExp(r'\s+'), ' ');
String _groupKey(String value) => normalizeOpenText(value).toLowerCase();
bool _validText(String value, int maximum, {bool empty = false}) =>
    (empty || value.trim().isNotEmpty) &&
    value.runes.length <= maximum &&
    !RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]').hasMatch(value);

class OpenProfile {
  const OpenProfile({
    required this.itemId,
    required this.comparisonName,
    this.hint = '',
    this.revision = 1,
    this.departureContextRevision = 1,
    this.returnContextRevision = 1,
    this.source = 'manual',
  });
  final int itemId, revision, departureContextRevision, returnContextRevision;
  final String comparisonName, hint, source;
  int contextRevisionFor(ChecklistStage stage) =>
      stage == ChecklistStage.departure
      ? departureContextRevision
      : returnContextRevision;
}

Set<int> indistinguishableOpenItemIds(List<OpenProfile> profiles) {
  final groups = <String, List<OpenProfile>>{};
  for (final profile in profiles) {
    groups
        .putIfAbsent(_groupKey(profile.comparisonName), () => [])
        .add(profile);
  }
  return Set.unmodifiable({
    for (final group in groups.values)
      if (group.length > 1 &&
          (group.any((p) => _groupKey(p.hint).isEmpty) ||
              group.map((p) => _groupKey(p.hint)).toSet().length !=
                  group.length))
        ...group.map((p) => p.itemId),
  });
}

class OpenSubject {
  const OpenSubject({
    required this.key,
    this.itemId,
    required this.comparisonName,
    this.hint = '',
    this.profileRevision = 0,
    this.contextRevision = 0,
    this.indistinguishable = false,
    this.suggestedCategory,
  });
  final String key, comparisonName, hint;
  final int? itemId;
  final int profileRevision, contextRevision;
  final bool indistinguishable;
  final PackingCategory? suggestedCategory;
  Map<String, String> toWireJson() => {
    'key': key,
    'name': comparisonName,
    'hint': hint,
  };
}

/// Used for the consent preview and again after the repository checks the
/// confirmed profiles. Request numbers follow selection order. Duplicate
/// detection still uses all targets in this stage, including unselected ones.
List<OpenSubject> openComparisonSubjects(
  List<OpenProfile> profiles,
  Iterable<int> itemIds,
  ChecklistStage stage,
) {
  final ambiguous = indistinguishableOpenItemIds(profiles);
  final byId = {for (final profile in profiles) profile.itemId: profile};
  final subjects = <OpenSubject>[];
  for (final id in itemIds) {
    final profile = byId[id];
    if (profile == null) throw const AnalysisFailure('INVALID_INPUT');
    subjects.add(
      OpenSubject(
        key: 'T${subjects.length + 1}',
        itemId: profile.itemId,
        comparisonName: profile.comparisonName,
        hint: profile.hint,
        profileRevision: profile.revision,
        contextRevision: profile.contextRevisionFor(stage),
        indistinguishable: ambiguous.contains(profile.itemId),
      ),
    );
  }
  return subjects;
}

/// Validates the entire user-confirmed payload before any SDK invocation.
String encodeOpenSubjects(BundlePurpose purpose, List<OpenSubject> subjects) {
  if (purpose == BundlePurpose.discovery) {
    if (subjects.isNotEmpty) throw const AnalysisFailure('INVALID_INPUT');
    return '[]';
  }
  if (subjects.isEmpty ||
      subjects.length > openMaximumSubjects ||
      subjects.map((s) => s.key).toSet().length != subjects.length ||
      subjects.map((s) => s.itemId).toSet().length != subjects.length ||
      !subjects.asMap().entries.every((e) => e.value.key == 'T${e.key + 1}') ||
      subjects.any(
        (s) =>
            s.itemId == null ||
            s.itemId! <= 0 ||
            !_validText(s.comparisonName, 80) ||
            !_validText(s.hint, 160, empty: true),
      )) {
    throw const AnalysisFailure('INVALID_INPUT');
  }
  final body = jsonEncode(subjects.map((s) => s.toWireJson()).toList());
  if (utf8.encode(body).length > 16384) {
    throw const AnalysisFailure('INVALID_INPUT');
  }
  return body;
}

class OpenCandidate {
  OpenCandidate({
    required this.key,
    required this.name,
    required Map<String, AnalysisFinding> observations,
    this.suggestedCategory,
  }) : observations = Map.unmodifiable(observations);
  final String key, name;
  final Map<String, AnalysisFinding> observations;
  final PackingCategory? suggestedCategory;
  AnalysisVerdict get aggregate => _aggregate(observations.values);
}

AnalysisVerdict _aggregate(Iterable<AnalysisFinding> findings) {
  final values = findings.map((f) => f.verdict).toList();
  if (values.isEmpty) throw const AnalysisFailure('INVALID_AI_RESPONSE');
  if (values.contains(AnalysisVerdict.seen)) return AnalysisVerdict.seen;
  if (values.contains(AnalysisVerdict.uncertain)) {
    return AnalysisVerdict.uncertain;
  }
  return AnalysisVerdict.notSeen;
}

class OpenAnalysisResponse {
  OpenAnalysisResponse({
    required this.purpose,
    List<OpenCandidate> candidates = const [],
    Map<String, Map<String, AnalysisFinding>> photoFindings = const {},
    this.overflow = false,
    this.modelVersion,
    this.responseId,
  }) : candidates = List.unmodifiable(candidates),
       photoFindings = Map.unmodifiable(
         photoFindings.map(
           (k, v) => MapEntry(k, Map<String, AnalysisFinding>.unmodifiable(v)),
         ),
       );
  final BundlePurpose purpose;
  final List<OpenCandidate> candidates;
  final Map<String, Map<String, AnalysisFinding>> photoFindings;
  final bool overflow;
  final String? modelVersion, responseId;
  void requireInput(List<String> slots, List<OpenSubject> subjects) {
    if (slots.isEmpty ||
        slots.length > 3 ||
        !slots.asMap().entries.every((e) => e.value == 'P${e.key + 1}') ||
        overflow) {
      throw const AnalysisFailure('INVALID_AI_RESPONSE');
    }
    bool validFinding(AnalysisFinding f) => _validText(f.reason, 120);
    if (purpose == BundlePurpose.discovery) {
      if (subjects.isNotEmpty ||
          photoFindings.isNotEmpty ||
          candidates.length > 20 ||
          candidates.map((c) => c.key).toSet().length != candidates.length ||
          candidates.any(
            (c) =>
                !RegExp(r'^C(?:[1-9]|1[0-9]|20)$').hasMatch(c.key) ||
                !_validText(c.name, 80) ||
                c.observations.isEmpty ||
                !c.observations.keys.every(slots.contains) ||
                c.observations.values.any(
                  (f) =>
                      !validFinding(f) || f.verdict == AnalysisVerdict.notSeen,
                ),
          )) {
        throw const AnalysisFailure('INVALID_AI_RESPONSE');
      }
    } else {
      encodeOpenSubjects(purpose, subjects);
      final keys = subjects.map((s) => s.key).toSet();
      if (candidates.isNotEmpty ||
          photoFindings.length != slots.length ||
          !photoFindings.keys.every(slots.contains) ||
          photoFindings.values.any(
            (rows) =>
                rows.length != keys.length ||
                !rows.keys.every(keys.contains) ||
                rows.values.any((f) => !validFinding(f)),
          )) {
        throw const AnalysisFailure('INVALID_AI_RESPONSE');
      }
    }
  }

  AnalysisVerdict aggregate(String key, {bool indistinguishable = false}) {
    final value = purpose == BundlePurpose.discovery
        ? candidates
              .firstWhere(
                (c) => c.key == key,
                orElse: () =>
                    throw const AnalysisFailure('INVALID_AI_RESPONSE'),
              )
              .aggregate
        : _aggregate(
            photoFindings.values.map(
              (rows) =>
                  rows[key] ??
                  (throw const AnalysisFailure('INVALID_AI_RESPONSE')),
            ),
          );
    return indistinguishable ? AnalysisVerdict.uncertain : value;
  }
}

bool _fields(Map<String, dynamic> data, Set<String> keys) =>
    data.length == keys.length && data.keys.every(keys.contains);

bool _fieldsWithOptional(
  Map<String, dynamic> data,
  Set<String> required,
  String optional,
) =>
    required.every(data.containsKey) &&
    data.keys.every((key) => required.contains(key) || key == optional);

PackingCategory? parseSuggestedPackingCategory(Object? value) => PackingCategory
    .values
    .where((category) => category.name == value)
    .firstOrNull;

PhotoEvidenceBox? decodeStoredOpenBox(Object? text) {
  if (text is! String || text.length > 256) return null;
  try {
    return PhotoEvidenceBox.fromJson(jsonDecode(text));
  } on FormatException {
    return null;
  }
}

AnalysisFinding _finding(Map<String, dynamic> row) {
  if (row['verdict'] is! String ||
      row['reason'] is! String ||
      !_validText(row['reason'] as String, 120)) {
    throw const FormatException();
  }
  final verdict = AnalysisVerdict.fromKey(row['verdict'] as String);
  return AnalysisFinding(
    verdict,
    (row['reason'] as String).trim(),
    box: verdict == AnalysisVerdict.seen
        ? PhotoEvidenceBox.fromJson(row['box'])
        : null,
  );
}

OpenAnalysisResponse parseOpenAnalysisResponse(
  String text,
  List<String> slots,
  BundlePurpose purpose,
  List<OpenSubject> subjects,
) {
  try {
    if (utf8.encode(text).length > 32768) throw const FormatException();
    final data = jsonDecode(text);
    if (data is! Map<String, dynamic> ||
        data['schemaVersion'] is! int ||
        data['schemaVersion'] != 3 ||
        data['purpose'] != purpose.name) {
      throw const FormatException();
    }
    late OpenAnalysisResponse response;
    if (purpose == BundlePurpose.discovery) {
      if (!_fields(data, {
            'schemaVersion',
            'purpose',
            'overflow',
            'candidates',
          }) ||
          data['overflow'] is! bool ||
          data['candidates'] is! List) {
        throw const FormatException();
      }
      final candidates = <OpenCandidate>[];
      for (final candidate in data['candidates'] as List) {
        if (candidate is! Map<String, dynamic> ||
            !_fieldsWithOptional(candidate, {
              'key',
              'name',
              'observations',
            }, 'category') ||
            candidate['key'] is! String ||
            candidate['name'] is! String ||
            candidate['observations'] is! List) {
          throw const FormatException();
        }
        final observations = <String, AnalysisFinding>{};
        for (final row in candidate['observations'] as List) {
          if (row is! Map<String, dynamic> ||
              !_fieldsWithOptional(row, {'slot', 'verdict', 'reason'}, 'box') ||
              row['slot'] is! String ||
              observations.containsKey(row['slot'])) {
            throw const FormatException();
          }
          observations[row['slot'] as String] = _finding(row);
        }
        candidates.add(
          OpenCandidate(
            key: candidate['key'] as String,
            name: candidate['name'] as String,
            observations: observations,
            suggestedCategory: parseSuggestedPackingCategory(
              candidate['category'],
            ),
          ),
        );
      }
      response = OpenAnalysisResponse(
        purpose: purpose,
        candidates: candidates,
        overflow: data['overflow'] as bool,
      );
    } else {
      if (!_fields(data, {'schemaVersion', 'purpose', 'photos'}) ||
          data['photos'] is! List) {
        throw const FormatException();
      }
      final photos = <String, Map<String, AnalysisFinding>>{};
      for (final photo in data['photos'] as List) {
        if (photo is! Map<String, dynamic> ||
            !_fields(photo, {'slot', 'results'}) ||
            photo['slot'] is! String ||
            photo['results'] is! List ||
            photos.containsKey(photo['slot'])) {
          throw const FormatException();
        }
        final rows = <String, AnalysisFinding>{};
        for (final row in photo['results'] as List) {
          if (row is! Map<String, dynamic> ||
              !_fieldsWithOptional(row, {'key', 'verdict', 'reason'}, 'box') ||
              row['key'] is! String ||
              rows.containsKey(row['key'])) {
            throw const FormatException();
          }
          rows[row['key'] as String] = _finding(row);
        }
        photos[photo['slot'] as String] = rows;
      }
      response = OpenAnalysisResponse(purpose: purpose, photoFindings: photos);
    }
    response.requireInput(slots, subjects);
    return response;
  } catch (_) {
    throw const AnalysisFailure('INVALID_AI_RESPONSE');
  }
}

class OpenRequest {
  OpenRequest({
    required this.id,
    required this.set,
    required this.requestId,
    required this.inputKey,
    required this.purpose,
    List<OpenSubject> subjects = const [],
    this.fullContextKey = '',
    this.model = analysisModel,
    this.promptVersion = openPromptVersion,
  }) : subjects = List.unmodifiable(subjects);
  final int id;
  final BundlePhotoSet set;
  final String requestId, inputKey, fullContextKey, model, promptVersion;
  final BundlePurpose purpose;
  final List<OpenSubject> subjects;
  String get ownerId => set.ownerId;
  int get tripId => set.tripId;
  ChecklistStage get stage => set.stage;
}

class OpenPhotoFinding {
  const OpenPhotoFinding({
    required this.slot,
    required this.photoId,
    required this.finding,
  });
  final String slot, photoId;
  final AnalysisFinding finding;
}

class OpenResult {
  OpenResult({
    required this.analysisId,
    required this.itemId,
    required this.subjectKey,
    required this.photoContextKey,
    required this.purpose,
    required this.comparisonName,
    this.hint = '',
    this.profileRevision = 0,
    this.contextRevision = 0,
    required this.original,
    this.override,
    this.userUpdatedAtUtcMs,
    required this.completedAtUtcMs,
    this.model = analysisModel,
    this.promptVersion = openPromptVersion,
    this.aggregationVersion = openAggregationVersion,
    this.stale = false,
    this.indistinguishable = false,
    this.analysisPhotos,
    List<OpenPhotoFinding> findings = const [],
  }) : findings = List.unmodifiable(findings);
  final int analysisId,
      itemId,
      profileRevision,
      contextRevision,
      completedAtUtcMs;
  final int? userUpdatedAtUtcMs;
  final String subjectKey,
      photoContextKey,
      comparisonName,
      hint,
      model,
      promptVersion,
      aggregationVersion;
  final BundlePurpose purpose;
  final AnalysisVerdict original;
  final AnalysisVerdict? override;
  final bool stale, indistinguishable;
  final BundlePhotoSet? analysisPhotos;
  final List<OpenPhotoFinding> findings;
  AnalysisVerdict get effective => override ?? original;
}

class OpenOverview {
  OpenOverview({
    required this.set,
    List<OpenProfile> profiles = const [],
    Map<int, OpenResult> results = const {},
    Map<int, OpenResult> staleResults = const {},
    this.latestState,
    this.latestRequestId,
    this.latestFailureCode,
    this.discoveryState,
    this.discoveryRequestId,
  }) : profiles = List.unmodifiable(profiles),
       results = Map.unmodifiable(results),
       staleResults = Map.unmodifiable(staleResults);
  final BundlePhotoSet set;
  final List<OpenProfile> profiles;
  final Map<int, OpenResult> results, staleResults;
  final AnalysisRunState? latestState, discoveryState;
  final String? latestRequestId, latestFailureCode, discoveryRequestId;
}

class OpenExistingItem {
  const OpenExistingItem({
    required this.itemId,
    required this.name,
    this.comparisonName,
  });
  final int itemId;
  final String name;
  final String? comparisonName;
}

class OpenReview {
  OpenReview({
    required this.request,
    required this.response,
    List<OpenExistingItem> existingItems = const [],
  }) : existingItems = List.unmodifiable(existingItems);
  final OpenRequest request;
  final OpenAnalysisResponse response;
  final List<OpenExistingItem> existingItems;
  List<OpenExistingItem> conflictsFor(String name) => existingItems
      .where(
        (e) =>
            _groupKey(e.name) == _groupKey(name) ||
            (e.comparisonName != null &&
                _groupKey(e.comparisonName!) == _groupKey(name)),
      )
      .toList(growable: false);
}

class OpenChoice {
  const OpenChoice({
    required this.candidateKey,
    required this.name,
    this.quantity = 1,
    this.memo = '',
    this.selected = true,
    this.allowDuplicate = false,
    required this.quantityConfirmed,
    this.hint = '',
    this.category = PackingCategory.unclassified,
  });
  final String candidateKey, name, memo, hint;
  final int quantity;
  final bool selected, allowDuplicate, quantityConfirmed;
  final PackingCategory category;
}

class OpenReceipt {
  OpenReceipt({
    required this.analysisId,
    required this.inputKey,
    required Map<String, int> itemIds,
  }) : itemIds = Map.unmodifiable(itemIds);
  final int analysisId;
  final String inputKey;
  final Map<String, int> itemIds;
  int get batchId => analysisId;
}

typedef OpenApplyReceipt = OpenReceipt;
