part of 'shared_pages.dart';

Future<String?> publishSharedChecklist(
  BuildContext context, {
  required SharedChecklistGateway gateway,
  required Trip trip,
  required List<PackingItem> items,
  required bool Function() isCurrent,
}) {
  if (!isCurrent()) return Future.value(null);
  return showDialog<String>(
    context: context,
    useRootNavigator: false,
    barrierDismissible: false,
    builder: (context) => _PublishListDialog(
      gateway: gateway,
      name: trip.name,
      items: items
          .where((item) => item.tripId == trip.id)
          .toList(growable: false),
      isCurrent: isCurrent,
    ),
  );
}

class _PublishListDialog extends StatefulWidget {
  const _PublishListDialog({
    required this.gateway,
    required this.name,
    required this.items,
    required this.isCurrent,
  });

  final SharedChecklistGateway gateway;
  final String name;
  final List<PackingItem> items;
  final bool Function() isCurrent;

  @override
  State<_PublishListDialog> createState() => _PublishListDialogState();
}

class _PublishListDialogState extends State<_PublishListDialog> {
  late final _name = TextEditingController(text: widget.name);
  late final _selection = <int>{
    if (widget.items.length <= _maxSharedItems)
      for (final item in widget.items) item.id,
  };
  bool _publishing = false;
  String? _issue;
  Map<String, Object?>? _retryPayload;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _publish() async {
    if (_publishing || !widget.isCurrent()) return;
    final name = _name.text.trim();
    if (name.isEmpty || name.length > 80) {
      setState(() => _issue = '공유 목록 이름을 1~80자로 입력해주세요.');
      return;
    }
    if (widget.items.isNotEmpty && _selection.isEmpty) {
      setState(() => _issue = '공유할 준비물을 선택해주세요.');
      return;
    }
    final items = widget.items.where((item) => _selection.contains(item.id));
    final data =
        _retryPayload ??
        {
          'name': name,
          'requestId': _requestId(),
          'items': [
            for (final item in items)
              {
                'name': item.name,
                'quantity': item.quantity,
                'category': item.category.name,
                'returnTarget': item.returnTarget,
                'returnOnly': item.isReturnOnly,
                'departureChecked': item.departureChecked,
                'returnChecked': item.returnChecked,
              },
          ],
        };
    setState(() {
      _publishing = true;
      _issue = null;
    });
    try {
      final result = await widget.gateway.call('publish', data);
      if (!mounted || !widget.isCurrent()) return;
      final id = result['listId'];
      if (id is! String || id.isEmpty) throw const FormatException();
      Navigator.of(context).pop(id);
    } catch (error) {
      if (mounted && widget.isCurrent()) {
        setState(() {
          _publishing = false;
          _retryPayload = _uncertain(error) ? data : null;
          _issue = _errorMessage(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.items.where((item) => _selection.contains(item.id));
    final departure = selected.where((item) => !item.isReturnOnly);
    final returning = selected.where((item) => item.returnTarget);
    final canEdit = !_publishing && _retryPayload == null;
    return PopScope(
      canPop: !_publishing,
      child: AlertDialog(
        title: const Text('공유 목록 만들기'),
        scrollable: true,
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _name,
                enabled: canEdit,
                maxLength: 80,
                decoration: const InputDecoration(labelText: '동행자에게 보일 목록 이름'),
              ),
              const Text(
                '선택한 물품의 이름·수량·분류와 두 단계 체크가 공유돼요. 공유 이름에 적힌 개인정보를 확인해주세요.',
              ),
              const SizedBox(height: 12),
              Text(
                '${_selection.length}/$_maxSharedItems개 선택\n'
                '출발 ${departure.where((item) => item.departureChecked).length}/${departure.length}개 완료 · '
                '복귀 ${returning.where((item) => item.returnChecked).length}/${returning.length}개 완료',
              ),
              const SizedBox(height: 8),
              if (widget.items.isEmpty)
                const Text('준비물은 공유 목록을 만든 뒤 추가할 수 있어요.'),
              for (final item in widget.items)
                CheckboxListTile(
                  key: ValueKey('share-candidate-${item.id}'),
                  contentPadding: EdgeInsets.zero,
                  title: Text('${item.name} · ${item.quantity}개'),
                  subtitle: Text(
                    [
                      item.category.label,
                      if (item.isReturnOnly) '복귀 전용',
                      if (!item.returnTarget) '복귀 제외',
                    ].join(' · '),
                  ),
                  value: _selection.contains(item.id),
                  onChanged:
                      canEdit &&
                          (_selection.length < _maxSharedItems ||
                              _selection.contains(item.id))
                      ? (selected) => setState(() {
                          if (selected == true) {
                            _selection.add(item.id);
                          } else {
                            _selection.remove(item.id);
                          }
                        })
                      : null,
                ),
              if (_issue case final issue?) _message(issue),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _publishing ? null : () => Navigator.of(context).pop(),
            child: const Text('취소'),
          ),
          FilledButton(
            key: const ValueKey('publish-shared-list'),
            onPressed: _publishing ? null : _publish,
            child: Text(
              _publishing
                  ? '만드는 중…'
                  : _retryPayload == null
                  ? '공유 목록 만들기'
                  : '발행 결과 확인',
            ),
          ),
        ],
      ),
    );
  }
}
