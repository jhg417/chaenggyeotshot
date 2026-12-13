import 'package:flutter/material.dart';

/// Shared presentation for the live and archived photo evidence pages.
class EvidencePhotoControl extends StatelessWidget {
  const EvidencePhotoControl({
    super.key,
    this.optionKey,
    required this.numbers,
    required this.selected,
    required this.duration,
    required this.onSelected,
  });

  final Key Function(int)? optionKey;
  final List<int> numbers;
  final int selected;
  final Duration duration;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.surfaceContainer,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Stack(
          children: [
            Positioned.fill(
              child: AnimatedAlign(
                alignment: AlignmentDirectional(
                  2 * numbers.indexOf(selected) / (numbers.length - 1) - 1,
                  0,
                ),
                duration: duration,
                curve: Curves.easeOutCubic,
                child: FractionallySizedBox(
                  widthFactor: 1 / numbers.length,
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: colors.primary,
                      shape: const StadiumBorder(),
                    ),
                  ),
                ),
              ),
            ),
            Row(
              children: [
                for (final number in numbers)
                  Expanded(
                    child: Semantics(
                      selected: number == selected,
                      child: TextButton(
                        key:
                            optionKey?.call(number) ??
                            ValueKey('evidence-photo-option-$number'),
                        onPressed: () => onSelected(number),
                        style: TextButton.styleFrom(
                          animationDuration: duration,
                          minimumSize: const Size(0, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          foregroundColor: number == selected
                              ? colors.onPrimary
                              : colors.onSurfaceVariant,
                          textStyle: theme.textTheme.labelLarge,
                        ),
                        child: Text('사진 $number', textAlign: TextAlign.center),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class EvidenceExplanation extends StatelessWidget {
  const EvidenceExplanation(this.reason, {super.key});
  final String reason;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'AI 분석 설명',
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 3),
            Text(reason, style: theme.textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }
}
