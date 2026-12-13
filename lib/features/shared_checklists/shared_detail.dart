part of 'shared_pages.dart';

class SharedDetailPage extends StatefulWidget {
  const SharedDetailPage({
    super.key,
    required this.gateway,
    required this.listId,
    required this.isCurrent,
  });

  final SharedChecklistGateway gateway;
  final String listId;
  final bool Function() isCurrent;

  @override
  State<SharedDetailPage> createState() => _SharedDetailPageState();
}

class _CheckAttempt {
  _CheckAttempt(this.payload);

  final Map<String, Object?> payload;
  bool sending = true;
  int? acknowledgedRevision;
}

class _SharedDetailPageState extends State<SharedDetailPage> {
  late Stream<SharedChecklist?> _stream;
  SharedChecklist? _current;
  String? _currentGeneration;
  Route<dynamic>? _dialog;
  bool _dialogOpen = false;
  bool _hadAccess = false;
  String? _error;
  ChecklistStage _stage = ChecklistStage.departure;
  final _pending = <(String, ChecklistStage), _CheckAttempt>{};

  @override
  void initState() {
    super.initState();
    _stream = widget.gateway.watchList(widget.listId);
  }

  bool _authorized(SharedChecklist list) =>
      mounted &&
      widget.isCurrent() &&
      _current?.generation == list.generation &&
      _current?.role == list.role;

  Map<String, Object?> _listFields(SharedChecklist list) => {
    'listId': widget.listId,
    'generation': list.generation,
  };

  Future<T?> _show<T>(WidgetBuilder builder) async {
    if (_dialogOpen) return null;
    _dialogOpen = true;
    try {
      return await showDialog<T>(
        context: context,
        useRootNavigator: false,
        barrierDismissible: false,
        builder: (context) {
          _dialog = ModalRoute.of(context);
          return builder(context);
        },
      );
    } finally {
      _dialog = null;
      _dialogOpen = false;
    }
  }

  void _readSnapshot(SharedChecklist? list) {
    _current = list;
    if (list == null || list.generation != _currentGeneration) {
      _currentGeneration = list?.generation;
      final route = _dialog;
      if (route != null && list == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _current == null && route.isActive) {
            route.navigator?.removeRoute(route);
          }
        });
      }
      if (list != null) {
        _pending.removeWhere(
          (_, attempt) => attempt.payload['generation'] != list.generation,
        );
      }
    }
    if (list == null) return;
    _hadAccess = true;
    final itemIds = list.items.map((item) => item.id).toSet();
    _pending.removeWhere((key, _) => !itemIds.contains(key.$1));
    for (final item in list.items) {
      for (final stage in ChecklistStage.values) {
        final key = (item.id, stage);
        final acknowledgement = _pending[key]?.acknowledgedRevision;
        if (acknowledgement != null &&
            _revision(item, stage) >= acknowledgement) {
          _pending.remove(key);
        }
      }
    }
  }

  int _revision(SharedItem item, ChecklistStage stage) =>
      stage == ChecklistStage.departure
      ? item.departureRevision
      : item.returnRevision;

  bool _checked(SharedItem item, ChecklistStage stage) =>
      stage == ChecklistStage.departure
      ? item.departureChecked
      : item.returnChecked;

  Future<void> _check(
    SharedChecklist list,
    SharedItem item,
    bool checked,
  ) async {
    if (!_authorized(list) || _dialogOpen) return;
    final stage = _stage;
    final key = (item.id, stage);
    final existing = _pending[key];
    if (existing?.sending == true) return;
    final attempt =
        existing ??
        _CheckAttempt({
          ..._listFields(list),
          'itemId': item.id,
          'stage': stage.name,
          'checked': checked,
          'revision': _revision(item, stage),
          'requestId': _requestId(),
        });
    setState(() {
      _error = null;
      attempt.sending = true;
      _pending[key] = attempt;
    });
    try {
      final result = await widget.gateway.call('setCheck', attempt.payload);
      if (!mounted || !widget.isCurrent() || _pending[key] != attempt) return;
      final revision = result['revision'];
      if (revision is! int) throw const FormatException();
      setState(() {
        attempt.acknowledgedRevision = revision;
        attempt.sending = false;
        _readSnapshot(_current);
      });
    } catch (error) {
      if (!mounted || !widget.isCurrent() || _pending[key] != attempt) return;
      setState(() {
        attempt.sending = false;
        if (!_uncertain(error)) _pending.remove(key);
        if (_authorized(list)) _error = _errorMessage(error);
      });
    }
  }

  Future<void> _editItem(SharedChecklist list, [SharedItem? item]) async {
    if (!_authorized(list)) return;
    await _show<bool>(
      (context) => _EditSharedItemDialog(
        item: item,
        canSave: () => _authorized(list),
        save: (data) async {
          await widget.gateway.call('saveItem', {
            ..._listFields(list),
            if (item != null) 'itemId': item.id,
            ...data,
          });
        },
      ),
    );
  }

  Future<void> _confirmAction(
    SharedChecklist list, {
    required String action,
    required String title,
    required String explanation,
    required String confirm,
    Map<String, Object?> fields = const {},
    bool leavePage = false,
  }) async {
    if (!_authorized(list)) return;
    final accepted = await _show<bool>(
      (context) => _SharedActionDialog(
        title: title,
        explanation: explanation,
        confirm: confirm,
        isCurrent: () => _authorized(list),
        canComplete: widget.isCurrent,
        onConfirm: () async {
          await widget.gateway.call(action, {..._listFields(list), ...fields});
        },
      ),
    );
    if (!mounted || !widget.isCurrent()) return;
    if (accepted == true &&
        leavePage &&
        ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _invite(SharedChecklist list) async {
    if (!_authorized(list)) return;
    await _show<void>(
      (context) => _InviteManagementDialog(
        gateway: widget.gateway,
        fields: _listFields(list),
        listName: list.name,
        memberCount: list.members.length,
        isCurrent: () => _authorized(list),
      ),
    );
  }

  String _categoryLabel(String key) =>
      PackingCategory.values
          .where((category) => category.name == key)
          .firstOrNull
          ?.label ??
      PackingCategory.unclassified.label;

  Widget _listView(SharedChecklist list) {
    final owner = list.role == 'owner';
    final items = list.items
        .where(
          (item) => _stage == ChecklistStage.departure
              ? !item.returnOnly
              : item.returnTarget,
        )
        .toList(growable: false);
    final completed = items.where((item) => _checked(item, _stage)).length;
    final members = list.members
        .where((member) => member.role != 'owner')
        .toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            const Chip(label: Text('공유 목록')),
            Chip(label: Text('${list.members.length}명 참여 중')),
          ],
        ),
        Text(list.name, style: Theme.of(context).textTheme.headlineSmall),
        const Text('동행자와 함께 관리하는 목록이에요.'),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final stage in ChecklistStage.values)
              ChoiceChip(
                label: Text(
                  stage == ChecklistStage.departure ? '출발 점검' : '복귀 점검',
                ),
                selected: _stage == stage,
                onSelected: (_) => setState(() => _stage = stage),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '완료 $completed/${items.length}개 · 남은 준비물 ${items.length - completed}개',
        ),
        if (items.isNotEmpty)
          LinearProgressIndicator(value: completed / items.length),
        if (_error case final error?) _message(error),
        const SizedBox(height: 12),
        if (owner)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => _invite(list),
                icon: const Icon(Icons.person_add_alt_1_outlined),
                label: const Text('초대 관리'),
              ),
              OutlinedButton.icon(
                onPressed: list.items.length >= _maxSharedItems
                    ? null
                    : () => _editItem(list),
                icon: const Icon(Icons.add),
                label: const Text('공유 준비물 추가'),
              ),
            ],
          ),
        if (items.isEmpty) _message('이 단계에 준비물이 없어요.'),
        for (final item in items)
          Builder(
            builder: (context) {
              final attempt = _pending[(item.id, _stage)];
              return ListTile(
                key: ValueKey('shared-item-${item.id}'),
                contentPadding: EdgeInsets.zero,
                leading: Checkbox(
                  key: ValueKey('shared-check-${item.id}'),
                  value: _checked(item, _stage),
                  semanticLabel: '${item.name} 완료',
                  onChanged: attempt != null
                      ? null
                      : (checked) => _check(list, item, checked!),
                ),
                title: Text(item.name),
                subtitle: Text(
                  '${item.quantity}개 · ${_categoryLabel(item.category)}'
                  '${attempt?.sending == true || attempt?.acknowledgedRevision != null ? ' · 확인 중…' : ''}',
                ),
                trailing:
                    attempt != null &&
                        !attempt.sending &&
                        attempt.acknowledgedRevision == null
                    ? TextButton(
                        onPressed: () => _check(
                          list,
                          item,
                          attempt.payload['checked']! as bool,
                        ),
                        child: const Text('결과 확인'),
                      )
                    : owner
                    ? PopupMenuButton<String>(
                        tooltip: '${item.name} 관리',
                        enabled: attempt == null,
                        onSelected: (action) {
                          if (action == 'edit') {
                            _editItem(list, item);
                          } else {
                            _confirmAction(
                              list,
                              action: 'deleteItem',
                              fields: {
                                'itemId': item.id,
                                'requestId': _requestId(),
                              },
                              title: '공유 준비물 삭제',
                              explanation:
                                  '‘${item.name}’이 동행자의 공유 목록에서도 사라져요.',
                              confirm: '삭제',
                            );
                          }
                        },
                        itemBuilder: (context) => const [
                          PopupMenuItem(value: 'edit', child: Text('준비물 편집')),
                          PopupMenuItem(value: 'delete', child: Text('준비물 삭제')),
                        ],
                      )
                    : null,
              );
            },
          ),
        const Divider(),
        Text('참여자', style: Theme.of(context).textTheme.titleMedium),
        const ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.person_outline),
          title: Text('소유자'),
        ),
        for (final (index, member) in members.indexed)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.person_outline),
            title: Text(
              member.label.isEmpty ? '동행자 ${index + 1}' : member.label,
            ),
            trailing: owner
                ? TextButton(
                    onPressed: () => _confirmAction(
                      list,
                      action: 'removeMember',
                      fields: {'memberId': member.id},
                      title: '동행자 내보내기',
                      explanation: '이 동행자는 공유 목록을 다시 열려면 새 초대를 받아야 해요.',
                      confirm: '내보내기',
                    ),
                    child: const Text('내보내기'),
                  )
                : null,
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => _confirmAction(
              list,
              action: owner ? 'close' : 'leave',
              title: owner ? '공유 종료' : '공유 목록 나가기',
              explanation: owner
                  ? '모든 동행자의 공유 목록 접근을 닫아요. 개인 여행의 체크는 유지돼요.'
                  : '이 목록에 다시 참여하려면 새 초대가 필요해요.',
              confirm: owner ? '공유 종료' : '나가기',
              leavePage: true,
            ),
            child: Text(owner ? '공유 종료' : '나가기'),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('함께 챙기는 여행')),
    body: SafeArea(
      child: StreamBuilder<SharedChecklist?>(
        stream: _stream,
        builder: (context, snapshot) {
          final list =
              widget.isCurrent() &&
                  !snapshot.hasError &&
                  snapshot.connectionState == ConnectionState.active
              ? snapshot.data
              : null;
          _readSnapshot(list);
          if (!widget.isCurrent()) return const SizedBox.shrink();
          if (list != null) return _listView(list);
          final error = snapshot.error;
          if (_hadAccess &&
              error is SharedFailure &&
              error.code == 'permission-denied') {
            final page = ModalRoute.of(context);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              final navigator = page?.navigator;
              if (mounted &&
                  _current == null &&
                  page?.isCurrent == true &&
                  navigator?.canPop() == true) {
                navigator?.pop();
              }
            });
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _message(
                snapshot.hasError
                    ? _errorMessage(snapshot.error!)
                    : snapshot.connectionState == ConnectionState.waiting
                    ? '서버에서 공유 목록을 확인하고 있어요.'
                    : '공유 목록 연결이 끊겼어요. 다시 연결해주세요.',
              ),
              OutlinedButton(
                onPressed: () => setState(
                  () => _stream = widget.gateway.watchList(widget.listId),
                ),
                child: const Text('다시 연결'),
              ),
            ],
          );
        },
      ),
    ),
  );
}

class _SharedActionDialog extends StatefulWidget {
  const _SharedActionDialog({
    required this.title,
    required this.explanation,
    required this.confirm,
    required this.onConfirm,
    required this.isCurrent,
    required this.canComplete,
  });

  final String title, explanation, confirm;
  final Future<void> Function() onConfirm;
  final bool Function() isCurrent;
  final bool Function() canComplete;

  @override
  State<_SharedActionDialog> createState() => _SharedActionDialogState();
}

class _SharedActionDialogState extends State<_SharedActionDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _confirm() async {
    if (_busy || !widget.isCurrent()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onConfirm();
      if (mounted && widget.canComplete()) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted && widget.isCurrent()) {
        setState(() {
          _busy = false;
          _error = _errorMessage(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: Text(widget.title),
      scrollable: true,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(widget.explanation),
          if (_error case final error?) _message(error),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: _busy ? null : _confirm,
          child: Text(_busy ? '확인 중…' : widget.confirm),
        ),
      ],
    ),
  );
}
