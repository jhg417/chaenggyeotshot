import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../storage/storage_failure.dart';
import '../trips/trip_controller.dart';
import '../trips/trip_models.dart';
import '../trips/trip_repository.dart';
import 'photo_coordinator.dart';
import 'photo_models.dart';

String _stageName(ChecklistStage stage) =>
    stage == ChecklistStage.departure ? '출발' : '복귀';

class PhotoReadFailure extends StatelessWidget {
  const PhotoReadFailure({
    super.key,
    required this.number,
    required this.error,
    required this.onRetry,
  });
  final int number;
  final Object error;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) {
    final failure = error is PhotoFailure
        ? (error as PhotoFailure).storageFailure
        : error is StorageFailure
        ? error as StorageFailure
        : error is FileSystemException
        ? StorageFailure.classify(error, photo: true)
        : const StorageFailure(StorageFailureCause.unreadablePhoto);
    return Semantics(
      liveRegion: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '사진 $number · ${failure?.cause == StorageFailureCause.missingPhoto ? '파일 누락' : '읽기 실패'}',
          ),
          Text(
            failure?.cause == StorageFailureCause.noSpace ||
                    failure?.cause == StorageFailureCause.access
                ? failure!.message
                : '보관한 사진을 읽지 못했어요. 사진 정보와 판정은 유지돼요.',
          ),
          TextButton(onPressed: onRetry, child: Text('사진 $number 다시 읽기')),
        ],
      ),
    );
  }
}

class PhotoSection extends StatefulWidget {
  const PhotoSection({
    super.key,
    required this.photos,
    required this.session,
    required this.trip,
    required this.stage,
    required this.enabled,
  });
  final PhotoCoordinator photos;
  final TripController session;
  final Trip trip;
  final ChecklistStage stage;
  final bool enabled;
  @override
  State<PhotoSection> createState() => _PhotoSectionState();
}

class _PhotoSectionState extends State<PhotoSection> {
  StagePhoto? _photo;
  String? _loadError;
  Object? _loadFailure;
  int _generation = 0;
  int _revision = -1;
  @override
  void initState() {
    super.initState();
    widget.photos.addListener(_changed);
    _load();
  }

  @override
  void didUpdateWidget(PhotoSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stage != widget.stage ||
        oldWidget.trip.id != widget.trip.id ||
        oldWidget.session.ownerId != widget.session.ownerId) {
      _photo = null;
      _load();
    }
  }

  void _changed() {
    if (widget.photos.revision != _revision) {
      _load();
    } else if (mounted) {
      setState(() {});
    }
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final stage = widget.stage;
    _revision = widget.photos.revision;
    _loadError = null;
    _loadFailure = null;
    try {
      final photo = await widget.photos.repository.getPhoto(
        widget.session.ownerId,
        widget.trip.id,
        stage,
      );
      if (!mounted || generation != _generation) return;
      _photo = photo;
      if (photo != null) await widget.photos.files.validateStored(photo);
    } catch (failure) {
      if (mounted && generation == _generation) {
        _loadError = failure is PhotoFailure
            ? failure.storageFailure?.message ?? failure.message
            : StorageFailure.classify(failure).message;
        _loadFailure = failure;
      }
    }
    if (mounted && generation == _generation) {
      setState(() {});
    }
  }

  Future<void> _choose() async {
    final source = await showDialog<PhotoSource>(
      context: context,
      useRootNavigator: false,
      builder: (context) => AlertDialog(
        title: Text('${_stageName(widget.stage)} 사진 추가'),
        content: const SingleChildScrollView(
          child: Text(
            '물품을 겹치지 않게 밝은 곳에 놓아주세요. 여권·객실 번호·얼굴 등 개인정보는 사진에서 제외해주세요.\n\n사진을 추가해도 직접 체크는 바뀌지 않아요.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('취소'),
          ),
          OutlinedButton.icon(
            key: const Key('photo-camera'),
            onPressed: () => Navigator.of(context).pop(PhotoSource.camera),
            icon: const Icon(Icons.camera_alt_outlined),
            label: const Text('사진 촬영'),
          ),
          FilledButton.icon(
            key: const Key('photo-gallery'),
            onPressed: () => Navigator.of(context).pop(PhotoSource.gallery),
            icon: const Icon(Icons.photo_library_outlined),
            label: const Text('사진 선택'),
          ),
        ],
      ),
    );
    if (!mounted || source == null) return;
    final selected = await widget.photos.pick(
      widget.session,
      widget.trip,
      widget.stage,
      source,
    );
    if (!mounted || !selected || !widget.session.active) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PhotoPreviewPage(
          photos: widget.photos,
          session: widget.session,
          tripName: widget.trip.name,
        ),
      ),
    );
  }

  @override
  void dispose() {
    widget.photos.removeListener(_changed);
    final pending = widget.photos.request;
    if (pending?.tripId == widget.trip.id &&
        pending?.ownerId == widget.session.ownerId) {
      unawaited(widget.photos.cancel(pending!.token).catchError((Object _) {}));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final photos = widget.photos;
    final photo = _photo;
    final active =
        widget.enabled && photos.ready && !photos.busy && !photos.external;
    final thumbnailScale = photo == null
        ? 1.0
        : math.min(1.0, 512 / math.max(photo.info.width, photo.info.height));
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: ExcludeSemantics(
                    child: Icon(
                      Icons.camera_alt_outlined,
                      color: colors.onSurfaceVariant,
                      size: 20,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '${_stageName(widget.stage)} 사진',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (photo != null && _loadError == null) ...[
              InkWell(
                onTap: active
                    ? () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => StoredPhotoPage(
                            photos: photos,
                            photo: photo,
                            tripName: widget.trip.name,
                          ),
                        ),
                      )
                    : null,
                child: Semantics(
                  button: true,
                  label: '${_stageName(widget.stage)} 사진 크게 보기',
                  child: SizedBox(
                    height: 120,
                    child: Image.file(
                      photos.files.objectFile(photo.id),
                      cacheWidth: math.max(
                        1,
                        (photo.info.width * thumbnailScale).floor(),
                      ),
                      cacheHeight: math.max(
                        1,
                        (photo.info.height * thumbnailScale).floor(),
                      ),
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Center(
                        child: Text('사진을 불러오지 못했어요. 다시 선택해주세요.'),
                      ),
                    ),
                  ),
                ),
              ),
            ],
            if (photo != null) ...[
              const SizedBox(height: 8),
              Text(
                '${photo.source == PhotoSource.camera ? '카메라 촬영' : '기기에서 선택'} · 앱에 추가한 시각 ${_addedAt(photo)}',
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (_loadError != null && _loadFailure is! PhotoFailure)
              Text(
                '$_loadError${photo == null ? ' 사진 정보를 확인하지 못했어요.' : ' 마지막 확인한 사진 정보예요.'}',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (_loadError != null)
              PhotoReadFailure(
                number: 1,
                error: _loadFailure!,
                onRetry: widget.session.active
                    ? () async {
                        PaintingBinding.instance.imageCache.clear();
                        await _load();
                      }
                    : null,
              ),
            Text(
              '사진은 직접 체크와 별도로 보관해요.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            if (photos.error != null)
              Text(
                photos.error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (photos.busy) ...[
              const SizedBox(height: 8),
              Text(
                photos.recovering
                    ? '사진 입력 확인 중…'
                    : photos.committing
                    ? '사진 저장 중…'
                    : photos.importing
                    ? '사진 가져오는 중…'
                    : photos.candidate != null
                    ? '사진 미리보기 확인 중…'
                    : '사진 선택 중…',
              ),
              if (!photos.committing && !photos.recovering)
                TextButton(
                  onPressed: () => photos.cancel().catchError((Object _) {}),
                  child: const Text('사진 입력 취소'),
                ),
            ],
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('photo-add'),
              onPressed: active ? _choose : null,
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: Text(
                photo == null
                    ? (_loadError == null ? '사진 추가' : '사진 정보 확인 후 추가/편집')
                    : '사진 교체',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _addedAt(StagePhoto photo) {
  final time = DateTime.fromMillisecondsSinceEpoch(
    photo.addedAtUtcMs,
    isUtc: true,
  ).add(Duration(minutes: photo.utcOffsetMinutes));
  String two(int value) => value.toString().padLeft(2, '0');
  final offset = photo.utcOffsetMinutes;
  return '${time.year}.${two(time.month)}.${two(time.day)} ${two(time.hour)}:${two(time.minute)} (UTC${offset < 0 ? '-' : '+'}${two(offset.abs() ~/ 60)}:${two(offset.abs() % 60)})';
}

class PhotoPreviewPage extends StatefulWidget {
  const PhotoPreviewPage({
    super.key,
    required this.photos,
    required this.session,
    required this.tripName,
  });
  final PhotoCoordinator photos;
  final TripController session;
  final String tripName;
  @override
  State<PhotoPreviewPage> createState() => _PhotoPreviewPageState();
}

class _PhotoPreviewPageState extends State<PhotoPreviewPage> {
  late final _pending = widget.photos.request;
  late final _info = widget.photos.candidate;
  bool _saving = false;
  String? _error;
  Future<void> _cancel() async {
    if (_saving) return;
    try {
      await widget.photos.cancel(_pending?.token);
    } catch (_) {}
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _confirm() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final repository = widget.session.repository;
      if (repository is SqliteTripRepository &&
          repository.storageHealth.isPaused) {
        await repository.recheckStorage();
        widget.session.ensureActive();
        if (!mounted) return;
        await repository.resumeStorage();
        widget.session.ensureActive();
      }
      await widget.photos.confirm(widget.session);
      if (mounted) Navigator.of(context).pop();
    } catch (failure) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = failure is PhotoFailure
              ? failure.storageFailure?.message ?? failure.message
              : StorageFailure.classify(failure, write: true).message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pending = _pending;
    final info = _info;
    if (pending == null || info == null) {
      return const Scaffold(body: Center(child: Text('사진을 다시 선택해주세요.')));
    }
    final staged = widget.photos.files.stagingFile(pending.token);
    final file = staged.existsSync()
        ? staged
        : widget.photos.files.objectFile(pending.token);
    return PopScope(
      canPop: !_saving,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          unawaited(
            widget.photos.cancel(pending.token).catchError((Object _) {}),
          );
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text('${_stageName(pending.stage)} 사진 미리보기'),
          leading: IconButton(
            tooltip: '취소하고 돌아가기',
            onPressed: _saving ? null : _cancel,
            icon: const BackButtonIcon(),
          ),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                widget.tripName,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text(pending.source == PhotoSource.camera ? '카메라 촬영' : '기기에서 선택'),
              const SizedBox(height: 12),
              const Text('아직 적용되지 않은 사진이에요. 개인정보가 없는지 확인해주세요.'),
              const SizedBox(height: 12),
              _ZoomPhoto(file: file, info: info),
              const SizedBox(height: 16),
              const Text('이 사진을 사용해도 출발·복귀 체크와 점검 기록은 바뀌지 않아요.'),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('photo-confirm'),
                onPressed: _saving ? null : _confirm,
                child: Text(_saving ? '사진 저장 중…' : '이 사진 사용'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                key: const Key('photo-cancel'),
                onPressed: _saving ? null : _cancel,
                child: const Text('취소'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class StoredPhotoPage extends StatelessWidget {
  const StoredPhotoPage({
    super.key,
    required this.photos,
    required this.photo,
    required this.tripName,
  });
  final PhotoCoordinator photos;
  final StagePhoto photo;
  final String tripName;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('${_stageName(photo.stage)} 사진')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(tripName, style: Theme.of(context).textTheme.titleLarge),
          Text('앱에 추가한 시각 ${_addedAt(photo)}'),
          const SizedBox(height: 16),
          _ZoomPhoto(file: photos.files.objectFile(photo.id), info: photo.info),
          const SizedBox(height: 16),
          const Text('보관한 사진이에요. 현재 준비물 상태와 다를 수 있어요.'),
        ],
      ),
    ),
  );
}

class _ZoomPhoto extends StatefulWidget {
  const _ZoomPhoto({required this.file, required this.info});
  final File file;
  final PhotoImageInfo info;
  @override
  State<_ZoomPhoto> createState() => _ZoomPhotoState();
}

class _ZoomPhotoState extends State<_ZoomPhoto> {
  int _readVersion = 0;
  @override
  Widget build(BuildContext context) {
    final file = widget.file;
    final info = widget.info;
    final scale = math.min(1.0, 2048 / math.max(info.width, info.height));
    return SizedBox(
      height: (MediaQuery.sizeOf(context).height * .48).clamp(160.0, 500.0),
      child: InteractiveViewer(
        minScale: 1,
        maxScale: 5,
        child: Center(
          child: Image.file(
            key: ValueKey(_readVersion),
            file,
            cacheWidth: math.max(1, (info.width * scale).floor()),
            cacheHeight: math.max(1, (info.height * scale).floor()),
            fit: BoxFit.contain,
            errorBuilder: (_, error, _) => SingleChildScrollView(
              child: PhotoReadFailure(
                number: 1,
                error: error,
                onRetry: () async {
                  await ResizeImage.resizeIfNeeded(
                    math.max(1, (info.width * scale).floor()),
                    math.max(1, (info.height * scale).floor()),
                    FileImage(file),
                  ).evict();
                  if (mounted) setState(() => ++_readVersion);
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
