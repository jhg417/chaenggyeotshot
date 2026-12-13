import 'package:flutter/material.dart';

import 'journey_style.dart';

/// Contextual actions for tabs that need a trip. The first journey itself
/// stays on the dashboard and records have their own independent empty state.
class TripListStatus extends StatelessWidget {
  const TripListStatus.library({super.key, required this.onPressed})
    : icon = Icons.luggage_outlined,
      title = '아직 여행이 없어요.',
      description = '첫 여행을 만들고\n준비물을 챙겨보세요.',
      retry = false;

  const TripListStatus.packing({super.key, required this.onPressed})
    : icon = Icons.checklist_rounded,
      title = '아직 준비할\n여행이 없어요.',
      description = '첫 여행을 만들고\n필요한 준비물을 챙겨보세요.',
      retry = false;

  const TripListStatus.assistant({super.key, required this.onPressed})
    : icon = Icons.chat_bubble_outline,
      title = '어떤 여행을\n준비하고 있나요?',
      description = '여행을 만들면 필요한 준비물을\n함께 고민할 수 있어요.',
      retry = false;

  const TripListStatus.failure({
    super.key,
    required this.description,
    required this.onPressed,
  }) : icon = Icons.info_outline_rounded,
       title = '여행을 불러오지\n못했어요.',
       retry = true;

  final IconData icon;
  final String title;
  final String description;
  final bool retry;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final paper = journeySheetColors(theme.colorScheme);
    // Prefer a phrase break only if the full line does not fit at the
    // user's font size. Screen readers always get one continuous sentence.
    Widget copy(String phrase, TextStyle? style) => LayoutBuilder(
      builder: (context, constraints) {
        final line = phrase.replaceAll('\n', ' ');
        final wrap =
            phrase != line &&
            TextPainter.computeWidth(
                  text: TextSpan(text: line, style: style),
                  textDirection: Directionality.of(context),
                  textScaler: MediaQuery.textScalerOf(context),
                  locale: Localizations.maybeLocaleOf(context),
                ) >
                constraints.maxWidth;
        return Text(
          wrap ? phrase : line,
          semanticsLabel: line,
          textAlign: TextAlign.center,
          style: style,
        );
      },
    );

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 432),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: paper.onSurfaceVariant, size: 36),
              const SizedBox(height: 14),
              Semantics(
                header: true,
                liveRegion: retry,
                child: copy(
                  title,
                  theme.textTheme.titleMedium?.copyWith(
                    color: paper.onSurface,
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
                    letterSpacing: -.35,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              copy(
                retry ? description.replaceFirst(' 다시 ', '\n다시 ') : description,
                theme.textTheme.bodyMedium?.copyWith(
                  color: paper.onSurfaceVariant,
                  height: 1.5,
                  letterSpacing: -.2,
                ),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                key: retry
                    ? const Key('retry-trip-list')
                    : const Key('create-trip'),
                onPressed: onPressed,
                icon: Icon(retry ? Icons.refresh_rounded : Icons.add, size: 20),
                label: Text(retry ? '다시 불러오기' : '여행 만들기'),
                style: FilledButton.styleFrom(
                  backgroundColor: paper.surfaceContainer,
                  foregroundColor: paper.primary,
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
