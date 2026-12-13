import 'package:flutter/material.dart';

import 'analysis_models.dart';
import 'discovery_models.dart';

/// An editable draft; only the coordinator can register and apply its review.
class DiscoveryReviewDialog extends StatefulWidget {
  const DiscoveryReviewDialog({
    super.key,
    required this.review,
    required this.onApply,
    required this.onRefresh,
  });
  final DiscoveryReview review;
  final Future<DiscoveryReceipt> Function(
    DiscoveryReview review,
    List<DiscoveryChoice> choices,
  )
  onApply;
  final Future<DiscoveryReview?> Function() onRefresh;

  @override
  State<DiscoveryReviewDialog> createState() => _DiscoveryReviewDialogState();
}

class _Draft {
  _Draft(DiscoveryChoice choice)
    : kind = choice.kind,
      name = TextEditingController(text: choice.name),
      quantity = TextEditingController(text: '${choice.quantity}'),
      memo = TextEditingController(text: choice.memo),
      selected = choice.selected,
      allowDuplicate = choice.allowDuplicate,
      previousName = choice.name;
  final AnalysisKind kind;
  final TextEditingController name;
  final TextEditingController quantity;
  final TextEditingController memo;
  bool selected;
  bool allowDuplicate;
  bool expanded = false;
  String previousName;
  DiscoveryChoice get choice => DiscoveryChoice(
    kind: kind,
    name: name.text,
    quantity: int.tryParse(quantity.text.trim()) ?? 0,
    memo: memo.text,
    selected: selected,
    allowDuplicate: allowDuplicate,
  );
  void dispose() {
    name.dispose();
    quantity.dispose();
    memo.dispose();
  }
}

class _DiscoveryReviewDialogState extends State<DiscoveryReviewDialog> {
  final _form = GlobalKey<FormState>();
  late DiscoveryReview _review = widget.review;
  late final _drafts = widget.review.defaultChoices.map(_Draft.new).toList();
  bool _saving = false;
  bool _stale = false;
  String? _error;

  @override
  void dispose() {
    for (final draft in _drafts) {
      draft.dispose();
    }
    super.dispose();
  }

  Set<(int, String, AnalysisKind?, int)> _conflicts(
    DiscoveryReview review,
    _Draft draft,
    String name,
  ) => review
      .conflictsFor(draft.kind, name)
      .map((item) => (item.itemId, item.name, item.kind, item.revision))
      .toSet();

  List<_Draft> _siblings(_Draft draft, {Map<AnalysisKind, String>? names}) {
    final name = (names?[draft.kind] ?? draft.name.text).trim();
    if (name.isEmpty) return const [];
    return _drafts
        .where(
          (other) =>
              other != draft &&
              (names?[other.kind] ?? other.name.text).trim() == name,
        )
        .toList();
  }

  void _nameChanged(_Draft draft) {
    final previousNames = {
      for (final other in _drafts) other.kind: other.previousName,
    };
    setState(() {
      for (final other in _drafts) {
        final before = _conflicts(_review, other, other.previousName);
        final after = _conflicts(_review, other, other.name.text);
        final beforeSiblings = _siblings(
          other,
          names: previousNames,
        ).map((value) => value.kind).toSet();
        final afterSiblings = _siblings(other)
            .map((value) => value.kind)
            .toSet();
        if (after.difference(before).isNotEmpty ||
            afterSiblings.difference(beforeSiblings).isNotEmpty) {
          other.selected = false;
          other.allowDuplicate = false;
        }
      }
      draft.previousName = draft.name.text;
    });
  }

  Future<void> _save() async {
    if (_saving || _stale || !_drafts.any((draft) => draft.selected)) return;
    final invalid = _drafts
        .where(
          (draft) =>
              draft.selected &&
              (draft.name.text.trim().isEmpty || draft.choice.quantity < 1),
        )
        .toList();
    if (invalid.isNotEmpty) {
      // Collapsed fields are not mounted in the form. Open every invalid
      // selected draft before asking the form to show its field errors.
      setState(() {
        for (final draft in invalid) {
          draft.expanded = true;
        }
      });
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      _form.currentState!.validate();
      return;
    }
    if (!_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final receipt = await widget.onApply(
        _review,
        _drafts.map((draft) => draft.choice).toList(),
      );
      if (mounted) Navigator.of(context).pop(receipt);
    } on DiscoveryConflict {
      // Re-open a coordinator review to verify the current photo and register
      // the latest snapshot before applying the preserved inputs again.
      try {
        final fresh = await widget.onRefresh();
        if (!mounted) return;
        setState(() {
          if (fresh == null || fresh.batch.id != _review.batch.id) {
            _stale = true;
            _error = '사진이나 후보가 바뀌었어요. 닫고 최신 후보를 다시 열어주세요.';
          } else {
            for (final draft in _drafts) {
              final before = _conflicts(_review, draft, draft.name.text);
              final after = _conflicts(fresh, draft, draft.name.text);
              if (after.difference(before).isNotEmpty) {
                draft.selected = false;
                draft.allowDuplicate = false;
              }
            }
            _review = fresh;
            _error = '등록 목록이나 후보 사이의 중복을 확인하고, 각각 별도로 추가할 항목을 다시 선택해주세요.';
          }
        });
      } catch (_) {
        if (mounted) {
          setState(() {
            _stale = true;
            _error = '최신 목록을 확인하지 못했어요. 닫고 후보 검토를 다시 열어주세요.';
          });
        }
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error is AnalysisFailure
              ? error.message
              : '준비물을 추가하지 못했어요. 입력을 확인하고 다시 시도해주세요.';
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _candidate(_Draft draft) {
    final conflicts = _review.conflictsFor(draft.kind, draft.name.text);
    final siblings = _siblings(draft);
    final hasConflict = conflicts.isNotEmpty || siblings.isNotEmpty;
    final finding = _review.batch.findings[draft.kind]!;
    final enabled = !_saving && !_stale;
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: CheckboxListTile(
                  key: Key('discovery-select-${draft.kind.key}'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text('${draft.name.text} · 수량 ${draft.quantity.text}'),
                  subtitle: Text(
                    [
                      finding.verdict.label,
                      if (conflicts.isNotEmpty) '기존 항목과 중복',
                      if (siblings.isNotEmpty) '다른 후보와 동명',
                    ].join(' · '),
                  ),
                  value: draft.selected,
                  onChanged: enabled && (!hasConflict || draft.allowDuplicate)
                      ? (value) => setState(() => draft.selected = value!)
                      : null,
                ),
              ),
              MergeSemantics(
                child: Semantics(
                  expanded: draft.expanded,
                  child: IconButton(
                    key: Key('discovery-expand-${draft.kind.key}'),
                    tooltip:
                        '${draft.kind.label} 상세 ${draft.expanded ? '접기' : '펼치기'}',
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    onPressed: enabled
                        ? () => setState(() => draft.expanded = !draft.expanded)
                        : null,
                    icon: Icon(
                      draft.expanded ? Icons.expand_less : Icons.expand_more,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (draft.expanded) ...[
            Text('사진 판정 근거: ${finding.reason}'),
            const SizedBox(height: 12),
            TextFormField(
              key: Key('discovery-name-${draft.kind.key}'),
              controller: draft.name,
              enabled: enabled,
              decoration: const InputDecoration(labelText: '준비물 이름'),
              onChanged: (_) => _nameChanged(draft),
              validator: (value) => draft.selected && value!.trim().isEmpty
                  ? '이름을 입력해주세요.'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: Key('discovery-quantity-${draft.kind.key}'),
              controller: draft.quantity,
              enabled: enabled,
              onChanged: (_) => setState(() {}),
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: '희망 수량',
                helperText: 'AI가 센 수량이 아니에요.',
              ),
              validator: (value) =>
                  draft.selected &&
                      (int.tryParse(value!.trim()) == null ||
                          int.parse(value.trim()) < 1)
                  ? '양의 정수를 입력해주세요.'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: Key('discovery-memo-${draft.kind.key}'),
              controller: draft.memo,
              enabled: enabled,
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(labelText: '메모 (선택)'),
            ),
            if (hasConflict) ...[
              const SizedBox(height: 8),
              if (conflicts.isNotEmpty)
                Text(
                  '이미 등록된 동종·동명 항목: ${conflicts.map((item) => item.name).join(', ')}',
                ),
              if (siblings.isNotEmpty)
                Text(
                  '같은 이름의 다른 후보: ${siblings.map((other) => other.kind.label).join(', ')}\n함께 추가하려면 각 후보에서 별도 항목 추가를 선택해주세요.',
                ),
              CheckboxListTile(
                key: Key('discovery-duplicate-${draft.kind.key}'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('별도 항목 추가'),
                subtitle: Text(
                  siblings.isNotEmpty
                      ? '같은 이름이어도 각각의 새 준비물로 추가해요.'
                      : '기존 항목은 그대로 두고 새 항목을 추가해요.',
                ),
                value: draft.allowDuplicate,
                onChanged: enabled
                    ? (value) => setState(() {
                        draft.allowDuplicate = value!;
                        draft.selected = value;
                      })
                    : null,
              ),
            ],
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selected = _drafts.where((draft) => draft.selected).length;
    final photoTime = DateTime.fromMillisecondsSinceEpoch(
      _review.batch.request.photo.addedAtUtcMs,
      isUtc: true,
    ).toLocal().toString().split('.').first;
    return PopScope(
      canPop: !_saving,
      child: Dialog(
        insetPadding: const EdgeInsets.all(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520, maxHeight: 680),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Form(
                    key: _form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Semantics(
                            header: true,
                            child: Text(
                              '추가할 준비물 검토',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                        ),
                        Text('출발 · 사진 추가: $photoTime'),
                        const SizedBox(height: 8),
                        const Text(
                          '사진에서 찾은 준비물 후보예요. 소유 여부·필요 수량을 확인해주세요. 추가해도 직접 완료 체크는 바뀌지 않아요.',
                        ),
                        const SizedBox(height: 8),
                        if (_drafts.isEmpty)
                          const Text(
                            '추가할 후보가 없어요. 수동으로 준비물을 등록하고 직접 점검할 수 있어요.',
                          ),
                        for (final draft in _drafts) _candidate(draft),
                        if (_error != null)
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              _error!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(8),
                child: OverflowBar(
                  spacing: 8,
                  overflowSpacing: 4,
                  alignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () => Navigator.of(context).pop(),
                      child: const Text('취소'),
                    ),
                    FilledButton(
                      key: const Key('discovery-apply'),
                      onPressed: _saving || _stale || selected == 0
                          ? null
                          : _save,
                      child: Text(_saving ? '추가 중…' : '선택 $selected개 추가'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
