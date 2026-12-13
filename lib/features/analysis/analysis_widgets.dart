import 'package:flutter/material.dart';

import '../trips/trip_models.dart';
import 'analysis_coordinator.dart';
import 'analysis_models.dart';
import 'discovery_models.dart';
import 'discovery_widgets.dart';

String _stageName(ChecklistStage stage) =>
    stage == ChecklistStage.departure ? '출발' : '복귀';
String _time(int value) => DateTime.fromMillisecondsSinceEpoch(
  value,
  isUtc: true,
).toLocal().toString().split('.').first;

Future<bool> _confirmTransmission(
  BuildContext context,
  AnalysisCoordinator analysis, {
  bool discovery = false,
}) async {
  if (!analysis.configured) {
    await showDialog<void>(
      context: context,
      useRootNavigator: false,
      builder: (context) => AlertDialog(
        title: const Text('AI 연결 준비'),
        scrollable: true,
        content: const Text(
          '개발자가 Firebase AI 연결 설정을 완료하면 사진을 분석할 수 있어요.\n\n지금도 사진 보관과 직접 체크·점검 기록을 사용할 수 있어요.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('확인'),
          ),
        ],
      ),
    );
    return false;
  }
  if (analysis.transmissionAcknowledged) return true;
  final consent = await showDialog<bool>(
    context: context,
    useRootNavigator: false,
    builder: (context) => AlertDialog(
      title: const Text('외부 사진 전송'),
      scrollable: true,
      content: Text(
        '이 사진과 ${discovery ? '준비물 후보 정보' : '선택한 물품 종류'}를 Google의 AI 서비스로 보내요. 얼굴·여권·객실 번호 등 개인정보가 없는지 확인해주세요.\n\n사진 처리·보관에는 서비스 이용 조건이 적용돼요. 수량·소유 여부·실제 수납은 직접 확인해요. 전송 후 기다리기를 중단해도 서버 처리는 계속될 수 있어요.\n\n재분석하면 새로운 사용량이 발생할 수 있어요.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(discovery ? '사진 1장 보내고 분석' : '분석 시작'),
        ),
      ],
    ),
  );
  if (!context.mounted || consent != true) return false;
  analysis.transmissionAcknowledged = true;
  return true;
}

class AnalysisSection extends StatefulWidget {
  const AnalysisSection({
    super.key,
    required this.analysis,
    required this.tripId,
    required this.stage,
    required this.items,
    required this.enabled,
    this.onItemsAdded,
    this.onAnalysisSaved,
  });
  final AnalysisCoordinator analysis;
  final int tripId;
  final ChecklistStage stage;
  final List<PackingItem> items;
  final bool enabled;
  final Future<void> Function()? onItemsAdded;

  final Future<void> Function(AnalysisOverview overview)? onAnalysisSaved;

  @override
  State<AnalysisSection> createState() => _AnalysisSectionState();
}

class _AnalysisSectionState extends State<AnalysisSection> {
  int _generation = 0;
  AnalysisCoordinator get analysis => widget.analysis;
  int get tripId => widget.tripId;
  ChecklistStage get stage => widget.stage;
  List<PackingItem> get items => widget.items;
  bool get enabled => widget.enabled;
  Future<void> Function()? get onItemsAdded => widget.onItemsAdded;

  @override
  void didUpdateWidget(covariant AnalysisSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stage != stage ||
        oldWidget.tripId != tripId ||
        oldWidget.analysis != analysis) {
      ++_generation;
    }
  }

  Future<void> _start(BuildContext context, {bool retry = false}) async {
    final generation = _generation;
    final coordinator = analysis;
    final selectedTrip = tripId;
    final selectedStage = stage;
    final onSaved = widget.onAnalysisSaved;
    if (!retry && !await _confirmTransmission(context, coordinator)) return;
    if (!mounted || generation != _generation) return;
    final success = retry
        ? await coordinator.retrySave()
        : await coordinator.start(selectedTrip, selectedStage);
    if (!mounted || generation != _generation || !success) return;
    final overview = coordinator.overview(selectedTrip, selectedStage);
    if (selectedStage == ChecklistStage.returning &&
        overview?.latestState == AnalysisRunState.succeeded &&
        overview?.photoId != null) {
      await onSaved?.call(overview!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final overview = analysis.overview(tripId, stage);
    final running = analysis.runningFor(tripId, stage);
    final retry = analysis.canRetrySave(tripId, stage);
    final error = analysis.errorFor(tripId, stage);
    final mappings =
        overview?.mappings.where((m) => m.kind != null).length ?? 0;
    final comparison = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          stage == ChecklistStage.departure
              ? '기존 준비물의 사진 판정'
              : '${_stageName(stage)} 사진 분석',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (stage == ChecklistStage.departure)
          const Text('이미 등록한 목록을 사진과 대조해요. 새 준비물은 위의 사진에서 준비물 찾기로 추가할 수 있어요.'),
        Text(
          '분석 종류 ${overview?.kinds.length ?? 0}개 · 연결 준비물 $mappings항목',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 4),
        Text(
          '시험용 후보 · 최종 지원 품목 확인 중\n사진 판정은 직접 완료 체크와 별개예요.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            OutlinedButton.icon(
              key: Key('analysis-start-${stage.name}'),
              onPressed:
                  enabled &&
                      !analysis.busy &&
                      !analysis.writing &&
                      !analysis.hasUnsavedResult
                  ? () => _start(context)
                  : null,
              icon: const Icon(Icons.image_search_outlined),
              label: Text(
                stage == ChecklistStage.departure
                    ? '등록 목록과 사진 대조'
                    : overview?.results.isNotEmpty == true
                    ? '다시 분석'
                    : '사진 분석',
              ),
            ),
            TextButton(
              key: Key('analysis-kinds-${stage.name}'),
              onPressed: enabled && !analysis.writing && items.isNotEmpty
                  ? () => showDialog<void>(
                      context: context,
                      useRootNavigator: false,
                      builder: (_) => _KindListDialog(
                        analysis: analysis,
                        tripId: tripId,
                        stage: stage,
                        items: items,
                      ),
                    )
                  : null,
              child: const Text('분석 종류 설정'),
            ),
            if (retry)
              FilledButton(
                onPressed: enabled ? () => _start(context, retry: true) : null,
                child: const Text('결과 저장 다시 시도'),
              ),
            if (analysis.busy || analysis.hasUnsavedResult)
              TextButton(
                onPressed: () => analysis.cancelForTrip(tripId),
                child: Text(
                  !analysis.hasUnsavedResult
                      ? '결과 기다리기 중단'
                      : analysis.busy
                      ? '결과 저장 대기 중단'
                      : '받은 결과 버리기',
                ),
              ),
          ],
        ),
        if (running)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      overview?.results.isNotEmpty == true
                          ? '재분석 중 · 이전 결과를 표시해요'
                          : '사진 분석 중 · 직접 점검은 계속할 수 있어요',
                    ),
                  ),
                ],
              ),
            ),
          )
        else if (!analysis.discoveringFor(tripId) &&
            !analysis.canRetryDiscoverySave(tripId) &&
            (analysis.busy || (analysis.hasUnsavedResult && !retry)))
          const Text('다른 단계의 분석을 마치거나 취소한 뒤 다시 분석할 수 있어요.'),
        if (overview?.catalogChanged == true)
          const Text('종류 기준이 바뀌어 재분석이 필요해요.'),
        if (overview?.photoId == null) const Text('현재 단계에 사용할 사진을 먼저 추가해주세요.'),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ),
      ],
    );
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (stage == ChecklistStage.departure &&
                analysis.discoverySupported)
              _DiscoverySection(
                analysis: analysis,
                tripId: tripId,
                enabled: enabled,
                onItemsAdded: onItemsAdded,
              ),
            if (stage == ChecklistStage.departure)
              ExpansionTile(
                key: const Key('departure-comparison-expand'),
                title: const Text('기존 목록과 사진 대조(선택)'),
                tilePadding: EdgeInsets.zero,
                children: [comparison],
              )
            else
              comparison,
          ],
        ),
      ),
    );
  }
}

class _DiscoverySection extends StatefulWidget {
  const _DiscoverySection({
    required this.analysis,
    required this.tripId,
    required this.enabled,
    this.onItemsAdded,
  });
  final AnalysisCoordinator analysis;
  final int tripId;
  final bool enabled;
  final Future<void> Function()? onItemsAdded;
  @override
  State<_DiscoverySection> createState() => _DiscoverySectionState();
}

class _DiscoverySectionState extends State<_DiscoverySection> {
  bool _opening = false;

  Future<void> _open({bool start = false}) async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      if (start) {
        if (!await _confirmTransmission(
          context,
          widget.analysis,
          discovery: true,
        )) {
          return;
        }
        if (!mounted) return;
        final success = await widget.analysis.startDiscovery(widget.tripId);
        if (!mounted || !success) return;
      }
      final review = await widget.analysis.prepareDiscovery(widget.tripId);
      if (!mounted) {
        await widget.analysis.cancelForTrip(widget.tripId);
        return;
      }
      if (review == null) return;
      final receipt = await showDialog<DiscoveryReceipt>(
        context: context,
        useRootNavigator: false,
        barrierDismissible: false,
        builder: (_) => DiscoveryReviewDialog(
          review: review,
          onApply: widget.analysis.applyDiscovery,
          onRefresh: () => widget.analysis.prepareDiscovery(widget.tripId),
        ),
      );
      await widget.analysis.cancelForTrip(widget.tripId);
      if (!mounted || receipt == null) return;
      await widget.onItemsAdded?.call();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('후보를 열지 못했어요. 다시 시도해주세요.')),
        );
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final analysis = widget.analysis;
    final ready =
        analysis.discovery(widget.tripId)?.state == DiscoveryState.ready;
    final retry = analysis.canRetryDiscoverySave(widget.tripId);
    final error = analysis.discoveryErrorFor(widget.tripId);
    final canAct =
        widget.enabled &&
        !_opening &&
        !analysis.busy &&
        !analysis.writing &&
        !analysis.hasUnsavedResult;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('출발 사진으로 목록 만들기', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        const Text(
          '등록한 준비물이 없어도 사진에서 후보를 찾아요. 검토한 항목만 추가하며, 수동 등록도 계속 사용할 수 있어요.',
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            FilledButton.icon(
              key: const Key('discovery-start-departure'),
              onPressed: canAct ? () => _open(start: true) : null,
              icon: const Icon(Icons.image_search_outlined),
              label: const Text('사진에서 준비물 찾기'),
            ),
            if (ready)
              OutlinedButton(
                key: const Key('discovery-review-departure'),
                onPressed: canAct ? () => _open() : null,
                child: const Text('추가 대기 후보 검토'),
              ),
            if (retry)
              OutlinedButton(
                onPressed: widget.enabled && !analysis.writing
                    ? () async {
                        if (await analysis.retryDiscoverySave() && mounted) {
                          await _open();
                        }
                      }
                    : null,
                child: const Text('후보 저장 다시 시도'),
              ),
          ],
        ),
        if (analysis.discoveringFor(widget.tripId))
          Semantics(
            liveRegion: true,
            child: const Text('사진에서 후보를 찾는 중 · 직접 점검은 계속할 수 있어요.'),
          ),
        if (ready) const Text('이전 후보를 검토할 수 있어요. 추가 전 이름·수량·소유 여부를 확인해주세요.'),
        if (error != null)
          Semantics(
            liveRegion: true,
            child: Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        const SizedBox(height: 16),
        const Divider(),
        const SizedBox(height: 8),
      ],
    );
  }
}

class AnalysisResultRow extends StatelessWidget {
  const AnalysisResultRow({
    super.key,
    required this.analysis,
    required this.tripId,
    required this.stage,
    required this.item,
    required this.enabled,
  });
  final AnalysisCoordinator analysis;
  final int tripId;
  final ChecklistStage stage;
  final PackingItem item;
  final bool enabled;
  @override
  Widget build(BuildContext context) {
    final overview = analysis.overview(tripId, stage);
    final result = overview?.results[item.id];
    final kind = overview?.mappingFor(item.id).kind;
    final text = kind == null
        ? '수동 점검'
        : result == null
        ? '사진 판정: 미분석'
        : '사진 판정: ${result.effective.label}${result.override == null ? '' : ' · 사용자 수정'}';
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(56, 0, 8, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(text, style: Theme.of(context).textTheme.bodySmall),
              ),
            ),
            if (result != null)
              TextButton(
                key: Key('analysis-result-${item.id}'),
                onPressed: enabled && !analysis.writing
                    ? () => showDialog<void>(
                        context: context,
                        useRootNavigator: false,
                        barrierDismissible: false,
                        builder: (_) => _VerdictDialog(
                          analysis: analysis,
                          tripId: tripId,
                          stage: stage,
                          item: item,
                          result: result,
                        ),
                      )
                    : null,
                child: const Text('판정 보기'),
              ),
          ],
        ),
      ),
    );
  }
}

Future<void> showAnalysisKindDialog(
  BuildContext context,
  AnalysisCoordinator analysis,
  int tripId,
  PackingItem item,
  ChecklistStage stage,
) => showDialog<void>(
  context: context,
  useRootNavigator: false,
  barrierDismissible: false,
  builder: (_) => _KindDialog(
    analysis: analysis,
    tripId: tripId,
    item: item,
    initial: analysis.overview(tripId, stage)?.mappingFor(item.id).kind,
  ),
);

class _KindListDialog extends StatelessWidget {
  const _KindListDialog({
    required this.analysis,
    required this.tripId,
    required this.stage,
    required this.items,
  });
  final AnalysisCoordinator analysis;
  final int tripId;
  final ChecklistStage stage;
  final List<PackingItem> items;
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('분석 종류 설정'),
    scrollable: true,
    content: SizedBox(
      width: 360,
      child: AnimatedBuilder(
        animation: analysis,
        builder: (context, _) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('이름만 보고 자동 연결하지 않아요. 실제 물품에 맞는 시험용 종류를 선택해주세요.'),
            for (final item in items)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(item.name),
                subtitle: Text(
                  analysis
                          .overview(tripId, stage)
                          ?.mappingFor(item.id)
                          .kind
                          ?.label ??
                      '수동 점검',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: analysis.writing
                    ? null
                    : () => showAnalysisKindDialog(
                        context,
                        analysis,
                        tripId,
                        item,
                        stage,
                      ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('닫기'),
      ),
    ],
  );
}

class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    checked: selected,
    inMutuallyExclusiveGroup: true,
    child: ListTile(
      contentPadding: EdgeInsets.zero,
      selected: selected,
      leading: ExcludeSemantics(
        child: Icon(
          selected ? Icons.radio_button_checked : Icons.radio_button_off,
        ),
      ),
      title: Text(label),
      onTap: onTap,
    ),
  );
}

class _KindDialog extends StatefulWidget {
  const _KindDialog({
    required this.analysis,
    required this.tripId,
    required this.item,
    required this.initial,
  });
  final AnalysisCoordinator analysis;
  final int tripId;
  final PackingItem item;
  final AnalysisKind? initial;
  @override
  State<_KindDialog> createState() => _KindDialogState();
}

class _KindDialogState extends State<_KindDialog> {
  late AnalysisKind? _kind = widget.initial;
  bool _busy = false;
  String? _error;
  Future<void> _save() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.analysis.setKind(widget.tripId, widget.item.id, _kind);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error is AnalysisFailure
              ? error.message
              : const AnalysisFailure('SAVE_FAILED').message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: const Text('사진 분석 종류'),
      scrollable: true,
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.item.name),
            const SizedBox(height: 8),
            const Text('시험용 후보예요. 종류를 바꿔도 이름·수량·직접 체크는 유지돼요.'),
            _Choice(
              key: const Key('kind-manual'),
              label: '수동 점검',
              selected: _kind == null,
              onTap: _busy ? null : () => setState(() => _kind = null),
            ),
            for (final kind in AnalysisKind.values)
              _Choice(
                key: Key('kind-${kind.key}'),
                label: kind.label,
                selected: _kind == kind,
                onTap: _busy ? null : () => setState(() => _kind = kind),
              ),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        FilledButton(
          key: Key('analysis-kind-save-${widget.item.id}'),
          onPressed: _busy ? null : _save,
          child: Text(_busy ? '저장 중…' : '종류 저장'),
        ),
      ],
    ),
  );
}

class _VerdictDialog extends StatefulWidget {
  const _VerdictDialog({
    required this.analysis,
    required this.tripId,
    required this.stage,
    required this.item,
    required this.result,
  });
  final AnalysisCoordinator analysis;
  final int tripId;
  final ChecklistStage stage;
  final PackingItem item;
  final AnalysisItemResult result;
  @override
  State<_VerdictDialog> createState() => _VerdictDialogState();
}

class _VerdictDialogState extends State<_VerdictDialog> {
  late AnalysisVerdict _selected = widget.result.effective;
  bool _busy = false;
  String? _error;
  Future<void> _save({bool restore = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.analysis.setVerdict(
        widget.tripId,
        widget.stage,
        widget.result,
        restore ? null : _selected,
      );
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error is AnalysisFailure
              ? error.message
              : const AnalysisFailure('SAVE_FAILED').message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.analysis,
    builder: (context, _) => _content(context),
  );

  Widget _content(BuildContext context) {
    final result = widget.result;
    final current = widget.analysis
        .overview(widget.tripId, widget.stage)
        ?.results[widget.item.id];
    final stale =
        current == null ||
        current.analysisId != result.analysisId ||
        current.source != result.source ||
        current.itemId != result.itemId ||
        current.kind != result.kind ||
        current.photoId != result.photoId ||
        current.revision != result.revision;
    final analyzing =
        widget.analysis.runningFor(widget.tripId, widget.stage) ||
        (widget.stage == ChecklistStage.departure &&
            widget.analysis.discoveringFor(widget.tripId));
    final blocked = _busy || stale || widget.analysis.writing || analyzing;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: const Text('사진 판정'),
        scrollable: true,
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.item.name,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text('${_stageName(widget.stage)} · ${result.kind.label}'),
              if (result.photoAddedAtUtcMs != null)
                Text('사진 추가: ${_time(result.photoAddedAtUtcMs!)}'),
              Text('분석 완료: ${_time(result.completedAtUtcMs)}'),
              Text(
                '설정 모델: ${result.model}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Text('원래 AI 판정: ${result.original.label}'),
              Text('원래 AI 근거: ${result.reason}'),
              if (result.override != null)
                Text('사용자 수정: ${result.override!.label}'),
              const SizedBox(height: 12),
              const Text('사진 판정만 수정해요. 직접 체크·진행률은 바뀌지 않아요.'),
              if (stale) const Text('사진이나 결과가 바뀌었어요. 닫고 최신 판정을 다시 열어주세요.'),
              if (!stale && analyzing)
                const Text('재분석 중에는 이전 판정을 읽을 수 있어요. 수정은 분석 후에 가능해요.'),
              for (final verdict in AnalysisVerdict.values)
                _Choice(
                  key: Key('verdict-${verdict.key}'),
                  label: verdict.label,
                  selected: _selected == verdict,
                  onTap: blocked
                      ? null
                      : () => setState(() => _selected = verdict),
                ),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: const Text('닫기'),
          ),
          if (result.override != null)
            TextButton(
              key: const Key('analysis-verdict-restore'),
              onPressed: blocked ? null : () => _save(restore: true),
              child: const Text('원래 AI 판정으로 복원'),
            ),
          FilledButton(
            key: const Key('analysis-verdict-save'),
            onPressed: blocked ? null : _save,
            child: Text(_busy ? '저장 중…' : '판정 저장'),
          ),
        ],
      ),
    );
  }
}
