import 'package:flutter/material.dart';

import '../analysis/analysis_models.dart';
import '../analysis/analysis_widgets.dart';
import '../bundles/bundle_coordinator.dart';
import '../bundles/bundle_models.dart';
import '../bundles/bundle_widgets.dart';
import '../storage/storage_failure.dart';
import '../trips/trip_models.dart';
import 'open_models.dart';
import 'open_profile_editor.dart';

String _normalized(String name) =>
    name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
String _time(int ms) => DateTime.fromMillisecondsSinceEpoch(
  ms,
  isUtc: true,
).toLocal().toString().split('.').first;

Future<bool?> showOpenProfileDialog(
  BuildContext context,
  BundleCoordinator c,
  int trip,
  PackingItem item,
  ChecklistStage stage,
) async {
  final profile = c
      .openOverview(trip, stage)
      ?.profiles
      .where((p) => p.itemId == item.id)
      .firstOrNull;
  final name = TextEditingController(
    text: profile?.comparisonName ?? item.name,
  );
  final hint = TextEditingController(text: profile?.hint ?? '');
  final form = GlobalKey<FormState>();
  final generation = c.contextGeneration;
  bool saving = false;
  String? error;
  try {
    return await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => PopScope(
          canPop: !saving,
          child: AlertDialog(
            title: const Text('사진 대조 정보'),
            scrollable: true,
            content: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '사진과 대조할 물품 이름을 확인해주세요. 외형 힌트는 선택 사항이며 이 내용만 사진과 함께 전송해요. 직접 체크와 표시 이름은 유지돼요.',
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    key: const Key('open-profile-name'),
                    controller: name,
                    enabled: !saving,
                    decoration: const InputDecoration(
                      labelText: '사진에서 찾을 물품 이름',
                    ),
                    validator: (v) =>
                        v == null ||
                            v.trim().isEmpty ||
                            v.trim().runes.length > 80
                        ? '이름을 1~80자로 입력해주세요.'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const Key('open-profile-hint'),
                    controller: hint,
                    enabled: !saving,
                    maxLines: null,
                    decoration: const InputDecoration(
                      labelText: '외형 힌트 (선택)',
                      hintText: '예: 파란색 뚜껑, 은색 본체',
                    ),
                    validator: (v) => (v?.trim().runes.length ?? 0) > 160
                        ? '힌트는 160자 이하로 입력해주세요.'
                        : null,
                  ),
                  if (error != null) Text(error!),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(context, false),
                child: const Text('취소'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        if (!form.currentState!.validate()) return;
                        setState(() {
                          saving = true;
                          error = null;
                        });
                        try {
                          if (!c.current(generation)) {
                            throw const AnalysisFailure('SESSION_CHANGED');
                          }
                          await resumeBundleStorageForRetry(c);
                          if (!c.current(generation)) {
                            throw const AnalysisFailure('SESSION_CHANGED');
                          }
                          await c.saveOpenProfile(
                            trip,
                            item.id,
                            name.text,
                            hint: hint.text,
                          );
                          if (context.mounted) Navigator.pop(context, true);
                        } catch (failure) {
                          if (context.mounted) {
                            setState(() {
                              saving = false;
                              error = failure is AnalysisFailure
                                  ? failure.storageFailure?.message ??
                                        failure.message
                                  : StorageFailure.classify(
                                      failure,
                                      write: true,
                                    ).message;
                            });
                          }
                        }
                      },
                child: Text(saving ? '저장 중…' : '대조 이름 확인'),
              ),
            ],
          ),
        ),
      ),
    );
  } finally {
    name.dispose();
    hint.dispose();
  }
}

class OpenTargetSelection {
  OpenTargetSelection(this.overview, this.itemIds);
  final OpenOverview overview;
  final List<int> itemIds;
}

class OpenTargetDialog extends StatefulWidget {
  const OpenTargetDialog({
    super.key,
    required this.coordinator,
    required this.tripId,
    required this.stage,
    required this.items,
  });
  final BundleCoordinator coordinator;
  final int tripId;
  final ChecklistStage stage;
  final List<PackingItem> items;
  @override
  State<OpenTargetDialog> createState() => _OpenTargetDialogState();
}

class _OpenTargetDialogState extends State<OpenTargetDialog> {
  late final _selected = {
    for (final p
        in widget.coordinator
                .openOverview(widget.tripId, widget.stage)
                ?.profiles ??
            <OpenProfile>[])
      p.itemId,
  };
  late final _generation = widget.coordinator.contextGeneration;
  bool _editing = false;
  @override
  Widget build(BuildContext context) {
    final c = widget.coordinator,
        overview = c.openOverview(widget.tripId, widget.stage);
    final profiles = {
      for (final p in overview?.profiles ?? <OpenProfile>[]) p.itemId: p,
    };
    final ambiguous = indistinguishableOpenItemIds(profiles.values.toList());
    return PopScope(
      canPop: !_editing,
      child: AlertDialog(
        title: const Text('사진과 대조할 준비물'),
        scrollable: true,
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('선택 ${_selected.length}/20 · 사진에서 찾을 이름을 확인해주세요.'),
              if (widget.items.isEmpty) const Text('준비물을 먼저 등록해주세요.'),
              for (final item in widget.items) ...[
                CheckboxListTile(
                  key: Key('open-target-${item.id}'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(item.name),
                  subtitle: Text(
                    profiles[item.id] == null
                        ? '대조 이름 확인 후 선택할 수 있어요.'
                        : '${profiles[item.id]!.comparisonName}${profiles[item.id]!.hint.isEmpty ? '' : ' · ${profiles[item.id]!.hint}'}${ambiguous.contains(item.id) ? '\n동명 물품을 구별하기 어려워 불확실로 안내해요.' : ''}',
                  ),
                  value: _selected.contains(item.id),
                  onChanged: _editing || profiles[item.id] == null
                      ? null
                      : (v) => setState(() {
                          if (v == true) {
                            _selected.add(item.id);
                          } else {
                            _selected.remove(item.id);
                          }
                        }),
                ),
                OpenProfileEditor(
                  key: ValueKey(item.id),
                  coordinator: c,
                  tripId: widget.tripId,
                  stage: widget.stage,
                  item: item,
                  profile: profiles[item.id],
                  enabled: !_editing,
                  onSavingChanged: (saving) {
                    if (mounted) setState(() => _editing = saving);
                  },
                  onSaved: () {
                    if (mounted) setState(() => _selected.add(item.id));
                  },
                ),
                const Divider(height: 1),
              ],
              if (_selected.length > 20)
                const Text(
                  '한 번에 최대 20항목을 선택해주세요. 나머지는 직접 점검하거나 다음에 분석할 수 있어요.',
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _editing ? null : () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed:
                _editing ||
                    overview == null ||
                    !c.current(_generation) ||
                    _selected.isEmpty ||
                    _selected.length > 20
                ? null
                : () => Navigator.pop(
                    context,
                    OpenTargetSelection(overview, List.unmodifiable(_selected)),
                  ),
            child: const Text('전송 내용 확인'),
          ),
        ],
      ),
    );
  }
}

class OpenAnalysisSection extends StatefulWidget {
  const OpenAnalysisSection({
    super.key,
    required this.coordinator,
    required this.tripId,
    required this.stage,
    required this.items,
    this.onItemsAdded,
    this.onAnalysisSaved,
  });
  final BundleCoordinator coordinator;
  final int tripId;
  final ChecklistStage stage;
  final List<PackingItem> items;
  final Future<void> Function()? onItemsAdded;
  final Future<void> Function(OpenOverview)? onAnalysisSaved;
  @override
  State<OpenAnalysisSection> createState() => _OpenAnalysisSectionState();
}

class _OpenAnalysisSectionState extends State<OpenAnalysisSection> {
  bool _opening = false;
  Future<void> _run(BundlePurpose purpose, {bool retry = false}) async {
    final c = widget.coordinator, trip = widget.tripId, stage = widget.stage;
    var before = c.openOverview(trip, stage);
    if (before == null) return;
    final generation = c.contextGeneration;
    bool current() =>
        mounted &&
        identical(c, widget.coordinator) &&
        trip == widget.tripId &&
        stage == widget.stage &&
        c.current(generation);
    List<int>? ids;
    if (!retry) {
      if (purpose == BundlePurpose.comparison) {
        final selected = await showDialog<OpenTargetSelection>(
          context: context,
          useRootNavigator: false,
          barrierDismissible: false,
          builder: (_) => OpenTargetDialog(
            coordinator: c,
            tripId: trip,
            stage: stage,
            items: widget.items,
          ),
        );
        if (!mounted || !current() || selected == null) return;
        before = selected.overview;
        ids = selected.itemIds;
      }
      final frozen = before;
      final accepted = await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (context) => AlertDialog(
          title: Text(c.configured ? '외부 사진 전송' : 'AI 연결 준비'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                c.configured
                    ? '사진 ${frozen.set.photos.length}장을 Google AI 서비스로 보내요. ${purpose == BundlePurpose.discovery ? '고정 품목 목록 없이 준비물 후보를 찾아요. 기존 준비물 목록은 전송하지 않아요.' : '다음 ${ids!.length}항목의 대조 이름과 확인한 힌트를 함께 보내요.'}'
                    : 'Firebase AI 연결 설정 후 분석할 수 있어요. 직접 점검과 기록 저장은 계속 사용할 수 있어요.',
              ),
              if (purpose == BundlePurpose.comparison)
                for (final p in frozen.profiles.where(
                  (p) => ids!.contains(p.itemId),
                ))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '• ${p.comparisonName}${p.hint.isEmpty ? '' : ' · ${p.hint}'}',
                    ),
                  ),
              const SizedBox(height: 12),
              const Text(
                '개인정보가 없는지 확인해주세요. 사진 판정은 참고 정보이며 소유 여부·수량·실제 수납은 직접 확인해요. 서비스 데이터 이용 조건이 적용되며 새 분석에는 사용량이 발생할 수 있어요.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, c.configured),
              child: Text(c.configured ? '분석 시작' : '확인'),
            ),
          ],
        ),
      );
      if (!mounted || !current() || accepted != true) return;
      c.transmissionAcknowledged = true;
    }
    if (retry) {
      try {
        await resumeBundleStorageForRetry(c);
      } catch (failure) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(StorageFailure.classify(failure).message)),
          );
        }
        return;
      }
    }
    final ok = retry
        ? await c.retryOpenSave()
        : await c.startOpen(
            trip,
            stage,
            purpose,
            itemIds: ids,
            expected: before,
          );
    if (!mounted || !ok || trip != widget.tripId || stage != widget.stage) {
      return;
    }
    if (stage == ChecklistStage.returning) {
      final value = c.openOverview(trip, stage);
      if (value != null) await widget.onAnalysisSaved?.call(value);
    } else if (purpose == BundlePurpose.discovery) {
      await _review();
    }
  }

  Future<void> _review() async {
    if (_opening) return;
    final c = widget.coordinator,
        trip = widget.tripId,
        stage = widget.stage,
        generation = c.contextGeneration;
    bool current() =>
        mounted &&
        identical(c, widget.coordinator) &&
        c.current(generation) &&
        trip == widget.tripId &&
        stage == widget.stage;
    setState(() => _opening = true);
    try {
      final review = await c.prepareOpenDiscovery(trip);
      if (!mounted || !current()) return;
      if (review == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('검토할 후보가 없어요. 사진에서 준비물을 찾은 뒤 다시 확인해주세요.'),
          ),
        );
        return;
      }
      final receipt = await showDialog<OpenReceipt>(
        context: context,
        useRootNavigator: false,
        barrierDismissible: false,
        builder: (_) => OpenDiscoveryDialog(
          review: review,
          onApply: c.applyOpenDiscovery,
          coordinator: c,
        ),
      );
      if (receipt != null && current()) await widget.onItemsAdded?.call();
    } catch (failure) {
      if (mounted && current()) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('후보를 불러오지 못했어요. 기존 목록과 사진은 유지돼요. 다시 시도해주세요.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.coordinator,
        value = c.openOverview(widget.tripId, widget.stage),
        departure = widget.stage == ChecklistStage.departure;
    final enabled =
        !c.busy &&
        c.draft == null &&
        !c.hasUnsavedResult &&
        value?.set.photos.isNotEmpty == true;
    final comparison = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('선택한 준비물을 사진과 대조해요.'),
        OutlinedButton(
          key: const Key('bundle-comparison'),
          onPressed: enabled ? () => _run(BundlePurpose.comparison) : null,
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

class _CandidateDraft {
  _CandidateDraft(this.candidate, bool conflict)
    : name = TextEditingController(text: candidate.name),
      selected = candidate.aggregate == AnalysisVerdict.seen && !conflict;
  final OpenCandidate candidate;
  final TextEditingController name;
  final quantity = TextEditingController(text: '1'),
      memo = TextEditingController();
  bool selected, confirmed = false, expanded = false, duplicate = false;
  void dispose() {
    name.dispose();
    quantity.dispose();
    memo.dispose();
  }
}

class OpenDiscoveryDialog extends StatefulWidget {
  const OpenDiscoveryDialog({
    super.key,
    required this.review,
    required this.onApply,
    this.coordinator,
  });
  final OpenReview review;
  final BundleCoordinator? coordinator;
  final Future<OpenReceipt> Function(OpenReview, List<OpenChoice>) onApply;
  @override
  State<OpenDiscoveryDialog> createState() => _OpenDiscoveryDialogState();
}

class _OpenDiscoveryDialogState extends State<OpenDiscoveryDialog> {
  late final _drafts = [
    for (final c in widget.review.response.candidates)
      _CandidateDraft(
        c,
        widget.review.conflictsFor(c.name).isNotEmpty ||
            widget.review.response.candidates.any(
              (o) =>
                  o.key != c.key && _normalized(o.name) == _normalized(c.name),
            ),
      ),
  ];
  bool _saving = false;
  String? _error;
  bool _conflict(_CandidateDraft d) =>
      widget.review.conflictsFor(d.name.text).isNotEmpty ||
      _drafts.any(
        (o) => o != d && _normalized(o.name.text) == _normalized(d.name.text),
      );
  @override
  void dispose() {
    for (final d in _drafts) {
      d.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final selected = _drafts.where((d) => d.selected).toList();
    if (selected.isEmpty ||
        selected.any(
          (d) =>
              d.name.text.trim().isEmpty ||
              d.name.text.trim().runes.length > 80 ||
              (int.tryParse(d.quantity.text) ?? 0) < 1 ||
              !d.confirmed ||
              (_conflict(d) && !d.duplicate),
        )) {
      setState(() {
        _error = '선택한 항목의 이름·수량 확인·중복 동의를 확인해주세요.';
        for (final d in selected) {
          if (d.name.text.trim().isEmpty ||
              (int.tryParse(d.quantity.text) ?? 0) < 1 ||
              (_conflict(d) && !d.duplicate)) {
            d.expanded = true;
          }
        }
      });
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (widget.coordinator != null) {
        await resumeBundleStorageForRetry(widget.coordinator!);
      }
      final receipt = await widget.onApply(widget.review, [
        for (final d in _drafts)
          OpenChoice(
            candidateKey: d.candidate.key,
            name: d.name.text,
            quantity: int.tryParse(d.quantity.text) ?? 0,
            memo: d.memo.text,
            selected: d.selected,
            allowDuplicate: d.duplicate,
            quantityConfirmed: d.confirmed,
          ),
      ]);
      if (mounted) Navigator.pop(context, receipt);
    } catch (failure) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = failure is AnalysisFailure
              ? failure.storageFailure?.message ?? failure.message
              : StorageFailure.classify(failure, write: true).message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: const Text('찾은 준비물 검토'),
      scrollable: true,
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('추가할 준비물을 선택하고 수량을 직접 확인해주세요.'),
            if (_drafts.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  '사진에서 준비물 후보를 찾지 못했어요. 수동 등록을 이용하거나 사진을 바꿔 다시 분석할 수 있어요.',
                ),
              ),
            for (final d in _drafts) ...[
              Row(
                children: [
                  Expanded(
                    child: CheckboxListTile(
                      key: Key('open-select-${d.candidate.key}'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(d.name.text),
                      subtitle: Text('사진 판정: ${d.candidate.aggregate.label}'),
                      value: d.selected,
                      onChanged: _saving
                          ? null
                          : (v) => setState(() => d.selected = v == true),
                    ),
                  ),
                  IconButton(
                    key: Key('open-expand-${d.candidate.key}'),
                    tooltip: '${d.name.text} 상세 ${d.expanded ? '접기' : '펼치기'}',
                    onPressed: _saving
                        ? null
                        : () => setState(() => d.expanded = !d.expanded),
                    icon: Icon(
                      d.expanded ? Icons.expand_less : Icons.expand_more,
                    ),
                  ),
                ],
              ),
              CheckboxListTile(
                key: Key('open-confirm-quantity-${d.candidate.key}'),
                contentPadding: EdgeInsets.zero,
                title: Text('수량 ${d.quantity.text}개 직접 확인'),
                value: d.confirmed,
                onChanged: _saving
                    ? null
                    : (v) => setState(() => d.confirmed = v == true),
              ),
              if (_conflict(d))
                const Text('같은 이름의 항목이 있어 기본 제외했어요. 별도 항목으로 추가할지 확인해주세요.'),
              if (d.expanded) ...[
                for (final f in d.candidate.observations.entries)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '사진 ${f.key.substring(1)} · 원래 AI ${f.value.verdict.label}',
                    ),
                    subtitle: Text(f.value.reason),
                  ),
                TextFormField(
                  key: Key('open-name-${d.candidate.key}'),
                  controller: d.name,
                  enabled: !_saving,
                  decoration: const InputDecoration(labelText: '준비물 이름'),
                  onChanged: (_) => setState(() {
                    for (final other in _drafts) {
                      if (_conflict(other)) {
                        other.selected = false;
                        other.duplicate = false;
                      }
                    }
                  }),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: Key('open-quantity-${d.candidate.key}'),
                  controller: d.quantity,
                  enabled: !_saving,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '희망 수량',
                    helperText: 'AI가 센 수량이 아니에요.',
                  ),
                  onChanged: (_) => setState(() => d.confirmed = false),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: d.memo,
                  enabled: !_saving,
                  maxLines: null,
                  decoration: const InputDecoration(labelText: '메모 (선택)'),
                ),
                if (_conflict(d))
                  CheckboxListTile(
                    key: Key('open-duplicate-${d.candidate.key}'),
                    contentPadding: EdgeInsets.zero,
                    value: d.duplicate,
                    title: const Text('별도 항목 추가'),
                    subtitle: const Text('기존 항목과 수량은 그대로 두고 새 항목을 추가해요.'),
                    onChanged: _saving
                        ? null
                        : (v) => setState(() => d.duplicate = v == true),
                  ),
              ],
              const Divider(),
            ],
            if (_error != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: _saving || _drafts.isEmpty ? null : _save,
          child: Text(_saving ? '저장 중…' : '선택한 준비물 추가'),
        ),
      ],
    ),
  );
}

class OpenResultRow extends StatelessWidget {
  const OpenResultRow({
    super.key,
    required this.coordinator,
    required this.tripId,
    required this.stage,
    required this.item,
  });
  final BundleCoordinator coordinator;
  final int tripId;
  final ChecklistStage stage;
  final PackingItem item;
  Future<void> _edit(BuildContext context, OpenResult result) async {
    AnalysisVerdict? choice = result.effective;
    bool saving = false;
    String? error;
    final generation = coordinator.contextGeneration;
    await showDialog<void>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) {
          Future<void> save(AnalysisVerdict? value) async {
            if (saving) return;
            setState(() {
              saving = true;
              error = null;
            });
            try {
              if (!coordinator.current(generation)) {
                throw const AnalysisFailure('SESSION_CHANGED');
              }
              await resumeBundleStorageForRetry(coordinator);
              if (!coordinator.current(generation)) {
                throw const AnalysisFailure('SESSION_CHANGED');
              }
              await coordinator.setOpenVerdict(tripId, stage, result, value);
              if (context.mounted) Navigator.pop(context);
            } catch (failure) {
              if (context.mounted) {
                setState(() {
                  saving = false;
                  error = failure is AnalysisFailure
                      ? failure.storageFailure?.message ?? failure.message
                      : StorageFailure.classify(failure, write: true).message;
                });
              }
            }
          }

          return PopScope(
            canPop: !saving,
            child: AlertDialog(
              title: const Text('사진 판정 수정'),
              scrollable: true,
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('직접 완료 체크는 바뀌지 않아요.'),
                  RadioGroup<AnalysisVerdict>(
                    groupValue: choice,
                    onChanged: saving
                        ? (_) {}
                        : (v) => setState(() => choice = v),
                    child: Column(
                      children: [
                        for (final verdict in AnalysisVerdict.values)
                          RadioListTile<AnalysisVerdict>(
                            title: Text(verdict.label),
                            value: verdict,
                          ),
                      ],
                    ),
                  ),
                  if (error != null) Text(error!),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: saving ? null : () => Navigator.pop(context),
                  child: const Text('취소'),
                ),
                TextButton(
                  onPressed: saving ? null : () => save(null),
                  child: const Text('원래 사진 판정 복원'),
                ),
                FilledButton(
                  onPressed: saving ? null : () => save(choice),
                  child: const Text('저장'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final overview = coordinator.openOverview(tripId, stage),
        result = overview?.results[item.id] ?? overview?.staleResults[item.id];
    if (result == null) {
      final legacy = coordinator.overview(tripId, stage);
      final hasOld =
          legacy?.results.containsKey(item.id) == true ||
          (legacy?.set.isLegacy == true &&
              coordinator.legacy
                      ?.overview(tripId, stage)
                      ?.results
                      .containsKey(item.id) ==
                  true);
      if (hasOld) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text('이전 6종 기준 · 과거 분석 참고'),
            ),
            if (legacy!.set.isLegacy)
              AnalysisResultRow(
                analysis: coordinator.legacy!,
                tripId: tripId,
                stage: stage,
                item: item,
                enabled: !coordinator.busy,
              )
            else
              BundleResultRow(
                coordinator: coordinator,
                tripId: tripId,
                stage: stage,
                item: item,
              ),
          ],
        );
      }
      final needsName =
          overview?.profiles.any((p) => p.itemId == item.id) != true;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Semantics(
              excludeSemantics: true,
              label: needsName ? '사진 대조용 이름 확인 필요' : '사진 분석 전',
              child: Text(
                needsName ? '사진 대조 이름 확인 필요' : '사진 분석 전',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            if (needsName)
              TextButton(
                key: Key('open-row-profile-${item.id}'),
                onPressed: coordinator.busy || coordinator.hasUnsavedResult
                    ? null
                    : () => showOpenProfileDialog(
                        context,
                        coordinator,
                        tripId,
                        item,
                        stage,
                      ),
                child: const Text('이름 확인'),
              ),
          ],
        ),
      );
    }
    final latestId = overview!.results.values.fold<int>(
      0,
      (a, r) => r.analysisId > a ? r.analysisId : a,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: Text(
          result.stale
              ? '대조 정보 변경 · 재분석 필요'
              : '사진 판정: ${result.effective.label}${result.override == null ? '' : ' · 사용자 수정'}${result.analysisId < latestId ? ' · 이전 분석' : ''}',
        ),
        children: [
          if (result.stale)
            Text('이전 참고값: ${result.effective.label} · 현재 유효 판정에 포함하지 않아요.'),
          Text(
            '대조 이름: ${result.comparisonName}${result.hint.isEmpty ? '' : ' · ${result.hint}'}',
          ),
          Text('원래 사진 판정: ${result.original.label}'),
          if (result.indistinguishable)
            const Text('동명 항목을 구별하기 어려워 원래 종합 판정을 불확실로 제한했어요.'),
          for (final f in result.findings)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                '사진 ${f.slot.substring(1)} · 원래 AI ${f.finding.verdict.label}',
              ),
              subtitle: Text(f.finding.reason),
            ),
          Text(
            '분석 ${_time(result.completedAtUtcMs)} · ${stage == ChecklistStage.departure ? '출발' : '복귀'}',
          ),
          if (!result.stale)
            TextButton(
              onPressed: coordinator.busy || coordinator.hasUnsavedResult
                  ? null
                  : () => _edit(context, result),
              child: const Text('사진 판정 수정/복원'),
            ),
        ],
      ),
    );
  }
}
