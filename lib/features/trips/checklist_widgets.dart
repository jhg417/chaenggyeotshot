import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../photos/photo_file_store.dart';
import '../photos/photo_models.dart';
import '../analysis/analysis_activity_widgets.dart';
import 'journey_style.dart';
import 'packing_item_menu.dart';
import 'trip_models.dart';

class ChecklistStageSelector extends StatelessWidget {
  const ChecklistStageSelector({
    super.key,
    required this.stage,
    required this.onChanged,
    this.underline = false,
  });

  final bool underline;
  final ChecklistStage stage;
  final ValueChanged<ChecklistStage>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (underline) {
      return Material(
        type: MaterialType.transparency,
        child: Wrap(
          children: [
            for (final option in ChecklistStage.values)
              Semantics(
                selected: stage == option,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: stage == option
                            ? const Color(0xff326b85)
                            : Colors.transparent,
                        width: stage == option ? 2 : 1,
                      ),
                    ),
                  ),
                  child: TextButton(
                    onPressed: onChanged == null
                        ? null
                        : () => onChanged!(option),
                    style: TextButton.styleFrom(
                      foregroundColor: stage == option
                          ? colors.onSurface
                          : colors.onSurfaceVariant,
                      minimumSize: const Size(44, 44),
                      padding: const EdgeInsets.symmetric(
                        vertical: 9,
                        horizontal: 4,
                      ),
                      shape: const RoundedRectangleBorder(),
                    ),
                    child: Text(
                      option == ChecklistStage.departure ? '출발' : '복귀',
                      key: Key(
                        option == ChecklistStage.departure
                            ? 'stage-departure'
                            : 'stage-return',
                      ),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: stage == option
                            ? colors.onSurface
                            : colors.onSurfaceVariant,
                        fontWeight: stage == option
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final half = constraints.maxWidth / 2;
        final stack =
            half < MediaQuery.textScalerOf(context).scale(16) * 4.6 + 36;
        return DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceContainer,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: Wrap(
              children: [
                for (final option in ChecklistStage.values)
                  SizedBox(
                    width: stack ? constraints.maxWidth - 6 : half - 3,
                    child: Semantics(
                      selected: stage == option,
                      child: Material(
                        color: stage == option
                            ? colors.surface
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(11),
                        elevation: stage == option ? 1 : 0,
                        shadowColor: Colors.black26,
                        child: TextButton.icon(
                          onPressed: onChanged == null
                              ? null
                              : () => onChanged!(option),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            foregroundColor: stage == option
                                ? colors.primary
                                : colors.onSurfaceVariant,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 8,
                            ),
                            textStyle: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: stage == option
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                          icon: Icon(
                            option == ChecklistStage.departure
                                ? Icons.flight_takeoff_rounded
                                : Icons.flight_land_rounded,
                            size: 20,
                          ),
                          label: Text(
                            option == ChecklistStage.departure
                                ? '출발 점검'
                                : '복귀 점검',
                            textAlign: TextAlign.center,
                            key: Key(
                              option == ChecklistStage.departure
                                  ? 'stage-departure'
                                  : 'stage-return',
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class ChecklistSummary extends StatelessWidget {
  const ChecklistSummary({
    super.key,
    required this.stage,
    required this.total,
    required this.completed,
    required this.progress,
  });

  final ChecklistStage stage;
  final int total;
  final int completed;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final returning = stage == ChecklistStage.returning;
    final label = returning ? '복귀' : '출발';
    final remaining = total - completed;
    if (total == 0) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '${returning ? "더 회수할 짐" : "더 챙길 짐"} $remaining개',
              semanticsLabel: '남은 준비물 $remaining개',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontSize: 24,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              '$completed / $total 완료',
              key: Key(returning ? 'return-progress' : 'departure-progress'),
              semanticsLabel: '$label 직접 체크 · $completed / $total항목 완료',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: 9),
        LinearProgressIndicator(
          value: progress,
          minHeight: 3,
          borderRadius: BorderRadius.circular(2),
          semanticsLabel: '$label 직접 체크 진행률',
          semanticsValue: '${(progress * 100).round()}%',
          backgroundColor: colors.outlineVariant,
          color: const Color(0xffffc88b),
        ),
      ],
    );
  }
}

class ChecklistFilterChip extends StatelessWidget {
  const ChecklistFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
    this.condensed = false,
  });

  final String label;
  final bool selected;
  final ValueChanged<bool> onSelected;
  final bool condensed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    return Semantics(
      selected: selected,
      child: TextButton(
        onPressed: () => onSelected(!selected),
        style: TextButton.styleFrom(
          foregroundColor: selected
              ? colors.onSurface
              : colors.onSurfaceVariant,
          padding: EdgeInsets.symmetric(horizontal: condensed ? 3 : 6),
          minimumSize: const Size(48, 48),
          shape: const RoundedRectangleBorder(),
        ),
        child: AnimatedContainer(
          duration: condensed && !MediaQuery.disableAnimationsOf(context)
              ? const Duration(milliseconds: 180)
              : Duration.zero,
          decoration: BoxDecoration(
            color: dark && selected
                ? Colors.white.withValues(alpha: .12)
                : null,
            borderRadius: dark ? BorderRadius.circular(9) : null,
            border: dark
                ? null
                : Border(
                    bottom: BorderSide(
                      color: selected ? colors.onSurface : Colors.transparent,
                      width: 2,
                    ),
                  ),
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(
              vertical: 6,
              horizontal: dark ? 8 : 0,
            ),
            child: Text(
              label,
              style: theme.textTheme.labelLarge?.copyWith(
                color: selected ? colors.onSurface : colors.onSurfaceVariant,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ChecklistPhotoAction extends StatelessWidget {
  const ChecklistPhotoAction({
    super.key,
    required this.editKey,
    required this.label,
    required this.photoCount,
    required this.photo,
    required this.files,
    required this.onTap,
    this.subtitle,
    this.actions,
    this.scanning = false,
  });

  final String label;
  final Key editKey;
  final int photoCount;
  final StagePhoto? photo;
  final PhotoFileStore files;
  final VoidCallback? onTap;
  final String? subtitle;
  final Widget? actions;
  final bool scanning;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final representative = photo;
    final edit = InkWell(
      key: editKey,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: SizedBox(
                width: 68,
                height: 56,
                child: representative == null
                    ? ColoredBox(
                        color: colors.surface,
                        child: Icon(
                          Icons.add_a_photo_outlined,
                          size: 23,
                          color: colors.primary,
                        ),
                      )
                    : ChecklistPhotoThumbnail(
                        key: ValueKey((files, representative.id)),
                        photo: representative,
                        files: files,
                        scanning: scanning,
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    subtitle ??
                        (photoCount > 0
                            ? '사진 $photoCount장 · 편집'
                            : '촬영 또는 사진 선택'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right,
              color: onTap == null ? colors.onSurfaceVariant : colors.primary,
            ),
          ],
        ),
      ),
    );
    return Material(
      color: colors.primaryContainer,
      borderRadius: BorderRadius.circular(13),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Loading, retry notices and larger type always get the full width.
          if (actions is FilledButton &&
              constraints.maxWidth >= 340 &&
              MediaQuery.textScalerOf(context).scale(16) <= 17) {
            return Padding(
              padding: const EdgeInsetsDirectional.only(end: 10),
              child: Row(
                children: [
                  Expanded(child: edit),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: constraints.maxWidth * .38,
                    ),
                    child: actions!,
                  ),
                ],
              ),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              edit,
              if (actions != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: actions!,
                ),
            ],
          );
        },
      ),
    );
  }
}

class ChecklistPhotoThumbnail extends StatefulWidget {
  const ChecklistPhotoThumbnail({
    super.key,
    required this.photo,
    required this.files,
    required this.scanning,
  });

  final StagePhoto photo;
  final PhotoFileStore files;
  final bool scanning;

  @override
  State<ChecklistPhotoThumbnail> createState() =>
      _ChecklistPhotoThumbnailState();
}

class _ChecklistPhotoThumbnailState extends State<ChecklistPhotoThumbnail> {
  late final _validated = widget.files.validateStored(widget.photo);

  @override
  Widget build(BuildContext context) {
    final photo = widget.photo;
    final color = Theme.of(context).colorScheme.primary;
    final scale = math.min(
      1.0,
      256 / math.max(photo.info.width, photo.info.height),
    );
    final failure = Icon(
      Icons.broken_image_outlined,
      color: color,
      semanticLabel: '사진 미리보기를 읽지 못했어요',
    );
    return FutureBuilder<void>(
      future: _validated,
      builder: (context, snapshot) {
        if (snapshot.hasError) return failure;
        if (snapshot.connectionState != ConnectionState.done) {
          return Icon(Icons.image_outlined, color: color);
        }
        final image = Image.file(
          widget.files.objectFile(photo.id),
          fit: BoxFit.cover,
          cacheWidth: math.max(1, (photo.info.width * scale).floor()),
          cacheHeight: math.max(1, (photo.info.height * scale).floor()),
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => failure,
        );
        return PhotoScanOverlay(active: widget.scanning, image: image);
      },
    );
  }
}

class ChecklistItemTile extends StatelessWidget {
  const ChecklistItemTile({
    super.key,
    required this.item,
    required this.stage,
    required this.onChanged,
    required this.onEdit,
    required this.onDelete,
    this.onAnalysisKind,
    this.analysisKindLabel = '사진 분석 종류',
    this.onImportanceChanged,
    this.importanceQualifier,
    this.importanceSaving = false,
    this.importanceError,
    this.importanceUnknown = false,
    this.onImportanceRetry,
    this.photoStatus,
    this.onPhotoEvidence,
    this.photoThumbnails = const [],
    this.compact = false,
    this.packing = false,
    this.packingActive = true,
    this.markedPhotoActions = const [],
  });

  final PackingItem item;
  final ChecklistStage stage;
  final ValueChanged<bool>? onChanged;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onAnalysisKind;
  final String analysisKindLabel;
  final ValueChanged<bool>? onImportanceChanged;
  final String? importanceQualifier;
  final bool importanceSaving;
  final String? importanceError;
  final bool importanceUnknown;
  final VoidCallback? onImportanceRetry;
  final String? photoStatus;
  final VoidCallback? onPhotoEvidence;
  final List<Widget> photoThumbnails;
  final bool compact;
  final bool packing;
  final bool packingActive;
  final List<PackingMarkedPhotoAction> markedPhotoActions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final checked = item.isCheckedFor(stage);
    final returning = stage == ChecklistStage.returning;
    final reference = item.isReturnOnly
        ? '복귀 전용'
        : '출발 체크: ${item.departureChecked ? '완료' : '미완료'}';
    final toggle = onChanged == null ? null : () => onChanged!(!checked);
    final importanceSubject =
        '${item.name}${importanceQualifier == null ? '' : ', $importanceQualifier'}';
    final importanceLabel =
        '$importanceSubject 중요 물품 ${item.isImportant ? '해제' : '지정'}';
    final importanceAction =
        onImportanceChanged == null ||
            importanceSaving ||
            importanceError != null ||
            importanceUnknown
        ? null
        : () => onImportanceChanged!(!item.isImportant);
    final importanceProgress = SizedBox.square(
      dimension: 20,
      child: CircularProgressIndicator(
        strokeWidth: 2,
        semanticsLabel: '중요 표시 저장 중',
      ),
    );
    return Material(
      color: theme.brightness == Brightness.dark
          ? Colors.transparent
          : colors.surface,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final stacked =
                  constraints.maxWidth < 320 ||
                  MediaQuery.textScalerOf(context).scale(16) > 23;
              final metadata = theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              );
              final name = Text(
                item.name,
                style:
                    (compact
                            ? theme.textTheme.bodyLarge
                            : theme.textTheme.titleMedium)
                        ?.copyWith(
                          decoration: compact && checked
                              ? TextDecoration.lineThrough
                              : null,
                          color: checked
                              ? colors.onSurfaceVariant
                              : colors.onSurface,
                          fontWeight: checked
                              ? FontWeight.w500
                              : FontWeight.w600,
                        ),
              );
              final showDetails = !compact || packing;
              final inlineQuantity =
                  stacked && showDetails && onPhotoEvidence != null;
              final stageName = returning ? '복귀' : '출발';
              final checkControl = Semantics(
                key: Key('item-toggle-${item.id}'),
                container: true,
                excludeSemantics: true,
                label: '${item.name} $stageName 직접 완료',
                value:
                    '희망 수량 ${item.quantity}개'
                    '${item.memo.isEmpty ? '' : ', ${item.memo}'}'
                    '${importanceQualifier != null && importanceQualifier != item.memo.trim() ? ', $importanceQualifier' : ''}'
                    '${packing && item.isImportant ? ', 중요 물품' : ''}'
                    '${returning ? ', $reference' : ''}',
                checked: checked,
                enabled: onChanged != null,
                onTap: toggle,
                child: SizedBox.square(
                  dimension: 48,
                  child: Checkbox(
                    shape: compact
                        ? RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(5),
                          )
                        : const CircleBorder(),
                    activeColor: compact && !packing
                        ? const Color(0xff326b85)
                        : packing
                        ? colors.primary
                        : null,
                    key: Key('check-${item.id}'),
                    value: checked,
                    onChanged: onChanged == null
                        ? null
                        : (value) => onChanged!(value!),
                  ),
                ),
              );
              // Only the checkbox and name toggle a check. No ancestor of the
              // photo, memo or surrounding whitespace handles that gesture.
              final title = ExcludeSemantics(
                child: InkWell(
                  canRequestFocus: false,
                  onTap: toggle,
                  child: name,
                ),
              );
              final photoLabel = '$importanceSubject $stageName 사진';
              final description = Text(
                photoStatus ?? '사진 근거 보기',
                key: Key('item-evidence-${item.id}'),
                style: metadata,
              );
              final details = Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (packing)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(child: title),
                          TweenAnimationBuilder<double>(
                            tween: Tween(end: item.isImportant ? 1.0 : 0.0),
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 160),
                            curve: Curves.easeOutCubic,
                            child: const Padding(
                              padding: EdgeInsetsDirectional.only(start: 3),
                              child: Icon(
                                Icons.star_rounded,
                                size: 14,
                                color: journeyPreparationAccent,
                              ),
                            ),
                            builder: (_, value, child) => Opacity(
                              key: item.isImportant
                                  ? Key('important-${item.id}')
                                  : null,
                              opacity: value,
                              child: Transform.scale(
                                scale: .7 + .3 * value,
                                child: child,
                              ),
                            ),
                          ),
                        ],
                      )
                    else
                      title,
                    if (showDetails &&
                        (photoStatus != null || onPhotoEvidence != null))
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: onPhotoEvidence == null
                            ? Semantics(
                                key: Key('item-photo-status-${item.id}'),
                                container: true,
                                excludeSemantics: true,
                                label: photoLabel,
                                value: photoStatus,
                                child: description,
                              )
                            : ExcludeSemantics(
                                child: InkWell(
                                  canRequestFocus: false,
                                  onTap: onPhotoEvidence,
                                  child: description,
                                ),
                              ),
                      ),
                    if (inlineQuantity)
                      ExcludeSemantics(
                        child: Text('${item.quantity}개', style: metadata),
                      ),
                    if (returning && (!compact || item.isReturnOnly))
                      ExcludeSemantics(
                        child: Text(
                          reference,
                          style: item.isReturnOnly
                              ? metadata?.copyWith(color: colors.primary)
                              : metadata,
                        ),
                      ),
                    if (importanceQualifier != null)
                      ExcludeSemantics(
                        child: Text(importanceQualifier!, style: metadata),
                      ),
                    if (showDetails &&
                        item.memo.isNotEmpty &&
                        item.memo.trim() != importanceQualifier)
                      ExcludeSemantics(child: Text(item.memo, style: metadata)),
                  ],
                ),
              );
              final quantity = ExcludeSemantics(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * .23,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      '${item.quantity}개',
                      textAlign: TextAlign.end,
                      style: metadata,
                    ),
                  ),
                ),
              );
              final menu = packing
                  ? PackingItemMenu(
                      key: Key('item-menu-${item.id}'),
                      item: item,
                      stage: stage,
                      subject: importanceSubject,
                      active: packingActive,
                      markedPhotos: markedPhotoActions,
                      onEvidence: onPhotoEvidence,
                      onProfile: onAnalysisKind,
                      profileLabel: analysisKindLabel,
                      onImportance: importanceAction,
                      onEdit: onEdit,
                      onDelete: onDelete,
                    )
                  : PopupMenuButton<String>(
                      key: Key('item-menu-${item.id}'),
                      tooltip: '$importanceSubject 물품 메뉴',
                      enabled:
                          (onEdit != null && onDelete != null) ||
                          onPhotoEvidence != null,
                      onSelected: (value) {
                        if (value == 'evidence') {
                          onPhotoEvidence?.call();
                        } else if (value == 'edit') {
                          onEdit?.call();
                        } else if (value == 'delete') {
                          onDelete?.call();
                        } else if (value == 'importance') {
                          importanceAction?.call();
                        } else if (value == 'analysis') {
                          onAnalysisKind?.call();
                        }
                      },
                      child: compact && !packing
                          ? ConstrainedBox(
                              constraints: const BoxConstraints(
                                minWidth: 40,
                                minHeight: 48,
                              ),
                              child: Align(
                                alignment: Alignment.centerRight,
                                widthFactor: 1,
                                child: quantity,
                              ),
                            )
                          : null,
                      itemBuilder: (_) => [
                        if (compact &&
                            !packing &&
                            (photoStatus != null ||
                                returning ||
                                item.memo.isNotEmpty))
                          PopupMenuItem<String>(
                            enabled: false,
                            child: Text(
                              [
                                ?photoStatus,
                                if (returning) reference,
                                if (item.memo.isNotEmpty) item.memo,
                              ].join(' · '),
                            ),
                          ),
                        if (onPhotoEvidence != null)
                          const PopupMenuItem(
                            value: 'evidence',
                            child: Text('사진 근거 보기'),
                          ),
                        PopupMenuItem(
                          value: 'importance',
                          enabled: importanceAction != null,
                          height: 48,
                          child: Text(
                            item.isImportant ? '중요 물품 해제' : '중요 물품 지정',
                            semanticsLabel: importanceLabel,
                          ),
                        ),
                        PopupMenuItem(
                          enabled: onEdit != null,
                          value: 'edit',
                          child: const Text('수정'),
                        ),
                        PopupMenuItem(
                          enabled: onDelete != null,
                          value: 'delete',
                          child: const Text('삭제'),
                        ),
                        if (onAnalysisKind != null)
                          PopupMenuItem(
                            value: 'analysis',
                            child: Text(analysisKindLabel),
                          ),
                      ],
                    );
              final actions = Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!packing && item.isImportant)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      child: Semantics(
                        key: Key('important-${item.id}'),
                        label: '$importanceSubject 중요 물품',
                        child: ExcludeSemantics(
                          child: Icon(
                            Icons.star_rounded,
                            size: 18,
                            color: colors.primary,
                          ),
                        ),
                      ),
                    ),
                  if (compact && !packing)
                    menu
                  else
                    SizedBox(width: 48, height: 48, child: menu),
                ],
              );
              final inlinePhoto = !stacked && photoThumbnails.length == 1;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: compact ? 0 : 2,
                        ),
                        child: checkControl,
                      ),
                      Expanded(child: details),
                      if (!inlineQuantity && showDetails) quantity,
                      if (onPhotoEvidence != null)
                        Semantics(
                          key: Key('item-photo-status-${item.id}'),
                          container: true,
                          excludeSemantics: true,
                          button: true,
                          label: '$photoLabel 근거 보기',
                          value: photoStatus,
                          onTap: onPhotoEvidence,
                          child: IconButton(
                            key: Key('item-photo-open-${item.id}'),
                            tooltip: '$photoLabel 근거 보기',
                            onPressed: onPhotoEvidence,
                            icon: Icon(
                              Icons.photo_outlined,
                              color: colors.primary,
                              size: 20,
                            ),
                          ),
                        ),
                      if (!showDetails) actions,
                      if (inlinePhoto) photoThumbnails.single,
                      if (showDetails) actions,
                    ],
                  ),
                  if (!inlinePhoto && photoThumbnails.isNotEmpty)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        start: 48,
                        bottom: 2,
                      ),
                      child: Wrap(
                        spacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: photoThumbnails,
                      ),
                    ),
                ],
              );
            },
          ),
          if (importanceSaving)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Semantics(
                liveRegion: true,
                child: Row(
                  children: [
                    importanceProgress,
                    const SizedBox(width: 8),
                    const Expanded(child: Text('중요 표시 저장 중')),
                  ],
                ),
              ),
            ),
          if (importanceError != null)
            Padding(
              key: Key('important-error-${item.id}'),
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      importanceError!,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.error,
                      ),
                    ),
                  ),
                  TextButton(
                    key: Key('important-retry-${item.id}'),
                    onPressed: onImportanceRetry,
                    child: Text(importanceUnknown ? '저장 결과 확인' : '다시 저장'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
