import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../widgets/review_page_layout.dart';
import '../trips/journey_style.dart';
import '../trips/trip_models.dart';

Future<T?> pushOpenPreparation<T>(
  BuildContext context,
  Widget page, {
  ValueChanged<bool>? onPushing,
}) async {
  final theme = Theme.of(context);
  final colors = journeySheetColors(theme.colorScheme);
  final navigator = Navigator.of(context);
  final reduced = MediaQuery.disableAnimationsOf(context);
  final route = PageRouteBuilder<T>(
    transitionDuration: reduced
        ? Duration.zero
        : const Duration(milliseconds: 240),
    reverseTransitionDuration: reduced
        ? Duration.zero
        : const Duration(milliseconds: 190),
    pageBuilder: (_, _, _) => Theme(
      data: theme.copyWith(
        colorScheme: colors,
        textTheme: theme.textTheme.apply(
          bodyColor: colors.onSurface,
          displayColor: colors.onSurface,
        ),
        dividerTheme: theme.dividerTheme.copyWith(color: colors.outlineVariant),
        checkboxTheme: theme.checkboxTheme.copyWith(
          side: WidgetStateBorderSide.resolveWith(
            (states) => BorderSide(
              color: states.contains(WidgetState.disabled)
                  ? colors.onSurface.withValues(alpha: .38)
                  : colors.onSurfaceVariant,
              width: 2,
            ),
          ),
        ),
      ),
      child: Scaffold(backgroundColor: Colors.white, body: page),
    ),
    transitionsBuilder: (_, animation, _, child) => reduced
        ? child
        : FadeTransition(
            opacity: animation.drive(CurveTween(curve: Curves.easeOutCubic)),
            child: child,
          ),
  );
  final Future<T?> result;
  onPushing?.call(true);
  try {
    result = navigator.push(route);
  } finally {
    onPushing?.call(false);
  }
  final value = await result;
  await route.completed;
  return value;
}

class OpenPreparationLayout extends StatelessWidget {
  const OpenPreparationLayout({
    super.key,
    required this.title,
    required this.tripName,
    required this.stage,
    required this.onBack,
    required this.body,
    required this.actions,
    required this.scrollKey,
    this.backTooltip,
    this.forceScroll = false,
  });

  final String title, tripName;
  final ChecklistStage stage;
  final VoidCallback? onBack;
  final Widget body, actions;
  final Key scrollKey;
  final String? backTooltip;
  final bool forceScroll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final stageLabel = stage == ChecklistStage.departure ? '출발 점검' : '복귀 점검';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light,
          child: Material(
            color: colors.primary,
            child: SafeArea(
              bottom: false,
              minimum: const EdgeInsets.only(left: 4, right: 16),
              child: Row(
                children: [
                  IconButton(
                    tooltip:
                        backTooltip ??
                        MaterialLocalizations.of(context).backButtonTooltip,
                    color: colors.onPrimary,
                    onPressed: onBack,
                    icon: const BackButtonIcon(),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              title,
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: colors.onPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text(
                            [
                              if (tripName.isNotEmpty) tripName,
                              stageLabel,
                            ].join(' · '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onPrimary.withValues(alpha: .83),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: SafeArea(
            top: false,
            child: ReviewPageLayout(
              header: const SizedBox.shrink(),
              scrollKey: scrollKey,
              forceScroll: forceScroll,
              body: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                child: body,
              ),
              actions: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                child: actions,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

ButtonStyle openPreparationButtonStyle() => FilledButton.styleFrom(
  minimumSize: const Size.fromHeight(48),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
);
