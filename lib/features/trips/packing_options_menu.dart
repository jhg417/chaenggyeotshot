import 'package:flutter/material.dart';

import 'journey_style.dart';
import 'trip_anchored_menu.dart';

enum PackingOptionGroup { inspection, trip, danger }

typedef PackingOption = ({
  String id,
  String label,
  IconData icon,
  PackingOptionGroup group,
  Key? key,
  bool enabled,
});

class PackingOptionsMenu extends StatefulWidget {
  const PackingOptionsMenu({
    super.key,
    required this.options,
    required this.selection,
    required this.active,
    required this.style,
    required this.onSelected,
  });

  final List<PackingOption> options;
  final Object selection;
  final bool active;
  final ButtonStyle style;
  final ValueChanged<String> onSelected;

  @override
  State<PackingOptionsMenu> createState() => _PackingOptionsMenuState();
}

class _PackingOptionsMenuState extends State<PackingOptionsMenu> {
  final _anchor = GlobalKey();
  TripAnchoredMenuRoute<String>? _route;

  @override
  void didUpdateWidget(PackingOptionsMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active || oldWidget.selection != widget.selection) {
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
    if (_route != null || !widget.active || host?.isCurrent != true) return;
    final navigator = Navigator.of(context);
    final options = widget.options;
    final selection = widget.selection;
    bool startsGroup(int index) =>
        index > 0 && options[index - 1].group != options[index].group;
    final groups = options.asMap().keys.where(startsGroup).length;
    late final TripAnchoredMenuRoute<String> route;
    route = TripAnchoredMenuRoute(
      anchor: _anchor,
      menuKey: const Key('packing-options-menu'),
      label: '여행과 점검 메뉴',
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      preferredWidth: 242,
      showOutline: true,
      reducedMotion: MediaQuery.disableAnimationsOf(context),
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      measureHeight: (context, width) =>
          12 +
          9 * groups +
          measureTripMenuRows(
            context,
            options.map((item) => item.label),
            _labelStyle(context),
            width - 62,
          ),
      builder: (context) {
        final colors = journeySheetColors(Theme.of(context).colorScheme);
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (index, option) in options.indexed) ...[
              if (startsGroup(index))
                Divider(
                  height: 9,
                  thickness: 1,
                  indent: 16,
                  endIndent: 16,
                  color: colors.outlineVariant,
                ),
              _row(context, option, colors, route),
            ],
          ],
        );
      },
    );
    setState(() => _route = route);
    final action = await navigator.push(route);
    await route.completed;
    if (!mounted) return;
    setState(() => _route = null);
    if (action != null &&
        !route.cancelled &&
        host?.isCurrent == true &&
        widget.active &&
        widget.selection == selection &&
        widget.options.any((option) => option.id == action && option.enabled)) {
      widget.onSelected(action);
    }
  }

  TextStyle? _labelStyle(BuildContext context) =>
      Theme.of(context).textTheme.bodyMedium
          ?.copyWith(fontWeight: FontWeight.w600);

  Widget _row(
    BuildContext context,
    PackingOption option,
    ColorScheme colors,
    TripAnchoredMenuRoute<String> route,
  ) {
    final color = !option.enabled
        ? colors.onSurface.withValues(alpha: .38)
        : option.group == PackingOptionGroup.danger
        ? colors.error
        : journeyCardInk;
    return Semantics(
      key: option.key,
      button: true,
      enabled: option.enabled,
      child: InkWell(
        overlayColor: WidgetStatePropertyAll(color.withValues(alpha: .08)),
        onTap: option.enabled
            ? () {
                if (route.isCurrent && !route.cancelled) {
                  Navigator.pop(context, option.id);
                }
              }
            : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Icon(option.icon, size: 19, color: color),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    option.label,
                    style: _labelStyle(context)?.copyWith(color: color),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Semantics(
    expanded: _route != null,
    child: IconButton(
      key: _anchor,
      tooltip: '여행과 점검 메뉴',
      style: widget.style,
      onPressed: widget.active ? _open : null,
      icon: const Icon(Icons.more_horiz),
    ),
  );
}
