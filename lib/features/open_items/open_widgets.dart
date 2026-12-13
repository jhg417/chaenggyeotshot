import 'package:flutter/material.dart';

import '../analysis/analysis_models.dart';

import '../bundles/bundle_coordinator.dart';
import '../bundles/bundle_models.dart';
import '../bundles/bundle_widgets.dart';
import '../storage/storage_failure.dart';
import '../trips/trip_models.dart';
import 'open_discovery_review.dart';
import 'open_models.dart';
import 'open_preparation_layout.dart';
import 'open_transmission_page.dart';

export 'open_discovery_review.dart' show OpenDiscoveryDialog;
export 'open_profile_editor.dart' show showOpenProfileDialog;
export 'open_transmission_page.dart' show OpenTransmissionPage;

/// Shared UI flow for the inline action and the explicitly saved photo editor.
Future<void> runOpenAnalysis(
  BuildContext context,
  BundleCoordinator c,
  int trip,
  ChecklistStage stage,
  BundlePurpose purpose, {
  required List<PackingItem> items,
  List<PackingItem>? allItems,
  String tripName = '',
  ValueChanged<bool>? onPushing,
  bool retry = false,
  bool Function()? isCurrent,
  Future<void> Function()? onItemsAdded,
  Future<void> Function(OpenOverview)? onAnalysisSaved,
  VoidCallback? onRequestStarted,
  VoidCallback? onRequestFailed,
}) async {
  var before = c.openOverview(trip, stage);
  if (before == null || c.busy || c.draft != null) return;
  if (!retry && purpose == BundlePurpose.comparison && items.isEmpty) return;
  final generation = c.contextGeneration;
  bool ownerCurrent() => context.mounted && (isCurrent?.call() ?? true);
  bool current() => ownerCurrent() && c.current(generation);
  List<int>? ids;
  if (!retry) {
    final selected = await pushOpenPreparation<OpenTargetSelection>(
      context,
      OpenTransmissionPage(
        coordinator: c,
        tripId: trip,
        tripName: tripName,
        stage: stage,
        purpose: purpose,
        initial: before,
        items: items,
        allItems: allItems ?? items,
        isCurrent: current,
      ),
      onPushing: onPushing,
    );
    if (!current() || selected == null) return;
    before = selected.overview;
    ids = selected.itemIds;
    c.transmissionAcknowledged = true;
  } else {
    try {
      await resumeBundleStorageForRetry(c);
      if (!context.mounted || !current()) return;
    } catch (failure) {
      if (context.mounted && current()) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(StorageFailure.classify(failure).message)),
        );
      }
      return;
    }
  }
  final operation = retry
      ? c.retryOpenSave()
      : c.startOpen(trip, stage, purpose, itemIds: ids, expected: before);
  final requestGeneration = c.contextGeneration;
  onRequestStarted?.call();
  final ok = await operation;
  if (!context.mounted || !ownerCurrent() || !c.current(requestGeneration)) {
    return;
  }
  if (!ok) {
    onRequestFailed?.call();
    return;
  }
  if (stage == ChecklistStage.returning) {
    final value = c.openOverview(trip, stage);
    if (value != null) await onAnalysisSaved?.call(value);
  } else if (purpose == BundlePurpose.discovery) {
    await reviewOpenDiscovery(
      context,
      c,
      trip,
      tripName: tripName,
      onPushing: onPushing,
      isCurrent: ownerCurrent,
      onItemsAdded: onItemsAdded,
    );
  }
}

Future<void> reviewOpenDiscovery(
  BuildContext context,
  BundleCoordinator c,
  int trip, {
  String tripName = '',
  ValueChanged<bool>? onPushing,
  bool Function()? isCurrent,
  Future<void> Function()? onItemsAdded,
}) async {
  final generation = c.contextGeneration;
  bool current() =>
      context.mounted && c.current(generation) && (isCurrent?.call() ?? true);
  try {
    final review = await c.prepareOpenDiscovery(trip);
    if (!context.mounted ||
        !current() ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    if (review == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('검토할 후보가 없어요. 사진에서 준비물을 찾은 뒤 다시 확인해주세요.')),
      );
      return;
    }
    await pushOpenPreparation<OpenReceipt>(
      context,
      OpenDiscoveryDialog(
        review: review,
        tripName: tripName,
        onApply: (review, choices) async {
          final receipt = await c.applyOpenDiscovery(review, choices);
          try {
            if (current()) await onItemsAdded?.call();
          } catch (_) {
            if (context.mounted && current()) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('준비물을 추가했어요. 목록을 다시 열어 확인해주세요.')),
              );
            }
          }
          return receipt;
        },
        coordinator: c,
      ),
      onPushing: onPushing,
    );
  } catch (_) {
    if (context.mounted && current()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('후보를 불러오지 못했어요. 기존 목록과 사진은 유지돼요. 다시 시도해주세요.'),
        ),
      );
    }
  }
}

class OpenAnalysisSection extends StatefulWidget {
  const OpenAnalysisSection({
    super.key,
    required this.coordinator,
    required this.tripId,
    required this.stage,
    required this.items,
    this.allItems,
    this.tripName = '',
    this.onPushing,
    this.onItemsAdded,
    this.onAnalysisSaved,
  });
  final BundleCoordinator coordinator;
  final int tripId;
  final ChecklistStage stage;
  final List<PackingItem> items;
  final List<PackingItem>? allItems;
  final String tripName;
  final ValueChanged<bool>? onPushing;
  final Future<void> Function()? onItemsAdded;
  final Future<void> Function(OpenOverview)? onAnalysisSaved;
  @override
  State<OpenAnalysisSection> createState() => _OpenAnalysisSectionState();
}

class _OpenAnalysisSectionState extends State<OpenAnalysisSection> {
  bool _opening = false;
  int _openingGeneration = 0;
  Future<void> _run(BundlePurpose purpose, {bool retry = false}) async {
    if (_opening) return;
    final openingGeneration = ++_openingGeneration;
    final c = widget.coordinator, trip = widget.tripId, stage = widget.stage;
    setState(() => _opening = true);
    try {
      await runOpenAnalysis(
        context,
        c,
        trip,
        stage,
        purpose,
        items: widget.items,
        allItems: widget.allItems,
        tripName: widget.tripName,
        onPushing: widget.onPushing,
        retry: retry,
        isCurrent: () =>
            mounted &&
            identical(c, widget.coordinator) &&
            trip == widget.tripId &&
            stage == widget.stage,
        onItemsAdded: widget.onItemsAdded,
        onAnalysisSaved: widget.onAnalysisSaved,
        onRequestStarted: () {
          if (mounted && _openingGeneration == openingGeneration) {
            setState(() => _opening = false);
          }
        },
      );
    } finally {
      if (mounted && _openingGeneration == openingGeneration) {
        setState(() => _opening = false);
      }
    }
  }

  Future<void> _review() async {
    if (_opening) return;
    final openingGeneration = ++_openingGeneration;
    final c = widget.coordinator, trip = widget.tripId, stage = widget.stage;
    setState(() => _opening = true);
    try {
      await reviewOpenDiscovery(
        context,
        c,
        trip,
        tripName: widget.tripName,
        onPushing: widget.onPushing,
        isCurrent: () =>
            mounted &&
            identical(c, widget.coordinator) &&
            trip == widget.tripId &&
            stage == widget.stage,
        onItemsAdded: widget.onItemsAdded,
      );
    } finally {
      if (mounted && _openingGeneration == openingGeneration) {
        setState(() => _opening = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.coordinator,
        value = c.openOverview(widget.tripId, widget.stage),
        departure = widget.stage == ChecklistStage.departure;
    final enabled =
        !_opening &&
        !c.busy &&
        c.draft == null &&
        !c.hasUnsavedResult &&
        value?.set.photos.isNotEmpty == true;
    final comparison = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton(
          key: const Key('bundle-comparison'),
          onPressed: enabled && widget.items.isNotEmpty
              ? () => _run(BundlePurpose.comparison)
              : null,
          child: Text(departure ? '등록 목록과 사진 대조' : '복귀 사진 분석'),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (departure) ...[
          FilledButton(
            key: const Key('bundle-discovery'),
            onPressed: enabled ? () => _run(BundlePurpose.discovery) : null,
            child: const Text('사진에서 준비물 찾기'),
          ),
          if (value?.discoveryRequestId != null &&
              c.pendingCandidateCount(widget.tripId) != 0)
            TextButton(
              key: const Key('bundle-review'),
              onPressed: !c.busy && !_opening ? _review : null,
              child: Text(
                _opening
                    ? '후보 확인 중…'
                    : '찾은 준비물 확인${c.pendingCandidateCount(widget.tripId) == null ? '' : ' · ${c.pendingCandidateCount(widget.tripId)}개'}',
              ),
            ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('기존 목록 대조 (선택)'),
            children: [comparison],
          ),
        ] else
          comparison,
        if (c.busy && c.activityFor(widget.tripId, widget.stage) == null)
          Text(c.writing ? '변경 사항 저장 중…' : '진행 중인 작업이 끝나면 분석할 수 있어요.'),
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text('사진 결과는 참고 정보예요. 실제 준비·회수는 직접 체크해주세요.'),
        ),
        if (c.hasUnsavedResult)
          OutlinedButton(
            onPressed: !c.busy
                ? () => _run(
                    departure
                        ? BundlePurpose.discovery
                        : BundlePurpose.comparison,
                    retry: true,
                  )
                : null,
            child: const Text('받은 결과만 다시 저장'),
          ),
        if (c.error != null)
          Semantics(
            liveRegion: true,
            child: Text(
              c.error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (value?.latestState != null &&
            value!.latestState != AnalysisRunState.succeeded &&
            value.latestState != AnalysisRunState.pending)
          Text(
            '최근 대조: ${value.latestFailureCode == null ? '중단됨' : AnalysisFailure(value.latestFailureCode!).message}',
          ),
      ],
    );
  }
}

class OpenResultRow extends StatelessWidget {
  const OpenResultRow({
    super.key,
    required this.coordinator,
    required this.tripId,
    required this.stage,
    required this.item,
    required this.itemBuilder,
    required this.openEvidence,
  });

  final BundleCoordinator coordinator;
  final int tripId;
  final ChecklistStage stage;
  final PackingItem item;
  final Widget Function(String status, VoidCallback? openEvidence) itemBuilder;
  final VoidCallback openEvidence;

  @override
  Widget build(BuildContext context) {
    final overview = coordinator.openOverview(tripId, stage);
    final result =
        overview?.results[item.id] ?? overview?.staleResults[item.id];
    final legacy = coordinator.overview(tripId, stage);
    final hasOld =
        legacy?.results.containsKey(item.id) == true ||
        (legacy?.set.isLegacy == true &&
            coordinator.legacy
                    ?.overview(tripId, stage)
                    ?.results
                    .containsKey(item.id) ==
                true);
    final latestId =
        overview?.results.values.fold<int>(
          0,
          (latest, entry) =>
              entry.analysisId > latest ? entry.analysisId : latest,
        ) ??
        0;
    final status = result == null
        ? hasOld
              ? '사진: 지난 분석'
              : overview?.profiles.any(
                      (profile) => profile.itemId == item.id,
                    ) !=
                    true
              ? '사진: 대조 이름 미확인'
              : '사진: 미분석'
        : result.stale
        ? '사진: 재분석 필요'
        : '사진: ${result.effective.label}${result.override == null ? '' : ' · 사용자 수정'}${result.analysisId < latestId ? ' · 이전 분석' : ''}';
    return itemBuilder(status, result != null || hasOld ? openEvidence : null);
  }
}
