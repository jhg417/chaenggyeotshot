import 'dart:math' as math;

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';

import 'journey_style.dart';
import 'trip_anchored_menu.dart';
import 'trip_models.dart';

typedef _CategorySelection = ({PackingCategory? category});
typedef _CategoryChoice = ({
  PackingCategory? category,
  String label,
  int count,
});

class PackingCategoryMenu extends StatefulWidget {
  const PackingCategoryMenu({
    super.key,
    required this.counts,
    required this.selected,
    required this.stage,
    required this.active,
    required this.onChanged,
  });

  final Map<PackingCategory, int> counts;
  final PackingCategory? selected;
  final ChecklistStage stage;
  final bool active;
  final ValueChanged<PackingCategory?> onChanged;

  @override
  State<PackingCategoryMenu> createState() => _PackingCategoryMenuState();
}

class _PackingCategoryMenuState extends State<PackingCategoryMenu> {
  final _anchor = GlobalKey();
  TripAnchoredMenuRoute<_CategorySelection>? _route;

  @override
  void didUpdateWidget(PackingCategoryMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active ||
        widget.stage != oldWidget.stage ||
        !mapEquals(widget.counts, oldWidget.counts)) {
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
    final choices = <_CategoryChoice>[
      (
        category: null,
        label: '모든 품목',
        count: widget.counts.values.fold(0, (a, b) => a + b),
      ),
      for (final category in PackingCategory.values)
        if (widget.counts[category] case final count?)
          (category: category, label: category.label, count: count),
    ];
    final style = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(fontWeight: FontWeight.w600);
    double widthOf(String text) => TextPainter.computeWidth(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    );
    final countWidth = choices
        .map((choice) => widthOf('${choice.count}'))
        .reduce(math.max)
        .ceilToDouble();
    final labelWidth = choices
        .map((choice) => widthOf(choice.label))
        .reduce(math.max);
    const reservedWidth = 72.0;
    final initial = widget.selected;
    final selected = ValueNotifier(initial);
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    late final TripAnchoredMenuRoute<_CategorySelection> route;
    route = TripAnchoredMenuRoute<_CategorySelection>(
      anchor: _anchor,
      menuKey: const Key('packing-category-actions'),
      label: '준비물 카테고리',
      showOutline: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      reducedMotion: reducedMotion,
      requestFocus: !keyboardVisible,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      preferredWidth: (labelWidth + countWidth + reservedWidth).clamp(
        176.0,
        268.0,
      ),
      maxHeight: 324,
      // Account for the same horizontal insets and trailing columns as the rows.
      measureHeight: (context, width) =>
          12 +
          measureTripMenuRows(
            context,
            choices.map((choice) => choice.label),
            style,
            width - countWidth - reservedWidth,
          ),
      builder: (context) => ValueListenableBuilder(
        valueListenable: selected,
        builder: (context, value, _) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final choice in choices)
              _CategoryMenuRow(
                choice: choice,
                selected: choice.category == value,
                autofocus: !keyboardVisible && choice.category == initial,
                countWidth: countWidth,
                duration: reducedMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 120),
                onTap: () {
                  if (!route.isCurrent || route.cancelled) return;
                  selected.value = choice.category;
                  navigator.pop((category: choice.category));
                },
              ),
          ],
        ),
      ),
    );
    setState(() => _route = route);
    try {
      final result = await navigator.push(route);
      if (mounted &&
          widget.active &&
          host?.isCurrent == true &&
          !route.cancelled &&
          result != null) {
        widget.onChanged(result.category);
      }
      await route.completed;
    } finally {
      selected.dispose();
      if (mounted) setState(() => _route = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final paper = journeySheetColors(Theme.of(context).colorScheme);
    final filtered = widget.selected;
    return Semantics(
      expanded: _route != null,
      child: IconButton(
        key: _anchor,
        tooltip: filtered == null ? '카테고리 선택' : '카테고리 선택 · ${filtered.label}',
        onPressed: widget.active ? _open : null,
        style: filtered == null
            ? null
            : IconButton.styleFrom(
                foregroundColor: paper.onPrimary,
                backgroundColor: paper.primary,
              ),
        color: filtered == null ? paper.onSurfaceVariant : null,
        icon: Icon(
          filtered == null ? Icons.filter_alt_outlined : Icons.filter_alt,
        ),
      ),
    );
  }
}

class _CategoryMenuRow extends StatelessWidget {
  const _CategoryMenuRow({
    required this.choice,
    required this.selected,
    required this.autofocus,
    required this.countWidth,
    required this.duration,
    required this.onTap,
  });

  final _CategoryChoice choice;
  final bool selected;
  final bool autofocus;
  final double countWidth;
  final Duration duration;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final paper = journeySheetColors(theme.colorScheme);
    const radius = BorderRadius.all(Radius.circular(10));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Semantics(
        key: Key('filter-category-${choice.category?.name ?? 'all'}'),
        button: true,
        selected: selected,
        label: '${choice.label} ${choice.count}개',
        onTap: onTap,
        excludeSemantics: true,
        child: AnimatedContainer(
          duration: duration,
          decoration: BoxDecoration(
            color: selected ? paper.surfaceContainer : Colors.transparent,
            borderRadius: radius,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              autofocus: autofocus,
              borderRadius: radius,
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          choice.label,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: paper.onSurface,
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: countWidth,
                        child: Text(
                          '${choice.count}',
                          maxLines: 1,
                          textAlign: TextAlign.end,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: Color.lerp(
                              paper.onSurfaceVariant,
                              paper.onSurface,
                              .25,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      SizedBox(
                        width: 24,
                        child: AnimatedOpacity(
                          duration: duration,
                          opacity: selected ? 1 : 0,
                          child: Icon(
                            Icons.check,
                            size: 18,
                            color: paper.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PackingCategoryClearChip extends StatelessWidget {
  const PackingCategoryClearChip({
    super.key,
    required this.category,
    required this.onClear,
  });

  final PackingCategory category;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final paper = journeySheetColors(theme.colorScheme);
    final label = '${category.label} 카테고리 해제';
    return Semantics(
      label: label,
      button: true,
      onTap: onClear,
      excludeSemantics: true,
      child: ActionChip(
        tooltip: label,
        backgroundColor: paper.surfaceContainer,
        side: BorderSide.none,
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        labelPadding: EdgeInsets.zero,
        materialTapTargetSize: MaterialTapTargetSize.padded,
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                category.label,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: paper.onSurface,
                ),
              ),
            ),
            const SizedBox(width: 5),
            Icon(Icons.close, size: 15, color: paper.onSurface),
          ],
        ),
        onPressed: onClear,
      ),
    );
  }
}
