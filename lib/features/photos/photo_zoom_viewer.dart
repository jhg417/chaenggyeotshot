import 'package:flutter/material.dart';

import 'photo_evidence_box.dart';

/// Kept in the same zoom scene as the image so both transform together.
class PhotoEvidenceOverlay extends StatelessWidget {
  const PhotoEvidenceOverlay({
    super.key,
    required this.imageSize,
    required this.box,
    required this.child,
    this.color,
    this.label,
    this.labelColor = Colors.white,
    this.fadeIn = false,
  });

  final Size imageSize;
  final PhotoEvidenceBox box;
  final Color? color;
  final String? label;
  final Color labelColor;
  final bool fadeIn;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final viewport = Offset.zero & constraints.biggest;
      final image = Alignment.center.inscribe(
        applyBoxFit(BoxFit.contain, imageSize, viewport.size).destination,
        viewport,
      );
      final marker = Rect.fromLTRB(
        image.left + image.width * box.left / 1000,
        image.top + image.height * box.top / 1000,
        image.left + image.width * box.right / 1000,
        image.top + image.height * box.bottom / 1000,
      );
      return Stack(
        fit: StackFit.expand,
        children: [
          child,
          Positioned.fromRect(
            rect: marker,
            child: IgnorePointer(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: fadeIn ? 0 : 1, end: 1),
                duration: fadeIn && !MediaQuery.disableAnimationsOf(context)
                    ? const Duration(milliseconds: 150)
                    : Duration.zero,
                builder: (_, opacity, child) =>
                    Opacity(opacity: opacity, child: child),
                child: DecoratedBox(
                  key: const Key('photo-evidence-outline'),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: const Color(0xFF173459),
                      width: 1,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(1),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: color ?? const Color(0xFF82DDFF),
                          width: 2,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (color != null && label != null)
            Positioned(
              left: marker.left,
              top: marker.top >= 22 ? marker.top - 22 : marker.top,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: viewport.right - marker.left,
                ),
                child: ColoredBox(
                  color: color!,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      label!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: labelColor, fontSize: 12),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// Photo presentation controls. The caller owns image loading and validation.
class PhotoZoomViewer extends StatefulWidget {
  const PhotoZoomViewer({
    super.key,
    required this.child,
    this.compactControls = false,
    this.fullScreenControls = false,
  });
  final bool compactControls;
  final bool fullScreenControls;

  final Widget child;

  @override
  State<PhotoZoomViewer> createState() => _PhotoZoomViewerState();
}

class _PhotoZoomViewerState extends State<PhotoZoomViewer>
    with SingleTickerProviderStateMixin {
  final _transformation = TransformationController();
  Size _viewport = Size.zero;
  Offset? _doubleTap;
  AnimationController? _transition;
  Animation<Matrix4>? _motion;

  void _zoom(double factor) {
    _transition?.stop();
    final matrix = _transformation.value;
    final scale = matrix.getMaxScaleOnAxis();
    final next = (scale * factor).clamp(.5, 4.0);
    final center = _viewport.center(Offset.zero);
    final sceneCenter = _transformation.toScene(center);
    _transformation.value = _at(next, center, sceneCenter);
  }

  Matrix4 _at(double scale, Offset position, Offset scene) {
    var offset = position - scene * scale;
    if (widget.fullScreenControls) {
      final dx = _viewport.width * (1 - scale);
      final dy = _viewport.height * (1 - scale);
      offset = scale < 1
          ? Offset(dx / 2, dy / 2)
          : Offset(offset.dx.clamp(dx, 0), offset.dy.clamp(dy, 0));
    }
    return Matrix4.diagonal3Values(scale, scale, scale)
      ..setTranslationRaw(offset.dx, offset.dy, 0);
  }

  void _fit() {
    _transition?.stop();
    _transformation.value = Matrix4.identity();
  }

  void _toggleZoom() {
    final point = _doubleTap ?? _viewport.center(Offset.zero);
    final current = _transformation.value;
    final target = current.getMaxScaleOnAxis() > 1.01
        ? Matrix4.identity()
        : _at(2, point, _transformation.toScene(point));
    if (MediaQuery.disableAnimationsOf(context)) {
      _transition?.stop();
      _transformation.value = target;
      return;
    }
    final transition = _transition ??=
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 185),
        )..addListener(() {
          if (_motion case final motion?) _transformation.value = motion.value;
        });
    _motion = transition.drive(
      Matrix4Tween(
        begin: current,
        end: target,
      ).chain(CurveTween(curve: Curves.easeOutCubic)),
    );
    transition.forward(from: 0);
  }

  void _resizeViewport(Size size) {
    final previous = _viewport;
    _viewport = size;
    if (!widget.fullScreenControls || previous.isEmpty || previous == size) {
      return;
    }
    final original = _transformation.value;
    final zoom = original.getMaxScaleOnAxis();
    if (original == Matrix4.identity()) return;
    final previousCenter = _transformation.toScene(
      previous.center(Offset.zero),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _viewport != size || _transformation.value != original) {
        return;
      }
      _transition?.stop();
      _transformation.value = _at(
        zoom,
        size.center(Offset.zero),
        Offset(
          previousCenter.dx / previous.width * size.width,
          previousCenter.dy / previous.height * size.height,
        ),
      );
    });
  }

  @override
  void dispose() {
    _transition?.dispose();
    _transformation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: LayoutBuilder(
          builder: (context, constraints) {
            _resizeViewport(constraints.biggest);
            final viewer = InteractiveViewer(
              key: widget.fullScreenControls
                  ? const Key('stage-photo-canvas')
                  : null,
              transformationController: _transformation,
              onInteractionStart: widget.fullScreenControls
                  ? (_) => _transition?.stop()
                  : null,
              minScale: .5,
              maxScale: 4,
              child: SizedBox.expand(child: Center(child: widget.child)),
            );
            return ClipRect(
              child: widget.fullScreenControls
                  ? GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onDoubleTapDown: (details) =>
                          _doubleTap = details.localPosition,
                      onDoubleTap: _toggleZoom,
                      child: viewer,
                    )
                  : viewer,
            );
          },
        ),
      ),
      Padding(
        padding: widget.fullScreenControls
            ? const EdgeInsets.fromLTRB(8, 6, 8, 8)
            : EdgeInsets.all(widget.compactControls ? 0 : 16),
        child: ValueListenableBuilder<Matrix4>(
          valueListenable: _transformation,
          builder: (context, matrix, _) => widget.fullScreenControls
              ? _fullScreenBar(context, matrix)
              : widget.compactControls
              ? Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: '축소',
                      onPressed: matrix.getMaxScaleOnAxis() > .5
                          ? () => _zoom(1 / 1.5)
                          : null,
                      icon: const Icon(Icons.zoom_out),
                    ),
                    IconButton(
                      tooltip: '화면에 맞추기',
                      onPressed: () =>
                          _transformation.value = Matrix4.identity(),
                      icon: const Icon(Icons.fit_screen),
                    ),
                    IconButton(
                      tooltip: '확대',
                      onPressed: matrix.getMaxScaleOnAxis() < 4
                          ? () => _zoom(1.5)
                          : null,
                      icon: const Icon(Icons.zoom_in),
                    ),
                  ],
                )
              : Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    TextButton.icon(
                      key: const Key('photo-zoom-out'),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: matrix.getMaxScaleOnAxis() > .5
                          ? () => _zoom(1 / 1.5)
                          : null,
                      icon: const Icon(Icons.zoom_out),
                      label: const Text('축소'),
                    ),
                    TextButton.icon(
                      key: const Key('photo-zoom-fit'),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: () =>
                          _transformation.value = Matrix4.identity(),
                      icon: const Icon(Icons.fit_screen),
                      label: const Text('화면에 맞추기'),
                    ),
                    TextButton.icon(
                      key: const Key('photo-zoom-in'),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: matrix.getMaxScaleOnAxis() < 4
                          ? () => _zoom(1.5)
                          : null,
                      icon: const Icon(Icons.zoom_in),
                      label: const Text('확대'),
                    ),
                  ],
                ),
        ),
      ),
    ],
  );

  Widget _fullScreenBar(BuildContext context, Matrix4 matrix) {
    final colors = Theme.of(context).colorScheme;
    final scale = matrix.getMaxScaleOnAxis();
    final style = IconButton.styleFrom(
      foregroundColor: colors.onSurface,
      disabledForegroundColor: colors.onSurface.withValues(alpha: .38),
      minimumSize: const Size.square(48),
    );
    return Align(
      alignment: Alignment.bottomCenter,
      child: Material(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(24),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              key: const Key('photo-zoom-out'),
              style: style,
              tooltip: '축소',
              onPressed: scale > .5 ? () => _zoom(1 / 1.5) : null,
              icon: const Icon(Icons.zoom_out_outlined),
            ),
            IconButton(
              key: const Key('photo-zoom-fit'),
              style: style,
              tooltip: '화면에 맞추기',
              onPressed: _fit,
              icon: const Icon(Icons.fit_screen_outlined),
            ),
            IconButton(
              key: const Key('photo-zoom-in'),
              style: style,
              tooltip: '확대',
              onPressed: scale < 4 ? () => _zoom(1.5) : null,
              icon: const Icon(Icons.zoom_in_outlined),
            ),
          ],
        ),
      ),
    );
  }
}
