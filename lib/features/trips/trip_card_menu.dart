import 'package:flutter/material.dart';

import 'journey_style.dart';
import 'trip_anchored_menu.dart';

enum TripCardAction { edit, share, delete }

class TripCardMenu extends StatefulWidget {
  const TripCardMenu({
    super.key,
    required this.tripName,
    required this.editLabel,
    required this.selectedTripId,
    required this.active,
    required this.onSelected,
  });

  final String tripName;
  final String editLabel;
  final int? selectedTripId;
  final bool active;
  final ValueChanged<TripCardAction>? onSelected;

  @override
  State<TripCardMenu> createState() => _TripCardMenuState();
}

class _TripCardMenuState extends State<TripCardMenu> {
  final _anchor = GlobalKey();
  TripAnchoredMenuRoute<TripCardAction>? _route;

  @override
  void didUpdateWidget(TripCardMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active ||
        widget.onSelected == null ||
        oldWidget.selectedTripId != widget.selectedTripId) {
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
    if (_route != null ||
        !widget.active ||
        widget.onSelected == null ||
        host?.isCurrent != true) {
      return;
    }
    final navigator = Navigator.of(context);
    final labels = [widget.editLabel, '체크리스트 공유', '여행 삭제'];
    late final TripAnchoredMenuRoute<TripCardAction> route;
    route = TripAnchoredMenuRoute<TripCardAction>(
      anchor: _anchor,
      menuKey: const Key('trip-card-actions'),
      label: '여행 메뉴',
      preferredWidth: 224,
      measureHeight: (context, width) =>
          21 +
          measureTripMenuRows(context, labels, _style(context), width - 62),
      builder: (context) => _menu(context, route, labels),
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      reducedMotion: MediaQuery.disableAnimationsOf(context),
      themes: InheritedTheme.capture(from: context, to: navigator.context),
    );
    setState(() => _route = route);
    final action = await navigator.push(route);
    // Let the transparent barrier and the menu finish leaving before the
    // chosen action presents its existing dialog.
    await route.completed;
    if (!mounted) return;
    setState(() => _route = null);
    if (host?.isCurrent == true &&
        widget.active &&
        !route.cancelled &&
        action != null) {
      widget.onSelected?.call(action);
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
    expanded: _route != null,
    child: IconButton(
      key: _anchor,
      tooltip: '${widget.tripName} 여행 메뉴',
      onPressed: widget.active && widget.onSelected != null ? _open : null,
      style: IconButton.styleFrom(
        foregroundColor: Colors.white,
        backgroundColor: _route == null ? Colors.transparent : Colors.black26,
        minimumSize: const Size.square(48),
      ),
      icon: const Icon(
        Icons.more_horiz,
        shadows: [Shadow(color: Colors.black87, blurRadius: 4)],
      ),
    ),
  );

  TextStyle? _style(BuildContext context) =>
      Theme.of(context).textTheme.bodyMedium
          ?.copyWith(fontWeight: FontWeight.w600);

  Widget _menu(
    BuildContext context,
    TripAnchoredMenuRoute<TripCardAction> route,
    List<String> labels,
  ) {
    final paper = journeySheetColors(Theme.of(context).colorScheme);
    final style = _style(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (index, action) in TripCardAction.values.indexed) ...[
          if (action == TripCardAction.delete)
            Divider(
              height: 9,
              thickness: 1,
              indent: 16,
              endIndent: 16,
              color: paper.outlineVariant,
            ),
          _menuRow(context, route, action, labels[index], style, paper),
        ],
      ],
    );
  }

  Widget _menuRow(
    BuildContext context,
    TripAnchoredMenuRoute<TripCardAction> route,
    TripCardAction action,
    String label,
    TextStyle? style,
    ColorScheme paper,
  ) {
    final color = action == TripCardAction.delete
        ? paper.error
        : journeyCardInk;
    final icon = switch (action) {
      TripCardAction.edit => Icons.edit_outlined,
      TripCardAction.share => Icons.share_outlined,
      TripCardAction.delete => Icons.delete_outline,
    };
    return Semantics(
      button: true,
      child: InkWell(
        autofocus: action == TripCardAction.edit,
        overlayColor: WidgetStatePropertyAll(color.withValues(alpha: .08)),
        onTap: () {
          if (route.isCurrent && !route.cancelled) {
            Navigator.pop(context, action);
          }
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Icon(icon, size: 19, color: color),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(label, style: style?.copyWith(color: color)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
