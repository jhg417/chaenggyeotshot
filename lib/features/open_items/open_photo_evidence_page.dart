import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../analysis/analysis_models.dart';
import '../bundles/bundle_coordinator.dart';
import '../bundles/bundle_models.dart';
import '../bundles/bundle_widgets.dart';
import '../photos/evidence_photo_controls.dart';
import '../photos/photo_evidence_box.dart';
import '../photos/photo_file_store.dart';
import '../photos/photo_models.dart';
import '../photos/photo_zoom_viewer.dart';
import '../storage/storage_failure.dart';
import '../trips/journey_style.dart';
import '../trips/return_review_models.dart';
import '../trips/trip_models.dart';
import 'open_models.dart';

typedef _Evidence = ({int number, StagePhoto? photo, AnalysisFinding finding});

Future<void> showOpenPhotoEvidence(
  BuildContext context, {
  required BundleCoordinator? coordinator,
  required Trip trip,
  required ChecklistStage stage,
  required PackingItem item,
  required String? qualifier,
  required Listenable changes,
  required bool Function() isCurrent,
  ReturnCheckReview? returnReview,
  PhotoFileStore? files,
  ValueChanged<OpenResult>? onVerdictSaved,
}) async {
  final reduced = MediaQuery.disableAnimationsOf(context);
  final theme = Theme.of(context);
  final route = PageRouteBuilder<void>(
    transitionDuration: Duration(milliseconds: reduced ? 0 : 210),
    reverseTransitionDuration: Duration(milliseconds: reduced ? 0 : 170),
    pageBuilder: (_, _, _) => Theme(
      data: theme.copyWith(colorScheme: journeySheetColors(theme.colorScheme)),
      child: _OpenPhotoEvidencePage(
        coordinator: coordinator,
        trip: trip,
        stage: stage,
        item: item,
        qualifier: qualifier,
        changes: changes,
        isCurrent: isCurrent,
        returnReview: returnReview,
        files: files ?? coordinator?.photos.files,
        onVerdictSaved: onVerdictSaved,
      ),
    ),
    transitionsBuilder: (_, animation, _, child) => reduced
        ? child
        : FadeTransition(
            opacity: animation.drive(CurveTween(curve: Curves.easeOutCubic)),
            child: child,
          ),
  );
  await Navigator.of(context).push(route);
  await route.completed;
}

class _OpenPhotoEvidencePage extends StatefulWidget {
  const _OpenPhotoEvidencePage({
    required this.coordinator,
    required this.trip,
    required this.stage,
    required this.item,
    required this.qualifier,
    required this.changes,
    required this.isCurrent,
    required this.returnReview,
    required this.files,
    required this.onVerdictSaved,
  });

  final BundleCoordinator? coordinator;
  final Trip trip;
  final ChecklistStage stage;
  final PackingItem item;
  final String? qualifier;
  final Listenable changes;
  final bool Function() isCurrent;
  final ReturnCheckReview? returnReview;
  final PhotoFileStore? files;
  final ValueChanged<OpenResult>? onVerdictSaved;

  @override
  State<_OpenPhotoEvidencePage> createState() => _OpenPhotoEvidencePageState();
}

class _OpenPhotoEvidencePageState extends State<_OpenPhotoEvidencePage> {
  BundleCoordinator? get _coordinator => widget.coordinator;
  OpenOverview? get _overview =>
      _coordinator?.openOverview(widget.trip.id, widget.stage);
  OpenResult? get _liveResult =>
      _overview?.results[widget.item.id] ??
      _overview?.staleResults[widget.item.id];
  OpenResult? get _result {
    final snapshot = widget.returnReview;
    if (snapshot == null) return _liveResult;
    final expected =
        snapshot.openAnalysis?.results[widget.item.id] ??
        snapshot.openAnalysis?.staleResults[widget.item.id];
    return expected != null && _sameResult(expected, _liveResult)
        ? _liveResult
        : expected;
  }

  BundleAnalysisOverview? get _bundleOverview => widget.returnReview == null
      ? _coordinator?.overview(widget.trip.id, widget.stage)
      : widget.returnReview!.bundleAnalysis;

  AnalysisItemResult? get _single {
    final snapshot = widget.returnReview;
    if (snapshot != null) {
      return snapshot.bundleAnalysis == null
          ? snapshot.analysis.results[widget.item.id]
          : null;
    }
    return _bundleOverview?.set.isLegacy == true
        ? _coordinator?.legacy
              ?.overview(widget.trip.id, widget.stage)
              ?.results[widget.item.id]
        : null;
  }

  String? get _ownerId => widget.returnReview?.ownerId ?? _coordinator?.ownerId;
  String get _stage => widget.stage == ChecklistStage.departure ? '출발' : '복귀';
  String get _itemName => [widget.item.name, ?widget.qualifier].join(' · ');

  final _storage = PageStorageBucket();
  int? _selectedNumber;
  OpenResult? _editing;
  AnalysisVerdict? _choice;
  bool _saving = false;
  bool _zooming = false;
  String? _error;

  StagePhoto? _matchingPhoto(BundlePhotoSet? set, int number, String id) {
    if (set == null ||
        set.ownerId != _ownerId ||
        set.tripId != widget.trip.id ||
        set.stage != widget.stage ||
        number < 1 ||
        number > set.photos.length) {
      return null;
    }
    final photo = set.photos[number - 1];
    return photo.id == id &&
            photo.ownerId == set.ownerId &&
            photo.tripId == set.tripId &&
            photo.stage == set.stage
        ? photo
        : null;
  }

  List<_Evidence> _photos(OpenResult? result) {
    if (result != null) {
      final archived =
          result.analysisPhotos ??
          (widget.returnReview == null
                  ? _overview
                  : widget.returnReview!.openAnalysis)
              ?.set;
      return [
        for (final row in result.findings)
          (
            number: int.parse(row.slot.substring(1)),
            photo: archived?.contextKey == result.photoContextKey
                ? _matchingPhoto(
                    archived,
                    int.parse(row.slot.substring(1)),
                    row.photoId,
                  )
                : null,
            finding: row.finding,
          ),
      ];
    }
    final legacy = _bundleOverview;
    final bundle = legacy?.results[widget.item.id];
    if (bundle != null) {
      return [
        for (final row in bundle.findings)
          (
            number: int.parse(row.slot.substring(1)),
            photo: legacy?.set.setId == bundle.setId
                ? _matchingPhoto(
                    legacy?.set,
                    int.parse(row.slot.substring(1)),
                    row.photoId,
                  )
                : null,
            finding: row.finding,
          ),
      ];
    }
    final single = _single;
    final photo = widget.returnReview == null
        ? legacy?.set.legacyPhoto
        : widget.returnReview!.photo;
    if (single == null) return const [];
    return [
      (
        number: 1,
        photo:
            photo?.id == single.photoId &&
                photo?.ownerId == _ownerId &&
                photo?.tripId == widget.trip.id &&
                photo?.stage == widget.stage
            ? photo
            : null,
        finding: AnalysisFinding(single.original, single.reason),
      ),
    ];
  }

  bool _sameResult(OpenResult expected, OpenResult? current) =>
      current != null &&
      current.analysisId == expected.analysisId &&
      current.subjectKey == expected.subjectKey &&
      current.photoContextKey == expected.photoContextKey &&
      current.profileRevision == expected.profileRevision &&
      current.contextRevision == expected.contextRevision &&
      current.stale == expected.stale;

  bool _editable(OpenResult? result) =>
      widget.isCurrent() &&
      result != null &&
      !result.stale &&
      _sameResult(result, _liveResult) &&
      _coordinator?.busy == false &&
      _coordinator?.hasUnsavedResult == false &&
      _overview?.latestState != AnalysisRunState.pending &&
      _overview?.discoveryState != AnalysisRunState.pending;

  Future<void> _save({bool restore = false}) async {
    final expected = _editing;
    final coordinator = _coordinator;
    if (_saving ||
        expected == null ||
        coordinator == null ||
        !_editable(_result)) {
      return;
    }
    if (!_sameResult(expected, _result) ||
        expected.override != _result?.override ||
        expected.userUpdatedAtUtcMs != _result?.userUpdatedAtUtcMs) {
      setState(() => _error = const AnalysisFailure('STALE_CONTEXT').message);
      return;
    }
    if (restore ? expected.override == null : _choice == expected.effective) {
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await resumeBundleStorageForRetry(coordinator);
      if (!mounted || !widget.isCurrent()) {
        throw const AnalysisFailure('SESSION_CHANGED');
      }
      await coordinator.setOpenVerdict(
        widget.trip.id,
        widget.stage,
        expected,
        restore ? null : _choice,
      );
      if (!mounted || !widget.isCurrent()) return;
      final updated = _result;
      final override = restore || _choice == expected.original ? null : _choice;
      final confirmed =
          updated != null &&
          _sameResult(expected, updated) &&
          updated.override == override;
      if (confirmed) widget.onVerdictSaved?.call(updated);
      setState(() {
        if (confirmed) {
          _editing = null;
        } else {
          _error = '판정은 저장했어요. 목록에서 근거를 다시 열어 확인해 주세요.';
        }
      });
    } catch (failure) {
      if (mounted) {
        setState(() {
          _error = failure is AnalysisFailure
              ? failure.storageFailure?.message ?? failure.message
              : StorageFailure.classify(failure, write: true).message;
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openPhoto(
    _Evidence evidence,
    OpenResult? result,
    PhotoEvidenceBox? box,
    BuildContext thumbnail,
  ) async {
    final photo = evidence.photo;
    final files = widget.files;
    bool current() {
      if (!mounted || !widget.isCurrent()) return false;
      final latest = _result;
      if (result == null ? latest != null : !_sameResult(result, latest)) {
        return false;
      }
      final entries = _photos(latest);
      final selected =
          entries
              .where((entry) => entry.number == _selectedNumber)
              .firstOrNull ??
          entries.firstOrNull;
      return selected?.number == evidence.number &&
          selected?.photo?.id == photo?.id;
    }

    if (_zooming || photo == null || files == null || !current()) return;
    _zooming = true;
    try {
      await showStagePhotoZoom(
        context,
        files,
        photo,
        evidence.number,
        isCurrent: current,
        photoContext: result?.stale != false ? '지난 분석 당시' : '분석 당시',
        box: box,
        markerLabel: _itemName,
        markerColor: _markerBlue,
        thumbnail: thumbnail,
      );
    } finally {
      _zooming = false;
    }
  }

  void _back() {
    if (_saving) return;
    if (_editing != null) {
      setState(() => _editing = null);
    } else {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.changes,
    builder: (context, _) {
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      final result = _result;
      final editing = _editing;
      final valid = widget.isCurrent();
      return PopScope(
        canPop: !_saving && editing == null,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && editing != null && !_saving) _back();
        },
        child: Scaffold(
          backgroundColor: colors.surface,
          body: Column(
            children: [
              AnnotatedRegion<SystemUiOverlayStyle>(
                value: SystemUiOverlayStyle.light.copyWith(
                  statusBarColor: Colors.transparent,
                ),
                child: Material(
                  color: colors.primary,
                  child: SafeArea(
                    bottom: false,
                    minimum: const EdgeInsets.only(left: 4, right: 16),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: MaterialLocalizations.of(context)
                              .backButtonTooltip,
                          onPressed: _saving ? null : _back,
                          color: colors.onPrimary,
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
                                    editing == null ? '사진 판정 근거' : '사진 판정 수정',
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          color: colors.onPrimary,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                ),
                                Text(
                                  '${widget.trip.name} · $_stage 점검',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.onPrimary.withValues(
                                      alpha: .83,
                                    ),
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
                child: PageStorage(
                  bucket: _storage,
                  child: AnimatedSwitcher(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 150),
                    layoutBuilder: (current, _) =>
                        current ?? const SizedBox.shrink(),
                    child: ListView(
                      key: PageStorageKey(editing != null),
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                      children: [
                        Text(
                          _itemName,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (!valid)
                          const Text('점검 화면이 바뀌었어요. 목록에서 근거를 다시 열어주세요.')
                        else if (editing != null)
                          ..._editor(context, editing)
                        else
                          ..._details(context, result),
                      ],
                    ),
                  ),
                ),
              ),
              SafeArea(
                top: false,
                minimum: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: editing == null
                        ? _back
                        : _saving ||
                              !_editable(result) ||
                              _choice == editing.effective
                        ? null
                        : _save,
                    child: Text(
                      editing == null
                          ? (widget.returnReview == null
                                ? '목록으로 돌아가기'
                                : '복귀 점검으로 돌아가기')
                          : _saving
                          ? '저장 중…'
                          : '판정 저장',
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

  List<Widget> _details(BuildContext context, OpenResult? result) {
    final colors = Theme.of(context).colorScheme;
    final legacy = _bundleOverview;
    final bundle = legacy?.results[widget.item.id];
    final single = _single;
    final verdict = result?.effective;
    final (label, icon, color) = switch ((result?.stale, verdict)) {
      (true, _) => ('재분석 필요', Icons.history_rounded, const Color(0xff88601c)),
      (null, _) => ('지난 분석', Icons.history_rounded, colors.onSurfaceVariant),
      (_, AnalysisVerdict.seen) => (
        '확인됨',
        Icons.check_circle_outline,
        const Color(0xff32634d),
      ),
      (_, AnalysisVerdict.notSeen) => (
        AnalysisVerdict.notSeen.label,
        Icons.remove_circle_outline,
        colors.onSurfaceVariant,
      ),
      _ => ('판단 불확실', Icons.help_outline, colors.onSurfaceVariant),
    };
    final photos = _photos(result);
    final selected =
        photos.where((p) => p.number == _selectedNumber).firstOrNull ??
        photos.firstOrNull;
    final original = result?.original ?? bundle?.original ?? single?.original;
    final previous = result?.stale == true
        ? verdict
        : result == null
        ? bundle?.effective ?? single?.effective
        : null;
    final userVerdict = result == null
        ? bundle?.override ?? single?.override
        : result.override;
    final verdictScope = result?.stale == false && photos.length > 1
        ? '사진 ${photos.length}장 종합 판정'
        : previous == null && userVerdict != null
        ? '사진 판정'
        : 'AI 사진 판정';
    final time =
        result?.completedAtUtcMs ??
        bundle?.completedAtUtcMs ??
        single?.completedAtUtcMs;
    final comparisonName =
        result?.comparisonName ?? bundle?.kind.label ?? single?.kind.label;
    final evidenceMotion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    return [
      _VerdictStatus(label: '$verdictScope · $label', icon: icon, color: color),
      if (previous != null) _note(context, '지난 판정 · ${previous.label}'),
      if (userVerdict != null)
        _note(context, previous != null ? '지난 판정은 사용자가 수정했어요.' : '사용자가 수정한 판정'),
      if (result?.indistinguishable == true)
        _note(context, '이름이 같은 물품을 사진에서 구별하기 어려웠어요.'),
      const SizedBox(height: 16),
      _section(context, '분석 근거'),
      if (photos.length > 1 && selected != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: EvidencePhotoControl(
            numbers: photos.map((entry) => entry.number).toList(),
            selected: selected.number,
            duration: evidenceMotion,
            onSelected: (number) {
              if (number != selected.number && !_zooming) {
                setState(() => _selectedNumber = number);
              }
            },
          ),
        ),
      if (selected == null)
        _note(context, '확인할 수 있는 분석 근거 사진이 없어요.')
      else
        AnimatedSize(
          duration: evidenceMotion,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(
            duration: evidenceMotion,
            transitionBuilder: (child, motion) =>
                _EvidenceMotion(animation: motion, child: child),
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.topCenter,
              children: [
                for (final old in previous)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    child: IgnorePointer(child: ExcludeSemantics(child: old)),
                  ),
                ?current,
              ],
            ),
            child: _SelectedEvidence(
              key: ValueKey((
                result?.analysisId,
                selected.number,
                selected.photo?.id,
              )),
              photos: photos.map((entry) => entry.photo).nonNulls.toList(),
              selected: selected,
              files: widget.files,
              stage: _stage,
              itemName: _itemName,
              box:
                  (result?.stale != false && widget.returnReview == null) ||
                      result?.indistinguishable == true
                  ? null
                  : selected.finding.box,
              open: (anchor, box) => _openPhoto(selected, result, box, anchor),
            ),
          ),
        ),
      const SizedBox(height: 16),
      if (comparisonName != null || original != null || time != null) ...[
        _section(context, '분석 정보'),
        const SizedBox(height: 4),
        if (comparisonName != null)
          _fact(
            context,
            '대조 이름',
            [
              comparisonName,
              if (result?.hint.isNotEmpty == true) result!.hint,
            ].join(' · '),
          ),
        if (original != null) _fact(context, '원래 AI 판정', original.label),
        if (time != null) _fact(context, '분석 시각', _minute(time)),
        const SizedBox(height: 10),
      ],
      if (result?.stale == false)
        ListTile(
          contentPadding: EdgeInsets.zero,
          minTileHeight: 48,
          leading: const Icon(Icons.edit_outlined, size: 19),
          trailing: const Icon(Icons.chevron_right, size: 20),
          title: const Text('사진 판정 수정/복원'),
          enabled: _editable(result),
          onTap: _editable(result)
              ? () => setState(() {
                  _editing = result;
                  _choice = result!.effective;
                  _error = null;
                })
              : null,
        ),
      _advice(context),
    ];
  }

  List<Widget> _editor(BuildContext context, OpenResult result) => [
    _fact(context, '원래 AI 판정', result.original.label),
    _fact(context, '현재 판정', result.effective.label),
    const SizedBox(height: 12),
    _section(context, '적용할 판정'),
    RadioGroup<AnalysisVerdict>(
      groupValue: _choice,
      onChanged: (value) {
        if (!_saving) setState(() => _choice = value);
      },
      child: Column(
        children: [
          for (final verdict in AnalysisVerdict.values)
            RadioListTile<AnalysisVerdict>(
              contentPadding: EdgeInsets.zero,
              enabled: !_saving,
              title: Text(verdict.label),
              value: verdict,
            ),
        ],
      ),
    ),
    Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        icon: const Icon(Icons.restore, size: 18),
        onPressed: !_saving && result.override != null && _editable(_result)
            ? () => _save(restore: true)
            : null,
        label: const Text('원래 AI 판정 복원'),
      ),
    ),
    if (_error case final error?)
      Semantics(
        liveRegion: true,
        child: Text(
          error,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ),
    _advice(context),
  ];
}

const _markerBlue = Color(0xff1955a5);

class _EvidenceMotion extends InheritedWidget {
  const _EvidenceMotion({required this.animation, required super.child});

  final Animation<double> animation;

  static Animation<double> of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_EvidenceMotion>()
          ?.animation ??
      kAlwaysCompleteAnimation;

  @override
  bool updateShouldNotify(_EvidenceMotion oldWidget) =>
      animation != oldWidget.animation;
}

class _SelectedEvidence extends StatelessWidget {
  const _SelectedEvidence({
    super.key,
    required this.photos,
    required this.selected,
    required this.files,
    required this.stage,
    required this.itemName,
    required this.box,
    required this.open,
  });

  final List<StagePhoto> photos;
  final _Evidence selected;
  final PhotoFileStore? files;
  final String stage, itemName;
  final PhotoEvidenceBox? box;
  final void Function(BuildContext, PhotoEvidenceBox?) open;

  @override
  Widget build(BuildContext context) {
    final motion = _EvidenceMotion.of(context);
    // Fade the copy out before the next photo's copy appears.
    final copy = motion.drive(CurveTween(curve: const Interval(.62, 1)));
    final photo = selected.photo;
    final files = this.files;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        FadeTransition(
          opacity: copy,
          child: Semantics(
            liveRegion: true,
            child: _informationRow(
              context,
              '분석 당시 $stage 사진 ${selected.number}',
              selected.finding.verdict.label,
              small: true,
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (photo == null || files == null)
          FadeTransition(
            opacity: copy,
            child: _note(context, '분석 당시 사진을 확인할 수 없어요.'),
          )
        else
          _EvidencePreview(
            files: files,
            photo: photo,
            photos: photos,
            box: box,
            label: itemName,
            open: open,
            imageOpacity: motion,
            copyOpacity: copy,
          ),
        const SizedBox(height: 8),
        FadeTransition(
          opacity: copy,
          child: EvidenceExplanation(selected.finding.reason),
        ),
      ],
    );
  }
}

class _EvidencePreview extends StatefulWidget {
  const _EvidencePreview({
    required this.files,
    required this.photo,
    required this.photos,
    required this.box,
    required this.label,
    required this.open,
    required this.imageOpacity,
    required this.copyOpacity,
  });

  final PhotoFileStore files;
  final StagePhoto photo;
  final List<StagePhoto> photos;
  final PhotoEvidenceBox? box;
  final String label;
  final void Function(BuildContext, PhotoEvidenceBox?) open;
  final Animation<double> imageOpacity, copyOpacity;

  @override
  State<_EvidencePreview> createState() => _EvidencePreviewState();
}

class _EvidencePreviewState extends State<_EvidencePreview> {
  late final _validation = widget.files.validateStored(widget.photo);
  late final _image = ResizeImage(
    FileImage(widget.files.objectFile(widget.photo.id)),
    width: 1024,
    height: 1024,
    policy: ResizeImagePolicy.fit,
  );
  final _anchor = GlobalKey();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final maxHeight = (MediaQuery.sizeOf(context).height * .29).clamp(
        120.0,
        232.0,
      );
      final height = widget.photos.fold<double>(0, (height, photo) {
        final fit =
            (constraints.maxWidth * photo.info.height / photo.info.width).clamp(
              0.0,
              maxHeight,
            );
        return fit > height ? fit : height;
      });
      final colors = Theme.of(context).colorScheme;
      final loading = SizedBox(
        height: height + 56,
        child: Center(child: _note(context, '분석 사진 불러오는 중…')),
      );
      final unavailable = _note(context, '분석 당시 사진을 읽을 수 없어요.');
      final box = widget.box;
      final action = box == null ? '분석 사진 보기' : '사진 확대 및 위치 확인';
      void open() {
        final anchor = _anchor.currentContext;
        if (anchor != null) widget.open(anchor, box);
      }

      final size = Size(
        widget.photo.info.width.toDouble(),
        widget.photo.info.height.toDouble(),
      );
      return FutureBuilder<void>(
        future: _validation,
        builder: (context, snapshot) {
          if (snapshot.hasError) return unavailable;
          if (snapshot.connectionState != ConnectionState.done) return loading;
          return Image(
            image: _image,
            fit: BoxFit.contain,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => unavailable,
            frameBuilder: (context, image, frame, synchronous) {
              if (frame == null && !synchronous) return loading;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FadeTransition(
                    opacity: widget.imageOpacity,
                    child: SizedBox(
                      height: height,
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: size.aspectRatio,
                          child: ClipRRect(
                            key: _anchor,
                            borderRadius: BorderRadius.circular(12),
                            child: Semantics(
                              button: true,
                              label: action,
                              child: GestureDetector(
                                onTap: open,
                                child: box == null
                                    ? image
                                    : PhotoEvidenceOverlay(
                                        imageSize: size,
                                        box: box,
                                        color: _markerBlue,
                                        label: widget.label,
                                        child: image,
                                      ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  FadeTransition(
                    opacity: widget.copyOpacity,
                    child: TextButton.icon(
                      key: ValueKey('evidence-zoom-${widget.photo.id}'),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        backgroundColor: colors.surfaceContainer,
                        foregroundColor: colors.onSurface,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.zoom_in, size: 20),
                      label: Text(action, textAlign: TextAlign.center),
                      onPressed: open,
                    ),
                  ),
                ],
              );
            },
          );
        },
      );
    },
  );
}

class _VerdictStatus extends StatelessWidget {
  const _VerdictStatus({
    required this.label,
    required this.icon,
    required this.color,
  });

  final String label;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, color: color, size: 20),
      const SizedBox(width: 8),
      Flexible(
        child: Text(
          label,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(color: color),
        ),
      ),
    ],
  );
}

Widget _section(BuildContext context, String label) => Semantics(
  header: true,
  child: Text(
    label,
    style: Theme.of(context).textTheme.titleMedium
        ?.copyWith(fontWeight: FontWeight.w700),
  ),
);

Widget _note(BuildContext context, String text) => Padding(
  padding: const EdgeInsets.only(top: 5),
  child: Text(
    text,
    style: Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
  ),
);

Widget _fact(BuildContext context, String label, String value) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 4),
  child: _informationRow(context, label, value),
);

Widget _informationRow(
  BuildContext context,
  String label,
  String value, {
  bool small = false,
}) {
  final theme = Theme.of(context);
  final style = small ? theme.textTheme.bodySmall : theme.textTheme.bodyMedium;
  final labelSize = style?.fontSize ?? 14;
  final largeText = MediaQuery.textScalerOf(context).scale(labelSize) > 18;
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        flex: small || largeText ? 3 : 2,
        child: Text(
          label,
          style: style?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        flex: small ? 2 : 3,
        child: Text(
          value,
          textAlign: TextAlign.end,
          style: small ? style?.copyWith(fontWeight: FontWeight.w700) : style,
        ),
      ),
    ],
  );
}

Widget _advice(BuildContext context) {
  final colors = Theme.of(context).colorScheme;
  return Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.info_outline, size: 17, color: colors.onSurfaceVariant),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            'AI 사진 판정은 참고 정보예요. 실제 준비 여부는 직접 확인해 주세요.',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: colors.onSurfaceVariant),
          ),
        ),
      ],
    ),
  );
}

String _minute(int milliseconds) {
  final date = DateTime.fromMillisecondsSinceEpoch(
    milliseconds,
    isUtc: true,
  ).toLocal();
  String pair(int value) => value.toString().padLeft(2, '0');
  return '${date.year}.${pair(date.month)}.${pair(date.day)} · '
      '${pair(date.hour)}:${pair(date.minute)}';
}
