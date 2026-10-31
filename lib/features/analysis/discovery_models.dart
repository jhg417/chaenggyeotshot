import 'dart:convert';

import '../photos/photo_models.dart';
import 'analysis_models.dart';

enum DiscoveryState {
  pending,
  ready,
  applied,
  failed,
  cancelled,
  interrupted,
  discarded,
}

class DiscoveryRequest {
  const DiscoveryRequest({
    required this.id,
    required this.ownerId,
    required this.tripId,
    required this.photo,
    required this.requestId,
    this.catalogVersion = analysisCatalogVersion,
    this.model = analysisModel,
  });
  final int id;
  final String ownerId;
  final int tripId;
  final StagePhoto photo;
  final String requestId;
  final String catalogVersion;
  final String model;
  List<AnalysisKind> get kinds => AnalysisKind.values;
}

class DiscoveryBatch {
  DiscoveryBatch({
    required this.request,
    required this.state,
    required Map<AnalysisKind, AnalysisFinding> findings,
    this.completedAtUtcMs,
    this.failureCode,
  }) : findings = Map.unmodifiable(findings);
  final DiscoveryRequest request;
  final DiscoveryState state;
  final Map<AnalysisKind, AnalysisFinding> findings;
  final int? completedAtUtcMs;
  final String? failureCode;
  int get id => request.id;
}

class DiscoveryExistingItem {
  const DiscoveryExistingItem({
    required this.itemId,
    required this.name,
    required this.kind,
    required this.revision,
  });
  final int itemId;
  final String name;
  final AnalysisKind? kind;
  final int revision;
}

class DiscoveryReview {
  DiscoveryReview({
    required this.batch,
    required List<DiscoveryExistingItem> existingItems,
  }) : existingItems = List.unmodifiable(existingItems);
  final DiscoveryBatch batch;
  final List<DiscoveryExistingItem> existingItems;
  List<DiscoveryExistingItem> conflictsFor(AnalysisKind kind, String name) =>
      existingItems
          .where((item) => item.kind == kind || item.name.trim() == name.trim())
          .toList(growable: false);
  List<DiscoveryChoice> get defaultChoices => [
    for (final kind in AnalysisKind.values)
      if (batch.findings[kind]?.verdict != AnalysisVerdict.notSeen &&
          batch.findings.containsKey(kind))
        DiscoveryChoice(
          kind: kind,
          name: kind.label,
          selected:
              batch.findings[kind]!.verdict == AnalysisVerdict.seen &&
              conflictsFor(kind, kind.label).isEmpty,
        ),
  ];
}

class DiscoveryChoice {
  const DiscoveryChoice({
    required this.kind,
    required this.name,
    this.quantity = 1,
    this.memo = '',
    this.selected = true,
    this.allowDuplicate = false,
  });
  final AnalysisKind kind;
  final String name;
  final int quantity;
  final String memo;
  final bool selected;
  final bool allowDuplicate;
}

class DiscoveryReceipt {
  DiscoveryReceipt({
    required this.batchId,
    required Map<AnalysisKind, int> itemIds,
  }) : itemIds = Map.unmodifiable(itemIds);
  final int batchId;
  final Map<AnalysisKind, int> itemIds;
}

class DiscoveryConflict implements Exception {
  const DiscoveryConflict(this.review);
  final DiscoveryReview review;
}

String discoveryPayloadKey(List<DiscoveryChoice> choices) {
  final selected = choices.where((choice) => choice.selected).toList()
    ..sort((a, b) => a.kind.index.compareTo(b.kind.index));
  if (selected.isEmpty ||
      selected.map((choice) => choice.kind).toSet().length != selected.length ||
      selected.any(
        (choice) => choice.name.trim().isEmpty || choice.quantity < 1,
      )) {
    throw const AnalysisFailure('INVALID_INPUT');
  }
  return jsonEncode([
    for (final choice in selected)
      [
        choice.kind.key,
        choice.name.trim(),
        choice.quantity,
        choice.memo.trim(),
        choice.allowDuplicate,
      ],
  ]);
}
