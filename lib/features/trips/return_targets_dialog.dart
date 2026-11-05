import 'package:flutter/material.dart';

import 'trip_detail_controller.dart';
import 'trip_models.dart';
import '../storage/storage_failure.dart';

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

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([widget.controller, widget.controller.session]),
    builder: (context, _) {
      final busy = _toggling || widget.controller.session.mutating;
      final items = widget.controller.items;
      return PopScope(
        canPop: !busy,
        child: AlertDialog(
          title: const Text('복귀 대상 관리'),
          scrollable: true,
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('끄면 복귀 점검에서만 제외돼요. 다시 포함해도 저장한 체크는 유지돼요.'),
                if (_error != null)
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (busy) const Text('저장 중…'),
                if (items.isEmpty) const Text('등록된 준비물이 없어요'),
                for (final item in items) ...[
                  const Divider(height: 24),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.name,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${item.quantity}개 · ${item.isReturnOnly ? '여행 중 추가 · 복귀 전용' : '출발 체크: ${item.departureChecked ? '완료' : '미완료'}'}\n복귀 체크: ${item.returnChecked ? '완료' : '미완료'}${item.returnTarget ? '' : ' · 대상 제외'}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      Semantics(
                        label: '${item.name} 복귀 점검 대상',
                        child: Switch(
                          key: Key('return-target-${item.id}'),
                          value: item.returnTarget,
                          onChanged: busy
                              ? null
                              : (value) => _toggle(item, value),
                        ),
                      ),
                      PopupMenuButton<String>(
                        key: Key('target-menu-${item.id}'),
                        tooltip: '${item.name} 수정·삭제',
                        enabled: !busy,
                        onSelected: (value) => value == 'edit'
                            ? widget.onEdit(item)
                            : widget.onDelete(item),
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'edit', child: Text('수정')),
                          PopupMenuItem(value: 'delete', child: Text('삭제')),
                        ],
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.of(context).pop(),
              child: const Text('닫기'),
            ),
          ],
        ),
      );
    },
  );
}
