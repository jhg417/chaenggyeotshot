part of 'bundle_widgets.dart';

const _editorPhotoLimit = 3;

class _BundleEditorGallery extends StatefulWidget {
  const _BundleEditorGallery({
    required this.coordinator,
    required this.draft,
    required this.enabled,
    required this.onEdit,
    required this.addActions,
    this.onPreviewChanged,
  });

  final BundleCoordinator coordinator;
  final PendingPhotoSetRequest draft;
  final bool enabled;
  final Future<void> Function(Future<void>) onEdit;
  final Widget addActions;
  final ValueChanged<bool>? onPreviewChanged;

  @override
  State<_BundleEditorGallery> createState() => _BundleEditorGalleryState();
}

class _BundleEditorGalleryState extends State<_BundleEditorGallery> {
  final _tileIdentities = <String, String>{};
  final _managePanel = GlobalKey();
  String? _managedPhotoId;
  ({StagePhoto photo, int number, int total})? _closingControls;

  @override
  void didUpdateWidget(_BundleEditorGallery oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.draft.photos;
    final after = widget.draft.photos;
    final remaining = {for (final photo in after) photo.id};
    if (oldWidget.coordinator != widget.coordinator ||
        oldWidget.draft.editKey != widget.draft.editKey) {
      _tileIdentities.clear();
      _managedPhotoId = null;
      _closingControls = null;
    } else if (before.length == after.length) {
      final previous = {for (final photo in before) photo.id};
      for (final (index, photo) in after.indexed) {
        final oldId = before[index].id;
        // Keep the old image in the same slot during a replacement. Photo
        // actions always use the actual photo ID, never this visual key.
        if (!previous.contains(photo.id) && !remaining.contains(oldId)) {
          _tileIdentities[photo.id] = _tileIdentities.remove(oldId) ?? oldId;
          if (_managedPhotoId == oldId) _managedPhotoId = photo.id;
        }
      }
    }
    _tileIdentities.removeWhere((id, _) => !remaining.contains(id));
    if (_managedPhotoId != null && !remaining.contains(_managedPhotoId)) {
      _rememberManagedPhoto(before);
      _managedPhotoId = null;
    }
  }

  void _rememberManagedPhoto(List<StagePhoto> photos) {
    final index = photos.indexWhere((photo) => photo.id == _managedPhotoId);
    if (index < 0) return;
    // Keep the outgoing title and controls attached to the same photo while
    // the gallery switches back to the add actions.
    _closingControls = (
      photo: photos[index],
      number: index + 1,
      total: photos.length,
    );
  }

  void _closeManagement() {
    setState(() {
      _rememberManagedPhoto(widget.draft.photos);
      _managedPhotoId = null;
    });
  }

  void _selectPhoto(String id) {
    if (!widget.enabled || ModalRoute.of(context)?.isCurrent != true) return;
    if (_managedPhotoId == id) {
      _closeManagement();
      return;
    }
    final wasClosed = _managedPhotoId == null;
    setState(() => _managedPhotoId = id);
    if (wasClosed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_managedPhotoId == id) _revealControls();
      });
    }
  }

  void _revealControls() {
    if (_managedPhotoId == null) return;
    if (_managePanel.currentContext case final panel?) {
      Scrollable.ensureVisible(
        panel,
        alignment: 1,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: MediaQuery.disableAnimationsOf(panel)
            ? Duration.zero
            : const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _editPhoto(
    String id,
    int generation,
    _EditorPhotoAction action,
  ) async {
    final coordinator = widget.coordinator;
    final draft = coordinator.draft;
    if (!widget.enabled ||
        coordinator.busy ||
        !coordinator.current(generation) ||
        ModalRoute.of(context)?.isCurrent != true ||
        _managedPhotoId != id ||
        draft == null ||
        draft.editKey != widget.draft.editKey) {
      return;
    }
    final index = draft.photos.indexWhere((photo) => photo.id == id);
    if (index < 0) return;
    await widget.onEdit(switch (action) {
      _EditorPhotoAction.replace => coordinator.pick(
        PhotoSource.gallery,
        replaceIndex: index,
      ),
      _EditorPhotoAction.earlier => coordinator.move(index, -1),
      _EditorPhotoAction.later => coordinator.move(index, 1),
      _EditorPhotoAction.remove => coordinator.remove(index),
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final text = MediaQuery.textScalerOf(context);
      final columns = size.maxWidth < 276 || text.scale(14) >= 19.6 ? 2 : 3;
      const spacing = 10.0;
      final width = (size.maxWidth - (columns - 1) * spacing) / columns;
      final imageHeight = width * 1.25;
      final captionHeight = math.max(48.0, text.scale(14) * 1.4 + 8);
      final tileHeight = imageHeight + captionHeight;
      final rows = (_editorPhotoLimit / columns).ceil();
      final duration = MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 230);
      double left(int index) => index % columns * (width + spacing);
      double top(int index) => index ~/ columns * (tileHeight + spacing);
      final photos = widget.draft.photos;
      final generation = widget.coordinator.contextGeneration;
      final selected = photos.indexWhere(
        (photo) => photo.id == _managedPhotoId,
      );
      final controls = photos.isEmpty
          ? null
          : selected >= 0
          ? (
              photo: photos[selected],
              number: selected + 1,
              total: photos.length,
            )
          : _closingControls ??
                (photo: photos.first, number: 1, total: photos.length);
      final grid = SizedBox(
        height: rows * tileHeight + (rows - 1) * spacing,
        child: Stack(
          children: [
            for (var slot = 0; slot < _editorPhotoLimit; slot++)
              PositionedDirectional(
                start: left(slot),
                top: top(slot),
                width: width,
                height: tileHeight,
                child: IgnorePointer(
                  ignoring: !widget.enabled || slot != photos.length,
                  child: AnimatedOpacity(
                    duration: duration,
                    opacity: slot < photos.length ? 0 : 1,
                    child: ExcludeSemantics(
                      excluding: slot < photos.length,
                      child: Column(
                        children: [
                          SizedBox(
                            height: imageHeight,
                            width: width,
                            child: Material(
                              color: Theme.of(context)
                                  .colorScheme
                                  .surfaceContainer,
                              borderRadius: BorderRadius.circular(12),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: widget.enabled && slot == photos.length
                                    ? () => widget.onEdit(
                                        widget.coordinator.pick(
                                          PhotoSource.gallery,
                                        ),
                                      )
                                    : null,
                                child: _EditorPhotoPlaceholder(
                                  icon: Icons.add,
                                  label: slot == photos.length
                                      ? '사진 선택으로 추가'
                                      : '사진 ${slot + 1} 빈 슬롯',
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            for (final (slot, photo) in photos.indexed)
              AnimatedPositionedDirectional(
                key: ValueKey(_tileIdentities[photo.id] ?? photo.id),
                start: left(slot),
                top: top(slot),
                width: width,
                height: tileHeight,
                curve: Curves.easeOutCubic,
                duration: duration,
                child: _EditorPhotoTile(
                  coordinator: widget.coordinator,
                  editKey: widget.draft.editKey,
                  photo: photo,
                  number: slot + 1,
                  enabled: widget.enabled,
                  selected: photo.id == _managedPhotoId,
                  imageHeight: imageHeight,
                  onManage: () => _selectPhoto(photo.id),
                  onPreviewChanged: widget.onPreviewChanged,
                ),
              ),
          ],
        ),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          grid,
          const SizedBox(height: 10),
          if (controls == null)
            widget.addActions
          else
            AnimatedCrossFade(
              duration: duration,
              firstCurve: const Interval(0, .48),
              secondCurve: const Interval(.52, 1),
              alignment: Alignment.center,
              crossFadeState: selected < 0
                  ? CrossFadeState.showFirst
                  : CrossFadeState.showSecond,
              // Both controls take part in layout so the next content starts
              // at the same height in either mode, including large text.
              layoutBuilder: (top, topKey, bottom, bottomKey) => Stack(
                alignment: Alignment.center,
                fit: StackFit.passthrough,
                children: [
                  KeyedSubtree(key: bottomKey, child: bottom),
                  KeyedSubtree(key: topKey, child: top),
                ],
              ),
              firstChild: widget.addActions,
              secondChild: _EditorPhotoControls(
                headerKey: _managePanel,
                photo: controls.photo,
                number: controls.number,
                total: controls.total,
                enabled: widget.enabled,
                onClose: _closeManagement,
                onAction: (action) =>
                    _editPhoto(controls.photo.id, generation, action),
              ),
            ),
        ],
      );
    },
  );
}

enum _EditorPhotoAction { replace, earlier, later, remove }

class _EditorPhotoTile extends StatefulWidget {
  const _EditorPhotoTile({
    required this.coordinator,
    required this.editKey,
    required this.photo,
    required this.number,
    required this.enabled,
    required this.selected,
    required this.imageHeight,
    required this.onManage,
    this.onPreviewChanged,
  });

  final BundleCoordinator coordinator;
  final String editKey;
  final StagePhoto photo;
  final int number;
  final bool enabled;
  final bool selected;
  final double imageHeight;
  final VoidCallback onManage;
  final ValueChanged<bool>? onPreviewChanged;

  @override
  State<_EditorPhotoTile> createState() => _EditorPhotoTileState();
}

class _EditorPhotoTileState extends State<_EditorPhotoTile> {
  final _previewAnchor = GlobalKey();
  late Future<ImageProvider> _read = _load(widget.photo);

  ImageProvider _provider(StagePhoto photo) {
    final size = _decodeSize(photo.info, 512);
    return ResizeImage.resizeIfNeeded(
      size.width,
      size.height,
      FileImage(widget.coordinator.photos.files.objectFile(photo.id)),
    );
  }

  Future<ImageProvider> _load(StagePhoto photo) async {
    await widget.coordinator.photos.files.validateStored(photo);
    final image = _provider(photo);
    if (!mounted || widget.photo.id != photo.id) return image;
    Object? failure;
    await precacheImage(image, context, onError: (error, _) => failure = error);
    if (failure != null) throw failure!;
    return image;
  }

  @override
  void didUpdateWidget(_EditorPhotoTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photo.id != widget.photo.id) {
      _read = _load(widget.photo)..ignore();
    }
  }

  Future<void> _retry() async {
    final photo = widget.photo;
    await _provider(photo).evict();
    if (mounted && photo.id == widget.photo.id) {
      setState(() => _read = _load(photo)..ignore());
    }
  }

  int _currentIndex(String id, String editKey, int generation) {
    final coordinator = widget.coordinator;
    final draft = coordinator.draft;
    if (!mounted ||
        !coordinator.current(generation) ||
        draft?.editKey != editKey) {
      return -1;
    }
    return draft!.photos.indexWhere((photo) => photo.id == id);
  }

  Future<void> _openPhoto() async {
    final photo = widget.photo;
    final generation = widget.coordinator.contextGeneration;
    final editKey = widget.editKey;
    bool isCurrent() => _currentIndex(photo.id, editKey, generation) >= 0;
    if (!widget.enabled ||
        !isCurrent() ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final onPreviewChanged = widget.onPreviewChanged;
    onPreviewChanged?.call(true);
    try {
      await showStagePhotoZoom(
        context,
        widget.coordinator.photos.files,
        photo,
        widget.number,
        isCurrent: isCurrent,
        thumbnail: _previewAnchor.currentContext,
      );
    } finally {
      onPreviewChanged?.call(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 200);
    return Column(
      children: [
        SizedBox(
          key: Key('editor-photo-choice-${widget.number}'),
          height: widget.imageHeight,
          width: double.infinity,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Material(
                key: _previewAnchor,
                color: colors.surfaceContainer,
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: FutureBuilder<ImageProvider>(
                  future: _read,
                  builder: (context, snapshot) {
                    final pending =
                        snapshot.connectionState != ConnectionState.done;
                    final image = snapshot.data;
                    if (snapshot.hasError && !pending) {
                      return InkWell(
                        onTap: widget.enabled ? _retry : null,
                        child: _EditorPhotoPlaceholder(
                          icon: Icons.broken_image_outlined,
                          label: '사진 ${widget.number} 다시 읽기',
                          caption: '다시 읽기',
                        ),
                      );
                    }
                    return Semantics(
                      label: '사진 ${widget.number} 크게 보기',
                      value: pending ? '읽는 중' : null,
                      button: true,
                      child: InkWell(
                        onTap: widget.enabled && (!pending || image == null)
                            ? _openPhoto
                            : null,
                        child: AnimatedSwitcher(
                          duration: duration,
                          layoutBuilder: (current, previous) => Stack(
                            fit: StackFit.expand,
                            children: [...previous, ?current],
                          ),
                          child: image == null
                              ? _EditorPhotoPlaceholder(
                                  icon: Icons.image_outlined,
                                  label: '사진 ${widget.number} 불러오는 중',
                                )
                              : Image(
                                  key: ValueKey(image),
                                  image: image,
                                  fit: BoxFit.contain,
                                  excludeFromSemantics: true,
                                  errorBuilder: (_, _, _) =>
                                      _EditorPhotoPlaceholder(
                                        icon: Icons.broken_image_outlined,
                                        label: '사진 ${widget.number} 읽기 오류',
                                      ),
                                ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              IgnorePointer(
                child: AnimatedContainer(
                  key: Key('editor-photo-outline-${widget.number}'),
                  duration: duration,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: widget.selected
                          ? colors.onSurface
                          : Colors.transparent,
                      width: 1.5,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                '사진 ${widget.number}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Semantics(
              selected: widget.selected,
              child: IconButton(
                key: Key('photo-actions-${widget.number}'),
                style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
                tooltip: '사진 ${widget.number} 관리',
                onPressed: widget.enabled ? widget.onManage : null,
                icon: AnimatedContainer(
                  duration: duration,
                  width: 30,
                  height: 28,
                  decoration: BoxDecoration(
                    color: widget.selected
                        ? colors.onSurface.withValues(alpha: .09)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  alignment: Alignment.center,
                  child: const Icon(Icons.more_horiz, size: 20),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _EditorPhotoControls extends StatelessWidget {
  const _EditorPhotoControls({
    required this.headerKey,
    required this.photo,
    required this.number,
    required this.total,
    required this.enabled,
    required this.onClose,
    required this.onAction,
  });

  final Key headerKey;
  final StagePhoto photo;
  final int number;
  final int total;
  final bool enabled;
  final VoidCallback onClose;
  final ValueChanged<_EditorPhotoAction> onAction;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final type = Theme.of(context).textTheme;
    const actionLabelSize = 13.0;
    final actionLabelStyle = (type.labelLarge ?? const TextStyle()).copyWith(
      fontSize: actionLabelSize,
      fontWeight: FontWeight.w600,
    );
    final disabledColor = Color.alphaBlend(
      colors.onSurface.withValues(alpha: .54),
      colors.surface,
    );
    final date = DateTime.fromMillisecondsSinceEpoch(
      photo.addedAtUtcMs,
      isUtc: true,
    ).add(Duration(minutes: photo.utcOffsetMinutes));
    final source = photo.source == PhotoSource.camera ? '촬영' : '앨범';
    String pad(int value) => value.toString().padLeft(2, '0');
    final added =
        '${pad(date.month)}.${pad(date.day)} · ${pad(date.hour)}:${pad(date.minute)} · $source';
    const extent = 48.0;
    const gap = 8.0;
    const iconSize = 22.0;
    const radius = BorderRadius.all(Radius.circular(12));
    const shape = RoundedRectangleBorder(borderRadius: radius);
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 100);
    final iconStyle = IconButton.styleFrom(
      fixedSize: const Size.square(extent),
      minimumSize: const Size.square(extent),
      visualDensity: VisualDensity.standard,
      tapTargetSize: MaterialTapTargetSize.padded,
      foregroundColor: colors.onSurface,
      disabledForegroundColor: disabledColor,
      padding: EdgeInsets.zero,
    ).copyWith(animationDuration: motion);
    final replace = TextButton.icon(
      key: const Key('bundle-photo-action-replace'),
      style: TextButton.styleFrom(
        animationDuration: motion,
        minimumSize: const Size(extent, extent),
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.padded,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        backgroundColor: colors.surfaceContainer,
        disabledBackgroundColor: colors.surfaceContainer,
        foregroundColor: colors.onSurface,
        disabledForegroundColor: disabledColor,
        textStyle: actionLabelStyle,
        shape: shape,
      ),
      onPressed: enabled ? () => onAction(_EditorPhotoAction.replace) : null,
      icon: const Icon(Icons.swap_horiz, size: iconSize),
      label: const Text('교체', semanticsLabel: '사진 교체'),
    );
    final reorder = Material(
      key: const Key('bundle-photo-reorder'),
      color: colors.surfaceContainer,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: const Key('bundle-photo-action-earlier'),
            tooltip: '사진을 이전 위치로 이동',
            style: iconStyle,
            onPressed: enabled && number > 1
                ? () => onAction(_EditorPhotoAction.earlier)
                : null,
            icon: const Icon(Icons.arrow_back, size: iconSize),
          ),
          SizedBox(
            height: 20,
            child: VerticalDivider(
              width: 1,
              thickness: 1,
              color: colors.outlineVariant,
            ),
          ),
          IconButton(
            key: const Key('bundle-photo-action-later'),
            tooltip: '사진을 다음 위치로 이동',
            style: iconStyle,
            onPressed: enabled && number < total
                ? () => onAction(_EditorPhotoAction.later)
                : null,
            icon: const Icon(Icons.arrow_forward, size: iconSize),
          ),
        ],
      ),
    );
    final remove = IconButton(
      key: const Key('bundle-photo-action-remove'),
      tooltip: '목록에서 사진 제거',
      style: iconStyle.copyWith(
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? disabledColor
              : colors.error,
        ),
        backgroundColor: WidgetStatePropertyAll(
          Color.alphaBlend(colors.error.withValues(alpha: .07), colors.surface),
        ),
        shape: const WidgetStatePropertyAll(shape),
      ),
      onPressed: enabled ? () => onAction(_EditorPhotoAction.remove) : null,
      icon: const Icon(Icons.delete_outline, size: iconSize),
    );
    return Material(
      key: const Key('bundle-photo-controls'),
      type: MaterialType.transparency,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 8),
              child: Row(
                key: headerKey,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            '사진 $number',
                            style: type.titleMedium?.copyWith(
                              color: colors.onSurface,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          added,
                          style: type.bodySmall?.copyWith(
                            color: Color.lerp(
                              colors.onSurfaceVariant,
                              colors.onSurface,
                              .22,
                            ),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const Key('bundle-photo-manage-close'),
                    tooltip: '개별 사진 관리 닫기',
                    onPressed: enabled ? onClose : null,
                    style: IconButton.styleFrom(
                      minimumSize: const Size.square(48),
                      visualDensity: VisualDensity.standard,
                      tapTargetSize: MaterialTapTargetSize.padded,
                      foregroundColor: colors.onSurfaceVariant,
                    ),
                    icon: const Icon(Icons.close, size: 22),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            LayoutBuilder(
              builder: (context, size) {
                final labelWidth =
                    MediaQuery.textScalerOf(context).scale(actionLabelSize) * 2;
                final replaceWidth = 24 + iconSize + gap + labelWidth;
                final requiredWidth = 3 * extent + 1 + gap * 2 + replaceWidth;
                if (size.maxWidth < requiredWidth) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      replace,
                      const SizedBox(height: gap),
                      Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        alignment: WrapAlignment.end,
                        children: [reorder, remove],
                      ),
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: replace),
                    const SizedBox(width: gap),
                    reorder,
                    const SizedBox(width: gap),
                    remove,
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _EditorPhotoPlaceholder extends StatelessWidget {
  const _EditorPhotoPlaceholder({
    required this.icon,
    required this.label,
    this.caption,
  });

  final IconData icon;
  final String label;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Ink(
        decoration: BoxDecoration(
          color: colors.surfaceContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: colors.onSurfaceVariant, size: 23),
              if (caption case final text?) ...[
                const SizedBox(height: 6),
                Text(
                  text,
                  style: Theme.of(context).textTheme.bodySmall,
                  textAlign: TextAlign.center,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
