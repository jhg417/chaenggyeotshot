import 'package:flutter/material.dart';

import 'return_review_models.dart';
import 'trip_repository.dart';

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
                photo == null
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
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (review.analysis.results[item.id]
                          case final result?) ...[
                        Text(
                          '사진 판정: ${result.effective.label}${result.override == null ? '' : ' · 사용자 수정'}',
                        ),
                        if (result.override != null)
                          Text('원래 AI 판정: ${result.original.label}'),
                        Text(result.reason),
                        Text(
                          '분석 ${_time(result.completedAtUtcMs)}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ] else
                        const Text('사진 판정: 미분석 또는 지원 외 · 수동 점검'),
                    ],
                  ),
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
