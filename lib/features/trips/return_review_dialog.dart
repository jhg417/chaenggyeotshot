import 'package:flutter/material.dart';

import '../analysis/analysis_models.dart';
import '../open_items/open_preparation_layout.dart';
import 'item_review_labels.dart';
import 'journey_style.dart';
import 'return_flow_widgets.dart';
import 'return_review_models.dart';
import 'trip_repository.dart';
import 'trip_models.dart';

/// A draft of direct completion checks, independent of photo verdicts.
class ReturnReviewDialog extends StatefulWidget {
  const ReturnReviewDialog({
    super.key,
    required this.review,
    required this.onApply,
    this.tripName = '',

    this.onViewEvidence,
  });

  final ReturnCheckReview review;
  final String tripName;
  final Future<ReturnCheckReview?> Function(
    BuildContext,
    ReturnCheckReview,
    PackingItem,
    String?,
  )?
  onViewEvidence;
  final Future<void> Function(ReturnCheckReview review, Map<int, bool> choices)
  onApply;

  @override
  State<ReturnReviewDialog> createState() => _ReturnReviewDialogState();
}

class _ReturnReviewDialogState extends State<ReturnReviewDialog> {
  late final _choices = {
    for (final item in widget.review.items) item.id: item.returnChecked,
  };
  late final _qualifiers = duplicateItemQualifiers(widget.review.allItems);
  bool _saving = false;
  bool _stale = false;
  bool _bulkOpen = false;
  String? _error;

  late var _review = widget.review;
  bool _viewingEvidence = false;

  Future<void> _openEvidence(PackingItem item) async {
    final open = widget.onViewEvidence;
    if (open == null || _viewingEvidence || _saving || _stale) return;
    _viewingEvidence = true;
    try {
      final next = await open(context, _review, item, _qualifiers[item.id]);
      if (mounted && next != null) setState(() => _review = next);
    } catch (_) {
      if (mounted) {
        setState(() {
          _stale = true;
          _error = const ReturnReviewStaleException().message;
        });
      }
    } finally {
      _viewingEvidence = false;
    }
  }

  void _selectAll(bool checked) => setState(() {
    for (final id in _choices.keys) {
      _choices[id] = checked;
    }
  });

  Future<void> _save() async {
    if (_saving || _stale || _viewingEvidence) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onApply(_review, Map.unmodifiable(_choices));
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _stale = error is ReturnReviewStaleException;
        _error = error is ReturnReviewStaleException
            ? error.message
            : error is RegistrationException
            ? error.message
            : '복귀 체크를 저장하지 못했어요. 선택을 유지했으니 다시 시도해주세요.';
      });
    }
  }

  String? _photoStatus(PackingItem item, {required bool showUnanalyzed}) {
    final review = _review;
    final free =
        review.openAnalysis?.results[item.id] ??
        review.openAnalysis?.staleResults[item.id];
    if (free?.stale == true) return '사진 · 재분석 필요';
    final bundle = review.bundleAnalysis?.results[item.id];
    final single = review.bundleAnalysis == null
        ? review.analysis.results[item.id]
        : null;
    final verdict = free?.effective ?? bundle?.effective ?? single?.effective;
    if (verdict == null) {
      return showUnanalyzed ? '사진 · 미분석 또는 지원 외' : null;
    }
    final edited =
        (free?.override ?? bundle?.override ?? single?.override) != null;
    return '사진 판정: ${verdict.label}${edited ? ' · 사용자 수정' : ''}';
  }

  Widget _checkTile(
    PackingItem item,
    bool enabled, {
    required String? photoStatus,
  }) {
    final qualifier = _qualifiers[item.id];
    final theme = Theme.of(context);
    final checked = _choices[item.id] == true;
    final meta = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final description = [
      ?photoStatus,
      if (item.isReturnOnly) '복귀 전용',
      if (item.memo.trim().isNotEmpty && item.memo.trim() != qualifier)
        item.memo,
    ];
    final name = Text(
      [item.name, ?qualifier].join(' · '),
      style: theme.textTheme.titleSmall?.copyWith(
        fontWeight: FontWeight.w700,
        decoration: checked ? TextDecoration.lineThrough : null,
      ),
    );
    return CheckboxListTile(
      key: Key('return-review-select-${item.id}'),
      value: checked,
      onChanged: enabled
          ? (value) => setState(() => _choices[item.id] = value!)
          : null,
      controlAffinity: ListTileControlAffinity.leading,
      contentPadding: EdgeInsets.zero,
      title: item.isImportant
          ? Row(
              children: [
                Flexible(child: name),
                const SizedBox(width: 5),
                const Icon(
                  Icons.star_rounded,
                  size: 16,
                  color: journeyPreparationAccent,
                  semanticLabel: '중요 물품',
                ),
              ],
            )
          : name,
      secondary: Text('${item.quantity}개', style: meta),
      subtitle: description.isEmpty
          ? null
          : Text.rich(
              TextSpan(
                children: [
                  if (photoStatus != null)
                    TextSpan(
                      text: photoStatus,
                      style: TextStyle(
                        color: _photoColor(item, theme.colorScheme),
                      ),
                    ),
                  if (description.length > (photoStatus == null ? 0 : 1))
                    TextSpan(
                      text: [
                        if (photoStatus != null) '',
                        ...description.skip(photoStatus == null ? 0 : 1),
                      ].join('\n'),
                    ),
                ],
              ),
              style: meta,
            ),
    );
  }

  bool _hasValidPhotoResult(PackingItem item) {
    final review = _review;
    final free =
        review.openAnalysis?.results[item.id] ??
        review.openAnalysis?.staleResults[item.id];
    if (free != null) return !free.stale;
    final bundle = review.bundleAnalysis;
    if (bundle != null) return bundle.results.containsKey(item.id);
    return review.analysis.results.containsKey(item.id);
  }

  bool _hasEvidence(PackingItem item) =>
      _review.openAnalysis?.results.containsKey(item.id) == true ||
      _review.openAnalysis?.staleResults.containsKey(item.id) == true ||
      (_review.bundleAnalysis?.results.containsKey(item.id) ??
          _review.analysis.results.containsKey(item.id));

  Color _photoColor(PackingItem item, ColorScheme colors) {
    final free =
        _review.openAnalysis?.results[item.id] ??
        _review.openAnalysis?.staleResults[item.id];
    if (free?.stale == true) return const Color(0xff88601c);
    final verdict =
        free?.effective ??
        (_review.bundleAnalysis == null
            ? _review.analysis.results[item.id]?.effective
            : _review.bundleAnalysis!.results[item.id]?.effective);
    return switch (verdict) {
      AnalysisVerdict.seen => const Color(0xff32634d),
      AnalysisVerdict.uncertain => const Color(0xff88601c),
      _ => colors.onSurfaceVariant,
    };
  }

  Widget _evidenceButton(PackingItem item, bool enabled) {
    final theme = Theme.of(context);
    final subject = [item.name, ?_qualifiers[item.id]].join(' · ');
    return TextButton.icon(
      key: Key('return-review-evidence-${item.id}'),
      onPressed: enabled ? () => _openEvidence(item) : null,
      iconAlignment: IconAlignment.end,
      icon: const Icon(Icons.chevron_right, size: 16),
      label: Text('근거', semanticsLabel: '$subject 사진 판정 근거 보기'),
      style: TextButton.styleFrom(
        foregroundColor: theme.colorScheme.onSurface,
        backgroundColor: theme.colorScheme.surfaceContainer,
        textStyle: theme.textTheme.labelMedium,
        minimumSize: const Size(0, 36),
        tapTargetSize: MaterialTapTargetSize.padded,
        visualDensity: VisualDensity.standard,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  Widget _progress(BuildContext context, int completed, int total) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (total == 0) {
      return const ReturnFlowNote(
        icon: Icons.checklist_outlined,
        title: '점검 대상 없음',
        description: '복귀 대상 준비물이 없어요.',
      );
    }
    final dirty = widget.review.items.any(
      (item) => _choices[item.id] != item.returnChecked,
    );
    final fraction = completed / total;
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '복귀 점검',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '${(fraction * 100).round()}%',
                key: const Key('return-review-percent'),
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          Text(
            dirty ? '$completed/$total개 체크 · 저장 전' : '$completed/$total개 직접 확인',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          TweenAnimationBuilder<double>(
            tween: Tween(end: fraction),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) => LinearProgressIndicator(
              value: value,
              minHeight: 4,
              borderRadius: BorderRadius.circular(2),
              color: journeyPreparationAccent,
              backgroundColor: colors.outlineVariant,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            dirty
                ? '변경한 복귀 체크는 아직 저장되지 않았어요.'
                : completed == total
                ? '모든 복귀 대상 확인 완료'
                : '아직 ${total - completed}개 항목을 확인해야 해요.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _bulkActions(BuildContext context, int total, bool enabled) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final buttonStyle = TextButton.styleFrom(
      foregroundColor: colors.primary,
      backgroundColor: colors.surfaceContainer,
      minimumSize: const Size(0, 48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '복귀 대상 $total개',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Semantics(
              expanded: _bulkOpen,
              child: TextButton.icon(
                key: const Key('return-review-bulk-toggle'),
                onPressed: enabled
                    ? () => setState(() => _bulkOpen = !_bulkOpen)
                    : null,
                style: TextButton.styleFrom(
                  foregroundColor: colors.primary,
                  minimumSize: const Size(0, 48),
                ),
                icon: Icon(
                  _bulkOpen ? Icons.expand_less : Icons.expand_more,
                  size: 18,
                ),
                label: const Text('일괄 선택'),
              ),
            ),
          ],
        ),
        AnimatedSize(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 160),
          alignment: Alignment.topCenter,
          curve: Curves.easeOutCubic,
          child: _bulkOpen
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '모든 물건을 실제로 챙긴 뒤에 전체 체크를 눌러주세요.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        TextButton(
                          key: const Key('return-review-select-all'),
                          style: buttonStyle,
                          onPressed: enabled ? () => _selectAll(true) : null,
                          child: Text(
                            '전체 체크',
                            semanticsLabel: '복귀 대상 $total개 모두 체크',
                          ),
                        ),
                        TextButton(
                          key: const Key('return-review-clear-all'),
                          style: buttonStyle,
                          onPressed: enabled ? () => _selectAll(false) : null,
                          child: Text(
                            '전체 해제',
                            semanticsLabel: '복귀 대상 $total개 모두 해제',
                          ),
                        ),
                      ],
                    ),
                  ],
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final review = _review;
    final colors = Theme.of(context).colorScheme;
    final enabled = !_saving && !_stale;
    final completed = _choices.values.where((checked) => checked).length;
    final total = review.items.length;
    final validPhotoCount = review.items.where(_hasValidPhotoResult).length;
    final photoCount =
        review.bundleAnalysis?.set.photos.length ??
        (review.photo == null
            ? review.openAnalysis?.set.photos.length ?? 0
            : 1);
    final manualOnly = photoCount == 0 && validPhotoCount == 0;
    final photoStatuses = {
      for (final item in review.items)
        item.id: _photoStatus(item, showUnanalyzed: !manualOnly),
    };
    final groups = <PackingCategory, List<PackingItem>>{};
    for (final item in review.items) {
      groups.putIfAbsent(item.category, () => []).add(item);
    }
    void close() => Navigator.of(context).pop();
    return PopScope(
      canPop: !_saving,
      child: OpenPreparationLayout(
        title: '복귀 체크리스트 확인',
        tripName: widget.tripName,
        stage: ChecklistStage.returning,
        onBack: _saving ? null : close,
        scrollKey: const Key('return-review-scroll'),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ReturnFlowHeading(
              '빠짐없이 챙겼나요?',
              '실제로 회수하고 가방에 넣은 물건을 체크해 주세요.',
            ),
            const SizedBox(height: 20),
            _progress(context, completed, total),
            const SizedBox(height: 20),
            if (manualOnly)
              const ReturnFlowNote(
                icon: Icons.no_photography_outlined,
                title: '사진 없이 직접 점검 중',
                description: '사진을 추가하지 않아도 복귀 체크를 저장할 수 있어요.',
              )
            else
              ReturnFlowNote(
                icon: Icons.photo_camera_outlined,
                title: photoCount == 0 ? '복귀 사진 없음' : '복귀 사진 $photoCount장',
                description: '사진 판정은 참고만 하고, 준비물은 직접 확인해 주세요.',
              ),
            if (photoStatuses.values.any((status) => status != null)) ...[
              const SizedBox(height: 8),
              Text(
                '유효 사진 판정 $validPhotoCount개 · 직접 체크 대상 전체 $total개',
                key: const Key('return-review-scope'),
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: colors.onSurfaceVariant),
              ),
            ],
            if (total > 0) ...[
              const SizedBox(height: 8),
              _bulkActions(context, total, enabled),
            ],
            for (final entry in groups.entries) ...[
              ReturnFlowCategory(entry.key.label, '${entry.value.length}개'),
              for (final item in entry.value)
                Row(
                  key: ValueKey(item.id),
                  children: [
                    Expanded(
                      child: _checkTile(
                        item,
                        enabled,
                        photoStatus: photoStatuses[item.id],
                      ),
                    ),
                    if (widget.onViewEvidence != null &&
                        _hasEvidence(item)) ...[
                      const SizedBox(width: 8),
                      _evidenceButton(item, enabled),
                    ],
                  ],
                ),
            ],
          ],
        ),
        actions: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_error case final error?) ...[
              Semantics(
                liveRegion: true,
                child: Text(
                  error,
                  key: const Key('return-review-error'),
                  style: TextStyle(color: colors.error),
                ),
              ),
              const SizedBox(height: 6),
            ],
            ReturnFlowActions(
              cancelKey: const Key('return-review-cancel'),
              primaryKey: const Key('return-review-save'),
              cancelLabel: _stale ? '닫고 다시 확인' : '취소',
              primaryLabel: _saving ? '저장 중…' : '복귀 체크 저장',
              onCancel: _saving ? null : close,
              onContinue: enabled && total > 0 ? _save : null,
            ),
          ],
        ),
      ),
    );
  }
}
