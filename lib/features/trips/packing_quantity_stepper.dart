import 'package:flutter/material.dart';

import 'trip_create_form_widgets.dart';

/// The quantity control shared by manual registration and photo review.
class PackingQuantityStepper extends StatefulWidget {
  const PackingQuantityStepper({
    super.key,
    required this.controller,
    required this.inputKey,
    required this.onChanged,
    this.focusNode,
    this.label = '수량',
    this.enabled = true,
    this.showUnit = false,
    this.textInputAction = TextInputAction.next,
  });

  final TextEditingController controller;
  final Key inputKey;
  final VoidCallback onChanged;
  final FocusNode? focusNode;
  final String label;
  final bool enabled, showUnit;
  final TextInputAction textInputAction;

  @override
  State<PackingQuantityStepper> createState() => _PackingQuantityStepperState();
}

class _PackingQuantityStepperState extends State<PackingQuantityStepper>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 150),
    value: 1,
  );

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  void _step(int quantity, int delta) {
    final text = (quantity + delta).toString();
    widget.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    widget.onChanged();
    if (!MediaQuery.disableAnimationsOf(context)) _motion.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final quantity = int.tryParse(widget.controller.text.trim()) ?? 0;
    final style = IconButton.styleFrom(
      foregroundColor: colors.onSurface,
      disabledForegroundColor: colors.onSurface.withValues(alpha: .34),
      minimumSize: const Size(48, 48),
    );
    return Material(
      color: colors.surfaceContainer,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          IconButton(
            tooltip: '수량 줄이기',
            style: style,
            onPressed: widget.enabled && quantity > 1
                ? () => _step(quantity, -1)
                : null,
            icon: const Icon(Icons.remove, size: 20),
          ),
          Expanded(
            child: FadeTransition(
              opacity: _motion.drive(
                Tween(
                  begin: .66,
                  end: 1.0,
                ).chain(CurveTween(curve: Curves.easeOut)),
              ),
              child: TripCreationField(
                label: widget.label,
                showLabel: false,
                focusedBorderSide: BorderSide(color: colors.outlineVariant),
                child: TextFormField(
                  key: widget.inputKey,
                  controller: widget.controller,
                  focusNode: widget.focusNode,
                  enabled: widget.enabled,
                  keyboardType: TextInputType.number,
                  textInputAction: widget.textInputAction,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    suffixText: widget.showUnit ? '개' : null,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  onChanged: (_) => widget.onChanged(),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: '수량 늘리기',
            style: style,
            onPressed:
                widget.enabled &&
                    quantity >= 1 &&
                    quantity != 0x7fffffffffffffff
                ? () => _step(quantity, 1)
                : null,
            icon: const Icon(Icons.add, size: 20),
          ),
        ],
      ),
    );
  }
}
