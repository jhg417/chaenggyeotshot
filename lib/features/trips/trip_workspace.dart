import '../records/inspection_record.dart';
import '../records/record_pages.dart';
import '../records/save_record_dialog.dart';
import '../records/record_evidence_coordinator.dart';
import '../records/record_evidence_files.dart';
import '../records/record_evidence_repository.dart';

import 'dart:async';

import '../photos/photo_coordinator.dart';
import '../photos/photo_widgets.dart';
import '../analysis/analysis_coordinator.dart';
import '../analysis/analysis_models.dart';
import '../analysis/analysis_widgets.dart';
import '../bundles/bundle_coordinator.dart';
import '../bundles/bundle_models.dart';
import '../bundles/bundle_widgets.dart';
import '../open_items/open_widgets.dart';
import '../open_items/open_models.dart';
import '../storage/storage_widgets.dart';

import 'package:flutter/material.dart';

import '../auth/auth_gateway.dart';
import 'trip_controller.dart';
import 'trip_detail_controller.dart';
import 'trip_models.dart';
import 'trip_repository.dart';
import 'registration_dialog.dart';
import 'confirmation_dialog.dart';
import 'return_targets_dialog.dart';
import 'return_review_dialog.dart';
import 'return_review_models.dart';
import 'checklist_widgets.dart';

Future<void> _resumeForSession(TripController session) async {
  session.ensureActive();
  await checkAndResumeStorage(session.repository);
  session.ensureActive();
}

class TripWorkspace extends StatefulWidget {
  const TripWorkspace({
    super.key,
    required this.user,
    required this.auth,
    required this.repository,
    this.photos,
    this.bundles,
    this.createAnalysis,
    this.isSessionCurrent,
  });
  final bool Function()? isSessionCurrent;
  final AuthUser user;
  final AuthGateway auth;
  final TripRepository repository;
  final PhotoCoordinator? photos;
  final BundleCoordinator? bundles;
  final AnalysisCoordinator Function(String ownerId)? createAnalysis;
  @override
  State<TripWorkspace> createState() => _TripWorkspaceState();
}

class _TripWorkspaceState extends State<TripWorkspace> {
  final _navigator = GlobalKey<NavigatorState>();
  final _routes = RouteObserver<PageRoute<dynamic>>();
  late final _analysis = widget.createAnalysis?.call(widget.user.id);
  late final _evidence =
      widget.photos != null && widget.repository is RecordEvidenceRepository
      ? RecordEvidenceCoordinator(
          repository: widget.repository as RecordEvidenceRepository,
          files: RecordEvidenceFiles(widget.photos!.files),
          isSessionCurrent: widget.isSessionCurrent,
        )
      : null;
  late final _controller = TripController(
    ownerId: widget.user.id,
    repository: widget.repository,
    onTripDeleted: widget.photos?.cleanUnused,
  )..load();
  String? _offeredRecovery;
  String? _offeredBundleRecovery;
  @override
  void initState() {
    super.initState();
    final evidence = _evidence;
    if (evidence != null) unawaited(evidence.cleanup());
    widget.photos?.addListener(_photoChanged);
    _photoChanged();
  }

  void _photoChanged() {
    final photos = widget.photos;
    final recovery = photos?.bundleRecovery;
    final bundles = widget.bundles;
    if (recovery != null &&
        bundles != null &&
        recovery.ownerId == widget.user.id &&
        _offeredBundleRecovery != recovery.editKey) {
      _offeredBundleRecovery = recovery.editKey;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted ||
            !_controller.active ||
            widget.isSessionCurrent?.call() == false) {
          return;
        }
        final navigatorContext = _navigator.currentState?.context;
        if (navigatorContext != null) {
          await showBundleEditor(
            navigatorContext,
            bundles,
            recovery.tripId,
            recovery.stage,
            recovered: recovery,
          );
        }
      });
    }
    final pending = photos?.request;
    if (photos == null ||
        pending == null ||
        !photos.recovered ||
        photos.candidate == null ||
        pending.ownerId != widget.user.id ||
        _offeredRecovery == pending.token) {
      return;
    }
    _offeredRecovery = pending.token;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final trips = await widget.repository.listTrips(widget.user.id);
        if (!mounted ||
            photos.request?.token != pending.token ||
            !_controller.active) {
          return;
        }
        final trip = trips
            .where((trip) => trip.id == pending.tripId)
            .firstOrNull;
        if (trip == null) {
          await photos.cancel(pending.token);
          return;
        }
        await _navigator.currentState?.push(
          MaterialPageRoute<void>(
            builder: (_) => PhotoPreviewPage(
              photos: photos,
              session: _controller,
              tripName: trip.name,
            ),
          ),
        );
      } catch (_) {
        await photos.cancel(pending.token).catchError((Object _) {});
      }
    });
  }

  @override
  void dispose() {
    widget.photos?.removeListener(_photoChanged);
    _analysis?.dispose();
    widget.bundles?.dispose();
    _evidence?.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NavigatorPopHandler<Object?>(
    onPopWithResult: (result) => _navigator.currentState!.maybePop(result),
    child: Navigator(
      key: _navigator,
      observers: [_routes],
      onGenerateRoute: (_) => MaterialPageRoute<void>(
        builder: (_) => _TripsPage(
          controller: _controller,
          auth: widget.auth,
          email: widget.user.email,
          photos: widget.photos,
          analysis: _analysis,
          bundles: widget.bundles,
          routes: _routes,
          evidence: _evidence,
        ),
      ),
    ),
  );
}

class _TripsPage extends StatefulWidget {
  const _TripsPage({
    required this.controller,
    required this.auth,
    required this.email,
    this.photos,
    this.analysis,
    this.bundles,
    this.routes,
    this.evidence,
  });
  final TripController controller;
  final AuthGateway auth;
  final String email;
  final PhotoCoordinator? photos;
  final AnalysisCoordinator? analysis;
  final BundleCoordinator? bundles;
  final RouteObserver<PageRoute<dynamic>>? routes;
  final RecordEvidenceCoordinator? evidence;
  @override
  State<_TripsPage> createState() => _TripsPageState();
}

class _TripsPageState extends State<_TripsPage> {
  bool _signingOut = false;
  Future<void> _signOut() async {
    if (_signingOut) return;
    setState(() => _signingOut = true);
    try {
      await widget.auth.signOut();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('로그아웃하지 못했어요. 다시 시도해주세요.')),
        );
      }
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  Future<void> _create() => showDialog<void>(
    context: context,
    useRootNavigator: false,
    barrierDismissible: false,
    builder: (_) => RegistrationDialog(
      item: false,
      onResumeStorage: () => _resumeForSession(widget.controller),
      onCheckSavedList: () async {
        await _resumeForSession(widget.controller);
        return widget.controller.listRegistrationEntries();
      },
      onSave: (name, quantity, memo) async {
        await widget.controller.createTrip(name);
      },
    ),
  );
  Future<void> _edit(Trip trip) => showDialog<void>(
    context: context,
    useRootNavigator: false,
    barrierDismissible: false,
    builder: (_) => RegistrationDialog(
      item: false,
      editing: true,
      onResumeStorage: () => _resumeForSession(widget.controller),
      initialName: trip.name,
      onSave: (name, quantity, memo) async {
        await widget.controller.renameTrip(trip.id, name);
      },
    ),
  );
  Future<void> _delete(Trip trip) => showDialog<void>(
    context: context,
    useRootNavigator: false,
    barrierDismissible: false,
    builder: (_) => ConfirmationDialog(
      title: '여행 삭제',
      message: _tripDeleteMessage(trip),
      onConfirm: () => widget.controller.deleteTrip(trip.id),
    ),
  );

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([
      widget.controller,
      ?repositoryStorageListenable(widget.controller.repository),
    ]),
    builder: (context, _) {
      final controller = widget.controller;
      return PopScope(
        canPop: !controller.mutating,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('나의 여행'),
            actions: [
              IconButton(
                key: const Key('open-records'),
                tooltip: '점검 기록',
                onPressed: controller.mutating
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => RecordListPage(
                            session: controller,
                            evidence: widget.evidence,
                          ),
                        ),
                      ),
                icon: const Icon(Icons.history),
              ),
              IconButton(
                tooltip: '로그아웃',
                onPressed: _signingOut || controller.mutating ? null : _signOut,
                icon: const Icon(Icons.logout),
              ),
            ],
          ),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RepositoryStorageBanner(
                repository: controller.repository,
                isSessionCurrent: () => controller.active,
                onResumed: controller.load,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
                child: Text(widget.email),
              ),
              if (controller.mutating)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 24),
                  child: Text('저장 중…'),
                ),
              if (controller.error != null && controller.trips.isNotEmpty)
                _ErrorNotice(
                  message: controller.error!,
                  retry: controller.load,
                ),
              Expanded(
                child: controller.loading && controller.trips.isEmpty
                    ? const Center(child: CircularProgressIndicator())
                    : controller.trips.isEmpty
                    ? _Message(
                        text:
                            controller.error ??
                            '아직 여행이 없어요.\n첫 여행을 만들고 준비물을 챙겨보세요.',
                        action: controller.error == null ? null : '다시 시도',
                        onAction: controller.load,
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                        itemCount: controller.trips.length,
                        separatorBuilder: (_, index) =>
                            const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final trip = controller.trips[index];
                          return Card(
                            child: ListTile(
                              leading: const Icon(Icons.luggage_outlined),
                              title: Text(trip.name),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('준비물 ${trip.itemCount}항목'),
                                  Wrap(
                                    spacing: 12,
                                    runSpacing: 4,
                                    children: [
                                      Text(
                                        '출발 ${trip.completedCount}/${trip.departureItemCount} 완료',
                                      ),
                                      Text(
                                        '복귀 ${trip.returnCompletedCount}/${trip.returnItemCount} 완료',
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              trailing: PopupMenuButton<String>(
                                key: Key('trip-menu-${trip.id}'),
                                tooltip: '${trip.name} 여행 메뉴',
                                enabled:
                                    !controller.mutating &&
                                    storageCanWrite(controller.repository),
                                onSelected: (value) {
                                  if (value == 'edit') {
                                    _edit(trip);
                                  } else {
                                    _delete(trip);
                                  }
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: 'edit',
                                    child: Text('이름 수정'),
                                  ),
                                  PopupMenuItem(
                                    value: 'delete',
                                    child: Text('여행 삭제'),
                                  ),
                                ],
                              ),
                              onTap: controller.mutating
                                  ? null
                                  : () async {
                                      await Navigator.of(context).push(
                                        MaterialPageRoute<void>(
                                          builder: (_) => _TripDetail(
                                            controller: controller,
                                            trip: trip,
                                            photos: widget.photos,
                                            analysis: widget.analysis,
                                            bundles: widget.bundles,
                                            routes: widget.routes,
                                            evidence: widget.evidence,
                                          ),
                                        ),
                                      );
                                      if (mounted) await controller.load();
                                    },
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed:
                !storageCanWrite(controller.repository) ||
                    controller.mutating ||
                    controller.loading ||
                    controller.error != null
                ? null
                : _create,
            icon: const Icon(Icons.add),
            label: const Text('여행 만들기'),
          ),
        ),
      );
    },
  );
}

String _tripDeleteMessage(Trip trip) =>
    '‘${trip.name}’을 삭제할까요?\n준비물 ${trip.itemCount}항목과 출발·복귀 체크도 함께 삭제되며 되돌릴 수 없습니다.\n저장된 점검 기록은 점검 기록 화면에 남아요.';

class _TripDetail extends StatefulWidget {
  const _TripDetail({
    required this.controller,
    required this.trip,
    this.photos,
    this.analysis,
    this.bundles,
    this.routes,
    this.evidence,
  });
  final TripController controller;
  final Trip trip;
  final PhotoCoordinator? photos;
  final AnalysisCoordinator? analysis;
  final BundleCoordinator? bundles;
  final RouteObserver<PageRoute<dynamic>>? routes;
  final RecordEvidenceCoordinator? evidence;
  @override
  State<_TripDetail> createState() => _TripDetailState();
}

class _TripDetailState extends State<_TripDetail> with RouteAware {
  int _reviewGeneration = 0;
  ChecklistStage _observedStage = ChecklistStage.departure;
  bool _openingReview = false;
  final _photoToolsKey = GlobalKey(debugLabel: 'trip-photo-tools');
  final _checklistScroll = ScrollController();

  Future<void> _showPhotoTools() async {
    for (
      var attempt = 0;
      _photoToolsKey.currentContext == null && attempt < 3;
      attempt++
    ) {
      if (!_checklistScroll.hasClients) return;
      _checklistScroll.jumpTo(_checklistScroll.position.maxScrollExtent);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
    final target = _photoToolsKey.currentContext;
    if (!mounted || target == null || !target.mounted) return;
    await Scrollable.ensureVisible(
      target,
      alignment: 0,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 250),
    );
    if (!mounted) return;
    // A lazy list may refine its extent as the destination is revealed.
    final settledTarget = _photoToolsKey.currentContext;
    if (settledTarget != null && settledTarget.mounted) {
      await Scrollable.ensureVisible(settledTarget, alignment: 0);
    }
  }

  late final _detail = TripDetailController(
    session: widget.controller,
    trip: widget.trip,
  );
  late final _changes = Listenable.merge([
    _detail,
    widget.controller,
    if (widget.photos != null) widget.photos!,
    if (widget.analysis != null) widget.analysis!,
    if (widget.bundles != null) widget.bundles!,
    ?repositoryStorageListenable(widget.controller.repository),
  ]);
  @override
  void initState() {
    super.initState();
    _detail.addListener(_analysisChanged);
    widget.photos?.addListener(_analysisChanged);
    _detail.load();
    _analysisChanged();
  }

  void _analysisChanged() {
    if (_observedStage != _detail.stage) {
      unawaited(widget.bundles?.cancelForTrip(widget.trip.id));
      unawaited(widget.analysis?.cancelForTrip(widget.trip.id));
      _observedStage = _detail.stage;
      ++_reviewGeneration;
      _detail.invalidateReturnReviews();
    }
    if (_detail.hasLoaded && !_detail.deleted) {
      unawaited(widget.analysis?.refreshTrip(widget.trip.id));
      unawaited(widget.bundles?.refreshTrip(widget.trip.id));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic>) widget.routes?.subscribe(this, route);
  }

  @override
  void didPushNext() {
    ++_reviewGeneration;
    _detail.invalidateReturnReviews();
    unawaited(widget.analysis?.cancelForTrip(widget.trip.id));
    unawaited(widget.bundles?.cancelForTrip(widget.trip.id));
  }

  @override
  void dispose() {
    ++_reviewGeneration;
    _detail.invalidateReturnReviews();
    widget.routes?.unsubscribe(this);
    _detail.removeListener(_analysisChanged);
    widget.photos?.removeListener(_analysisChanged);
    unawaited(widget.analysis?.cancelForTrip(widget.trip.id, notify: false));
    unawaited(widget.bundles?.cancelForTrip(widget.trip.id, notify: false));
    _detail.dispose();
    _checklistScroll.dispose();
    super.dispose();
  }

  Future<void> _editTrip() => showDialog<void>(
    context: context,
    useRootNavigator: false,
    barrierDismissible: false,
    builder: (_) => RegistrationDialog(
      item: false,
      editing: true,
      initialName: _detail.trip.name,
      onResumeStorage: () => _resumeForSession(widget.controller),
      onSave: (name, quantity, memo) => _detail.rename(name),
    ),
  );
  Future<void> _deleteTrip() async {
    final deleted = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: false,
      builder: (_) => ConfirmationDialog(
        title: '여행 삭제',
        message: _tripDeleteMessage(_detail.trip),
        onConfirm: _detail.deleteTrip,
      ),
    );
    if (mounted && deleted == true) Navigator.of(context).pop();
  }

  Future<void> _editItem(PackingItem item) => showDialog<void>(
    context: context,
    useRootNavigator: false,
    barrierDismissible: false,
    builder: (_) => RegistrationDialog(
      item: true,
      editing: true,
      returnOnly: item.isReturnOnly,
      initialName: item.name,
      initialQuantity: item.quantity,
      initialMemo: item.memo,
      onResumeStorage: () => _resumeForSession(widget.controller),
      onSave: (name, quantity, memo) =>
          _detail.updateItem(item.id, name, quantity, memo),
    ),
  );
  Future<void> _deleteItem(PackingItem item) => showDialog<void>(
    context: context,
    useRootNavigator: false,
    barrierDismissible: false,
    builder: (_) => ConfirmationDialog(
      title: '준비물 삭제',
      message: '‘${item.name}’을 삭제할까요?\n이 준비물의 출발·복귀 체크도 함께 삭제되며 되돌릴 수 없습니다.',
      onConfirm: () => _detail.deleteItem(item.id),
    ),
  );
  Future<void> _add() => showDialog<void>(
    context: context,
    useRootNavigator: false,
    barrierDismissible: false,
    builder: (_) => RegistrationDialog(
      item: true,
      returnOnly: _detail.returning,
      onResumeStorage: () => _resumeForSession(widget.controller),
      onCheckSavedList: () async {
        await _resumeForSession(widget.controller);
        return _detail.listRegistrationEntries();
      },
      onSave: _detail.addItem,
    ),
  );

  Future<void> _manageTargets() => showDialog<void>(
    context: context,
    useRootNavigator: false,
    barrierDismissible: false,
    builder: (_) => ReturnTargetsDialog(
      controller: _detail,
      onResumeStorage: () => _resumeForSession(widget.controller),
      onEdit: _editItem,
      onDelete: _deleteItem,
    ),
  );

  bool _reviewCurrent(int generation) =>
      mounted &&
      widget.controller.active &&
      !_detail.deleted &&
      _detail.returning &&
      generation == _reviewGeneration;

  bool _sameAnalysis(AnalysisOverview expected, AnalysisOverview? current) =>
      current != null &&
      current.photoId == expected.photoId &&
      current.latestRequestId == expected.latestRequestId &&
      current.latestState == AnalysisRunState.succeeded;
  bool _sameBundle(
    BundleAnalysisOverview expected,
    BundleAnalysisOverview? current,
  ) =>
      current != null &&
      current.set.contextKey == expected.set.contextKey &&
      current.latestRequestId == expected.latestRequestId &&
      current.latestState == AnalysisRunState.succeeded;

  Future<void> _openReturnReview({
    int? generation,
    AnalysisOverview? expectedAnalysis,
    BundleAnalysisOverview? expectedBundle,
    OpenOverview? expectedOpen,
  }) async {
    final selectedGeneration = generation ?? _reviewGeneration;
    if (_openingReview ||
        !_reviewCurrent(selectedGeneration) ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    bool sameOpen(OpenOverview? value) =>
        value != null &&
        expectedOpen != null &&
        value.set.contextKey == expectedOpen.set.contextKey &&
        value.latestRequestId == expectedOpen.latestRequestId &&
        value.latestState == AnalysisRunState.succeeded;
    bool expectedCurrent() =>
        (expectedOpen == null ||
            sameOpen(
              widget.bundles?.openOverview(
                widget.trip.id,
                ChecklistStage.returning,
              ),
            )) &&
        (expectedBundle == null ||
            _sameBundle(
              expectedBundle,
              widget.bundles?.overview(
                widget.trip.id,
                ChecklistStage.returning,
              ),
            )) &&
        (expectedAnalysis == null ||
            _sameAnalysis(
              expectedAnalysis,
              widget.analysis?.overview(
                widget.trip.id,
                ChecklistStage.returning,
              ),
            ));
    if (!expectedCurrent()) return;
    _openingReview = true;
    try {
      final review = await _detail.prepareReturnReview();
      if (!mounted ||
          !_reviewCurrent(selectedGeneration) ||
          !expectedCurrent() ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      if (expectedAnalysis != null &&
          !_sameAnalysis(expectedAnalysis, review.analysis)) {
        return;
      }
      if (expectedBundle != null &&
          !_sameBundle(expectedBundle, review.bundleAnalysis)) {
        return;
      }
      if (expectedOpen != null && !sameOpen(review.openAnalysis)) return;
      await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        barrierDismissible: false,
        builder: (_) => ReturnReviewDialog(
          review: review,
          onApply: (review, choices) async {
            if (!_reviewCurrent(selectedGeneration)) {
              throw const ReturnReviewStaleException();
            }
            await _resumeForSession(widget.controller);
            if (!_reviewCurrent(selectedGeneration)) {
              throw const ReturnReviewStaleException();
            }
            await _detail.applyReturnReview(review, choices);
          },
        ),
      );
    } catch (error) {
      if (mounted && _reviewCurrent(selectedGeneration)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is RegistrationException
                  ? error.message
                  : '복귀 체크리스트를 열지 못했어요. 다시 시도해주세요.',
            ),
          ),
        );
      }
    } finally {
      _detail.invalidateReturnReviews();
      _openingReview = false;
    }
  }

  Future<void> _saveRecord() async {
    final record = await showDialog<InspectionRecordDetail>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: false,
      builder: (_) =>
          SaveRecordDialog(detail: _detail, evidence: widget.evidence),
    );
    if (!mounted || record == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${stageLabel(record.summary.stage)} 기록을 저장했어요'),
        showCloseIcon: true,
        action: SnackBarAction(
          label: '기록 보기',
          onPressed: () {
            if (mounted && widget.controller.active) {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => RecordDetailPage(
                    session: widget.controller,
                    recordId: record.summary.id,
                    evidence: widget.evidence,
                  ),
                ),
              );
            }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _changes,
    builder: (context, _) {
      final busy = widget.controller.mutating || (widget.photos?.busy ?? false);
      final canWrite =
          !busy &&
          _detail.hasLoaded &&
          !_detail.loading &&
          !_detail.deleted &&
          storageCanWrite(widget.controller.repository);
      final visible = _detail.visibleItems;
      final openMode = widget.bundles?.openEnabled == true;
      final bundleMode =
          widget.bundles
              ?.overview(widget.trip.id, _detail.stage)
              ?.set
              .isLegacy ==
          false;
      final reviewGeneration = _reviewGeneration;
      return PopScope(
        canPop: !busy,
        child: Scaffold(
          appBar: AppBar(
            leading: IconButton(
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onPressed: busy ? null : () => Navigator.of(context).maybePop(),
              icon: const BackButtonIcon(),
            ),
            title: Text(_detail.trip.name),
            actions: [
              RepositoryStorageAction(
                repository: widget.controller.repository,
                isSessionCurrent: () => widget.controller.active,
                onResumed: () => _detail.load(),
              ),
              IconButton(
                key: const Key('trip-records'),
                tooltip: '이 여행 기록',
                onPressed: busy
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => RecordListPage(
                            session: widget.controller,
                            tripId: _detail.trip.id,
                            evidence: widget.evidence,
                          ),
                        ),
                      ),
                icon: const Icon(Icons.history),
              ),
              PopupMenuButton<String>(
                key: const Key('detail-menu'),
                tooltip: '여행 수정·삭제',
                enabled: canWrite,
                onSelected: (value) {
                  if (value == 'edit') {
                    _editTrip();
                  } else {
                    _deleteTrip();
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('여행 이름 수정')),
                  PopupMenuItem(value: 'delete', child: Text('여행 삭제')),
                ],
              ),
            ],
          ),
          body: !_detail.hasLoaded
              ? _detail.loading
                    ? const Center(child: CircularProgressIndicator())
                    : _Message(
                        text: _detail.loadError ?? '준비물을 불러오지 못했어요.',
                        action: '다시 시도',
                        onAction: _detail.load,
                      )
              : SafeArea(
                  bottom: false,
                  child: CustomScrollView(
                    controller: _checklistScroll,
                    key: ValueKey(
                      'checklist-${_detail.trip.id}-${_detail.stage.name}',
                    ),
                    slivers: [
                      SliverToBoxAdapter(
                        child: RepositoryStorageBanner(
                          repository: widget.controller.repository,
                          isSessionCurrent: () => widget.controller.active,
                          onResumed: () => _detail.load(),
                        ),
                      ),
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                        sliver: SliverToBoxAdapter(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ChecklistStageSelector(
                                stage: _detail.stage,
                                onChanged: busy ? null : _detail.changeStage,
                              ),
                              const SizedBox(height: 20),
                              ChecklistSummary(
                                stage: _detail.stage,
                                total: _detail.targetItems.length,
                                completed: _detail.completedCount,
                                progress: _detail.progress,
                              ),
                              const SizedBox(height: 12),
                              if (!_detail.returning &&
                                  widget.photos != null) ...[
                                OutlinedButton.icon(
                                  key: const Key('departure-photo-shortcut'),
                                  onPressed: canWrite ? _showPhotoTools : null,
                                  icon: const Icon(
                                    Icons.add_photo_alternate_outlined,
                                  ),
                                  label: const Text('사진으로 목록 만들기'),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '사진을 추가한 뒤 준비물을 찾고, 이름·수량을 확인해요.',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                                const SizedBox(height: 8),
                              ],
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  ChoiceChip(
                                    key: const Key('filter-all'),
                                    label: Text(
                                      '전체 ${_detail.targetItems.length}',
                                    ),
                                    showCheckmark: false,
                                    selected: !_detail.onlyIncomplete,
                                    onSelected: (_) => _detail.filter(false),
                                  ),
                                  ChoiceChip(
                                    key: const Key('filter-incomplete'),
                                    label: Text(
                                      '미완료 ${_detail.targetItems.length - _detail.completedCount}',
                                    ),
                                    showCheckmark: false,
                                    selected: _detail.onlyIncomplete,
                                    onSelected: (_) => _detail.filter(true),
                                  ),
                                  if (_detail.returning)
                                    TextButton.icon(
                                      onPressed: canWrite
                                          ? _manageTargets
                                          : null,
                                      icon: const Icon(Icons.tune, size: 18),
                                      label: const Text('복귀 대상 관리'),
                                    ),
                                  if (_detail.returning)
                                    TextButton.icon(
                                      key: const Key('return-review-open'),
                                      onPressed: canWrite
                                          ? () => _openReturnReview()
                                          : null,
                                      icon: const Icon(
                                        Icons.checklist,
                                        size: 18,
                                      ),
                                      label: const Text('체크리스트 한 번에 확인'),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_detail.loadError != null)
                        SliverToBoxAdapter(
                          child: _ErrorNotice(
                            message: _detail.loadError!,
                            retry: busy ? null : _detail.load,
                          ),
                        ),
                      if (_detail.saveError != null)
                        SliverToBoxAdapter(
                          child: _ErrorNotice(
                            message: _detail.saveError!,
                            retry: busy ? null : _detail.load,
                          ),
                        ),
                      if (visible.isEmpty)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              _detail.targetItems.isEmpty
                                  ? (_detail.returning
                                        ? '복귀 대상 준비물이 없어요'
                                        : widget.photos != null
                                        ? '무엇을 챙겨갈까요?\n사진으로 목록을 만들거나 준비물을 직접 추가해보세요.'
                                        : '무엇을 챙겨갈까요?\n준비물 이름과 수량을 등록해주세요.')
                                  : '미완료 준비물이 없어요.\n전체 목록에서 체크를 해제할 수 있어요.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      else
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                          sliver: SliverList.separated(
                            itemCount: visible.length,
                            separatorBuilder: (_, index) => const Divider(),
                            itemBuilder: (context, index) {
                              final item = visible[index];
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  ChecklistItemTile(
                                    key: ValueKey(item.id),
                                    item: item,
                                    stage: _detail.stage,
                                    onChanged: canWrite
                                        ? (checked) => _detail.setChecked(
                                            item.id,
                                            checked,
                                          )
                                        : null,
                                    onEdit: canWrite
                                        ? () => _editItem(item)
                                        : null,
                                    onDelete: canWrite
                                        ? () => _deleteItem(item)
                                        : null,
                                    analysisKindLabel: openMode
                                        ? '사진 대조 정보'
                                        : '사진 분석 종류',
                                    onAnalysisKind:
                                        canWrite &&
                                            widget.analysis != null &&
                                            !widget.analysis!.writing &&
                                            !(widget.bundles?.busy ?? false) &&
                                            !(widget
                                                    .bundles
                                                    ?.hasUnsavedResult ??
                                                false)
                                        ? () async {
                                            if (openMode) {
                                              await showOpenProfileDialog(
                                                context,
                                                widget.bundles!,
                                                widget.trip.id,
                                                item,
                                                _detail.stage,
                                              );
                                            } else {
                                              await showAnalysisKindDialog(
                                                context,
                                                widget.analysis!,
                                                widget.trip.id,
                                                item,
                                                _detail.stage,
                                              );
                                            }
                                            await widget.bundles?.refreshTrip(
                                              widget.trip.id,
                                            );
                                          }
                                        : null,
                                  ),
                                  if (openMode)
                                    OpenResultRow(
                                      coordinator: widget.bundles!,
                                      tripId: widget.trip.id,
                                      stage: _detail.stage,
                                      item: item,
                                    )
                                  else if (bundleMode)
                                    BundleResultRow(
                                      coordinator: widget.bundles!,
                                      tripId: widget.trip.id,
                                      stage: _detail.stage,
                                      item: item,
                                    )
                                  else if (widget.analysis != null)
                                    AnalysisResultRow(
                                      analysis: widget.analysis!,
                                      tripId: widget.trip.id,
                                      stage: _detail.stage,
                                      item: item,
                                      enabled: canWrite,
                                    ),
                                ],
                              );
                            },
                          ),
                        ),
                      if (widget.bundles != null)
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                          sliver: SliverToBoxAdapter(
                            child: BundlePhotoSection(
                              key: _photoToolsKey,
                              coordinator: widget.bundles!,
                              tripId: widget.trip.id,
                              stage: _detail.stage,
                              enabled: canWrite,
                            ),
                          ),
                        ),
                      if (widget.photos != null && widget.bundles == null)
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
                          sliver: SliverToBoxAdapter(
                            child: PhotoSection(
                              key: widget.bundles == null
                                  ? _photoToolsKey
                                  : null,
                              photos: widget.photos!,
                              session: widget.controller,
                              trip: _detail.trip,
                              stage: _detail.stage,
                              enabled: canWrite,
                            ),
                          ),
                        )
                      else
                        const SliverToBoxAdapter(child: SizedBox(height: 24)),
                      if (openMode)
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                          sliver: SliverToBoxAdapter(
                            child: OpenAnalysisSection(
                              coordinator: widget.bundles!,
                              tripId: widget.trip.id,
                              stage: _detail.stage,
                              items: _detail.targetItems,
                              onAnalysisSaved: (overview) => _openReturnReview(
                                generation: reviewGeneration,
                                expectedOpen: overview,
                              ),
                              onItemsAdded: () async {
                                if (!mounted || !widget.controller.active) {
                                  return;
                                }
                                await widget.controller.load();
                                if (mounted && widget.controller.active) {
                                  await _detail.load();
                                }
                              },
                            ),
                          ),
                        )
                      else if (bundleMode)
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                          sliver: SliverToBoxAdapter(
                            child: BundleAnalysisSection(
                              coordinator: widget.bundles!,
                              tripId: widget.trip.id,
                              stage: _detail.stage,
                              onAnalysisSaved: (overview) => _openReturnReview(
                                generation: reviewGeneration,
                                expectedBundle: overview,
                              ),
                              onItemsAdded: () async {
                                if (!mounted || !widget.controller.active) {
                                  return;
                                }
                                await widget.controller.load();
                                if (mounted && widget.controller.active) {
                                  await _detail.load();
                                }
                              },
                            ),
                          ),
                        )
                      else if (widget.analysis != null)
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                          sliver: SliverToBoxAdapter(
                            child: AnalysisSection(
                              analysis: widget.analysis!,
                              tripId: widget.trip.id,
                              stage: _detail.stage,
                              items: _detail.targetItems,
                              enabled: canWrite,
                              onAnalysisSaved: (overview) => _openReturnReview(
                                generation: reviewGeneration,
                                expectedAnalysis: overview,
                              ),
                              onItemsAdded: () async {
                                if (!mounted || !widget.controller.active) {
                                  return;
                                }
                                await widget.controller.load();
                                if (!mounted || !widget.controller.active) {
                                  return;
                                }
                                await _detail.load();
                              },
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
          bottomNavigationBar: !_detail.hasLoaded
              ? null
              : DecoratedBox(
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    border: Border(
                      top: BorderSide(
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                    ),
                  ),
                  child: SafeArea(
                    top: false,
                    minimum: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            widget.controller.mutating
                                ? '저장 중…'
                                : _detail.saveError != null
                                ? '저장 실패 · 기존 체크 유지'
                                : _detail.loadError != null
                                ? '목록을 다시 불러와주세요'
                                : '체크 자동 저장',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: _detail.saveError != null
                                      ? Theme.of(context).colorScheme.error
                                      : Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final recordButton = OutlinedButton.icon(
                              key: const Key('save-record'),
                              onPressed:
                                  canWrite && _detail.targetItems.isNotEmpty
                                  ? _saveRecord
                                  : null,
                              icon: const Icon(Icons.bookmark_border, size: 18),
                              label: const Text('기록 저장'),
                            );
                            final addButton = FilledButton.icon(
                              key: const Key('add-item'),
                              onPressed: canWrite ? _add : null,
                              icon: const Icon(Icons.add, size: 20),
                              label: Text(
                                _detail.returning ? '구입품 추가' : '준비물 추가',
                              ),
                            );
                            if (MediaQuery.textScalerOf(context).scale(14) >
                                20) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  recordButton,
                                  const SizedBox(height: 8),
                                  addButton,
                                ],
                              );
                            }
                            return Row(
                              children: [
                                Expanded(flex: 5, child: recordButton),
                                const SizedBox(width: 12),
                                Expanded(flex: 6, child: addButton),
                              ],
                            );
                          },
                        ),
                        if (_detail.targetItems.isEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            '저장할 대상이 없어요',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
        ),
      );
    },
  );
}

class _ErrorNotice extends StatelessWidget {
  const _ErrorNotice({required this.message, this.retry});
  final String message;
  final VoidCallback? retry;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Row(
      children: [
        Expanded(
          child: Text(
            message,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
        TextButton(onPressed: retry, child: const Text('다시 불러오기')),
      ],
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.action, this.onAction});
  final String text;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, textAlign: TextAlign.center),
          if (action != null)
            TextButton(onPressed: onAction, child: Text(action!)),
        ],
      ),
    ),
  );
}
