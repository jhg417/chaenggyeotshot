import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../trips/journey_style.dart';
import '../trips/trip_models.dart';
import 'photo_evidence_box.dart';
import 'photo_file_store.dart';
import 'photo_models.dart';
import 'photo_widgets.dart';
import 'photo_zoom_viewer.dart';

Future<void> showStagePhotoZoom(
  BuildContext context,
  PhotoFileStore files,
  StagePhoto photo,
  int number, {
  bool Function()? isCurrent,
  String? photoContext,
  PhotoEvidenceBox? box,
  String? markerLabel,
  Color? markerColor,
  BuildContext? thumbnail,
}) async {
  final navigator = Navigator.of(context);
  final theme = Theme.of(context);
  final dark =
      ColorScheme.fromSeed(
        seedColor: journeySheetColors(theme.colorScheme).primary,
        brightness: Brightness.dark,
      ).copyWith(
        surface: const Color(0xff202426),
        surfaceContainer: const Color(0xff30383d),
        primary: const Color(0xfff2f5f6),
        onSurface: const Color(0xfff3f5f5),
        onSurfaceVariant: const Color(0xffc3cacc),
      );
  final reduced = MediaQuery.disableAnimationsOf(context);
  final anchor = thumbnail?.findRenderObject();
  final overlay = navigator.overlay?.context.findRenderObject();
  var alignment = Alignment.center;
  if (anchor is RenderBox &&
      overlay is RenderBox &&
      anchor.attached &&
      anchor.hasSize &&
      overlay.hasSize &&
      !overlay.size.isEmpty) {
    final point = anchor.localToGlobal(
      anchor.size.center(Offset.zero),
      ancestor: overlay,
    );
    if (point.isFinite) {
      alignment = Alignment(
        (point.dx / overlay.size.width * 2 - 1).clamp(-1, 1),
        (point.dy / overlay.size.height * 2 - 1).clamp(-1, 1),
      );
    }
  }
  final route = PageRouteBuilder<void>(
    transitionDuration: reduced
        ? Duration.zero
        : const Duration(milliseconds: 280),
    reverseTransitionDuration: reduced
        ? Duration.zero
        : const Duration(milliseconds: 240),
    pageBuilder: (_, _, _) => Theme(
      data: theme.copyWith(colorScheme: dark, brightness: Brightness.dark),
      child: _StagePhotoViewer(
        files: files,
        photo: photo,
        number: number,
        isCurrent: isCurrent,
        photoContext: photoContext,
        box: box,
        markerLabel: markerLabel,
        markerColor: markerColor,
      ),
    ),
    transitionsBuilder: (_, animation, _, child) {
      if (reduced) return child;
      final motion = animation.drive(CurveTween(curve: Curves.easeOutCubic));
      return FadeTransition(
        opacity: motion,
        child: ScaleTransition(
          alignment: alignment,
          scale: motion.drive(
            Tween(begin: thumbnail == null ? .975 : .94, end: 1.0),
          ),
          child: child,
        ),
      );
    },
  );
  await navigator.push(route);
  await route.completed;
}

class _StagePhotoViewer extends StatefulWidget {
  const _StagePhotoViewer({
    required this.files,
    required this.photo,
    required this.number,
    this.isCurrent,
    this.photoContext,
    this.box,
    this.markerLabel,
    this.markerColor,
  });

  final PhotoFileStore files;
  final StagePhoto photo;
  final int number;
  final bool Function()? isCurrent;
  final String? photoContext;
  final PhotoEvidenceBox? box;
  final String? markerLabel;
  final Color? markerColor;

  @override
  State<_StagePhotoViewer> createState() => _StagePhotoViewerState();
}

class _StagePhotoViewerState extends State<_StagePhotoViewer> {
  late final _image = ResizeImage(
    FileImage(widget.files.objectFile(widget.photo.id)),
    width: 2048,
    height: 2048,
    policy: ResizeImagePolicy.fit,
  );
  late Future<void> _validation = widget.files.validateStored(widget.photo);
  bool get _current => mounted && widget.isCurrent?.call() != false;

  Future<void> _reload() async {
    await widget.files.validateStored(widget.photo);
    if (_current) await _image.evict();
  }

  Widget _failure(Object error) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: PhotoReadFailure(
        number: widget.number,
        error: error,
        onRetry: () {
          if (!_current) return;
          final validation = _reload()..ignore();
          setState(() {
            _validation = validation;
          });
        },
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final stage = widget.photo.stage == ChecklistStage.departure ? '출발' : '복귀';
    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        backgroundColor: colors.surface,
        foregroundColor: colors.onSurface,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: SystemUiOverlayStyle.light.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: colors.surface,
        ),
        leading: const BackButton(key: Key('stage-photo-back')),
        title: Text('$stage 사진 ${widget.number}'),
        titleTextStyle: theme.textTheme.titleMedium?.copyWith(
          color: colors.onSurface,
          fontWeight: FontWeight.w700,
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_current && widget.photoContext != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 12,
                  runSpacing: 3,
                  children: [
                    Text(
                      widget.photoContext == '분석 당시'
                          ? '분석 당시 사진'
                          : widget.photoContext!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    if (widget.box != null && widget.markerLabel != null)
                      Text(
                        'AI 위치 · ${widget.markerLabel}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurface,
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: FutureBuilder<void>(
                future: _current ? _validation : null,
                builder: (context, snapshot) {
                  if (!_current) {
                    return const Center(child: Text('사진 정보를 다시 열어주세요.'));
                  }
                  if (snapshot.connectionState != ConnectionState.done) {
                    return Center(
                      child: Text(
                        '사진 불러오는 중…',
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                    );
                  }
                  if (snapshot.hasError) return _failure(snapshot.error!);
                  final info = widget.photo.info;
                  final imageSize = Size(
                    info.width.toDouble(),
                    info.height.toDouble(),
                  );
                  final box = widget.box;
                  return PhotoZoomViewer(
                    fullScreenControls: true,
                    child: Image(
                      image: _image,
                      width: double.infinity,
                      height: double.infinity,
                      fit: BoxFit.contain,
                      semanticLabel: '사진 ${widget.number} 확대',
                      gaplessPlayback: true,
                      errorBuilder: (_, error, _) => _failure(error),
                      frameBuilder: box == null
                          ? null
                          : (_, child, frame, synchronous) {
                              if (frame == null && !synchronous) return child;
                              // Stored coordinates use the same oriented image bounds
                              // that photo inspection and analysis decode.
                              return PhotoEvidenceOverlay(
                                imageSize: imageSize,
                                box: box,
                                color: widget.markerColor,
                                fadeIn: !synchronous,
                                child: child,
                              );
                            },
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
