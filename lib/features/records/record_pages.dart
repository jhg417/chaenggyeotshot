import 'package:flutter/material.dart';

import '../trips/trip_controller.dart';
import '../trips/trip_models.dart';
import '../trips/confirmation_dialog.dart';
import 'inspection_record.dart';
import 'record_controller.dart';
import 'record_evidence_coordinator.dart';
import 'record_evidence_models.dart';
import 'record_evidence_widgets.dart';
import '../storage/storage_widgets.dart';

class RecordListPage extends StatefulWidget {
  const RecordListPage({
    super.key,
    required this.session,
    this.tripId,
    this.evidence,
  });
  final TripController session;
  final int? tripId;
  final RecordEvidenceCoordinator? evidence;
  @override
  State<RecordListPage> createState() => _RecordListPageState();
}

class _RecordListPageState extends State<RecordListPage> {
  late final _controller = RecordController(
    session: widget.session,
    tripId: widget.tripId,
    evidence: widget.evidence,
  )..load();
  late final _changes = Listenable.merge([_controller, widget.session]);
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _open(InspectionRecordSummary record) async {
    final deleted = await Navigator.of(context).push<int>(
      MaterialPageRoute(
        builder: (_) => RecordDetailPage(
          session: widget.session,
          recordId: record.id,
          evidence: widget.evidence,
        ),
      ),
    );
    if (!mounted) return;
    if (deleted != null) _controller.removeCommitted(deleted);
    await _controller.load();
  }

  Future<void> _delete(InspectionRecordSummary record) => showDialog<void>(
    context: context,
    useRootNavigator: false,
    barrierDismissible: false,
    builder: (_) => ConfirmationDialog(
      title: '기록 삭제',
      message: recordDeleteMessage(record),
      onConfirm: () => _controller.delete(record.id),
    ),
  );
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _changes,
    builder: (context, _) {
      final busy = widget.session.mutating;
      return PopScope(
        canPop: !busy,
        child: Scaffold(
          appBar: AppBar(
            leading: IconButton(
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onPressed: busy ? null : () => Navigator.of(context).maybePop(),
              icon: const BackButtonIcon(),
            ),
            title: Text(widget.tripId == null ? '점검 기록' : '이 여행 기록'),
            actions: [
              RepositoryStorageAction(
                repository: widget.session.repository,
                isSessionCurrent: () => widget.session.active,
                onResumed: _controller.load,
              ),
            ],
          ),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RepositoryStorageBanner(
                repository: widget.session.repository,
                isSessionCurrent: () => widget.session.active,
                onResumed: _controller.load,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Wrap(
                  spacing: 8,
                  children: [
                    for (final stage in [null, ...ChecklistStage.values])
                      ChoiceChip(
                        key: Key('history-filter-${stage?.name ?? 'all'}'),
                        label: Text(stage == null ? '전체' : stageLabel(stage)),
                        selected: _controller.stage == stage,
                        onSelected: busy
                            ? null
                            : (_) => _controller.changeStage(stage),
                      ),
                  ],
                ),
              ),
              if (_controller.error != null)
                RecordError(
                  message: _controller.error!,
                  retry: busy ? null : _controller.load,
                ),
              Expanded(
                child: _controller.loading && _controller.records.isEmpty
                    ? const Center(child: CircularProgressIndicator())
                    : _controller.records.isEmpty
                    ? Center(
                        child: Text(
                          _controller.error == null
                              ? '아직 저장한 점검 기록이 없어요'
                              : '기록을 확인하지 못했어요',
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                        itemCount: _controller.records.length + 1,
                        itemBuilder: (context, index) {
                          if (index == _controller.records.length) {
                            return _controller.nextCursor == null
                                ? const SizedBox.shrink()
                                : Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: TextButton(
                                      onPressed:
                                          busy ||
                                              _controller.loading ||
                                              _controller.loadingMore
                                          ? null
                                          : _controller.loadMore,
                                      child: Text(
                                        _controller.loadingMore
                                            ? '불러오는 중…'
                                            : '더 보기',
                                      ),
                                    ),
                                  );
                          }
                          final record = _controller.records[index];
                          return Card(
                            key: Key('record-${record.id}'),
                            child: ListTile(
                              title: Text(
                                '${record.tripName} · ${stageLabel(record.stage)}',
                              ),
                              subtitle: Text(
                                '${recordTime(record)}\n완료 ${record.completedCount}/${record.targetCount}항목 · 미완료 ${record.incompleteCount}${record.sourceTripExists ? '' : '\n삭제된 여행의 기록'}\n${record.evidenceError ? '기록 첨부 읽기 오류' : recordAttachmentLabel(record.evidenceSummary)}',
                              ),
                              trailing: PopupMenuButton<String>(
                                key: Key('record-menu-${record.id}'),
                                enabled: !busy,
                                onSelected: (_) => _delete(record),
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: 'delete',
                                    child: Text('기록 삭제'),
                                  ),
                                ],
                              ),
                              onTap: busy ? null : () => _open(record),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class RecordDetailPage extends StatefulWidget {
  const RecordDetailPage({
    super.key,
    required this.session,
    required this.recordId,
    this.evidence,
  });
  final TripController session;
  final int recordId;
  final RecordEvidenceCoordinator? evidence;
  @override
  State<RecordDetailPage> createState() => _RecordDetailPageState();
}

class _RecordDetailPageState extends State<RecordDetailPage> {
  late final _controller = RecordDetailController(
    session: widget.session,
    recordId: widget.recordId,
    evidence: widget.evidence,
  )..load();
  late final _changes = Listenable.merge([_controller, widget.session]);
  bool _onlyIncomplete = false;
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    final record = _controller.record;
    if (record == null) return;
    final deleted = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: false,
      builder: (_) => ConfirmationDialog(
        title: '기록 삭제',
        message: recordDeleteMessage(record.summary),
        onConfirm: _controller.delete,
      ),
    );
    if (mounted && deleted == true) Navigator.of(context).pop(widget.recordId);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _changes,
    builder: (context, _) {
      final busy = widget.session.mutating;
      final record = _controller.record;
      return PopScope(
        canPop: !busy,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('점검 기록 상세'),
            leading: IconButton(
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onPressed: busy ? null : () => Navigator.of(context).maybePop(),
              icon: const BackButtonIcon(),
            ),
            actions: [
              RepositoryStorageAction(
                repository: widget.session.repository,
                isSessionCurrent: () => widget.session.active,
                onResumed: _controller.load,
              ),
              PopupMenuButton<String>(
                key: const Key('record-detail-menu'),
                enabled:
                    !busy &&
                    record != null &&
                    storageCanWrite(widget.session.repository),
                onSelected: (_) => _delete(),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'delete', child: Text('기록 삭제')),
                ],
              ),
            ],
          ),
          body: record == null
              ? _controller.loading
                    ? const Center(child: CircularProgressIndicator())
                    : Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_controller.error ?? '기록을 불러오지 못했어요'),
                            TextButton(
                              onPressed: busy ? null : _controller.load,
                              child: const Text('다시 시도'),
                            ),
                          ],
                        ),
                      )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
                  children: [
                    RepositoryStorageBanner(
                      repository: widget.session.repository,
                      isSessionCurrent: () => widget.session.active,
                      onResumed: _controller.load,
                    ),
                    if (_controller.error != null)
                      RecordError(
                        message: _controller.error!,
                        retry: busy ? null : _controller.load,
                      ),
                    Text(
                      '${record.summary.tripName} · ${stageLabel(record.summary.stage)}',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    Text(recordTime(record.summary)),
                    if (!record.summary.sourceTripExists)
                      const Text('삭제된 여행의 기록'),
                    const SizedBox(height: 12),
                    const Text('저장 당시 상태예요. 현재 점검과 다를 수 있어요'),
                    const SizedBox(height: 8),
                    Text(
                      '완료 ${record.summary.completedCount} / ${record.summary.targetCount}항목 · 미완료 ${record.summary.incompleteCount}',
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(value: record.summary.progress),
                    const SizedBox(height: 16),
                    RecordEvidencePanel(
                      evidence: record.evidence,
                      evidenceError: record.evidenceError,
                      session: widget.session,
                      coordinator: widget.evidence,
                    ),
                    const SizedBox(height: 16),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          key: const Key('record-filter-all'),
                          label: const Text('전체 대상'),
                          selected: !_onlyIncomplete,
                          onSelected: (_) =>
                              setState(() => _onlyIncomplete = false),
                        ),
                        ChoiceChip(
                          key: const Key('record-filter-incomplete'),
                          label: const Text('미완료'),
                          selected: _onlyIncomplete,
                          onSelected: (_) =>
                              setState(() => _onlyIncomplete = true),
                        ),
                      ],
                    ),
                    if (_onlyIncomplete && record.summary.incompleteCount == 0)
                      const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('미완료 준비물이 없어요'),
                      ),
                    for (final item in record.targets.where(
                      (item) =>
                          !_onlyIncomplete ||
                          !item.isCheckedFor(record.summary.stage),
                    ))
                      _RecordItem(
                        item: item,
                        stage: record.summary.stage,
                        target: true,
                        ai: record.evidence?.results[item.id],
                      ),
                    if (record.items.length > record.targets.length)
                      ExpansionTile(
                        title: Text(
                          '점검 대상 외 ${record.items.length - record.targets.length}항목',
                        ),
                        children: [
                          for (final item in record.items.where(
                            (item) => !item.isTargetFor(record.summary.stage),
                          ))
                            _RecordItem(
                              item: item,
                              stage: record.summary.stage,
                              target: false,
                            ),
                        ],
                      ),
                  ],
                ),
        ),
      );
    },
  );
}

class _RecordItem extends StatelessWidget {
  const _RecordItem({
    required this.item,
    required this.stage,
    required this.target,
    this.ai,
  });
  final PackingItem item;
  final ChecklistStage stage;
  final bool target;
  final RecordAiResult? ai;
  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      leading: Icon(
        !target
            ? Icons.remove_circle_outline
            : item.isCheckedFor(stage)
            ? Icons.check_circle
            : Icons.radio_button_unchecked,
        semanticLabel: !target
            ? '점검 대상 외'
            : item.isCheckedFor(stage)
            ? '완료'
            : '미완료',
      ),
      title: Text(item.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (target) Text('직접 체크: ${item.isCheckedFor(stage) ? '완료' : '미완료'}'),
          if (!target)
            Text(
              stage == ChecklistStage.departure
                  ? '복귀 전용 · 출발 대상 아님'
                  : '복귀 대상 제외',
            ),
          if (item.isReturnOnly)
            const Text('여행 중 추가 · 복귀 전용')
          else if (stage == ChecklistStage.returning)
            Text('당시 출발 체크: ${item.departureChecked ? '완료' : '미완료'}'),
          if (item.memo.isNotEmpty) Text(item.memo),
          if (target && ai != null) RecordAiResultView(result: ai!),
        ],
      ),
      trailing: Text('${item.quantity}개'),
    ),
  );
}

class RecordError extends StatelessWidget {
  const RecordError({super.key, required this.message, this.retry});
  final String message;
  final VoidCallback? retry;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          message,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
        TextButton(onPressed: retry, child: const Text('다시 불러오기')),
      ],
    ),
  );
}

String recordDeleteMessage(InspectionRecordSummary record) =>
    '${record.tripName} · ${stageLabel(record.stage)} · ${recordTime(record)} 기록을 삭제할까요?\n이 기록의 보관 사진·판정도 삭제됩니다. 현재 여행·준비물·출발·복귀 체크·사진과 다른 기록은 유지됩니다. 되돌릴 수 없습니다.';
