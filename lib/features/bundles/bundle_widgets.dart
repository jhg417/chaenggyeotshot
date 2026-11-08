import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../analysis/analysis_models.dart';
import '../analysis/analysis_activity.dart';
import '../analysis/analysis_activity_widgets.dart';
import '../analysis/discovery_models.dart';
import '../photos/photo_models.dart';
import '../photos/photo_widgets.dart';
import '../storage/storage_failure.dart';
import '../trips/trip_models.dart';
import '../trips/trip_repository.dart';
import 'bundle_coordinator.dart';
import 'bundle_models.dart';

String _time(int value) => DateTime.fromMillisecondsSinceEpoch(
  value,
  isUtc: true,
).toLocal().toString().split('.').first;
String _stage(ChecklistStage stage) =>
    stage == ChecklistStage.departure ? '출발' : '복귀';

Future<void> resumeBundleStorageForRetry(BundleCoordinator coordinator) async {
  final repository = coordinator.repository;
  if (repository is! SqliteTripRepository ||
      !repository.storageHealth.isPaused) {
    return;
  }
  final generation = coordinator.contextGeneration;
  if (!coordinator.current(generation)) {
    throw const AnalysisFailure('SESSION_CHANGED');
  }
  await repository.recheckStorage();
  if (!coordinator.current(generation)) {
    throw const AnalysisFailure('SESSION_CHANGED');
  }
  await repository.resumeStorage();
  if (!coordinator.current(generation)) {
    throw const AnalysisFailure('SESSION_CHANGED');
  }
}

Future<void> _zoom(
  BuildContext context,
  BundleCoordinator coordinator,
  StagePhoto photo,
  int number,
) {
  int readVersion = 0;
  return showDialog<void>(
    context: context,
    useRootNavigator: false,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => Dialog.fullscreen(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                '${_stage(photo.stage)} 사진 $number 확대',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Flexible(
              child: InteractiveViewer(
                minScale: 0.5,
                maxScale: 4,
                child: Image.file(
                  key: ValueKey(readVersion),
                  coordinator.photos.files.objectFile(photo.id),
                  cacheWidth: math.min(2048, photo.info.width),
                  semanticLabel: '사진 $number 확대',
                  errorBuilder: (_, error, _) => SingleChildScrollView(
                    child: PhotoReadFailure(
                      number: number,
                      error: error,
                      onRetry: () async {
                        await ResizeImage.resizeIfNeeded(
                          math.min(2048, photo.info.width),
                          null,
                          FileImage(
                            coordinator.photos.files.objectFile(photo.id),
                          ),
                        ).evict();
                        if (context.mounted) setState(() => ++readVersion);
                      },
                    ),
                  ),
                ),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('닫기'),
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _thumbnail(
  BuildContext context,
  BundleCoordinator coordinator,
  StagePhoto p,
  int number, {
  bool fullSize = false,
  bool showDetails = true,
  bool scanning = false,
}) => _BundleThumbnail(
  coordinator: coordinator,
  photo: p,
  number: number,
  fullSize: fullSize,
  showDetails: showDetails,
  scanning: scanning,
);

class _BundleThumbnail extends StatefulWidget {
  const _BundleThumbnail({
    required this.coordinator,
    required this.photo,
    required this.number,
    required this.fullSize,
    required this.showDetails,
    required this.scanning,
  });
  final BundleCoordinator coordinator;
  final StagePhoto photo;
  final int number;
  final bool fullSize;
  final bool showDetails;
  final bool scanning;
  @override
  State<_BundleThumbnail> createState() => _BundleThumbnailState();
}

class _BundleThumbnailState extends State<_BundleThumbnail> {
  late Future<void> _read = widget.coordinator.photos.files.validateStored(
    widget.photo,
  );
  @override
  void didUpdateWidget(_BundleThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photo.id != widget.photo.id) {
      _read = widget.coordinator.photos.files.validateStored(widget.photo);
      _read.ignore();
    }
  }

  Future<void> _retry() async {
    await ResizeImage.resizeIfNeeded(
      math.min(512, widget.photo.info.width),
      null,
      FileImage(widget.coordinator.photos.files.objectFile(widget.photo.id)),
    ).evict();
    if (!mounted) return;
    setState(() {
      _read = widget.coordinator.photos.files.validateStored(widget.photo);
      _read.ignore();
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: _read,
    builder: (context, snapshot) {
      final coordinator = widget.coordinator;
      final p = widget.photo;
      final number = widget.number;
      final fullSize = widget.fullSize;
      if (snapshot.hasError) {
        return SizedBox(
          width: fullSize ? null : 112,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PhotoReadFailure(
                number: number,
                error: snapshot.error!,
                onRetry: _retry,
              ),
              Text(
                '앱 추가 ${_time(p.addedAtUtcMs)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        );
      }
      final image = Image.file(
        coordinator.photos.files.objectFile(p.id),
        cacheWidth: math.min(fullSize ? 2048 : 512, p.info.width),
        fit: BoxFit.contain,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => IconButton(
          tooltip: '사진 $number 다시 읽기',
          onPressed: _retry,
          icon: const Icon(Icons.broken_image_outlined),
        ),
      );
      return SizedBox(
        width: fullSize ? null : 112,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              label: '사진 $number 크게 보기',
              value: snapshot.connectionState == ConnectionState.done
                  ? '불러옴'
                  : '읽는 중',
              button: true,
              child: InkWell(
                onTap: () => _zoom(context, coordinator, p, number),
                child: PhotoScanOverlay(
                  active: widget.scanning,
                  child: fullSize
                      ? LayoutBuilder(
                          builder: (context, constraints) => SizedBox(
                            height: math.min(
                              constraints.maxWidth *
                                  p.info.height /
                                  p.info.width,
                              math.min(
                                320,
                                MediaQuery.sizeOf(context).height * .45,
                              ),
                            ),
                            child: Center(
                              child: AspectRatio(
                                aspectRatio: p.info.width / p.info.height,
                                child: image,
                              ),
                            ),
                          ),
                        )
                      : SizedBox(height: 88, child: image),
                ),
              ),
            ),
            if (widget.showDetails)
              Text(
                '사진 $number · ${p.source == PhotoSource.camera ? '촬영' : '선택'}',
              ),
            if (widget.showDetails)
              Tooltip(
                message: '앱 추가 ${_time(p.addedAtUtcMs)}',
                child: Text(
                  fullSize
                      ? '앱 추가 ${_time(p.addedAtUtcMs)}'
                      : '추가 ${_time(p.addedAtUtcMs).substring(5, 16).replaceAll('-', '.')}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ),
      );
    },
  );
}

Future<void> showBundleEditor(
  BuildContext context,
  BundleCoordinator coordinator,
  int trip,
  ChecklistStage stage, {
  PendingPhotoSetRequest? recovered,
}) async {
  String? editingKey;
  try {
    await coordinator.edit(trip, stage, recovered: recovered);
    editingKey = coordinator.draft?.editKey;
    if (!context.mounted) {
      await coordinator.cancelEdit();
      return;
    }
    final proceed = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.add_photo_alternate_outlined),
        title: const Text('사진 추가 안내'),
        scrollable: true,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('물품을 겹치지 않게 밝은 곳에 놓아주세요.'),
            const SizedBox(height: 12),
            const Text('여권·객실 번호·얼굴 등 개인정보는 사진에서 제외해주세요.'),
            const SizedBox(height: 16),
            Text(
              '사진은 ‘사진 묶음 사용’을 눌러야 저장돼요. 직접 완료 체크는 별도로 해주세요.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          TextButton(
            key: const Key('bundle-guide-cancel'),
            onPressed: () => Navigator.pop(context, false),
            child: const Text('취소'),
          ),
          FilledButton(
            key: const Key('bundle-guide-continue'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('확인하고 계속'),
          ),
        ],
      ),
    );
    if (proceed != true ||
        !context.mounted ||
        coordinator.draft?.editKey != editingKey) {
      return;
    }
    await showDialog<void>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: false,
      builder: (_) => BundleEditorDialog(coordinator: coordinator),
    );
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is AnalysisFailure
                ? e.storageFailure?.message ?? e.message
                : e is PhotoFailure
                ? e.storageFailure?.message ?? e.message
                : StorageFailure.classify(e).message,
          ),
        ),
      );
    }
  } finally {
    if (editingKey != null && coordinator.draft?.editKey == editingKey) {
      await coordinator.cancelEdit();
    }
  }
}

class BundlePhotoSection extends StatelessWidget {
  const BundlePhotoSection({
    super.key,
    required this.coordinator,
    required this.tripId,
    required this.stage,
    required this.enabled,
  });
  final BundleCoordinator coordinator;
  final int tripId;
  final ChecklistStage stage;
  final bool enabled;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: coordinator,
    builder: (context, _) {
      final set = coordinator.overview(tripId, stage)?.set;
      final activity = coordinator.activityFor(tripId, stage);
      final notice = coordinator.noticeFor(tripId, stage);
      final previousResults =
          coordinator.openOverview(tripId, stage)?.results.isNotEmpty == true ||
          coordinator.overview(tripId, stage)?.results.isNotEmpty == true ||
          (stage == ChecklistStage.departure &&
              (coordinator.pendingCandidateCount(tripId) ?? 0) > 0);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              Text(
                '${_stage(stage)} 사진 ${set?.photos.length ?? 0}/3',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              OutlinedButton.icon(
                key: const Key('bundle-edit'),
                onPressed:
                    enabled &&
                        coordinator.photos.ready &&
                        !coordinator.busy &&
                        !coordinator.photos.external
                    ? () =>
                          showBundleEditor(context, coordinator, tripId, stage)
                    : null,
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('사진 관리'),
              ),
            ],
          ),
          if (coordinator.error != null && set == null)
            const Text('사진 정보를 불러오지 못했어요. 다시 확인해주세요.'),
          if (set != null && set.photos.isNotEmpty)
            _BundleGallery(
              key: ValueKey((tripId, stage)),
              coordinator: coordinator,
              photos: set.photos,
              scanning:
                  activity?.step == AnalysisStep.waiting &&
                  activity!.matchesPhotos(set.photos.map((p) => p.id)),
            )
          else
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('사진을 추가하거나 직접 점검을 시작하세요.'),
            ),
          if (activity != null)
            AnalysisActivityStatus(
              activity: activity,
              onCancel: () => coordinator.cancelForTrip(tripId),
            ),
          if (activity?.step == AnalysisStep.waiting && previousResults)
            const Text('재분석 중 · 이전 결과를 표시해요.'),
          if (notice != null)
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(notice),
              ),
            ),
        ],
      );
    },
  );
}

class _BundleGallery extends StatefulWidget {
  const _BundleGallery({
    super.key,
    required this.coordinator,
    required this.photos,
    required this.scanning,
  });
  final BundleCoordinator coordinator;
  final List<StagePhoto> photos;
  final bool scanning;
  @override
  State<_BundleGallery> createState() => _BundleGalleryState();
}

class _BundleGalleryState extends State<_BundleGallery> {
  String? _selectedId;
  @override
  Widget build(BuildContext context) {
    final found = widget.photos.indexWhere((p) => p.id == _selectedId);
    final index = found < 0 ? 0 : found;
    final selected = widget.photos[index];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        _thumbnail(
          context,
          widget.coordinator,
          selected,
          index + 1,
          fullSize: true,
          showDetails: false,
          scanning: widget.scanning,
        ),
        const SizedBox(height: 8),
        Text(
          '미리보기 ${index + 1}/${widget.photos.length}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < widget.photos.length; i++)
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    right: i < widget.photos.length - 1 ? 8 : 0,
                  ),
                  child: Semantics(
                    selected: i == index,
                    button: true,
                    label: '사진 ${i + 1} 미리보기 선택',
                    child: InkWell(
                      key: Key('photo-choice-${i + 1}'),
                      onTap: () =>
                          setState(() => _selectedId = widget.photos[i].id),
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: i == index
                              ? Theme.of(context).colorScheme.primaryContainer
                              : Theme.of(context).colorScheme.surface,
                          border: Border.all(
                            color: i == index
                                ? Theme.of(context).colorScheme.primary
                                : Theme.of(context).colorScheme.outlineVariant,
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          children: [
                            SizedBox(
                              height: 48,
                              child: Image.file(
                                widget.coordinator.photos.files.objectFile(
                                  widget.photos[i].id,
                                ),
                                cacheWidth: 256,
                                fit: BoxFit.contain,
                                excludeFromSemantics: true,
                                errorBuilder: (_, _, _) =>
                                    const Icon(Icons.broken_image_outlined),
                              ),
                            ),
                            Text('사진 ${i + 1}', textAlign: TextAlign.center),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('사진 정보'),
          children: [
            for (var i = 0; i < widget.photos.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '사진 ${i + 1} · ${widget.photos[i].source == PhotoSource.camera ? '촬영' : '선택'} · 앱 추가 ${_time(widget.photos[i].addedAtUtcMs)}',
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class BundleEditorDialog extends StatelessWidget {
  const BundleEditorDialog({super.key, required this.coordinator});
  final BundleCoordinator coordinator;
  Future<void> _save(BuildContext context) async {
    if (coordinator.draft!.photos.isEmpty) {
      final accepted = await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (context) => AlertDialog(
          title: const Text('모든 사진 제거'),
          scrollable: true,
          content: const Text('이 단계의 현재 사진을 모두 제거할까요? 직접 체크와 기존 기록은 유지돼요.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('모두 제거'),
            ),
          ],
        ),
      );
      if (accepted != true) return;
    }
    try {
      await resumeBundleStorageForRetry(coordinator);
      await coordinator.confirm();
      if (context.mounted && coordinator.draft == null) Navigator.pop(context);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: coordinator,
    builder: (context, _) {
      final draft = coordinator.draft;
      if (draft == null) return const SizedBox.shrink();
      final enabled = !coordinator.busy && !coordinator.photos.external;
      return PopScope(
        canPop: enabled,
        child: Dialog(
          insetPadding: const EdgeInsets.all(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560, maxHeight: 720),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '${_stage(draft.stage)} 사진 편집 ${draft.photos.length}/3',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        for (var i = 0; i < draft.photos.length; i++) ...[
                          const Divider(),
                          _thumbnail(
                            context,
                            coordinator,
                            draft.photos[i],
                            i + 1,
                            fullSize: true,
                          ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: PopupMenuButton<String>(
                              key: Key('photo-actions-${i + 1}'),
                              tooltip: '사진 ${i + 1} 관리',
                              enabled: enabled,
                              onSelected: (action) {
                                if (action == 'up') coordinator.move(i, -1);
                                if (action == 'down') coordinator.move(i, 1);
                                if (action == 'replace') {
                                  coordinator.pick(
                                    PhotoSource.gallery,
                                    replaceIndex: i,
                                  );
                                }
                                if (action == 'remove') coordinator.remove(i);
                              },
                              itemBuilder: (_) => [
                                PopupMenuItem(
                                  value: 'up',
                                  enabled: i > 0,
                                  child: Text('사진 ${i + 1} 앞으로'),
                                ),
                                PopupMenuItem(
                                  value: 'down',
                                  enabled: i < draft.photos.length - 1,
                                  child: Text('사진 ${i + 1} 뒤로'),
                                ),
                                PopupMenuItem(
                                  value: 'replace',
                                  child: Text('사진 ${i + 1} 교체'),
                                ),
                                PopupMenuItem(
                                  value: 'remove',
                                  child: Text('사진 ${i + 1} 제거'),
                                ),
                              ],
                            ),
                          ),
                        ],
                        if (draft.photos.length < 3)
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                key: const Key('bundle-camera'),
                                onPressed: enabled
                                    ? () => coordinator.pick(PhotoSource.camera)
                                    : null,
                                icon: const Icon(Icons.camera_alt_outlined),
                                label: const Text('추가 촬영'),
                              ),
                              OutlinedButton.icon(
                                key: const Key('bundle-gallery'),
                                onPressed: enabled
                                    ? () =>
                                          coordinator.pick(PhotoSource.gallery)
                                    : null,
                                icon: const Icon(Icons.photo_library_outlined),
                                label: const Text('여러 장 선택'),
                              ),
                            ],
                          ),
                        if (coordinator.busy) const Text('사진 준비 중…'),
                        if (coordinator.error != null)
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              coordinator.error!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                        for (final error in coordinator.inputErrors)
                          Text(
                            error,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        if (coordinator.inputErrors.isNotEmpty)
                          TextButton(
                            onPressed: coordinator.excludeFailedInputs,
                            child: const Text('오류 사진 제외하고 계속'),
                          ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: OverflowBar(
                    spacing: 8,
                    overflowSpacing: 4,
                    alignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        key: const Key('bundle-editor-cancel'),
                        onPressed: enabled
                            ? () => Navigator.pop(context)
                            : null,
                        child: const Text('편집 취소'),
                      ),
                      FilledButton(
                        key: const Key('bundle-editor-save'),
                        onPressed: enabled && coordinator.inputErrors.isEmpty
                            ? () => _save(context)
                            : null,
                        child: const Text('사진 묶음 사용'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class BundleAnalysisSection extends StatefulWidget {
  const BundleAnalysisSection({
    super.key,
    required this.coordinator,
    required this.tripId,
    required this.stage,
    this.onItemsAdded,
    this.onAnalysisSaved,
  });
  final BundleCoordinator coordinator;
  final int tripId;
  final ChecklistStage stage;
  final Future<void> Function()? onItemsAdded;
  final Future<void> Function(BundleAnalysisOverview)? onAnalysisSaved;
  @override
  State<BundleAnalysisSection> createState() => _BundleAnalysisSectionState();
}

class _BundleAnalysisSectionState extends State<BundleAnalysisSection> {
  bool _openingReview = false;
  Future<void> _run(BundlePurpose purpose, {bool retry = false}) async {
    final c = widget.coordinator, trip = widget.tripId, stage = widget.stage;
    final before = c.overview(trip, stage);
    if (before == null) return;
    if (!retry) {
      final consent = await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (context) => AlertDialog(
          title: Text(c.configured ? '외부 사진 전송' : 'AI 연결 준비'),
          scrollable: true,
          content: Text(
            c.configured
                ? '사진 ${before.set.photos.length}장과 ${purpose == BundlePurpose.discovery ? 6 : before.kinds.length}종류 정보를 Google AI 서비스로 보내요. 개인정보가 없는지 확인해주세요. 소유 여부·수량·실제 수납은 직접 확인해요. 서비스 데이터 이용 조건이 적용되며 다시 분석하면 새 사용량이 발생할 수 있어요.'
                : 'Firebase AI 연결 설정 후 분석할 수 있어요. 지금도 사진 보관과 직접 점검·기록 저장을 사용할 수 있어요.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, c.configured),
              child: Text(c.configured ? '분석 시작' : '확인'),
            ),
          ],
        ),
      );
      if (!mounted ||
          consent != true ||
          widget.tripId != trip ||
          widget.stage != stage) {
        return;
      }
      c.transmissionAcknowledged = true;
    }
    if (retry) {
      try {
        await resumeBundleStorageForRetry(c);
      } catch (failure) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(StorageFailure.classify(failure).message)),
          );
        }
        return;
      }
    }
    final ok = retry
        ? await c.retrySave()
        : await c.start(trip, stage, purpose);
    if (!mounted || !ok || widget.tripId != trip || widget.stage != stage) {
      return;
    }
    if (stage == ChecklistStage.returning) {
      final overview = c.overview(trip, stage);
      if (overview != null) await widget.onAnalysisSaved?.call(overview);
    } else if (purpose == BundlePurpose.discovery) {
      await _review();
    }
  }

  Future<void> _review() async {
    if (_openingReview) return;
    final c = widget.coordinator;
    final trip = widget.tripId;
    final stage = widget.stage;
    final generation = c.contextGeneration;
    bool current() =>
        mounted &&
        identical(c, widget.coordinator) &&
        c.current(generation) &&
        trip == widget.tripId &&
        stage == widget.stage;
    setState(() => _openingReview = true);
    try {
      final review = await c.prepareDiscovery(trip);
      if (!mounted || !current()) return;
      if (review == null) {
        if (!c.busy && !c.hasUnsavedResult) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('검토할 후보가 없어요. 사진에서 준비물을 찾은 뒤 다시 확인해주세요.'),
            ),
          );
        }
        return;
      }
      final receipt = await showDialog<DiscoveryReceipt>(
        context: context,
        useRootNavigator: false,
        barrierDismissible: false,
        builder: (_) => BundleDiscoveryDialog(
          review: review,
          coordinator: c,
          onApply: c.applyDiscovery,
          onRefresh: () => c.prepareDiscovery(widget.tripId),
        ),
      );
      if (receipt != null && current()) await widget.onItemsAdded?.call();
    } catch (_) {
      if (mounted && current()) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('후보를 불러오지 못했어요. 기존 목록과 사진은 유지돼요. 다시 시도해주세요.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _openingReview = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.coordinator,
        value = c.overview(widget.tripId, widget.stage),
        departure = widget.stage == ChecklistStage.departure;
    final enabled =
        !c.busy &&
        c.draft == null &&
        value?.set.photos.isNotEmpty == true &&
        !c.hasUnsavedResult;
    final comparison = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('사진 판정은 종류 참고 정보예요. 같은 종류의 여러 항목·수량·소유자는 사진으로 구분할 수 없어요.'),
        OutlinedButton(
          key: const Key('bundle-comparison'),
          onPressed: enabled && value!.kinds.isNotEmpty
              ? () => _run(BundlePurpose.comparison)
              : null,
          child: Text(departure ? '등록 목록과 사진 대조' : '복귀 사진 분석'),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (departure) ...[
          FilledButton(
            key: const Key('bundle-discovery'),
            onPressed: enabled ? () => _run(BundlePurpose.discovery) : null,
            child: const Text('사진에서 준비물 찾기'),
          ),
          TextButton(
            key: const Key('bundle-review'),
            onPressed: !c.busy && !_openingReview ? _review : null,
            child: Text(_openingReview ? '후보 확인 중…' : '추가 대기 후보 검토'),
          ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('기존 목록 대조 (선택)'),
            children: [comparison],
          ),
        ] else
          comparison,
        if (c.busy && c.activityFor(widget.tripId, widget.stage) == null)
          Text(c.writing ? '변경 사항 저장 중…' : '진행 중인 작업이 끝나면 분석할 수 있어요.'),
        if (c.hasUnsavedResult)
          OutlinedButton(
            onPressed: !c.busy
                ? () => _run(
                    departure
                        ? BundlePurpose.discovery
                        : BundlePurpose.comparison,
                    retry: true,
                  )
                : null,
            child: const Text('받은 결과만 다시 저장'),
          ),
        if (c.error != null)
          Semantics(
            liveRegion: true,
            child: Text(
              c.error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (value?.latestState != null &&
            value!.latestState != AnalysisRunState.succeeded &&
            value.latestState != AnalysisRunState.pending)
          Text(
            '최근 대조: ${value.latestFailureCode == null ? '중단됨' : AnalysisFailure(value.latestFailureCode!).message}',
          ),
      ],
    );
  }
}

class BundleResultRow extends StatelessWidget {
  const BundleResultRow({
    super.key,
    required this.coordinator,
    required this.tripId,
    required this.stage,
    required this.item,
  });
  final BundleCoordinator coordinator;
  final int tripId;
  final ChecklistStage stage;
  final PackingItem item;
  Future<void> _edit(BuildContext context, BundleItemResult result) async {
    AnalysisVerdict? selected = result.effective;
    String? error;
    await showDialog<void>(
      context: context,
      useRootNavigator: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('사진 판정 수정'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('직접 완료 체크는 바뀌지 않아요.'),
              RadioGroup<AnalysisVerdict>(
                groupValue: selected,
                onChanged: (v) => setState(() => selected = v),
                child: Column(
                  children: [
                    for (final value in AnalysisVerdict.values)
                      RadioListTile<AnalysisVerdict>(
                        title: Text(value.label),
                        value: value,
                      ),
                  ],
                ),
              ),
              if (error != null) Text(error!),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('취소'),
            ),
            TextButton(
              onPressed: () async {
                try {
                  await resumeBundleStorageForRetry(coordinator);
                  await coordinator.setVerdict(tripId, stage, result, null);
                  if (context.mounted) Navigator.pop(context);
                } catch (failure) {
                  if (context.mounted) {
                    setState(
                      () => error = failure is AnalysisFailure
                          ? failure.storageFailure?.message ?? failure.message
                          : StorageFailure.classify(
                              failure,
                              write: true,
                            ).message,
                    );
                  }
                }
              },
              child: const Text('원래 사진 판정 복원'),
            ),
            FilledButton(
              onPressed: () async {
                try {
                  await resumeBundleStorageForRetry(coordinator);
                  await coordinator.setVerdict(tripId, stage, result, selected);
                  if (context.mounted) Navigator.pop(context);
                } catch (failure) {
                  if (context.mounted) {
                    setState(
                      () => error = failure is AnalysisFailure
                          ? failure.storageFailure?.message ?? failure.message
                          : StorageFailure.classify(
                              failure,
                              write: true,
                            ).message,
                    );
                  }
                }
              },
              child: const Text('저장'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final value = coordinator.overview(tripId, stage),
        result = value?.results[item.id];
    final mapping = value?.mappings
        .where((m) => m.itemId == item.id)
        .firstOrNull;
    final siblings = mapping?.kind == null
        ? 0
        : value!.mappings.where((m) => m.kind == mapping!.kind).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: result == null
          ? Text(mapping?.kind == null ? '사진 판정: 지원 외 · 수동 점검' : '사진 판정: 미분석')
          : ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(
                '사진 판정: ${result.effective.label}${result.override == null ? '' : ' · 사용자 수정'}',
              ),
              children: [
                Text('여러 사진을 종합한 원래 판정: ${result.original.label}'),
                if (siblings > 1)
                  Text('동일 종류 $siblings항목 · 사진으로 어느 항목/수량인지는 구분할 수 없어요.'),
                for (final f in result.findings)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '사진 ${f.slot.substring(1)} · 원래 AI: ${f.finding.verdict.label}',
                    ),
                    subtitle: Text(f.finding.reason),
                  ),
                Text('분석 ${_time(result.completedAtUtcMs)}'),
                ExpansionTile(
                  title: const Text('분석 정보'),
                  children: [
                    Text('모델: ${result.model}'),
                    Text('사진 종합 기준: ${result.aggregationVersion}'),
                  ],
                ),
                TextButton(
                  onPressed: coordinator.busy
                      ? null
                      : () => _edit(context, result),
                  child: const Text('사진 판정 수정/복원'),
                ),
              ],
            ),
    );
  }
}

class _CandidateDraft {
  _CandidateDraft(this.kind, this.verdict, bool conflict)
    : name = TextEditingController(text: kind.label),
      quantity = TextEditingController(text: '1'),
      memo = TextEditingController(),
      selected = verdict == AnalysisVerdict.seen && !conflict;
  final AnalysisKind kind;
  final AnalysisVerdict verdict;
  final TextEditingController name, quantity, memo;
  bool selected, expanded = false, confirmed = false, duplicate = false;
  BundleDiscoveryChoice get choice => BundleDiscoveryChoice(
    kind: kind,
    name: name.text,
    quantity: int.tryParse(quantity.text.trim()) ?? 0,
    memo: memo.text,
    selected: selected,
    allowDuplicate: duplicate,
    quantityConfirmed: confirmed,
  );
  void dispose() {
    name.dispose();
    quantity.dispose();
    memo.dispose();
  }
}

class BundleDiscoveryDialog extends StatefulWidget {
  const BundleDiscoveryDialog({
    super.key,
    required this.review,
    required this.onApply,
    required this.onRefresh,
    this.coordinator,
  });
  final BundleDiscoveryReview review;
  final BundleCoordinator? coordinator;
  final Future<DiscoveryReceipt> Function(
    BundleDiscoveryReview,
    List<BundleDiscoveryChoice>,
  )
  onApply;
  final Future<BundleDiscoveryReview?> Function() onRefresh;
  @override
  State<BundleDiscoveryDialog> createState() => _BundleDiscoveryDialogState();
}

class _BundleDiscoveryDialogState extends State<BundleDiscoveryDialog> {
  final _form = GlobalKey<FormState>();
  late BundleDiscoveryReview _review = widget.review;
  late final _drafts = [
    for (final kind in _review.request.kinds)
      if (_review.response.aggregate(kind) != AnalysisVerdict.notSeen)
        _CandidateDraft(
          kind,
          _review.response.aggregate(kind),
          _review.conflictsFor(kind, kind.label).isNotEmpty,
        ),
  ];
  bool _saving = false, _stale = false;
  String? _error;
  late Map<AnalysisKind, Set<String>> _lastCollisions;
  @override
  void initState() {
    super.initState();
    _lastCollisions = _collisionKeys();
  }

  bool _conflict(_CandidateDraft d) =>
      _review.conflictsFor(d.kind, d.name.text).isNotEmpty ||
      _drafts.any((o) => o != d && o.name.text.trim() == d.name.text.trim());
  Map<AnalysisKind, Set<String>> _collisionKeys() => {
    for (final d in _drafts)
      d.kind: {
        for (final item in _review.conflictsFor(d.kind, d.name.text))
          '${item.itemId}/${item.name}/${item.kind}/${item.revision}',
        for (final other in _drafts)
          if (other != d && other.name.text.trim() == d.name.text.trim())
            'kind:${other.kind.key}',
      },
  };
  Future<void> _save() async {
    if (_saving || _stale) return;
    final invalid = _drafts
        .where(
          (d) =>
              d.selected &&
              (d.name.text.trim().isEmpty ||
                  d.choice.quantity < 1 ||
                  !d.confirmed ||
                  (_conflict(d) && !d.duplicate)),
        )
        .toList();
    if (invalid.isNotEmpty) {
      setState(() {
        for (final d in invalid) {
          d.expanded = true;
        }
        _error = '선택한 후보의 이름·양의 수량과 수량 확인·별도 추가 동의를 확인해주세요.';
      });
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) _form.currentState?.validate();
      return;
    }
    if (!_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (widget.coordinator != null) {
        await resumeBundleStorageForRetry(widget.coordinator!);
      }
      final receipt = await widget.onApply(
        _review,
        _drafts.map((d) => d.choice).toList(),
      );
      if (mounted) Navigator.pop(context, receipt);
    } catch (e) {
      if (e is! AnalysisFailure ||
          (e.code != 'STALE_CONTEXT' &&
              e.code != 'DUPLICATE_CONFIRMATION_REQUIRED')) {
        if (mounted) {
          setState(() {
            _stale =
                e is AnalysisFailure &&
                (e.code == 'SESSION_CHANGED' || e.code == 'RECEIPT_MISMATCH');
            _error = e is AnalysisFailure
                ? e.storageFailure?.message ?? e.message
                : StorageFailure.classify(e, write: true).message;
          });
        }
        return;
      }
      try {
        final before = _collisionKeys(), fresh = await widget.onRefresh();
        if (!mounted) return;
        if (fresh == null || fresh.request.id != _review.request.id) {
          setState(() {
            _stale = true;
            _error = '사진이나 후보가 바뀌었어요. 닫고 최신 후보를 다시 열어주세요.';
          });
        } else {
          _review = fresh;
          final after = _collisionKeys();
          _lastCollisions = after;
          setState(() {
            for (final d in _drafts) {
              if (after[d.kind]!.difference(before[d.kind]!).isNotEmpty) {
                d.selected = false;
                d.duplicate = false;
              }
            }
            _error = e.message;
          });
        }
      } catch (_) {
        if (mounted) {
          setState(() => _error = '최신 목록을 확인하지 못했어요. 입력을 유지했으니 다시 시도해주세요.');
        }
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    for (final d in _drafts) {
      d.dispose();
    }
    super.dispose();
  }

  Widget _candidate(_CandidateDraft d) {
    final conflict = _conflict(d), enabled = !_saving && !_stale;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(),
        Row(
          children: [
            Expanded(
              child: CheckboxListTile(
                key: Key('bundle-select-${d.kind.key}'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text('${d.name.text} · 수량 ${d.quantity.text}'),
                subtitle: Text(
                  '${d.verdict.label} · ${d.confirmed ? '수량 확인함' : '미확인 수량'}${conflict ? ' · 중복' : ''}',
                ),
                value: d.selected,
                onChanged: enabled && (!conflict || d.duplicate)
                    ? (v) => setState(() => d.selected = v!)
                    : null,
              ),
            ),
            Semantics(
              expanded: d.expanded,
              child: IconButton(
                key: Key('bundle-expand-${d.kind.key}'),
                tooltip: '${d.kind.label} 상세 ${d.expanded ? '접기' : '펼치기'}',
                onPressed: enabled
                    ? () => setState(() => d.expanded = !d.expanded)
                    : null,
                icon: Icon(d.expanded ? Icons.expand_less : Icons.expand_more),
              ),
            ),
          ],
        ),
        CheckboxListTile(
          key: Key('bundle-confirm-quantity-${d.kind.key}'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text('수량 ${d.quantity.text}개 확인'),
          subtitle: const Text('AI가 센 수량이 아니에요. 직접 확인해주세요.'),
          value: d.confirmed,
          onChanged: enabled ? (v) => setState(() => d.confirmed = v!) : null,
        ),
        if (d.expanded) ...[
          Text('원래 묶음 판정: ${d.verdict.label} · 사진 수를 수량으로 합산하지 않아요.'),
          for (final entry in _review.response.photoFindings.entries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading:
                  widget.coordinator != null &&
                      _review.request.set.photos.length >
                          int.parse(entry.key.substring(1)) - 1
                  ? SizedBox(
                      width: 56,
                      height: 56,
                      child: Image.file(
                        widget.coordinator!.photos.files.objectFile(
                          _review
                              .request
                              .set
                              .photos[int.parse(entry.key.substring(1)) - 1]
                              .id,
                        ),
                        cacheWidth: 256,
                        fit: BoxFit.cover,
                        semanticLabel: '근거 사진 ${entry.key.substring(1)}',
                        errorBuilder: (_, _, _) =>
                            const Icon(Icons.broken_image_outlined),
                      ),
                    )
                  : null,
              title: Text(
                '사진 ${entry.key.substring(1)} · 원래 AI ${entry.value[d.kind]!.verdict.label}',
              ),
              subtitle: Text(entry.value[d.kind]!.reason),
              onTap:
                  widget.coordinator != null &&
                      _review.request.set.photos.length >
                          int.parse(entry.key.substring(1)) - 1
                  ? () => _zoom(
                      context,
                      widget.coordinator!,
                      _review.request.set.photos[int.parse(
                            entry.key.substring(1),
                          ) -
                          1],
                      int.parse(entry.key.substring(1)),
                    )
                  : null,
            ),
          const SizedBox(height: 12),
          TextFormField(
            key: Key('bundle-name-${d.kind.key}'),
            controller: d.name,
            enabled: enabled,
            decoration: const InputDecoration(labelText: '준비물 이름'),
            validator: (v) =>
                d.selected && v!.trim().isEmpty ? '이름을 입력해주세요.' : null,
            onChanged: (_) {
              setState(() {
                final after = _collisionKeys();
                for (final other in _drafts) {
                  if (after[other.kind]!
                      .difference(_lastCollisions[other.kind]!)
                      .isNotEmpty) {
                    other.selected = false;
                    other.duplicate = false;
                  }
                }
                _lastCollisions = after;
              });
            },
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: Key('bundle-quantity-${d.kind.key}'),
            controller: d.quantity,
            enabled: enabled,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: '희망 수량',
              helperText: '초기1은 AI가 센 수량이 아닌 편집 전 기본값이에요.',
            ),
            onChanged: (_) => setState(() => d.confirmed = false),
            validator: (v) => d.selected && (int.tryParse(v!.trim()) ?? 0) < 1
                ? '양의 정수를 입력해주세요.'
                : null,
          ),
          TextFormField(
            controller: d.memo,
            enabled: enabled,
            minLines: 1,
            maxLines: 3,
            decoration: const InputDecoration(labelText: '메모 (선택)'),
          ),
          if (conflict)
            CheckboxListTile(
              key: Key('bundle-duplicate-${d.kind.key}'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('별도 항목 추가'),
              subtitle: const Text('기존 동종·동명 항목과 다른 후보를 합치지 않고 새 항목으로 추가해요.'),
              value: d.duplicate,
              onChanged: enabled
                  ? (v) => setState(() {
                      d.duplicate = v!;
                      d.selected = v;
                    })
                  : null,
            ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = _drafts.where((d) => d.selected).length;
    return PopScope(
      canPop: !_saving,
      child: Dialog(
        insetPadding: const EdgeInsets.all(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540, maxHeight: 720),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Form(
                    key: _form,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '추가할 준비물 검토',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          '사진에서 찾은 종류의 초안이에요. 소유 여부와 실제 수량을 확인해주세요. 추가해도 직접 완료 체크는 바뀌지 않아요.',
                        ),
                        if (_drafts.isEmpty)
                          const Text('추가할 후보가 없어요. 수동 등록과 점검은 계속할 수 있어요.'),
                        for (final d in _drafts) _candidate(d),
                        if (_error != null)
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              _error!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(8),
                child: OverflowBar(
                  spacing: 8,
                  overflowSpacing: 4,
                  alignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: _saving ? null : () => Navigator.pop(context),
                      child: const Text('취소'),
                    ),
                    FilledButton(
                      key: const Key('bundle-apply'),
                      onPressed: _saving || _stale || count == 0 ? null : _save,
                      child: Text(_saving ? '추가 중…' : '선택 $count개 추가'),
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
