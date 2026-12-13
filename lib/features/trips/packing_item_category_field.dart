import 'package:flutter/material.dart';

import 'journey_style.dart';
import 'trip_anchored_menu.dart';
import 'trip_models.dart';

class PackingItemCategoryField extends StatefulWidget {
  const PackingItemCategoryField({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final PackingCategory value;
  final ValueChanged<PackingCategory>? onChanged;

  @override
  State<PackingItemCategoryField> createState() =>
      _PackingItemCategoryFieldState();
}

class _PackingItemCategoryFieldState extends State<PackingItemCategoryField> {
  final _anchor = GlobalKey();
  TripAnchoredMenuRoute<PackingCategory>? _menu;

  @override
  void dispose() {
    _menu?.dismiss();
    super.dispose();
  }

  Future<void> _open() async {
    final host = ModalRoute.of(context);
    if (_menu != null || host?.isCurrent != true) return;
    final navigator = Navigator.of(context);
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    final paper = journeySheetColors(Theme.of(context).colorScheme);
    final style = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: paper.onSurface, fontWeight: FontWeight.w600);
    final initial = widget.value;
    final selected = ValueNotifier(initial);
    final motion = !MediaQuery.disableAnimationsOf(context);
    final route = TripAnchoredMenuRoute<PackingCategory>(
      anchor: _anchor,
      menuKey: const Key('packing-item-category-menu'),
      label: '카테고리 선택',
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      reducedMotion: !motion,
      requestFocus: !keyboardVisible,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      showOutline: true,
      preferredWidth: 210,
      maxHeight: 320,
      measureHeight: (context, width) =>
          12 +
          measureTripMenuRows(
            context,
            PackingCategory.values.map((c) => c.label),
            style,
            width - 64,
          ),
      builder: (context) => ValueListenableBuilder(
        valueListenable: selected,
        builder: (_, value, _) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final category in PackingCategory.values)
              Semantics(
                selected: value == category,
                button: true,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    autofocus: !keyboardVisible && initial == category,
                    onTap: () {
                      if (_menu?.isCurrent != true) return;
                      selected.value = category;
                      navigator.pop(category);
                    },
                    child: AnimatedContainer(
                      duration: motion
                          ? const Duration(milliseconds: 120)
                          : Duration.zero,
                      constraints: const BoxConstraints(minHeight: 48),
                      decoration: BoxDecoration(
                        color: value == category
                            ? paper.surfaceContainer
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Expanded(child: Text(category.label, style: style)),
                          const SizedBox(width: 8),
                          AnimatedOpacity(
                            opacity: value == category ? 1 : 0,
                            duration: motion
                                ? const Duration(milliseconds: 120)
                                : Duration.zero,
                            child: Icon(
                              Icons.check,
                              color: paper.primary,
                              size: 18,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    setState(() => _menu = route);
    try {
      final result = await navigator.push(route);
      if (mounted &&
          host?.isCurrent == true &&
          !route.cancelled &&
          result != null) {
        widget.onChanged?.call(result);
      }
      await route.completed;
    } finally {
      selected.dispose();
      if (mounted) setState(() => _menu = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final paper = journeySheetColors(Theme.of(context).colorScheme);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 150);
    return Semantics(
      button: true,
      label: '카테고리',
      value: widget.value.label,
      expanded: _menu != null,
      child: Material(
        key: _anchor,
        color: paper.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          // Keep the active text field and keyboard in place on pointer taps.
          canRequestFocus: MediaQuery.viewInsetsOf(context).bottom == 0,
          onTap: widget.onChanged == null ? null : _open,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: ExcludeSemantics(
                    child: AnimatedSwitcher(
                      duration: duration,
                      layoutBuilder: (current, previous) => Stack(
                        alignment: AlignmentDirectional.centerStart,
                        children: [...previous, ?current],
                      ),
                      child: Text(
                        widget.value.label,
                        key: ValueKey(widget.value),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                AnimatedRotation(
                  turns: _menu == null ? 0 : .5,
                  duration: duration,
                  child: const Icon(Icons.keyboard_arrow_down, size: 20),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
