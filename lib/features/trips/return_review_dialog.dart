import 'package:flutter/material.dart';

import 'return_review_models.dart';
import 'trip_repository.dart';
import 'trip_models.dart';

/// A draft of direct completion checks, independent of the frozen photo verdicts.
class ReturnReviewDialog extends StatefulWidget {
  const ReturnReviewDialog({
    super.key,
    required this.review,
    required this.onApply,
  });

  final ReturnCheckReview review;
  final Future<void> Function(ReturnCheckReview review, Map<int, bool> choices)
  onApply;

  @override
  State<ReturnReviewDialog> createState() => _ReturnReviewDialogState();
}

class _ReturnReviewDialogState extends State<ReturnReviewDialog> {
  late final _choices = {
    for (final item in widget.review.items) item.id: item.returnChecked,
  };
  bool _saving = false;
  bool _stale = false;
  String? _error;

  String _time(int value) => DateTime.fromMillisecondsSinceEpoch(
    value,
    isUtc: true,
  ).toLocal().toString().split('.').first;

  void _selectAll(bool checked) => setState(() {
    for (final id in _choices.keys) {
      _choices[id] = checked;
    }
  });

  Future<void> _save() async {
    if (_saving || _stale) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onApply(widget.review, Map.unmodifiable(_choices));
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

  Widget _photoResult(PackingItem item) {
    final review = widget.review;
    final free =
        review.openAnalysis?.results[item.id] ??
        review.openAnalysis?.staleResults[item.id];
    if (free != null) {
      return ExpansionTile(
        key: Key('return-review-details-${item.id}'),
        tilePadding: EdgeInsets.zero,
        dense: true,
        title: Text(
          free.stale
              ? '대조 정보 변경 · 재분석 필요'
              : '사진 판정: ${free.effective.label}${free.override == null ? '' : ' · 사용자 수정'}',
        ),
        childrenPadding: const EdgeInsets.only(bottom: 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '대조 이름: ${free.comparisonName}${free.hint.isEmpty ? '' : ' · ${free.hint}'}',
          ),
          if (free.stale)
            Text('이전 참고값: ${free.effective.label} · 현재 유효 판정에 포함하지 않아요.'),
          Text('원래 사진 판정: ${free.original.label}'),
          if (free.indistinguishable) const Text('동명 항목을 구별하기 어려워 불확실로 안내해요.'),
          for (final f in free.findings)
            Text(
              '사진 ${f.slot.substring(1)} · 원래 AI ${f.finding.verdict.label}: ${f.finding.reason}',
            ),
          Text('분석 ${_time(free.completedAtUtcMs)}'),
        ],
      );
    }
    final bundle = review.bundleAnalysis?.results[item.id];
    final single = review.bundleAnalysis == null
        ? review.analysis.results[item.id]
        : null;
    if (bundle == null && single == null) {
      return const Text('사진 판정: 미분석 또는 지원 외 · 수동 점검');
    }
    final verdict = bundle?.effective ?? single!.effective;
    final edited = (bundle?.override ?? single?.override) != null;
    return ExpansionTile(
      key: Key('return-review-details-${item.id}'),
      tilePadding: EdgeInsets.zero,
      dense: true,
      title: Wrap(
        spacing: 12,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '사진 판정: ${verdict.label}${edited ? ' · 사용자 수정' : ''}',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          Text(
            '판정 근거 보기',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: Theme.of(context).colorScheme.primary),
          ),
        ],
      ),
      childrenPadding: const EdgeInsets.only(bottom: 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (bundle != null) ...[
          Text('원래 사진 판정: ${bundle.original.label}'),
          for (final finding in bundle.findings)
            Text(
              '사진 ${finding.slot.substring(1)} · 원래 AI ${finding.finding.verdict.label}: ${finding.finding.reason}',
            ),
          Text(
            '분석 ${_time(bundle.completedAtUtcMs)}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ] else ...[
          if (single!.override != null)
            Text('원래 AI 판정: ${single.original.label}'),
          Text(single.reason),
          Text(
            '분석 ${_time(single.completedAtUtcMs)}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final review = widget.review;
    final photo = review.photo;
    final enabled = !_saving && !_stale;
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        constraints: const BoxConstraints(maxWidth: 520),
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        title: const Text('복귀 체크리스트 확인'),
        scrollable: true,
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '실제로 회수하고 가방에 넣은 물품을 직접 체크해주세요. 사진 판정이 확인됨이어도 자동으로 체크하지 않아요.',
              ),
              const SizedBox(height: 8),
              Text(
                review.bundleAnalysis != null
                    ? '복귀 사진 묶음 ${review.bundleAnalysis!.set.photos.length}장 · 직접 체크와 별개예요.'
                    : photo == null
                    ? '복귀 사진 없음 · 사진 없이 직접 점검할 수 있어요.'
                    : '복귀 사진 · 앱 추가 ${_time(photo.addedAtUtcMs)}',
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  TextButton(
                    key: const Key('return-review-select-all'),
                    onPressed: enabled ? () => _selectAll(true) : null,
                    child: const Text('전체 선택'),
                  ),
                  TextButton(
                    key: const Key('return-review-clear-all'),
                    onPressed: enabled ? () => _selectAll(false) : null,
                    child: const Text('전체 해제'),
                  ),
                ],
              ),
              for (final item in review.items) ...[
                const Divider(),
                CheckboxListTile(
                  key: Key('return-review-select-${item.id}'),
                  value: _choices[item.id],
                  onChanged: enabled
                      ? (value) => setState(() => _choices[item.id] = value!)
                      : null,
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  title: Text(item.name),
                  subtitle: Text(
                    '희망 수량 ${item.quantity}${item.isReturnOnly ? ' · 복귀 전용' : ''}${item.memo.isEmpty ? '' : '\n${item.memo}'}',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 16, bottom: 8),
                  child: _photoResult(item),
                ),
              ],
              if (review.items.isEmpty) const Text('복귀 대상 준비물이 없어요.'),
              if (_error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    key: const Key('return-review-error'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            key: const Key('return-review-cancel'),
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: Text(_stale ? '닫고 다시 확인' : '취소'),
          ),
          FilledButton(
            key: const Key('return-review-save'),
            onPressed: enabled && review.items.isNotEmpty ? _save : null,
            child: Text(_saving ? '저장 중…' : '복귀 체크 저장'),
          ),
        ],
      ),
    );
  }
}
