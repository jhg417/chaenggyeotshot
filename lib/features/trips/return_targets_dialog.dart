import 'package:flutter/material.dart';

import '../open_items/open_preparation_layout.dart';
import 'packing_item_menu.dart';
import 'return_flow_widgets.dart';
import 'trip_detail_controller.dart';
import 'trip_models.dart';
import '../storage/storage_failure.dart';
import 'item_review_labels.dart';

class ReturnTargetsDialog extends StatefulWidget {
  const ReturnTargetsDialog({
    super.key,
    required this.controller,
    required this.onEdit,
    required this.onDelete,
    this.onResumeStorage,
  });
  final TripDetailController controller;
  final Future<void> Function(PackingItem) onEdit;
  final Future<void> Function(PackingItem) onDelete;
  final Future<void> Function()? onResumeStorage;
  @override
  State<ReturnTargetsDialog> createState() => _ReturnTargetsDialogState();
}

class _ReturnTargetsDialogState extends State<ReturnTargetsDialog> {
  String? _error;
  bool _toggling = false;
  Future<void> _toggle(PackingItem item, bool target) async {
    if (_toggling || widget.controller.session.mutating) return;
    setState(() {
      _error = null;
      _toggling = true;
    });
    try {
      await widget.onResumeStorage?.call();
      if (!mounted || !widget.controller.session.active) return;
      await widget.controller.load();
      if (!mounted || !widget.controller.session.active) return;
      final current = widget.controller.items
          .where((value) => value.id == item.id)
          .firstOrNull;
      if (current?.returnTarget == target) return;
      await widget.controller.setReturnTarget(item.id, target);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is StorageFailure
              ? error.message
              : '복귀 대상을 저장하지 못했어요. 다시 시도해주세요.',
        );
      }
    } finally {
      if (mounted) setState(() => _toggling = false);
    }
  }

  Widget _item(PackingItem item, String? qualifier, bool busy) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final subject = [item.name, ?qualifier].join(' · ');
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 150);
    final stageChecks = [
      '${item.quantity}개',
      item.isReturnOnly
          ? '복귀 전용'
          : '출발 ${item.departureChecked ? '완료' : '미완료'}',
      '복귀 ${item.returnChecked ? '완료' : '미완료'}',
    ].join(' · ');
    return Padding(
      key: ValueKey(item.id),
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedDefaultTextStyle(
                  duration: motion,
                  style: theme.textTheme.titleSmall!.copyWith(
                    fontWeight: FontWeight.w700,
                    color: item.returnTarget
                        ? colors.onSurface
                        : colors.onSurfaceVariant,
                  ),
                  child: Text(subject),
                ),
                const SizedBox(height: 3),
                Text(stageChecks, style: muted),
                if (item.memo.trim().isNotEmpty &&
                    item.memo.trim() != qualifier)
                  Text(item.memo, style: muted),
                AnimatedSize(
                  duration: motion,
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topLeft,
                  child: item.returnTarget
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text('복귀 대상 제외', style: muted),
                        ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Semantics(
            label: '$subject 복귀 점검 대상',
            child: Switch(
              key: Key('return-target-${item.id}'),
              value: item.returnTarget,
              thumbColor: const WidgetStatePropertyAll(Colors.white),
              trackColor: WidgetStateProperty.resolveWith((states) {
                final selected = states.contains(WidgetState.selected);
                if (states.contains(WidgetState.disabled)) {
                  return selected
                      ? colors.onSurfaceVariant
                      : colors.surfaceContainer;
                }
                return selected ? colors.primary : colors.secondaryContainer;
              }),
              trackOutlineColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.selected)
                    ? Colors.transparent
                    : colors.outline,
              ),
              onChanged: busy ? null : (value) => _toggle(item, value),
            ),
          ),
          PackingItemMenu(
            key: Key('target-menu-${item.id}'),
            item: item,
            stage: ChecklistStage.returning,
            subject: subject,
            active: !busy,
            markedPhotos: const [],
            onEdit: () => widget.onEdit(item),
            onDelete: () => widget.onDelete(item),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([widget.controller, widget.controller.session]),
    builder: (context, _) {
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      final busy = _toggling || widget.controller.session.mutating;
      final items = widget.controller.items;
      final qualifiers = duplicateItemQualifiers(items);
      final groups = <PackingCategory, List<PackingItem>>{};
      for (final item in items) {
        groups.putIfAbsent(item.category, () => []).add(item);
      }
      final included = items.where((item) => item.returnTarget).length;
      void close() => Navigator.of(context).pop();
      return PopScope(
        canPop: !busy,
        child: OpenPreparationLayout(
          title: '복귀 대상 관리',
          tripName: widget.controller.trip.name,
          stage: ChecklistStage.returning,
          onBack: busy ? null : close,
          scrollKey: const Key('return-targets-scroll'),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const ReturnFlowHeading('다시 가져올 준비물', '돌아갈 때 확인할 준비물을 선택해 주세요.'),
              const SizedBox(height: 16),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surfaceContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Semantics(
                    liveRegion: true,
                    child: Row(
                      children: [
                        for (final (label, count) in [
                          ('복귀 대상', included),
                          ('복귀 제외', items.length - included),
                        ])
                          Expanded(
                            child: Column(
                              children: [
                                Text(
                                  label,
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '$count개',
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              if (items.isEmpty) ...[
                const SizedBox(height: 20),
                const Text('등록된 준비물이 없어요'),
              ],
              for (final entry in groups.entries) ...[
                ReturnFlowCategory(
                  entry.key.label,
                  '${entry.value.where((item) => item.returnTarget).length}/${entry.value.length}개 포함',
                ),
                for (final item in entry.value)
                  _item(item, qualifiers[item.id], busy),
              ],
              const SizedBox(height: 16),
              const ReturnFlowNote(
                icon: Icons.info_outline,
                description: '제외한 물건은 복귀 점검에서만 빠져요. 다시 포함하면 기존 체크가 유지돼요.',
              ),
            ],
          ),
          actions: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_error case final error?) ...[
                Semantics(
                  liveRegion: true,
                  child: Text(error, style: TextStyle(color: colors.error)),
                ),
                const SizedBox(height: 6),
              ],
              FilledButton(
                key: const Key('return-targets-close'),
                style: openPreparationButtonStyle(),
                onPressed: busy ? null : close,
                child: Text(busy ? '저장 중…' : '목록으로 돌아가기'),
              ),
            ],
          ),
        ),
      );
    },
  );
}
