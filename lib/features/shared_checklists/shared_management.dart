part of 'shared_pages.dart';

class _EditSharedItemDialog extends StatefulWidget {
  const _EditSharedItemDialog({
    this.item,
    required this.canSave,
    required this.save,
  });

  final SharedItem? item;
  final bool Function() canSave;
  final Future<void> Function(Map<String, Object?>) save;

  @override
  State<_EditSharedItemDialog> createState() => _EditSharedItemDialogState();
}

class _EditSharedItemDialogState extends State<_EditSharedItemDialog> {
  late final _name = TextEditingController(text: widget.item?.name ?? '');
  late final _quantity = TextEditingController(
    text: '${widget.item?.quantity ?? 1}',
  );
  late PackingCategory _category =
      PackingCategory.values
          .where((category) => category.name == widget.item?.category)
          .firstOrNull ??
      PackingCategory.unclassified;
  late bool _returnOnly = widget.item?.returnOnly ?? false;
  late bool _returnTarget = widget.item?.returnTarget ?? true;
  bool _busy = false;
  String? _error;
  Map<String, Object?>? _retry;

  @override
  void dispose() {
    _name.dispose();
    _quantity.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !widget.canSave()) return;
    final name = _name.text.trim();
    final quantity = int.tryParse(_quantity.text.trim());
    if (name.isEmpty ||
        name.length > 120 ||
        quantity == null ||
        quantity < 1 ||
        quantity > 9007199254740991) {
      setState(() => _error = '준비물 이름은 1~120자, 수량은 양의 정수로 입력해주세요.');
      return;
    }
    final fields =
        _retry ??
        {
          'name': name,
          'quantity': quantity,
          'category': _category.name,
          'returnTarget': _returnTarget,
          'returnOnly': _returnOnly,
          'requestId': _requestId(),
        };
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.save(fields);
      if (mounted && widget.canSave()) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted || !widget.canSave()) return;
      setState(() {
        _busy = false;
        _retry = _uncertain(error) ? fields : null;
        _error = _errorMessage(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final editable = !_busy && _retry == null;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: Text(widget.item == null ? '공유 준비물 추가' : '공유 준비물 편집'),
        scrollable: true,
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _name,
                enabled: editable,
                maxLength: 120,
                decoration: const InputDecoration(labelText: '공유 이름'),
              ),
              TextField(
                controller: _quantity,
                enabled: editable,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '수량'),
              ),
              DropdownButtonFormField<PackingCategory>(
                initialValue: _category,
                isExpanded: true,
                decoration: const InputDecoration(labelText: '카테고리'),
                items: [
                  for (final category in PackingCategory.values)
                    DropdownMenuItem(
                      value: category,
                      child: Text(category.label),
                    ),
                ],
                onChanged: editable
                    ? (value) {
                        if (value != null) setState(() => _category = value);
                      }
                    : null,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('복귀 점검 포함'),
                value: _returnTarget,
                onChanged: editable && !_returnOnly
                    ? (value) => setState(() => _returnTarget = value)
                    : null,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('복귀 전용'),
                subtitle: const Text('출발 점검에는 표시하지 않아요.'),
                value: _returnOnly,
                onChanged: editable
                    ? (value) => setState(() {
                        _returnOnly = value;
                        if (value) _returnTarget = true;
                      })
                    : null,
              ),
              if (_error case final error?) _message(error),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: _busy ? null : _save,
            child: Text(
              _busy
                  ? '저장 중…'
                  : _retry == null
                  ? '저장'
                  : '결과 확인',
            ),
          ),
        ],
      ),
    );
  }
}

class _InviteManagementDialog extends StatefulWidget {
  const _InviteManagementDialog({
    required this.gateway,
    required this.fields,
    required this.listName,
    required this.memberCount,
    required this.isCurrent,
  });

  final String listName;
  final int memberCount;
  final SharedChecklistGateway gateway;
  final Map<String, Object?> fields;
  final bool Function() isCurrent;

  @override
  State<_InviteManagementDialog> createState() =>
      _InviteManagementDialogState();
}

class _InviteManagementDialogState extends State<_InviteManagementDialog> {
  List<({String id, int expiresAtMs})> _invites = const [];
  String? _link;
  String? _issuedId;
  String? _error;
  bool _busy = true;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    _change();
  }

  bool get _current => mounted && widget.isCurrent();

  Future<void> _change({String? action, String? inviteId}) async {
    if (!_current) return;
    setState(() {
      _busy = true;
      _error = null;
      _copied = false;
      if (action == 'issueInvite') {
        _link = null;
        _issuedId = null;
      }
    });
    try {
      if (action != null) {
        final reply = await widget.gateway.call(action, {
          ...widget.fields,
          'inviteId': ?inviteId,
        });
        if (!_current) return;
        if (action == 'issueInvite') {
          final token = reply['token'], id = reply['inviteId'];
          if (token is! String || id is! String) throw const FormatException();
          _link = widget.gateway.inviteLink(token);
          _issuedId = id;
        } else if (_issuedId == inviteId) {
          _link = null;
          _issuedId = null;
        }
      }
      final reply = await widget.gateway.call('listInvites', widget.fields);
      if (!_current) return;
      final invites = reply['invites'];
      if (invites is! List) throw const FormatException();
      setState(() {
        _invites = [
          for (final value in invites)
            if (value is Map &&
                value['id'] is String &&
                value['expiresAtMs'] is int)
              (
                id: value['id'] as String,
                expiresAtMs: value['expiresAtMs'] as int,
              ),
        ];
        if (!_invites.any((invite) => invite.id == _issuedId)) {
          _link = null;
          _issuedId = null;
        }
        _busy = false;
      });
    } catch (error) {
      if (!_current) return;
      setState(() {
        _busy = false;
        _error = _errorMessage(error);
      });
    }
  }

  String _expiry(int ms) {
    final date = DateTime.fromMillisecondsSinceEpoch(ms);
    final time = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(date));
    return '${date.month}월 ${date.day}일 $time';
  }

  Future<void> _send({required bool copy}) async {
    final link = _link;
    if (!_current || _busy || link == null) return;
    setState(() {
      _busy = true;
      _copied = false;
      _error = null;
    });
    try {
      if (copy) {
        await Clipboard.setData(ClipboardData(text: link));
      } else {
        await _shareChannel.invokeMethod<void>('shareText', link);
      }
      if (_current && copy) setState(() => _copied = true);
    } catch (_) {
      if (_current) setState(() => _error = '초대 링크를 전달하지 못했어요. 다시 시도해주세요.');
    } finally {
      if (_current) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Dialog.fullscreen(
      backgroundColor: Colors.white,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.zero,
                    children: [
                      Stack(
                        children: [
                          ScenicSheetHeader(
                            height: (MediaQuery.sizeOf(context).height * .32)
                                .clamp(160.0, 260.0),
                            child: Padding(
                              padding: const EdgeInsets.only(top: 42),
                              child: Text(
                                widget.listName,
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineMedium
                                    ?.copyWith(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                            ),
                          ),
                          Positioned(
                            top: 6,
                            left: 8,
                            child: IconButton.filled(
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.black54,
                                foregroundColor: Colors.white,
                              ),
                              tooltip: '닫기',
                              onPressed: _busy
                                  ? null
                                  : () => Navigator.of(context).pop(),
                              icon: const Icon(Icons.arrow_back),
                            ),
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(22, 6, 22, 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              '동행자 초대',
                              style: Theme.of(context).textTheme.headlineSmall
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 6),
                            const Text('링크를 받은 동행자와 출발·복귀 체크를 함께할 수 있어요.'),
                            const SizedBox(height: 18),
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.group_outlined),
                              title: const Text('참여 중인 동행자'),
                              subtitle: Text('나 포함 ${widget.memberCount}명'),
                            ),
                            const Divider(),
                            const ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(Icons.link),
                              title: Text('초대 링크'),
                              subtitle: Text('1회 사용 · 발급 후 48시간'),
                            ),
                            if (_busy) const LinearProgressIndicator(),
                            if (_error case final error?) ...[
                              _message(error),
                              TextButton(
                                onPressed: _busy ? null : _change,
                                child: const Text('초대 상태 다시 확인'),
                              ),
                            ],
                            if (_link != null) ...[
                              Wrap(
                                spacing: 8,
                                children: [
                                  TextButton.icon(
                                    onPressed: _busy
                                        ? null
                                        : () => _send(copy: true),
                                    icon: const Icon(Icons.content_copy),
                                    label: const Text('링크 복사'),
                                  ),
                                  TextButton.icon(
                                    onPressed: _busy
                                        ? null
                                        : () => _send(copy: false),
                                    icon: const Icon(Icons.ios_share),
                                    label: const Text('링크 보내기'),
                                  ),
                                ],
                              ),
                              if (_copied) _message('초대 링크를 복사했어요.'),
                            ],
                            for (final (index, invite) in _invites.indexed)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text('초대 ${index + 1}'),
                                subtitle: Text(
                                  '${_expiry(invite.expiresAtMs)} 만료',
                                ),
                                trailing: TextButton(
                                  onPressed: _busy
                                      ? null
                                      : () => _change(
                                          action: 'revokeInvite',
                                          inviteId: invite.id,
                                        ),
                                  child: const Text('초대 취소'),
                                ),
                              ),
                            if (_invites.isEmpty && !_busy && _error == null)
                              _message('사용할 수 있는 초대가 없어요.'),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xff243039),
                      minimumSize: const Size.fromHeight(50),
                    ),
                    onPressed: _busy
                        ? null
                        : () => _change(action: 'issueInvite'),
                    icon: const Icon(Icons.link),
                    label: const Text('초대 링크 만들기'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
