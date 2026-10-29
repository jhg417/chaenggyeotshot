import 'package:flutter/material.dart';

import 'trip_repository.dart';

class RegistrationDialog extends StatefulWidget {
  const RegistrationDialog({
    super.key,
    required this.item,
    required this.onSave,
    this.editing = false,
    this.returnOnly = false,
    this.initialName = '',
    this.initialQuantity = 1,
    this.initialMemo = '',
  });
  final bool item;
  final bool editing;
  final bool returnOnly;
  final String initialName;
  final int initialQuantity;
  final String initialMemo;
  final Future<void> Function(String name, int quantity, String memo) onSave;
  @override
  State<RegistrationDialog> createState() => _RegistrationDialogState();
}

class _RegistrationDialogState extends State<RegistrationDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _quantity = TextEditingController(text: '1');
  final _memo = TextEditingController();
  bool _saving = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _name.text = widget.initialName;
    _quantity.text = widget.initialQuantity.toString();
    _memo.text = widget.initialMemo;
  }

  @override
  void dispose() {
    _name.dispose();
    _quantity.dispose();
    _memo.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(
        _name.text.trim(),
        widget.item ? int.parse(_quantity.text.trim()) : 1,
        _memo.text.trim(),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (failure) {
      if (mounted) {
        setState(() {
          _error = failure is RegistrationException
              ? failure.message
              : '저장하지 못했어요. 입력 내용을 확인하고 다시 시도해주세요.';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: Text(
        widget.editing
            ? (widget.item ? '준비물 수정' : '여행 이름 수정')
            : (widget.item
                  ? (widget.returnOnly ? '복귀 준비물 추가' : '준비물 등록')
                  : '여행 만들기'),
      ),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.returnOnly) ...[
                  const Text('여행 중 추가 · 복귀 전용\n출발 목록에는 추가되지 않아요.'),
                  const SizedBox(height: 24),
                ],
                TextFormField(
                  key: Key(widget.item ? 'item-name' : 'trip-name'),
                  controller: _name,
                  enabled: !_saving,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: widget.item ? '준비물 이름' : '여행 이름',
                  ),
                  textInputAction: widget.item
                      ? TextInputAction.next
                      : TextInputAction.done,
                  onFieldSubmitted: (_) {
                    if (!widget.item) _save();
                  },
                  validator: (value) => value!.trim().isEmpty
                      ? '${widget.item ? '준비물' : '여행'} 이름을 입력해주세요.'
                      : null,
                ),
                if (widget.item) ...[
                  const SizedBox(height: 16),
                  TextFormField(
                    key: const Key('item-quantity'),
                    controller: _quantity,
                    enabled: !_saving,
                    decoration: const InputDecoration(labelText: '수량'),
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.next,
                    validator: (value) {
                      final quantity = int.tryParse(value!.trim());
                      return quantity == null || quantity < 1
                          ? '수량은 1 이상의 정수로 입력해주세요.'
                          : null;
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    key: const Key('item-memo'),
                    controller: _memo,
                    enabled: !_saving,
                    decoration: const InputDecoration(labelText: '메모 (선택)'),
                    minLines: 2,
                    maxLines: 4,
                  ),
                ],
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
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
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? '저장 중…' : '저장'),
        ),
      ],
    ),
  );
}
