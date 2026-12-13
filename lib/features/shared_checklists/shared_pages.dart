import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../widgets/scenic_sheet_header.dart';
import '../trips/trip_models.dart';
import 'shared_gateway.dart';

part 'shared_detail.dart';
part 'shared_publish.dart';
part 'shared_management.dart';

const _shareChannel = MethodChannel('chaenggyeotshot/checklist_share');
const _maxSharedItems = 100;

String _requestId() {
  final random = Random.secure();
  return base64Url.encode(List.generate(24, (_) => random.nextInt(256)));
}

String _errorMessage(Object error) {
  if (error is SharedFailure) {
    return switch (error.code) {
      'aborted' => '다른 동행자가 먼저 변경했어요. 현재 상태를 확인해주세요.',
      'unauthenticated' => '다시 로그인한 뒤 확인해주세요.',
      'permission-denied' => '이 공유 목록에 접근할 수 없어요.',
      'failed-precondition' => '현재 상태에서는 이 작업을 할 수 없어요. 목록이나 초대를 다시 확인해주세요.',
      'not-found' => '초대 또는 항목을 찾을 수 없어요. 새 초대를 요청하거나 목록을 확인해주세요.',
      'resource-exhausted' => '공유 인원 또는 항목 한도에 도달했어요.',
      'invalid-argument' => '공유 목록의 입력값을 확인해주세요.',
      'already-exists' => '이미 처리했거나 사용할 수 없는 초대예요.',
      _ => '서버 응답을 확인할 수 없어요. 연결 상태를 확인한 뒤 다시 시도해주세요.',
    };
  }
  return '서버 응답을 확인할 수 없어요. 연결 상태를 확인한 뒤 다시 시도해주세요.';
}

bool _uncertain(Object error) =>
    error is! SharedFailure ||
    !const {
      'aborted',
      'unauthenticated',
      'permission-denied',
      'failed-precondition',
      'not-found',
      'resource-exhausted',
      'invalid-argument',
      'already-exists',
    }.contains(error.code);

Widget _message(String text) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 8),
  child: Semantics(liveRegion: true, child: Text(text)),
);

class SharedListsPage extends StatefulWidget {
  const SharedListsPage({
    super.key,
    required this.gateway,
    required this.ownerId,
    required this.isCurrent,
    this.initialLink,
  });

  final SharedChecklistGateway gateway;
  final String ownerId;
  final bool Function() isCurrent;
  final String? initialLink;

  @override
  State<SharedListsPage> createState() => _SharedListsPageState();
}

class _SharedListsPageState extends State<SharedListsPage> {
  late Stream<List<SharedListSummary>> _lists;
  bool _openingInvite = false;
  bool _loadingInvite = false;
  String? _inviteError;

  @override
  void initState() {
    super.initState();
    _lists = widget.gateway.watchLists();
    if (widget.initialLink case final link?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.isCurrent()) _openInvite(link);
      });
    }
  }

  Future<void> _openInvite([String? initial]) async {
    if (_openingInvite || !widget.isCurrent()) return;
    _openingInvite = true;
    try {
      final link =
          initial ??
          await showDialog<String>(
            context: context,
            useRootNavigator: false,
            builder: (context) => const _PasteInviteDialog(),
          );
      if (!mounted || !widget.isCurrent() || link == null) return;
      final token = widget.gateway.parseInviteLink(link);
      if (token == null) {
        setState(() => _inviteError = '챙겼샷 초대 링크를 다시 확인해주세요.');
        return;
      }
      setState(() {
        _loadingInvite = true;
        _inviteError = null;
      });
      final preview = await widget.gateway.call('previewInvite', {
        'token': token,
      });
      if (!mounted || !widget.isCurrent()) return;
      final name = preview['name'];
      if (name is! String || name.isEmpty) throw const FormatException();
      setState(() => _loadingInvite = false);
      final id = await showDialog<String>(
        context: context,
        useRootNavigator: false,
        barrierDismissible: false,
        builder: (context) => _AcceptInviteDialog(
          gateway: widget.gateway,
          name: name,
          token: token,
          isCurrent: widget.isCurrent,
        ),
      );
      if (!mounted || !widget.isCurrent() || id == null) return;
      await _openList(id);
    } catch (error) {
      if (mounted && widget.isCurrent()) {
        setState(() => _inviteError = _errorMessage(error));
      }
    } finally {
      if (mounted && widget.isCurrent()) {
        setState(() {
          _openingInvite = false;
          _loadingInvite = false;
        });
      }
    }
  }

  Future<void> _openList(String id) async {
    if (!widget.isCurrent()) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => SharedDetailPage(
          gateway: widget.gateway,
          listId: id,
          isCurrent: widget.isCurrent,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('함께 챙기는 여행')),
    body: SafeArea(
      child: StreamBuilder<List<SharedListSummary>>(
        stream: _lists,
        builder: (context, snapshot) {
          if (!widget.isCurrent()) return const SizedBox.shrink();
          final lists = snapshot.connectionState == ConnectionState.active
              ? snapshot.data
              : null;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              FilledButton.icon(
                onPressed: _openingInvite ? null : _openInvite,
                icon: const Icon(Icons.link),
                label: const Text('초대 링크 입력'),
              ),
              if (_loadingInvite) _message('초대를 확인하고 있어요.'),
              if (_inviteError case final error?) _message(error),
              const SizedBox(height: 12),
              if (snapshot.hasError) ...[
                _message(_errorMessage(snapshot.error!)),
                TextButton(
                  onPressed: () =>
                      setState(() => _lists = widget.gateway.watchLists()),
                  child: const Text('목록 다시 연결'),
                ),
              ] else if (lists == null)
                _message('공유 목록을 확인하고 있어요.')
              else if (lists.isEmpty)
                _message('함께 챙기는 여행이 없어요. 개인 여행 메뉴에서 공유 목록을 만들 수 있어요.')
              else
                for (final list in lists)
                  ListTile(
                    leading: const Icon(Icons.groups_outlined),
                    title: Text(list.name),
                    subtitle: Text(
                      list.role == 'owner' ? '소유한 공유 목록' : '참여 중인 공유 목록',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _openingInvite ? null : () => _openList(list.id),
                  ),
            ],
          );
        },
      ),
    ),
  );
}

class _PasteInviteDialog extends StatefulWidget {
  const _PasteInviteDialog();

  @override
  State<_PasteInviteDialog> createState() => _PasteInviteDialogState();
}

class _PasteInviteDialogState extends State<_PasteInviteDialog> {
  final _link = TextEditingController();

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('초대 링크 입력'),
    scrollable: true,
    content: TextField(
      controller: _link,
      keyboardType: TextInputType.url,
      enableSuggestions: false,
      autocorrect: false,
      decoration: const InputDecoration(labelText: '받은 초대 링크'),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('취소'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(_link.text.trim()),
        child: const Text('초대 확인'),
      ),
    ],
  );
}

class _AcceptInviteDialog extends StatefulWidget {
  const _AcceptInviteDialog({
    required this.gateway,
    required this.name,
    required this.token,
    required this.isCurrent,
  });

  final SharedChecklistGateway gateway;
  final String name;
  final String token;
  final bool Function() isCurrent;

  @override
  State<_AcceptInviteDialog> createState() => _AcceptInviteDialogState();
}

class _AcceptInviteDialogState extends State<_AcceptInviteDialog> {
  bool _joining = false;
  String? _error;

  Future<void> _accept() async {
    if (_joining || !widget.isCurrent()) return;
    setState(() {
      _joining = true;
      _error = null;
    });
    try {
      final reply = await widget.gateway.call('acceptInvite', {
        'token': widget.token,
      });
      if (!mounted || !widget.isCurrent()) return;
      final id = reply['listId'];
      if (id is! String || id.isEmpty) throw const FormatException();
      Navigator.of(context).pop(id);
    } catch (error) {
      if (!mounted || !widget.isCurrent()) return;
      setState(() {
        _joining = false;
        _error = _errorMessage(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_joining,
    child: AlertDialog(
      title: const Text('공유 목록 초대'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.name, style: Theme.of(context).textTheme.titleMedium),
          const Text('현재 로그인한 계정으로 참여해요. 출발·복귀 체크를 동행자와 함께 볼 수 있어요.'),
          if (_error case final error?) _message(error),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _joining ? null : () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: _joining ? null : _accept,
          child: Text(_joining ? '참여 확인 중…' : '참여하기'),
        ),
      ],
    ),
  );
}
