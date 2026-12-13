import 'package:flutter/material.dart';

import 'journey_style.dart';
import 'trip_anchored_menu.dart';
import 'trip_models.dart';

typedef PackingMarkedPhotoAction = ({
  String photoId,
  int number,
  Future<bool> Function() exists,
  VoidCallback open,
});

enum _ItemMenuGroup { photo, manage, danger }

typedef _ItemMenuAction = ({
  Object id,
  String label,
  IconData icon,
  _ItemMenuGroup group,
  VoidCallback run,
});

class PackingItemMenu extends StatefulWidget {
  const PackingItemMenu({
    super.key,
    required this.item,
    required this.stage,
    required this.subject,
    required this.active,
    required this.markedPhotos,
    this.onEvidence,
    this.onProfile,
    this.profileLabel = '사진 대조 정보',
    this.onImportance,
    this.onEdit,
    this.onDelete,
  });

  final PackingItem item;
  final ChecklistStage stage;
  final String subject;
  final bool active;
  final List<PackingMarkedPhotoAction> markedPhotos;
  final VoidCallback? onEvidence, onProfile, onImportance, onEdit, onDelete;
  final String profileLabel;

  @override
  State<PackingItemMenu> createState() => _PackingItemMenuState();
}

class _PackingItemMenuState extends State<PackingItemMenu> {
  final _anchor = GlobalKey();
  TripAnchoredMenuRoute<Object>? _route;
  bool _opening = false;

  List<_ItemMenuAction> _actions(Iterable<PackingMarkedPhotoAction> photos) => [
    if (widget.onEvidence case final open?)
      (
        id: 'evidence',
        label: '사진 근거 보기',
        icon: Icons.image_outlined,
        group: _ItemMenuGroup.photo,
        run: open,
      ),
    for (final photo in photos)
      (
        id: ('photo', photo.photoId),
        label: '사진 ${photo.number} · 물건 표시 보기',
        icon: Icons.center_focus_strong_outlined,
        group: _ItemMenuGroup.photo,
        run: photo.open,
      ),
    if (widget.onProfile case final open?)
      (
        id: 'profile',
        label: widget.profileLabel,
        icon: Icons.info_outline,
        group: _ItemMenuGroup.photo,
        run: open,
      ),
    if (widget.onImportance case final change?)
      (
        id: 'importance',
        label: widget.item.isImportant ? '중요 물품 해제' : '중요 물품 지정',
        icon: widget.item.isImportant
            ? Icons.star_rounded
            : Icons.star_border_rounded,
        group: _ItemMenuGroup.manage,
        run: change,
      ),
    if (widget.onEdit case final edit?)
      (
        id: 'edit',
        label: '수정',
        icon: Icons.edit_outlined,
        group: _ItemMenuGroup.manage,
        run: edit,
      ),
    if (widget.onDelete case final delete?)
      (
        id: 'delete',
        label: '삭제',
        icon: Icons.delete_outline,
        group: _ItemMenuGroup.danger,
        run: delete,
      ),
  ];

  @override
  void didUpdateWidget(PackingItemMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active ||
        oldWidget.stage != widget.stage ||
        oldWidget.item.id != widget.item.id ||
        oldWidget.item.isImportant != widget.item.isImportant) {
      _route?.dismiss();
    }
  }

  @override
  void dispose() {
    _route?.dismiss();
    super.dispose();
  }

  Future<void> _open() async {
    final host = ModalRoute.of(context);
    if (_opening || !widget.active || host?.isCurrent != true) return;
    final stage = widget.stage;
    final itemId = widget.item.id;
    bool isCurrent() =>
        mounted &&
        widget.active &&
        widget.stage == stage &&
        widget.item.id == itemId &&
        host?.isCurrent == true;
    _opening = true;
    try {
      final available = await Future.wait(
        widget.markedPhotos.map((photo) async {
          try {
            return await photo.exists() ? photo.photoId : null;
          } on Exception {
            return null;
          }
        }),
      );
      if (!mounted || !isCurrent()) return;
      final actions = _actions(
        widget.markedPhotos.where((photo) => available.contains(photo.photoId)),
      );
      if (actions.isEmpty) return;
      final navigator = Navigator.of(context);
      final keyboardVisible = View.of(context).viewInsets.bottom > 0;
      final style = Theme.of(context).textTheme.bodyMedium
          ?.copyWith(fontWeight: FontWeight.w600);
      final groupCount = actions.map((action) => action.group).toSet().length;
      late final TripAnchoredMenuRoute<Object> route;
      route = TripAnchoredMenuRoute<Object>(
        anchor: _anchor,
        lowerBoundary: Scrollable.maybeOf(
          context,
          axis: Axis.vertical,
        )?.context,
        menuKey: Key('packing-item-actions-$itemId'),
        label: '${widget.subject} 물품 메뉴',
        barrierLabel: MaterialLocalizations.of(context)
            .modalBarrierDismissLabel,
        reducedMotion: MediaQuery.disableAnimationsOf(context),
        themes: InheritedTheme.capture(from: context, to: navigator.context),
        preferredWidth: actions.any((a) => a.id is (String, String))
            ? 250
            : 208,
        maxHeight: 344,
        showOutline: true,
        requestFocus: !keyboardVisible,
        measureHeight: (context, width) =>
            12 +
            (groupCount - 1) * 9 +
            measureTripMenuRows(
              context,
              actions.map((a) => a.label),
              style,
              width - 62,
            ),
        builder: (context) =>
            _menu(context, route, actions, style, !keyboardVisible),
      );
      setState(() => _route = route);
      final selection = await navigator.push(route);
      await route.completed;
      if (!isCurrent() || route.cancelled || selection == null) return;
      _actions(widget.markedPhotos)
          .where((action) => action.id == selection)
          .firstOrNull
          ?.run();
    } finally {
      _opening = false;
      if (mounted && _route != null) setState(() => _route = null);
    }
  }

  Widget _menu(
    BuildContext context,
    TripAnchoredMenuRoute<Object> route,
    List<_ItemMenuAction> actions,
    TextStyle? style,
    bool autofocus,
  ) {
    final paper = journeySheetColors(Theme.of(context).colorScheme);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (index, action) in actions.indexed) ...[
          if (index > 0 && actions[index - 1].group != action.group)
            Divider(
              height: 9,
              thickness: 1,
              indent: 16,
              endIndent: 16,
              color: paper.outlineVariant,
            ),
          Semantics(
            button: true,
            child: InkWell(
              autofocus: autofocus && index == 0,
              overlayColor: WidgetStatePropertyAll(
                paper.onSurface.withValues(alpha: .08),
              ),
              onTap: () {
                if (route.isCurrent && !route.cancelled) {
                  Navigator.pop(context, action.id);
                }
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        action.icon,
                        size: 19,
                        color: action.group == _ItemMenuGroup.danger
                            ? paper.error
                            : action.icon == Icons.star_rounded
                            ? journeyPreparationAccent
                            : paper.onSurfaceVariant,
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Text(
                          action.label,
                          style: style?.copyWith(
                            color: action.group == _ItemMenuGroup.danger
                                ? paper.error
                                : journeyCardInk,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Semantics(
    expanded: _route != null,
    child: IconButton(
      key: _anchor,
      tooltip: '${widget.subject} 물품 메뉴',
      style: IconButton.styleFrom(
        backgroundColor: _route != null
            ? Theme.of(context).colorScheme.surfaceContainer
            : null,
      ),
      onPressed: widget.active && _actions(widget.markedPhotos).isNotEmpty
          ? _open
          : null,
      icon: const Icon(Icons.more_vert),
    ),
  );
}
