import 'package:flutter/material.dart';

import '../open_items/open_preparation_layout.dart';
import 'journey_route_painter.dart';
import 'journey_style.dart';

class ReturnFlowHeading extends StatelessWidget {
  const ReturnFlowHeading(this.title, this.description, {super.key});

  final String title, description;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(height: 5),
        Text(
          description,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class ReturnFlowNote extends StatelessWidget {
  const ReturnFlowNote({
    super.key,
    required this.icon,
    this.title,
    required this.description,
    this.emphasized = false,
  });

  final IconData icon;
  final String? title;
  final String description;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: muted, size: emphasized ? 24 : 20),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (title case final title?) ...[
                Text(
                  title,
                  style:
                      (emphasized
                              ? theme.textTheme.titleMedium
                              : theme.textTheme.titleSmall)
                          ?.copyWith(fontWeight: FontWeight.w700),
                ),
                SizedBox(height: emphasized ? 4 : 2),
              ],
              Text(
                description,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: emphasized ? theme.colorScheme.onSurface : muted,
                  height: emphasized ? 1.45 : null,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class ReturnFlowActions extends StatelessWidget {
  const ReturnFlowActions({
    super.key,
    this.cancelKey,
    this.primaryKey,
    this.cancelLabel = '취소',
    required this.primaryLabel,
    required this.onCancel,
    required this.onContinue,
  });

  final Key? cancelKey, primaryKey;
  final String cancelLabel, primaryLabel;
  final VoidCallback? onCancel, onContinue;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final cancel = TextButton(
      key: cancelKey,
      onPressed: onCancel,
      style: TextButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        backgroundColor: colors.surfaceContainer,
        foregroundColor: colors.onSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: Text(cancelLabel, textAlign: TextAlign.center),
    );
    final primary = FilledButton(
      key: primaryKey,
      style: openPreparationButtonStyle(),
      onPressed: onContinue,
      child: Text(primaryLabel, textAlign: TextAlign.center),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context);
        final narrow = constraints.maxWidth < scale.scale(14) * 15;
        return narrow
            ? Column(children: [cancel, const SizedBox(height: 8), primary])
            : Row(
                children: [
                  Expanded(child: cancel),
                  const SizedBox(width: 8),
                  Expanded(flex: 2, child: primary),
                ],
              );
      },
    );
  }
}

class ReturnFlowCategory extends StatelessWidget {
  const ReturnFlowCategory(this.name, this.summary, {super.key});

  final String name, summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 4),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                name,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            summary,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class ReturnGuideRouteGraphic extends StatelessWidget {
  const ReturnGuideRouteGraphic({super.key});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Row(
      children: [
        const Icon(Icons.luggage_outlined, size: 34, color: journeyCardInk),
        const SizedBox(width: 10),
        const Expanded(
          child: SizedBox(
            height: 74,
            child: CustomPaint(painter: JourneyRoutePainter.returnGuide()),
          ),
        ),
        const SizedBox(width: 10),
        const Icon(
          Icons.home_outlined,
          size: 34,
          color: journeyPreparationAccent,
        ),
      ],
    ),
  );
}
