import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../photos/photo_file_store.dart';
import '../photos/photo_widgets.dart';
import '../photos/photo_zoom_viewer.dart';
import '../trips/trip_models.dart';
import 'item_photo_marks.dart';

class ItemPhotoReview extends StatefulWidget {
  const ItemPhotoReview({
    super.key,
    required this.album,
    required this.initialId,
    required this.files,
    required this.onCheck,
    required this.canCheck,
    this.saveError,
    this.imageAnchor,
  });
  final MarkedItemPhoto album;
  final int initialId;
  final PhotoFileStore files;
  final Future<bool> Function(int id, bool checked) onCheck;
  final bool canCheck;
  final String? saveError;
  final GlobalKey? imageAnchor;

  @override
  State<ItemPhotoReview> createState() => _ItemPhotoReviewState();
}

class _ItemPhotoReviewState extends State<ItemPhotoReview> {
  late int selectedId = widget.initialId;
  late Future<void> validation = widget.files.validateStored(
    widget.album.photo,
  );
  bool saving = false;
  bool showOtherMarks = false;
  String? failure;
  late final image = ResizeImage(
    FileImage(widget.files.objectFile(widget.album.photo.id)),
    width: 2048,
    height: 2048,
    policy: ResizeImagePolicy.fit,
  );
  void select(int id) {
    if (!saving) {
      setState(() {
        selectedId = id;
        failure = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: const Color(0xff56626a),
          brightness: Brightness.dark,
        ).copyWith(
          surface: const Color(0xff202426),
          primary: Colors.white,
          onPrimary: const Color(0xff24292c),
          onSurface: const Color(0xfff3f5f5),
          onSurfaceVariant: const Color(0xffc3cacc),
        );
    final dark = ThemeData(useMaterial3: true, colorScheme: scheme);
    return Theme(
      data: dark,
      child: Builder(builder: _buildReview),
    );
  }

  Widget _buildReview(BuildContext context) {
    final album = widget.album;
    final selected = album.marks[selectedId] ?? album.marks.values.first;
    final checked = selected.item.isCheckedFor(album.photo.stage);
    final returning = album.photo.stage == ChecklistStage.returning;
    final theme = Theme.of(context);
    Widget readFailure(Object error) => Center(
      child: SingleChildScrollView(
        child: PhotoReadFailure(
          number: album.number,
          error: error,
          onRetry: () {
            setState(() {
              validation = () async {
                await widget.files.validateStored(album.photo);
                await image.evict();
              }();
            });
          },
        ),
      ),
    );
    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      appBar: AppBar(
        leading: BackButton(onPressed: () => Navigator.of(context).pop()),
        centerTitle: true,
        backgroundColor: theme.colorScheme.surface,
        titleTextStyle: theme.textTheme.titleMedium,
        title: Text('${returning ? '복귀' : '출발'} 사진 ${album.number}'),
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) => ListView(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      selected.previous ? '선택한 물품 · 이전 분석' : '선택한 물품',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      '${selected.name} · ${selected.item.quantity}개',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: math.min(
                  constraints.maxHeight * .56,
                  constraints.maxWidth *
                          album.photo.info.height /
                          album.photo.info.width +
                      48,
                ),
                child: FutureBuilder<void>(
                  future: validation,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) return readFailure(snapshot.error!);
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Center(
                        child: CircularProgressIndicator(
                          semanticsLabel: '사진 불러오는 중',
                        ),
                      );
                    }
                    return PhotoZoomViewer(
                      compactControls: true,
                      child: Image(
                        key: widget.imageAnchor,
                        image: image,
                        width: double.infinity,
                        height: double.infinity,
                        fit: BoxFit.contain,
                        semanticLabel: '분석 당시 사진 ${album.number}',
                        errorBuilder: (_, error, _) => readFailure(error),
                        frameBuilder: (context, child, frame, synchronous) =>
                            frame == null && !synchronous
                            ? child
                            : _LabelledPhoto(
                                album: album,
                                selected: selected.item.id,
                                showOtherMarks: showOtherMarks,
                                onSelect: select,
                                child: child,
                              ),
                      ),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '사진 속 물품 · ${album.marks.length}',
                      style: theme.textTheme.labelMedium,
                    ),
                    const SizedBox(height: 6),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final mark in album.marks.values)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 6),
                              child: Semantics(
                                key: ValueKey(
                                  'item-photo-choice-${mark.item.id}',
                                ),
                                selected: mark.item.id == selected.item.id,
                                child: ItemPhotoCrop(
                                  photo: album.photo,
                                  number: album.number,
                                  name: mark.name,
                                  box: mark.box,
                                  color: mark.item.id == selected.item.id
                                      ? mark.color
                                      : Colors.transparent,
                                  image: image,
                                  validation: validation,
                                  onTap: saving
                                      ? null
                                      : () => select(mark.item.id),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (album.marks.values.any(
                      (mark) =>
                          mark.item.id != selected.item.id && mark.box != null,
                    ))
                      SwitchListTile(
                        title: const Text('다른 물품 표시'),
                        contentPadding: EdgeInsets.zero,
                        value: showOtherMarks,
                        onChanged: (value) =>
                            setState(() => showOtherMarks = value),
                      ),
                    const Divider(),
                    Row(
                      children: [
                        if (selected.box != null) ...[
                          ClipRRect(
                            borderRadius: BorderRadius.circular(9),
                            child: ItemPhotoRegion(
                              key: const Key('selected-photo-region'),
                              side: 76,
                              photo: album.photo,
                              box: selected.box,
                              image: image,
                              validation: validation,
                            ),
                          ),
                          const SizedBox(width: 12),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                selected.previous ? '이전 사진 판정' : '사진 판정',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                              Text(
                                '사진에서 확인',
                                style: theme.textTheme.titleMedium,
                              ),
                              if (selected.box == null)
                                const Text('이 물품의 위치 정보가 없는 사진이에요.'),
                              if (selected.reason.isNotEmpty)
                                Text(selected.reason),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        key: const Key('photo-direct-check'),
                        onPressed: !widget.canCheck || saving
                            ? null
                            : () async {
                                setState(() {
                                  saving = true;
                                  failure = null;
                                });
                                final ok = await widget.onCheck(
                                  selected.item.id,
                                  !checked,
                                );
                                if (mounted) {
                                  setState(() {
                                    saving = false;
                                    if (!ok) {
                                      failure =
                                          widget.saveError ??
                                          '체크를 저장하지 못했어요. 다시 시도해주세요.';
                                    }
                                  });
                                }
                              },
                        icon: Icon(
                          checked
                              ? Icons.check_circle
                              : Icons.radio_button_unchecked,
                        ),
                        label: Text(
                          '${returning ? '복귀' : '출발'} 직접 체크${checked ? ' 해제' : '하기'}',
                        ),
                      ),
                    ),
                    if (failure != null)
                      Text(
                        failure!,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('점검 목록으로'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LabelledPhoto extends StatelessWidget {
  const _LabelledPhoto({
    required this.album,
    required this.selected,
    required this.showOtherMarks,
    required this.onSelect,
    required this.child,
  });
  final MarkedItemPhoto album;
  final int selected;
  final bool showOtherMarks;
  final ValueChanged<int> onSelect;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final viewport = Offset.zero & constraints.biggest,
          info = album.photo.info;
      final photo = Alignment.center.inscribe(
        applyBoxFit(
          BoxFit.contain,
          Size(info.width.toDouble(), info.height.toDouble()),
          viewport.size,
        ).destination,
        viewport,
      );
      final marks = [
        if (showOtherMarks)
          ...album.marks.values.where((m) => m.item.id != selected),
        ?album.marks[selected],
      ];
      final labels = <Rect>[], boxes = <Widget>[], tags = <Widget>[];
      for (final m in marks) {
        final b = m.box, id = m.item.id, active = id == selected;
        if (b == null) continue;
        final rect = Rect.fromLTRB(
          photo.left + photo.width * b.left / 1000,
          photo.top + photo.height * b.top / 1000,
          photo.left + photo.width * b.right / 1000,
          photo.top + photo.height * b.bottom / 1000,
        );
        boxes.add(
          Positioned.fromRect(
            rect: rect,
            child: GestureDetector(
              key: ValueKey('photo-box-$id'),
              excludeFromSemantics: true,
              behavior: HitTestBehavior.opaque,
              onTap: () => onSelect(id),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white, width: 1),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: .16),
                      blurRadius: 2,
                      blurStyle: BlurStyle.outer,
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.all(1),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: m.color,
                        width: active ? 3 : 1.5,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final style = TextStyle(
          fontSize: 12,
          fontWeight: active ? FontWeight.w800 : FontWeight.w600,
          color: Colors.white,
        );
        final painter = TextPainter(
          text: TextSpan(text: m.name, style: style),
          maxLines: 1,
          ellipsis: '…',
          textScaler: MediaQuery.textScalerOf(context),
          textDirection: Directionality.of(context),
        )..layout(maxWidth: math.max(1, photo.width - 14));
        final w = math.min(photo.width, painter.width + 14),
            h = math.min(photo.height, painter.height + 5);
        painter.dispose();
        Rect position(double x, double y) => Rect.fromLTWH(
          x.clamp(photo.left, math.max(photo.left, photo.right - w)),
          y.clamp(photo.top, math.max(photo.top, photo.bottom - h)),
          w,
          h,
        );
        final choices = [
          position(rect.left, rect.top - h),
          position(rect.left, rect.bottom),
          position(rect.right - w, rect.top),
          position(rect.left, rect.top),
        ];
        final tag = choices.firstWhere(
          (r) => !labels.any((other) => other.overlaps(r)),
          orElse: () => choices.first,
        );
        labels.add(tag);
        tags.add(
          Positioned.fromRect(
            rect: tag,
            child: GestureDetector(
              excludeFromSemantics: true,
              onTap: () => onSelect(id),
              child: ColoredBox(
                color: m.color,
                child: Center(
                  child: Text(
                    m.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
                ),
              ),
            ),
          ),
        );
      }
      return Stack(fit: StackFit.expand, children: [child, ...boxes, ...tags]);
    },
  );
}

/// Moves the original thumbnail crop into the contained photo without changing
/// the selected item, viewer zoom, or either checklist.
class ItemPhotoTransition extends StatelessWidget {
  const ItemPhotoTransition({
    super.key,
    required this.animation,
    required this.thumbnail,
    required this.imageAnchor,
    required this.photo,
    required this.itemId,
    required this.isCurrent,
    required this.files,
    required this.child,
  });
  final Animation<double> animation;
  final BuildContext thumbnail;
  final GlobalKey imageAnchor;
  final MarkedItemPhoto photo;
  final int itemId;
  final bool Function() isCurrent;
  final PhotoFileStore files;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        FadeTransition(
          opacity: reduced ? kAlwaysCompleteAnimation : animation,
          child: child,
        ),
        if (!reduced && !animation.isCompleted) ?_movingPhoto(context),
      ],
    );
  }

  Widget? _movingPhoto(BuildContext context) {
    final imageContext = imageAnchor.currentContext;
    if (!thumbnail.mounted || imageContext == null || !isCurrent()) return null;
    final origin = thumbnail.findRenderObject(),
        target = imageContext.findRenderObject();
    final overlay = Overlay.of(context).context.findRenderObject();
    if (origin is! RenderBox ||
        target is! RenderBox ||
        overlay is! RenderBox ||
        !origin.attached ||
        !target.attached ||
        !origin.hasSize ||
        !target.hasSize) {
      return null;
    }
    // A zoomed image has a different paint size from its layout size.
    Rect bounds(RenderBox box) => MatrixUtils.transformRect(
      box.getTransformTo(overlay),
      Offset.zero & box.size,
    );
    final start = bounds(origin),
        viewport = bounds(target),
        info = photo.photo.info;
    if (!start.isFinite ||
        start.isEmpty ||
        !viewport.isFinite ||
        viewport.isEmpty) {
      return null;
    }
    final end = Alignment.center.inscribe(
      applyBoxFit(
        BoxFit.contain,
        Size(info.width.toDouble(), info.height.toDouble()),
        viewport.size,
      ).destination,
      viewport,
    );
    final t = Curves.easeOutCubic.transform(animation.value);
    final frame = Rect.lerp(start, end, t)!;
    final crop = itemPhotoCropRect(
      photo.photo,
      photo.marks[itemId]?.box,
      start.width,
    );
    final image = Rect.lerp(crop, Offset.zero & end.size, t)!;
    return Positioned.fromRect(
      rect: frame,
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: Opacity(
            opacity: (1 - t).clamp(0, .15) / .15,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(9 * (1 - t)),
              child: Stack(
                children: [
                  Positioned.fromRect(
                    rect: image,
                    child: Image(
                      image: ResizeImage(
                        FileImage(files.objectFile(photo.photo.id)),
                        width: 512,
                        height: 512,
                        policy: ResizeImagePolicy.fit,
                      ),
                      fit: BoxFit.fill,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
