import 'package:flutter/material.dart';

import 'trip_detail_controller.dart';
import 'trip_models.dart';

class ReturnTargetsDialog extends StatefulWidget {
  const ReturnTargetsDialog({
    super.key,
    required this.controller,
    required this.onEdit,
    required this.onDelete,
  });
  final TripDetailController controller;
  final Future<void> Function(PackingItem) onEdit;
  final Future<void> Function(PackingItem) onDelete;
  @override
  State<ReturnTargetsDialog> createState() => _ReturnTargetsDialogState();
}

class _ReturnTargetsDialogState extends State<ReturnTargetsDialog> {
  String? _error;
  Future<void> _toggle(PackingItem item, bool target) async {
    setState(() => _error = null);
    try {
      await widget.controller.setReturnTarget(item.id, target);
    } catch (_) {
      if (mounted) setState(() => _error = '복귀 대상을 저장하지 못했어요. 다시 시도해주세요.');
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([widget.controller, widget.controller.session]),
    builder: (context, _) {
      final busy = widget.controller.session.mutating;
      final items = widget.controller.items;
      return PopScope(
        canPop: !busy,
        child: AlertDialog(
          title: const Text('복귀 대상 관리'),
          content: SizedBox(
            width: 440,
            height: MediaQuery.sizeOf(context).height * .45,
            child: Column(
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
                Expanded(
                  child: items.isEmpty
                      ? const Center(child: Text('등록된 준비물이 없어요'))
                      : ListView.builder(
                          itemCount: items.length,
                          itemBuilder: (context, index) {
                            final item = items[index];
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(item.name),
                              subtitle: Text(
                                '${item.quantity}개 · ${item.isReturnOnly ? '여행 중 추가 · 복귀 전용' : '출발 체크: ${item.departureChecked ? '완료' : '미완료'}'}\n복귀 체크: ${item.returnChecked ? '완료' : '미완료'}${item.returnTarget ? '' : ' · 대상 제외'}',
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Switch(
                                    key: Key('return-target-${item.id}'),
                                    value: item.returnTarget,
                                    onChanged: busy
                                        ? null
                                        : (value) => _toggle(item, value),
                                  ),
                                  PopupMenuButton<String>(
                                    key: Key('target-menu-${item.id}'),
                                    enabled: !busy,
                                    onSelected: (value) => value == 'edit'
                                        ? widget.onEdit(item)
                                        : widget.onDelete(item),
                                    itemBuilder: (_) => const [
                                      PopupMenuItem(
                                        value: 'edit',
                                        child: Text('수정'),
                                      ),
                                      PopupMenuItem(
                                        value: 'delete',
                                        child: Text('삭제'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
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
