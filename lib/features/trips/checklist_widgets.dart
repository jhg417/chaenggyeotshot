import 'package:flutter/material.dart';

import 'trip_models.dart';

class ChecklistStageSelector extends StatelessWidget {
  const ChecklistStageSelector({
    super.key,
    required this.stage,
    required this.onChanged,
  });

  final ChecklistStage stage;
  final ValueChanged<ChecklistStage>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            for (final option in ChecklistStage.values)
              Expanded(
                child: Semantics(
                  selected: stage == option,
                  child: TextButton.icon(
                    onPressed: onChanged == null
                        ? null
                        : () => onChanged!(option),
                    style: TextButton.styleFrom(
                      foregroundColor: stage == option
                          ? colors.primary
                          : colors.onSurfaceVariant,
                      shape: const RoundedRectangleBorder(),
                    ),
                    icon: Icon(
                      option == ChecklistStage.departure
                          ? Icons.flight_takeoff
                          : Icons.home_outlined,
                      size: 20,
                    ),
                    label: Text(
                      option == ChecklistStage.departure ? '출발' : '복귀',
                      key: Key(
                        option == ChecklistStage.departure
                            ? 'stage-departure'
                            : 'stage-return',
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        Row(
          children: [
            for (final option in ChecklistStage.values)
              Expanded(
                child: Container(
                  height: 3,
                  color: option == stage
                      ? colors.primary
                      : colors.outlineVariant,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class ChecklistSummary extends StatelessWidget {
  const ChecklistSummary({
    super.key,
    required this.stage,
    required this.total,
    required this.completed,
    required this.progress,
  });

  final ChecklistStage stage;
  final int total;
  final int completed;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final returning = stage == ChecklistStage.returning;
    final label = returning ? '복귀' : '출발';
    final remaining = total - completed;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: colors.onSurfaceVariant),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 16,
              runSpacing: 4,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Text(
                  returning ? '복귀 점검' : '출발 준비',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                Text(
                  '직접 체크 · $completed / $total항목 완료',
                  key: Key(
                    returning ? 'return-progress' : 'departure-progress',
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              total == 0
                  ? '점검 대상이 없어요'
                  : remaining > 0
                  ? '$remaining항목 남았어요'
                  : returning
                  ? '복귀 준비물을 모두 확인했어요'
                  : '출발 준비를 모두 확인했어요',
              style: theme.textTheme.titleLarge?.copyWith(
                color: colors.onSurface,
              ),
            ),
            const SizedBox(height: 4),
            Text(returning ? '회수해서 가방에 넣은 뒤 직접 체크하세요' : '가방에 넣은 뒤 직접 체크하세요'),
            const SizedBox(height: 16),
            LinearProgressIndicator(
              value: progress,
              minHeight: 5,
              semanticsLabel: '$label 직접 체크 진행률',
            ),
          ],
        ),
      ),
    );
  }
}

class ChecklistItemTile extends StatelessWidget {
  const ChecklistItemTile({
    super.key,
    required this.item,
    required this.stage,
    required this.onChanged,
    required this.onEdit,
    required this.onDelete,
    this.onAnalysisKind,
    this.analysisKindLabel = '사진 분석 종류',
  });

  final PackingItem item;
  final ChecklistStage stage;
  final ValueChanged<bool>? onChanged;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onAnalysisKind;
  final String analysisKindLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final checked = item.isCheckedFor(stage);
    final returning = stage == ChecklistStage.returning;
    final reference = item.isReturnOnly
        ? '여행 중 추가 · 복귀 전용'
        : '출발 체크: ${item.departureChecked ? '완료' : '미완료'}';
    final toggle = onChanged == null ? null : () => onChanged!(!checked);
    return Material(
      color: colors.surface,
      clipBehavior: Clip.antiAlias,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Semantics(
              key: Key('item-toggle-${item.id}'),
              label: '${item.name} ${returning ? '복귀' : '출발'} 직접 완료',
              value:
                  '희망 수량 ${item.quantity}개'
                  '${item.memo.isEmpty ? '' : ', ${item.memo}'}'
                  '${returning ? ', $reference' : ''}',
              checked: checked,
              enabled: onChanged != null,
              onTap: toggle,
              child: ExcludeSemantics(
                child: InkWell(
                  onTap: toggle,
                  excludeFromSemantics: true,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 12, 0, 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Checkbox(
                          key: Key('check-${item.id}'),
                          value: checked,
                          onChanged: onChanged == null
                              ? null
                              : (value) => onChanged!(value!),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 4,
                                  children: [
                                    Text(
                                      item.name,
                                      style: theme.textTheme.titleMedium,
                                    ),
                                    Text(
                                      '${item.quantity}개',
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: colors.onSurfaceVariant,
                                          ),
                                    ),
                                  ],
                                ),
                                if (item.memo.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    item.memo,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                                if (returning) ...[
                                  const SizedBox(height: 8),
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (item.isReturnOnly) ...[
                                        Icon(
                                          Icons.shopping_bag_outlined,
                                          size: 16,
                                          color: colors.primary,
                                        ),
                                        const SizedBox(width: 4),
                                      ],
                                      Expanded(
                                        child: Text(
                                          reference,
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                color: item.isReturnOnly
                                                    ? colors.primary
                                                    : colors.onSurfaceVariant,
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 4, 0),
            child: PopupMenuButton<String>(
              key: Key('item-menu-${item.id}'),
              tooltip: '${item.name} 수정·삭제',
              enabled: onEdit != null && onDelete != null,
              onSelected: (value) {
                if (value == 'edit') {
                  onEdit?.call();
                } else if (value == 'delete') {
                  onDelete?.call();
                } else {
                  onAnalysisKind?.call();
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'edit', child: Text('수정')),
                const PopupMenuItem(value: 'delete', child: Text('삭제')),
                if (onAnalysisKind != null)
                  PopupMenuItem(
                    value: 'analysis',
                    child: Text(analysisKindLabel),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
