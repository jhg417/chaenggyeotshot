import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../trips/journey_style.dart';
import '../trips/trip_models.dart';
import 'checklist_copy_link.dart';

const _channel = MethodChannel('chaenggyeotshot/checklist_share');

enum _ShareMode { collaborate, copy, text }

Future<void> showChecklistShare(
  BuildContext context, {
  required Trip trip,
  required ChecklistStage stage,
  required List<PackingItem> items,
  bool Function()? isCurrent,
  VoidCallback? onCollaborate,
}) async {
  if (isCurrent?.call() == false) return;
  final targets = items
      .where((item) => item.tripId == trip.id && item.isTargetFor(stage))
      .toList(growable: false);
  final mode = await showDialog<_ShareMode>(
    context: context,
    useRootNavigator: false,
    builder: (context) {
      final theme = Theme.of(context);
      final paper = journeySheetColors(theme.colorScheme);
      final collaboration = ListTile(
        leading: const Icon(Icons.group_outlined),
        title: const Text('함께 체크하기'),
        subtitle: Text(
          onCollaborate == null
              ? '이 버전에서는 함께 체크하기를 이용할 수 없어요.'
              : '동행자 한 명이 체크하면 모두에게 표시돼요.',
        ),
        enabled: onCollaborate != null,
        onTap: onCollaborate == null
            ? null
            : () => Navigator.pop(context, _ShareMode.collaborate),
      );
      return Theme(
        data: theme.copyWith(colorScheme: paper),
        child: SimpleDialog(
          backgroundColor: paper.surface,
          title: const Text('체크리스트 공유'),
          children: [
            if (onCollaborate != null) collaboration,
            ListTile(
              leading: const Icon(Icons.link),
              title: const Text('복사용 링크 보내기'),
              subtitle: const Text('받는 사람이 자기 여행에 복사해 따로 체크해요.'),
              onTap: () => Navigator.pop(context, _ShareMode.copy),
            ),
            ListTile(
              leading: const Icon(Icons.notes_outlined),
              title: const Text('텍스트로 보내기'),
              subtitle: const Text('준비물과 체크 상태를 메시지로 보내요.'),
              onTap: () => Navigator.pop(context, _ShareMode.text),
            ),
            if (onCollaborate == null) collaboration,
          ],
        ),
      );
    },
  );
  if (mode == null || !context.mounted || isCurrent?.call() == false) return;
  if (mode == _ShareMode.collaborate) {
    onCollaborate?.call();
    return;
  }
  await showDialog<void>(
    context: context,
    useRootNavigator: false,
    builder: (context) =>
        _SharePreview(trip.name, stage, targets, mode, isCurrent),
  );
}

class _SharePreview extends StatefulWidget {
  const _SharePreview(
    this.tripName,
    this.stage,
    this.items,
    this.mode,
    this.isCurrent,
  );

  final String tripName;
  final ChecklistStage stage;
  final List<PackingItem> items;
  final _ShareMode mode;
  final bool Function()? isCurrent;

  @override
  State<_SharePreview> createState() => _SharePreviewState();
}

class _SharePreviewState extends State<_SharePreview> {
  bool _includeMemo = false;
  bool _opening = false;
  String? _error;
  String? _copyLink;
  late final _selected = {for (final item in widget.items) item.id};
  bool get _copy => widget.mode == _ShareMode.copy;
  bool get _countAllowed =>
      _selected.isNotEmpty && _selected.length <= ChecklistCopyLink.maxItems;
  String get _stageName =>
      widget.stage == ChecklistStage.departure ? '출발' : '복귀';

  String get _preview {
    final complete = widget.items
        .where((item) => item.isCheckedFor(widget.stage))
        .length;
    return [
      '${widget.tripName} · $_stageName 체크리스트',
      '$complete/${widget.items.length}개 완료',
      for (final item in widget.items) ...[
        '[${item.isCheckedFor(widget.stage) ? '완료' : '미완료'}] ${item.name} ${item.quantity}개',
        if (_includeMemo && item.memo.trim().isNotEmpty)
          '메모: ${item.memo.trim()}',
      ],
    ].join('\n');
  }

  Future<void> _share() async {
    if (_opening || widget.items.isEmpty || widget.isCurrent?.call() == false) {
      return;
    }
    setState(() {
      _opening = true;
      _error = null;
    });
    try {
      final text = _copy
          ? (_copyLink ??= ChecklistCopyLink.create(widget.tripName, [
              for (final item in widget.items)
                if (_selected.contains(item.id))
                  (name: item.name, quantity: item.quantity),
            ]))
          : _preview;
      await _channel.invokeMethod<void>('shareText', text);
      if (mounted &&
          widget.isCurrent?.call() != false &&
          ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context);
      }
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on PlatformException catch (error) {
      if (mounted) {
        setState(
          () => _error = !_copy && error.code == 'invalid_share_text'
              ? '공유할 내용이 너무 길어요. 메모 포함 설정을 확인해주세요.'
              : '공유 화면을 열 수 없어요. 다시 시도해주세요.',
        );
      }
    } on MissingPluginException {
      if (mounted) setState(() => _error = '공유 화면을 열 수 없어요. 다시 시도해주세요.');
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  void _select(VoidCallback change) {
    setState(() {
      change();
      _copyLink = null;
      _error = null;
    });
  }

  Widget _copyChoices(BuildContext context) => SizedBox(
    width: 400,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(
          child: CustomScrollView(
            shrinkWrap: true,
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.tripName,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Text('여행 이름과 선택한 $_stageName 준비물의 이름·수량만 보내요.'),
                    const SizedBox(height: 8),
                    const Text('링크에는 만료일이 없어요. 전달받은 사람도 목록을 복사할 수 있어요.'),
                    TextButton(
                      onPressed: _opening
                          ? null
                          : () => _select(() {
                              if (_selected.isNotEmpty) {
                                _selected.clear();
                              } else {
                                _selected.addAll(
                                  widget.items.map((item) => item.id),
                                );
                              }
                            }),
                      child: Text(_selected.isEmpty ? '전체 선택' : '전체 해제'),
                    ),
                  ],
                ),
              ),
              SliverList.builder(
                itemCount: widget.items.length,
                itemBuilder: (context, index) {
                  final item = widget.items[index];
                  return CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text('${item.name} · ${item.quantity}개'),
                    value: _selected.contains(item.id),
                    onChanged: _opening
                        ? null
                        : (checked) => _select(() {
                            if (checked == true) {
                              _selected.add(item.id);
                            } else {
                              _selected.remove(item.id);
                            }
                          }),
                  );
                },
              ),
            ],
          ),
        ),
        const Divider(),
        Text('${widget.items.length}개 중 ${_selected.length}개 선택'),
        if (_selected.length > ChecklistCopyLink.maxItems)
          const Text(
            '링크 하나에 담을 준비물을 최대 ${ChecklistCopyLink.maxItems}개까지 선택해주세요.',
          ),
        if (_error case final error?)
          Semantics(liveRegion: true, child: Text(error)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(_copy ? '복사용 링크 보내기' : '텍스트로 보내기'),
    scrollable: !_copy || widget.items.isEmpty,
    content: _copy && widget.items.isNotEmpty
        ? _copyChoices(context)
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.items.isEmpty)
                const Text('이 단계에 공유할 준비물이 없어요.')
              else ...[
                const Text('아래 내용이 텍스트로 공유돼요.'),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('메모 포함'),
                  value: _includeMemo,
                  onChanged: _opening
                      ? null
                      : (value) =>
                            setState(() => _includeMemo = value ?? false),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
                const Divider(),
                SelectableText(_preview),
              ],
              if (_error case final error?)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Semantics(liveRegion: true, child: Text(error)),
                ),
            ],
          ),
    actions: [
      TextButton(
        onPressed: _opening ? null : () => Navigator.pop(context),
        child: const Text('취소'),
      ),
      if (widget.items.isNotEmpty)
        FilledButton(
          onPressed: _opening || (_copy && !_countAllowed) ? null : _share,
          child: const Text('공유 화면 열기'),
        ),
    ],
  );
}
