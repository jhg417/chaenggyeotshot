import '../records/inspection_record.dart';
import '../records/record_pages.dart';
import '../records/record_style.dart';
import '../records/save_record_dialog.dart';
import '../records/record_evidence_coordinator.dart';
import '../records/record_evidence_files.dart';
import '../records/record_evidence_repository.dart';

import 'dart:async';
import 'dart:ui' show ImageFilter, TileMode;

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter/rendering.dart' show RenderSliver;

import '../photos/photo_coordinator.dart';
import '../photos/photo_widgets.dart';
import '../analysis/analysis_coordinator.dart';
import '../analysis/analysis_activity.dart';
import '../analysis/analysis_activity_widgets.dart';
import '../analysis/analysis_models.dart';
import '../analysis/analysis_widgets.dart';
import '../bundles/bundle_coordinator.dart';
import '../bundles/bundle_models.dart';
import '../bundles/bundle_widgets.dart';
import '../open_items/open_photo_evidence_page.dart';
import '../open_items/open_preparation_layout.dart';
import '../open_items/open_widgets.dart';
import '../open_items/open_models.dart';
import '../open_items/item_photo_marks.dart';
import '../open_items/item_photo_review.dart';
import '../storage/storage_widgets.dart';
import '../travel_tools/checklist_share.dart';
import '../travel_tools/checklist_copy_link.dart';
import '../travel_tools/checklist_copy_review.dart';
import '../travel_tools/travel_weather_card.dart';
import '../travel_tools/travel_weather_service.dart';
import '../travel_assistant/travel_assistant_section.dart';
import '../travel_assistant/travel_chat_store.dart';
import '../shared_checklists/shared_gateway.dart';
import '../shared_checklists/shared_pages.dart';

import 'package:flutter/material.dart';

import '../../widgets/travel_stamp.dart';
import '../travel_assistant/assistant_header.dart';
import '../travel_assistant/assistant_keyboard.dart';

import '../auth/auth_brand_header.dart';
import '../auth/auth_gateway.dart';
import 'account_menu.dart';
import 'trip_card_menu.dart';
import 'trip_controller.dart';
import 'trip_list_status.dart';
import 'journey_style.dart';
import 'packing_category_filter.dart';
import 'packing_options_menu.dart';
import 'packing_search_widgets.dart';
import 'packing_tab_widgets.dart';
import 'trip_cover_widgets.dart';
import 'travel_dashboard.dart';
import 'travel_tab_stack.dart';
import 'trip_create_dialog.dart';
import 'trip_import_picker.dart';
import 'trip_create_form_widgets.dart';
import 'trip_detail_controller.dart';
import 'trip_models.dart';
import 'trip_repository.dart';
import 'registration_dialog.dart';
import 'confirmation_dialog.dart';
import 'return_targets_dialog.dart';
import 'return_review_dialog.dart';
import 'return_review_models.dart';
import 'checklist_widgets.dart';
import 'checklist_paper_panel.dart';
import 'item_review_labels.dart';

Future<void> _resumeForSession(TripController session) async {
  session.ensureActive();
  await checkAndResumeStorage(session.repository);
  session.ensureActive();
}

Future<void> _publishTripChecklist(
  BuildContext context, {
  required TripController controller,
  required SharedChecklistGateway gateway,
  required Trip trip,
  required bool Function() isCurrent,
}) async {
  if (!isCurrent() ||
      controller.mutating ||
      ModalRoute.of(context)?.isCurrent != true) {
    return;
  }
  List<PackingItem> items;
  try {
    items = await controller.listItems(trip.id);
  } catch (_) {
    if (context.mounted && isCurrent()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('준비물을 불러오지 못했어요. 다시 시도해주세요.')),
      );
    }
    return;
  }
  if (!context.mounted ||
      !isCurrent() ||
      controller.mutating ||
      ModalRoute.of(context)?.isCurrent != true) {
    return;
  }
  final listId = await publishSharedChecklist(
    context,
    gateway: gateway,
    trip: trip,
    items: items,
    isCurrent: isCurrent,
  );
  if (listId == null || !context.mounted || !isCurrent()) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => SharedDetailPage(
        gateway: gateway,
        listId: listId,
        isCurrent: isCurrent,
      ),
    ),
  );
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
    this.sharedGateway,
    this.pendingInvite,
    this.weatherService,
  });
  final bool Function()? isSessionCurrent;
  final SharedChecklistGateway? sharedGateway;
  final ValueNotifier<String?>? pendingInvite;
  final TravelWeatherService? weatherService;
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
  final _tripsPage = GlobalKey<_TripsPageState>();
  final _coverFlights = MaterialApp.createMaterialHeroController();
  final _routes = RouteObserver<PageRoute<dynamic>>();
  late final _inviteRoutes = _InviteRouteObserver(_offerInvite);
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
    isSessionCurrent: widget.isSessionCurrent,
  )..load();
  String? _offeredRecovery;
  String? _offeredBundleRecovery;
  bool _openingInvite = false;
  @override
  void initState() {
    super.initState();
    final evidence = _evidence;
    if (evidence != null) unawaited(evidence.cleanup());
    widget.photos?.addListener(_photoChanged);
    widget.pendingInvite?.addListener(_offerInvite);
    if (widget.pendingInvite != null) _controller.addListener(_offerInvite);
    _photoChanged();
    _offerInvite();
  }

  bool _sharedSessionCurrent() =>
      mounted && _controller.active && widget.isSessionCurrent?.call() != false;

  void _offerInvite() {
    final pending = widget.pendingInvite;
    final gateway = widget.sharedGateway;
    final isCopy = pending?.value?.startsWith(ChecklistCopyLink.prefix) == true;
    if (_openingInvite ||
        pending?.value == null ||
        !_sharedSessionCurrent() ||
        (isCopy && _inviteRoutes.blocksCopy) ||
        (!isCopy && _navigator.currentState?.canPop() == true) ||
        _controller.mutating) {
      return;
    }
    _openingInvite = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (!_sharedSessionCurrent() || _controller.mutating) return;
        final navigator = _navigator.currentState;
        final link = pending!.value;
        if (navigator == null || link == null) return;
        if (link.startsWith(ChecklistCopyLink.prefix)) {
          if (_inviteRoutes.blocksCopy) return;
          final page = _tripsPage.currentState;
          if (page == null || navigator.overlay == null) return;
          pending.value = null;
          await page._receiveCopy(
            link: link,
            routeContext: navigator.overlay!.context,
          );
          return;
        }
        if (navigator.canPop()) return;
        pending.value = null;
        if (gateway == null || gateway.parseInviteLink(link) == null) return;
        await navigator.push<void>(
          MaterialPageRoute(
            builder: (_) => SharedListsPage(
              gateway: gateway,
              ownerId: widget.user.id,
              isCurrent: _sharedSessionCurrent,
              initialLink: link,
            ),
          ),
        );
      } finally {
        _openingInvite = false;
        if (mounted && _navigator.currentState != null) _offerInvite();
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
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
            tripName:
                _controller.trips
                    .where((trip) => trip.id == recovery.tripId)
                    .firstOrNull
                    ?.name ??
                '',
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
    widget.pendingInvite?.removeListener(_offerInvite);
    _controller.removeListener(_offerInvite);
    _analysis?.dispose();
    widget.bundles?.dispose();
    _evidence?.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TripCoverScope(
    session: _controller,
    child: NavigatorPopHandler<Object?>(
      onPopWithResult: (result) => _navigator.currentState!.maybePop(result),
      child: Navigator(
        key: _navigator,
        observers: [
          _coverFlights,
          _routes,
          if (widget.pendingInvite != null) _inviteRoutes,
        ],
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) => _TripsPage(
            key: _tripsPage,
            controller: _controller,
            auth: widget.auth,
            email: widget.user.email,
            photos: widget.photos,
            analysis: _analysis,
            bundles: widget.bundles,
            routes: _routes,
            evidence: _evidence,
            isSessionCurrent: widget.isSessionCurrent,
            sharedGateway: widget.sharedGateway,
            weatherService: widget.weatherService,
          ),
        ),
      ),
    ),
  );
}

class _InviteRouteObserver extends NavigatorObserver {
  _InviteRouteObserver(this.onRouteChanged);

  final VoidCallback onRouteChanged;
  Route<dynamic>? _top;
  int _closingPopups = 0;

  bool get blocksCopy => _top is PopupRoute || _closingPopups > 0;

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    _top = topRoute;
    onRouteChanged();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is! PopupRoute) return;
    _closingPopups++;
    unawaited(
      route.completed.whenComplete(() {
        _closingPopups--;
        onRouteChanged();
      }),
    );
  }
}

class _TripsPage extends StatefulWidget {
  const _TripsPage({
    super.key,
    required this.controller,
    required this.auth,
    required this.email,
    this.photos,
    this.analysis,
    this.bundles,
    this.routes,
    this.evidence,
    this.isSessionCurrent,
    this.sharedGateway,
    this.weatherService,
  });
  final TripController controller;
  final AuthGateway auth;
  final String email;
  final PhotoCoordinator? photos;
  final AnalysisCoordinator? analysis;
  final BundleCoordinator? bundles;
  final RouteObserver<PageRoute<dynamic>>? routes;
  final RecordEvidenceCoordinator? evidence;
  final bool Function()? isSessionCurrent;
  final SharedChecklistGateway? sharedGateway;
  final TravelWeatherService? weatherService;
  @override
  State<_TripsPage> createState() => _TripsPageState();
}

class _TripsPageState extends State<_TripsPage> with WidgetsBindingObserver {
  bool _signingOut = false;
  bool _creating = false;
  bool _openingCopyReview = false;
  bool _pickingImport = false;
  TripImportSelection? _pendingImport;
  ({int id, Trip? previous})? _createdTrip;
  static const _createdTripMotion = Duration(milliseconds: 380);
  int _tab = 0;
  int? _selectedTripId;
  static const _packingTab = 2;
  static const _recordsTab = 3;
  static const _chatTab = 4;
  int _packingRequest = 0;
  int? _packingModeTripId;
  (int, ChecklistStage, int)? _packingEntry;
  Trip? _packingPreviousCover;
  int? _chatTripId;
  ({int tripId, TripPlan plan, TravelWeatherBrief brief})? _chatForecast;
  final _visitedStages = <int, ChecklistStage>{};
  Trip? _toolsTrip;
  Future<List<PackingItem>>? _toolsItems;
  final _weatherSummaries =
      <(int, TripPlan), ({TravelWeatherBrief brief, DateTime fetchedAt})>{};
  final _weatherRequests =
      <
        (int, TripPlan),
        ({DateTime started, Future<TravelWeatherLookup?> result})
      >{};
  bool get _weatherAvailable =>
      widget.weatherService != null || travelWeatherEnabled;

  Timer? _dayChange;
  bool _openingLatestRecord = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      _watchCalendarDay();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _dayChange?.cancel();
    if (state == AppLifecycleState.resumed) {
      setState(() {});
      _watchCalendarDay();
    }
  }

  void _watchCalendarDay() {
    final now = DateTime.now();
    final midnight = DateTime(now.year, now.month, now.day + 1);
    _dayChange = Timer(midnight.difference(now), () {
      setState(() {});
      _watchCalendarDay();
    });
  }

  @override
  void dispose() {
    _dayChange?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<bool> _libraryHasRecord(int tripId) async {
    final controller = widget.controller;
    final page = await controller.repository.listInspectionRecords(
      controller.ownerId,
      tripId: tripId,
      limit: 1,
    );
    return controller.active && page.records.isNotEmpty;
  }

  Future<void> _openLatestRecord(Trip trip, {int originTab = 0}) async {
    if (_openingLatestRecord || !widget.controller.active) return;
    _openingLatestRecord = true;
    try {
      final page = await widget.controller.repository.listInspectionRecords(
        widget.controller.ownerId,
        tripId: trip.id,
        limit: 1,
      );
      if (!mounted ||
          !_hasCurrentPlan(trip) ||
          _tab != originTab ||
          chooseDashboardTrip(
                widget.controller.trips,
                _selectedTripId,
                DateTime.now(),
              )?.id !=
              trip.id ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      final latest = page.records.firstOrNull;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => latest == null
              ? RecordListPage(
                  session: widget.controller,
                  tripId: trip.id,
                  evidence: widget.evidence,
                )
              : RecordDetailPage(
                  session: widget.controller,
                  recordId: latest.id,
                  evidence: widget.evidence,
                ),
        ),
      );
    } catch (_) {
      if (mounted &&
          _sharedCurrent() &&
          _tab == originTab &&
          ModalRoute.of(context)?.isCurrent == true) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('마지막 점검 기록을 불러오지 못했어요.')));
      }
    } finally {
      _openingLatestRecord = false;
    }
  }

  bool _sharedCurrent() =>
      mounted &&
      widget.controller.active &&
      widget.isSessionCurrent?.call() != false;

  Future<void> _receiveCopy({String? link, BuildContext? routeContext}) async {
    if (_openingCopyReview || !_sharedCurrent() || widget.controller.mutating) {
      return;
    }
    _openingCopyReview = true;
    final Trip? trip;
    try {
      trip = await showChecklistCopyReview(
        routeContext ?? context,
        controller: widget.controller,
        initialLink: link,
        isCurrent: _sharedCurrent,
      );
    } finally {
      _openingCopyReview = false;
    }
    if (!mounted || !_sharedCurrent() || trip == null) return;
    final imported = trip;
    if (link != null && ModalRoute.of(context)?.isCurrent == true) {
      unawaited(_openTrip(trip));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('내 여행에 ‘${trip.name}’ 목록을 복사했어요.'),
          action: SnackBarAction(
            label: '열기',
            onPressed: () {
              if (_sharedCurrent() &&
                  ModalRoute.of(context)?.isCurrent == true) {
                unawaited(_openTrip(imported));
              }
            },
          ),
        ),
      );
    }
  }

  void _openSharedLists() {
    final gateway = widget.sharedGateway;
    if (!_sharedCurrent() || gateway == null || widget.controller.mutating) {
      return;
    }
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => SharedListsPage(
            gateway: gateway,
            ownerId: widget.controller.ownerId,
            isCurrent: _sharedCurrent,
          ),
        ),
      ),
    );
  }

  Future<void> _addSuggested(Trip trip, String name) async {
    final controller = widget.controller;
    controller.ensureActive();
    if (!_hasCurrentPlan(trip)) throw const TripAccessException();
    await controller.addItem(trip.id, name, 1, '', rejectDuplicate: true);
  }

  bool _hasCurrentPlan(Trip trip) =>
      mounted &&
      widget.controller.active &&
      widget.isSessionCurrent?.call() != false &&
      widget.controller.trips.any(
        (current) => current.id == trip.id && current.plan == trip.plan,
      );

  Future<TravelWeatherLookup?>? _initialWeather(Trip trip) {
    if (!_weatherAvailable) return null;
    final plan = trip.plan;
    final cached = _weatherRequests[(trip.id, plan)];
    if (cached != null &&
        DateTime.now().difference(cached.started) <
            const Duration(minutes: 15)) {
      return cached.result;
    }
    if (plan.weatherDisconnected || plan.destination.trim().isEmpty) {
      return null;
    }
    if (plan.weatherPlace == null && !plan.destination.contains(',')) {
      return null;
    }
    return _requestWeather(trip, plan.weatherPlace, requireSavedLabel: true);
  }

  Future<TravelWeatherLookup?> _requestWeather(
    Trip trip,
    WeatherPlace? place, {
    bool requireSavedLabel = false,
  }) {
    final key = (trip.id, trip.plan);
    late final Future<TravelWeatherLookup?> request;
    request = Future.microtask(() async {
      bool current() =>
          _hasCurrentPlan(trip) &&
          identical(_weatherRequests[key]?.result, request);
      final result = await lookupTravelWeather(
        widget.weatherService ?? const OpenMeteoWeatherService(),
        trip.plan.destination,
        place: place,
        requireSavedLabel: requireSavedLabel,
        isCurrent: current,
      );
      if (current() && result?.weather == null) _weatherRequests.remove(key);
      return result;
    });
    _weatherRequests[key] = (started: DateTime.now(), result: request);
    return request;
  }

  Future<List<PackingItem>> _itemsForTools(Trip trip) {
    if (!identical(_toolsTrip, trip)) {
      _toolsTrip = trip;
      _toolsItems = widget.controller.listItems(trip.id);
    }
    return _toolsItems!;
  }

  Widget _overview(Trip trip, Widget cover, {required bool canWrite}) {
    return FutureBuilder<List<PackingItem>>(
      key: ValueKey(trip.id),
      future: _itemsForTools(trip),
      builder: (_, snapshot) => TravelWeatherCard(
        key: ValueKey((trip.id, trip.plan)),
        tripHeader: const SizedBox.shrink(),
        cover: cover,
        weatherService: widget.weatherService,
        initialLookup: () => _initialWeather(trip),
        manualLookup: (place) => _requestWeather(
          trip,
          place ?? trip.plan.weatherPlace,
          requireSavedLabel:
              !trip.plan.weatherDisconnected &&
              trip.plan.destination.contains(','),
        ),
        destination: trip.plan.destination,
        startDate: trip.plan.startDate,
        endDate: trip.plan.endDate,
        itemNames:
            snapshot.data
                ?.where((item) => item.tripId == trip.id)
                .map((item) => item.name) ??
            const [],
        onAdd: canWrite && snapshot.hasData && !snapshot.hasError
            ? (name) => _addSuggested(trip, name)
            : null,
        onAssistantForecast: widget.controller.mutating
            ? null
            : (forecast) {
                if (!_hasCurrentPlan(trip)) return;
                setState(() {
                  _chatTripId = _selectedTripId = trip.id;
                  _chatForecast = (
                    tripId: trip.id,
                    plan: trip.plan,
                    brief: forecast,
                  );
                  _tab = _chatTab;
                });
              },
        onAssistantWeather: (brief) {
          if (!_hasCurrentPlan(trip)) return;
          _weatherSummaries[(trip.id, trip.plan)] = (
            brief: brief,
            fetchedAt: DateTime.now(),
          );
          // The lookup can finish after the user has already entered chat.
          if (_tab == _chatTab) setState(() {});
        },
      ),
    );
  }

  Widget _assistantBody(Trip trip, bool canWrite, Widget accountMenu) {
    final controller = widget.controller;
    final gateway = widget.bundles?.gateway;
    final repository = controller.repository;
    final source = _chatForecast;
    final forecast = source?.tripId == trip.id && source?.plan == trip.plan
        ? source?.brief
        : null;
    final savedWeather = _weatherSummaries[(trip.id, trip.plan)];
    final weather =
        savedWeather != null &&
            DateTime.now().difference(savedWeather.fetchedAt) <
                const Duration(hours: 2)
        ? savedWeather.brief
        : null;
    return AssistantFrame(
      trip: trip,
      action: accountMenu,
      onBack: controller.mutating ? null : () => setState(() => _tab = 0),
      onChooseTrip: controller.trips.length > 1 && !controller.mutating
          ? _chooseTrip
          : null,
      child: FutureBuilder<List<PackingItem>>(
        key: ValueKey((controller.ownerId, trip.id, trip.plan)),
        future: _itemsForTools(trip),
        builder: (pageContext, snapshot) {
          if (!snapshot.hasData || snapshot.hasError) {
            return snapshot.hasError
                ? _Message(
                    text: '준비물 목록을 불러오지 못했어요.',
                    action: '다시 시도',
                    onAction: () => setState(() => _toolsTrip = null),
                  )
                : const Center(child: CircularProgressIndicator());
          }
          return TravelAssistantSection(
            tripName: trip.name,
            store: repository is TravelChatStore
                ? repository as TravelChatStore
                : null,
            tripId: trip.id,
            canWrite: canWrite && repository is TravelChatStore,
            gateway: gateway is TravelAssistantGateway
                ? gateway as TravelAssistantGateway
                : null,
            ownerId: controller.ownerId,
            destination: trip.plan.destination,
            schedule: travelDates(trip.plan) ?? '',
            weather: (forecast ?? weather)?.text ?? '',
            brief: forecast ?? weather,
            forecastQuestion: forecast != null,
            items: snapshot.requireData,
            isCurrent: () => pageContext.mounted && _hasCurrentPlan(trip),
            onAdd: (name) => _addSuggested(trip, name),
          );
        },
      ),
    );
  }

  Future<void> _chooseTrip({VoidCallback? onCreate}) async {
    final selected = chooseDashboardTrip(
      widget.controller.trips,
      _selectedTripId,
      DateTime.now(),
    );
    final details = tripChoiceDetails(widget.controller.trips);
    var createRequested = false;
    final trip = await showModalBottomSheet<Trip>(
      context: context,
      useSafeArea: true,
      builder: (context) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 12),
        children: [
          if (onCreate != null)
            ListTile(
              key: const Key('create-trip'),
              leading: const Icon(Icons.add),
              title: const Text('새 여행'),
              onTap: () {
                createRequested = true;
                Navigator.pop(context);
              },
            ),
          for (final trip in widget.controller.trips)
            ListTile(
              title: Text(trip.name),
              subtitle:
                  trip.plan.destination.isEmpty && details[trip.id] == null
                  ? null
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (trip.plan.destination.isNotEmpty)
                          Text(trip.plan.destination),
                        if (details[trip.id] case final detail?) Text(detail),
                      ],
                    ),
              trailing: trip.id == selected?.id
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: () => Navigator.pop(context, trip),
            ),
        ],
      ),
    );
    if (mounted && createRequested) {
      onCreate?.call();
      return;
    }
    if (mounted &&
        trip != null &&
        widget.controller.active &&
        widget.isSessionCurrent?.call() != false) {
      setState(() {
        if (_selectedTripId != trip.id) _chatForecast = null;
        if (_tab == _packingTab && _selectedTripId != trip.id) {
          _packingPreviousCover = chooseDashboardTrip(
            widget.controller.trips,
            _selectedTripId,
            DateTime.now(),
          );
          _packingEntry = null;
          _visitedStages[trip.id] = packingEntryStage(
            trip,
            DateTime.now(),
            _visitedStages[trip.id],
          );
        }
        _selectedTripId = trip.id;
        if (_tab == _chatTab) _chatTripId = trip.id;
      });
    }
  }

  Future<void> _signOut() async {
    if (!mounted ||
        _signingOut ||
        !widget.controller.active ||
        widget.controller.mutating ||
        widget.isSessionCurrent?.call() == false) {
      return;
    }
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

  Future<void> _importFromLibrary() async {
    final controller = widget.controller;
    if (_creating ||
        _pickingImport ||
        !controller.active ||
        controller.mutating ||
        widget.isSessionCurrent?.call() == false ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    _pickingImport = true;
    try {
      final selection = await showTripImportSheet(
        context,
        builder: (_) => TripImportPicker(
          controller: controller,
          initialSelection: _pendingImport,
          onResumeStorage: () => _resumeForSession(controller),
          isSessionCurrent: () =>
              mounted && widget.isSessionCurrent?.call() != false,
        ),
      );
      if (!mounted ||
          !controller.active ||
          widget.isSessionCurrent?.call() == false ||
          selection == null) {
        return;
      }
      _pendingImport = selection;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              '준비물 ${selection.selectedItems.length}개를 선택했어요. 새 여행을 저장할 때 가져와요.',
            ),
            action: SnackBarAction(label: '새 여행 만들기', onPressed: _create),
          ),
        );
    } finally {
      _pickingImport = false;
    }
  }

  void _showFirstJourney(Trip trip) {
    setState(() {
      _selectedTripId = trip.id;
      _chatForecast = null;
      _tab = 0;
    });
  }

  Future<void> _create() async {
    final controller = widget.controller;
    if (!controller.active ||
        controller.mutating ||
        widget.isSessionCurrent?.call() == false ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    // The controller publishes the saved trip before the dialog closes.
    final firstJourney = controller.hasLoaded && controller.trips.isEmpty;
    if (controller.canImportTrips || controller.canPlanTrips) {
      if (_creating || _pickingImport) return;
      _creating = true;
      try {
        final navigator = Navigator.of(context);
        final reducedMotion = MediaQuery.disableAnimationsOf(context);
        final route = tripFormDialogRoute<Trip>(
          context,
          builder: (_) => TripCreateDialog(
            controller: controller,
            initialImportSelection: _pendingImport,
            weatherService: _weatherAvailable
                ? widget.weatherService ?? const OpenMeteoWeatherService()
                : null,
            onResumeStorage: () => _resumeForSession(controller),
            isSessionCurrent: () =>
                mounted &&
                controller.active &&
                widget.isSessionCurrent?.call() != false,
          ),
        );
        final trip = await navigator.push(route);
        // Reveal the saved summary directly behind the closing form, including
        // when creation started in the empty library or packing tab.
        if (firstJourney && trip != null && _sharedCurrent()) {
          _showFirstJourney(trip);
        }
        await route.completed;
        if (!mounted ||
            !controller.active ||
            widget.isSessionCurrent?.call() == false) {
          return;
        }
        if (trip == null) {
          await controller.load();
          return;
        }
        _pendingImport = null;
        if (trip.plan.weatherPlace != null) unawaited(_initialWeather(trip));
        if (firstJourney) return;
        if (_tab == _packingTab) {
          _openPacking(trip, ChecklistStage.departure);
          return;
        }
        if (_tab == 1 && !reducedMotion) {
          final previous = chooseDashboardTrip(
            controller.trips
                .where((candidate) => candidate.id != trip.id)
                .toList(),
            _selectedTripId,
            DateTime.now(),
          );
          setState(() {
            _selectedTripId = trip.id;
            _createdTrip = (id: trip.id, previous: previous);
          });
          await Future<void>.delayed(_createdTripMotion);
          if (!mounted) return;
          setState(() => _createdTrip = null);
          if (_tab != 1 || _selectedTripId != trip.id) return;
        }
        await _openTrip(trip, fromCreation: true);
      } finally {
        _creating = false;
      }
      return;
    }
    Trip? created;
    final saved = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: false,
      builder: (_) => RegistrationDialog(
        item: false,
        onResumeStorage: () => _resumeForSession(controller),
        onCheckSavedList: () async {
          await _resumeForSession(controller);
          return controller.listRegistrationEntries();
        },
        onSave: (name, quantity, memo) async {
          created = await controller.createTrip(name);
        },
      ),
    );
    final trip = created;
    if (_sharedCurrent() && saved == true && trip != null) {
      if (firstJourney) {
        _showFirstJourney(trip);
      } else if (_tab == _packingTab) {
        _openPacking(trip, ChecklistStage.departure);
      } else {
        await _openTrip(trip);
      }
    }
  }

  void _openPacking(Trip trip, ChecklistStage stage) {
    if (!_sharedCurrent() ||
        widget.controller.mutating ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _tab = _packingTab;
      _selectedTripId = trip.id;
      _visitedStages[trip.id] = stage;
      _packingEntry = (trip.id, stage, ++_packingRequest);
      _packingPreviousCover = null;
    });
  }

  Future<void> _openTrip(
    Trip trip, {
    ChecklistStage stage = ChecklistStage.departure,
    bool fromCreation = false,
  }) async {
    final controller = widget.controller;
    if (!controller.active ||
        controller.mutating ||
        widget.isSessionCurrent?.call() == false ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    setState(() {
      _visitedStages[trip.id] = stage;
      _selectedTripId = trip.id;
    });
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    await Navigator.of(context).push(
      PageRouteBuilder<void>(
        transitionDuration: reducedMotion
            ? Duration.zero
            : Duration(milliseconds: fromCreation ? 230 : 200),
        reverseTransitionDuration: reducedMotion
            ? Duration.zero
            : Duration(milliseconds: fromCreation ? 190 : 160),
        transitionsBuilder: (_, animation, _, child) {
          final motion = animation.drive(
            CurveTween(curve: Curves.easeOutCubic),
          );
          if (fromCreation) {
            return SlideTransition(
              position: motion.drive(
                Tween(begin: const Offset(0, .055), end: Offset.zero),
              ),
              child: child,
            );
          }
          return FadeTransition(
            opacity: animation.drive(CurveTween(curve: Curves.easeOut)),
            child: child,
          );
        },
        pageBuilder: (_, _, _) => _TripDetail(
          controller: controller,
          trip: trip,
          initialStage: stage,
          listFirst: false,
          onEdit: (detail) => _edit(detail.trip, detail),
          onStageChanged: (stage) {
            if (mounted &&
                controller.active &&
                widget.isSessionCurrent?.call() != false) {
              setState(() => _visitedStages[trip.id] = stage);
            }
          },
          photos: widget.photos,
          analysis: widget.analysis,
          bundles: widget.bundles,
          routes: widget.routes,
          evidence: widget.evidence,
          isSessionCurrent: widget.isSessionCurrent,
          sharedGateway: widget.sharedGateway,
        ),
      ),
    );
    if (mounted &&
        controller.active &&
        widget.isSessionCurrent?.call() != false) {
      await controller.load();
    }
  }

  Future<void> _edit(Trip trip, [TripDetailController? detail]) async {
    final controller = widget.controller;
    if (!controller.canPlanTrips) {
      await showDialog<void>(
        context: context,
        useRootNavigator: false,
        barrierDismissible: false,
        builder: (_) => RegistrationDialog(
          item: false,
          editing: true,
          initialName: trip.name,
          onResumeStorage: () => _resumeForSession(controller),
          onSave: (name, quantity, memo) async {
            if (detail != null) {
              await detail.rename(name);
            } else {
              await controller.renameTrip(trip.id, name);
            }
          },
        ),
      );
      return;
    }
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final saved = await Navigator.of(context).push<Trip>(
      PageRouteBuilder<Trip>(
        transitionDuration: reducedMotion
            ? Duration.zero
            : const Duration(milliseconds: 260),
        reverseTransitionDuration: reducedMotion
            ? Duration.zero
            : const Duration(milliseconds: 200),
        transitionsBuilder: (_, animation, _, child) => FadeTransition(
          opacity: animation.drive(CurveTween(curve: Curves.easeOutCubic)),
          child: child,
        ),
        pageBuilder: (_, _, _) => TripCreateDialog(
          editTrip: trip,
          onEditSave: detail == null
              ? null
              : (name, plan) async {
                  await detail.rename(name, plan: plan);
                  return detail.trip;
                },
          controller: controller,
          weatherService: _weatherAvailable
              ? widget.weatherService ?? const OpenMeteoWeatherService()
              : null,
          onResumeStorage: () => _resumeForSession(controller),
          isSessionCurrent: () =>
              mounted &&
              controller.active &&
              widget.isSessionCurrent?.call() != false,
        ),
      ),
    );
    if (!_sharedCurrent() || saved == null || trip.plan == saved.plan) return;
    setState(() {
      _weatherRequests.remove((trip.id, trip.plan));
      _weatherSummaries.remove((trip.id, trip.plan));
    });
    if (saved.plan.weatherPlace != null) unawaited(_initialWeather(saved));
  }

  Future<void> _delete(Trip trip) => showDialog<void>(
    context: context,
    useRootNavigator: false,
    barrierDismissible: false,
    builder: (_) => ConfirmationDialog(
      title: '여행을 삭제할까요?',
      subject: trip.name,
      confirmLabel: '여행 삭제',
      message: _tripDeleteMessage(trip),
      onConfirm: () async {
        await widget.controller.deleteTrip(trip.id);
        _weatherRequests.remove((trip.id, trip.plan));
        _weatherSummaries.remove((trip.id, trip.plan));
        if (mounted) setState(() => _visitedStages.remove(trip.id));
      },
    ),
  );

  Future<void> _runTripMenu(Trip trip, String value) async {
    if (value == 'edit') {
      _edit(trip);
    } else if (value == 'share') {
      final stage = _visitedStages[trip.id] ?? ChecklistStage.departure;
      List<PackingItem> items;
      try {
        items = await widget.controller.listItems(trip.id);
      } catch (_) {
        if (mounted && _sharedCurrent()) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('공유할 준비물을 불러오지 못했어요.')));
        }
        return;
      }
      if (!mounted ||
          !_sharedCurrent() ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      final gateway = widget.sharedGateway;
      await showChecklistShare(
        context,
        trip: trip,
        stage: stage,
        items: items,
        isCurrent: _sharedCurrent,
        onCollaborate: gateway == null
            ? null
            : () => _publishTripChecklist(
                context,
                controller: widget.controller,
                gateway: gateway,
                trip: trip,
                isCurrent: _sharedCurrent,
              ),
      );
    } else if (value == 'collaborate') {
      final gateway = widget.sharedGateway;
      if (gateway != null) {
        unawaited(
          _publishTripChecklist(
            context,
            controller: widget.controller,
            gateway: gateway,
            trip: trip,
            isCurrent: _sharedCurrent,
          ),
        );
      }
    } else {
      _delete(trip);
    }
  }

  Widget _tripMenu(Trip trip, bool canWrite) => PopupMenuButton<String>(
    key: Key('trip-menu-${trip.id}'),
    tooltip: '${trip.name} 여행 메뉴',
    enabled: canWrite,
    style: IconButton.styleFrom(
      foregroundColor: Colors.white,
      backgroundColor: Colors.transparent,
      minimumSize: const Size.square(48),
    ),
    icon: const Icon(
      Icons.more_horiz,
      shadows: [Shadow(color: Colors.black87, blurRadius: 4)],
    ),
    onSelected: (value) => _runTripMenu(trip, value),
    itemBuilder: (_) => [
      PopupMenuItem(
        value: 'edit',
        child: Text(widget.controller.canPlanTrips ? '여행 정보 수정' : '이름 수정'),
      ),
      const PopupMenuItem(value: 'share', child: Text('체크리스트 공유')),
      if (widget.sharedGateway != null)
        const PopupMenuItem(value: 'collaborate', child: Text('동행자와 함께 체크')),
      const PopupMenuItem(value: 'delete', child: Text('여행 삭제')),
    ],
  );

  Widget _libraryBackdrop(Trip trip) => ExcludeSemantics(
    child: ClipRect(
      child: ImageFiltered(
        imageFilter: ImageFilter.blur(
          sigmaX: 24,
          sigmaY: 24,
          tileMode: TileMode.clamp,
        ),
        child: TripCoverArtwork.forTrip(trip),
      ),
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
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      final hasTrips = controller.trips.isNotEmpty;
      final canWrite =
          !controller.mutating && storageCanWrite(controller.repository);
      final checkingTrips =
          controller.loading ||
          (!controller.hasLoaded && controller.error == null);
      final canCreate = canWrite && !checkingTrips && controller.error == null;
      final today = DateTime.now();
      final width = MediaQuery.sizeOf(context).width;
      final shortLabels =
          MediaQuery.textScalerOf(context).scale(width < 365 ? 9.5 : 11) * 5.4 >
          (width - 32) / 5;
      final selected = chooseDashboardTrip(
        controller.trips,
        _selectedTripId,
        today,
      );
      final end = selected?.plan.daysUntilEnd(today);
      final stage =
          _visitedStages[selected?.id] ??
          (end != null &&
                  end <= 0 &&
                  (selected!.plan.daysUntilStart(today) ?? 1) < 0
              ? ChecklistStage.returning
              : ChecklistStage.departure);
      final tabOverCover =
          (_tab <= 1 || _tab == _packingTab) && selected != null;
      final packingModeActive =
          _tab == _packingTab &&
          _packingModeTripId != null &&
          selected?.id == _packingModeTripId;
      final paper = journeySheetColors(colors);
      Widget accountMenu({bool onCover = false}) => AccountMenu(
        email: widget.email,
        onCover: onCover,
        onSignOut: _signingOut || controller.mutating ? null : _signOut,
      );
      void retryTrips() {
        // A second tap can arrive before the button leaves the tree.
        if (_sharedCurrent() &&
            !controller.loading &&
            controller.error != null) {
          unawaited(controller.load());
        }
      }

      Widget tripStatus(Widget empty) {
        if (checkingTrips) {
          return const Padding(
            padding: EdgeInsets.all(32),
            child: Center(
              child: CircularProgressIndicator(semanticsLabel: '여행 불러오는 중'),
            ),
          );
        }
        if (controller.error case final message?) {
          return TripListStatus.failure(
            description: message,
            onPressed: retryTrips,
          );
        }
        return empty;
      }

      Widget statusBody(Widget empty) => SafeArea(
        top: false,
        bottom: false,
        child: Column(
          children: [
            RepositoryStorageBanner(
              repository: controller.repository,
              isSessionCurrent: () => controller.active,
              onResumed: controller.load,
            ),
            Expanded(
              child: Center(
                child: SingleChildScrollView(child: tripStatus(empty)),
              ),
            ),
          ],
        ),
      );

      Widget travelBody(bool dashboard) => SafeArea(
        top:
            selected != null &&
            (!dashboard || !canWrite || controller.error != null),
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: dashboard ? double.infinity : 580,
            ),
            child: ListView(
              // The first journey can be scrolled to reach the action. Its
              // offset must never crop the cover of the newly saved trip.
              key: dashboard && !hasTrips
                  ? const PageStorageKey('first-journey')
                  : PageStorageKey('travel-tab-$dashboard'),
              padding: EdgeInsets.zero,
              children: [
                RepositoryStorageBanner(
                  repository: controller.repository,
                  isSessionCurrent: () => controller.active,
                  onResumed: controller.load,
                ),
                if (controller.mutating)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Semantics(
                      liveRegion: true,
                      child: const Text('저장 중…'),
                    ),
                  ),
                if (hasTrips && controller.error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 8,
                    ),
                    child: Column(
                      children: [
                        Text(
                          controller.error!,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: Colors.white,
                          ),
                        ),
                        TextButton.icon(
                          onPressed: retryTrips,
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.white,
                          ),
                          icon: const Icon(Icons.refresh_rounded, size: 20),
                          label: const Text('다시 불러오기'),
                        ),
                      ],
                    ),
                  ),
                if (dashboard)
                  TravelDashboard(
                    trip: selected,
                    today: today,
                    loading: checkingTrips,
                    readFailed: controller.error != null,
                    onCreate: canCreate ? _create : null,
                    accountMenu: selected != null
                        ? accountMenu(onCover: true)
                        : null,
                    onChoose: controller.mutating
                        ? null
                        : () =>
                              _chooseTrip(onCreate: canCreate ? _create : null),
                    onEdit:
                        selected != null && canWrite && controller.canPlanTrips
                        ? () => _edit(selected)
                        : null,
                    initialStage: stage,
                    tripMenu: selected == null
                        ? null
                        : _tripMenu(selected, canWrite),
                    onOpenList: selected == null || controller.mutating
                        ? null
                        : (stage) => _openPacking(selected, stage),
                    onOpen: selected == null || controller.mutating
                        ? null
                        : (stage) => _openPacking(selected, stage),
                    onOpenCover: selected == null || controller.mutating
                        ? null
                        : (stage) => _openTrip(selected, stage: stage),
                    onRecords: selected == null || controller.mutating
                        ? null
                        : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => RecordListPage(
                                session: controller,
                                tripId: selected.id,
                                evidence: widget.evidence,
                              ),
                            ),
                          ),
                    onLatestRecord: selected == null || controller.mutating
                        ? null
                        : () => _openLatestRecord(selected),
                    buildOverview: selected == null
                        ? null
                        : (cover) =>
                              _overview(selected, cover, canWrite: canWrite),
                  )
                else ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 11, 20, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        OverflowBar(
                          alignment: MainAxisAlignment.spaceBetween,
                          overflowAlignment: OverflowBarAlignment.start,
                          overflowSpacing: 8,
                          children: [
                            Semantics(
                              header: true,
                              child: Text(
                                '내 여행',
                                key: const Key('library-title'),
                                style: theme.textTheme.headlineLarge?.copyWith(
                                  color: hasTrips
                                      ? Colors.white
                                      : paper.onSurface,
                                  fontSize: 25,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (hasTrips)
                              Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 4,
                                children: [
                                  FilledButton.icon(
                                    key: const ValueKey('create-trip'),
                                    onPressed: canCreate ? _create : null,
                                    style: FilledButton.styleFrom(
                                      backgroundColor: const Color(0xff28383f),
                                      foregroundColor: Colors.white,
                                      side: const BorderSide(
                                        color: Colors.white38,
                                      ),
                                      shape: const StadiumBorder(),
                                    ),
                                    icon: const Icon(Icons.add, size: 18),
                                    label: const Text('새 여행'),
                                  ),
                                  accountMenu(onCover: true),
                                ],
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (hasTrips) ...[
                    TripCoverShelf(
                      key: ValueKey(controller.trips.length > 1),
                      trips: controller.trips,
                      selectedTripId: selected!.id,
                      createdTripId: _createdTrip?.id,
                      creationMotion: _createdTripMotion,
                      onSelected: (id) => setState(() => _selectedTripId = id),
                      visitedStages: _visitedStages,
                      today: today,
                      onOpen: controller.mutating
                          ? null
                          : (trip, stage) => _openTrip(trip, stage: stage),
                      onContinue: controller.mutating ? null : _openPacking,
                      hasRecord:
                          _tab == 1 &&
                              !controller.loading &&
                              !controller.mutating
                          ? _libraryHasRecord
                          : null,
                      onOpenRecord: controller.mutating
                          ? null
                          : (trip) => _openLatestRecord(trip, originTab: 1),
                      tripMenu: (trip) => TripCardMenu(
                        key: Key('trip-menu-${trip.id}'),
                        tripName: trip.name,
                        editLabel: controller.canPlanTrips
                            ? '여행 정보 수정'
                            : '이름 수정',
                        selectedTripId: selected.id,
                        active: _tab == 1,
                        onSelected: canWrite
                            ? (action) {
                                if (_sharedCurrent() &&
                                    !controller.mutating &&
                                    storageCanWrite(controller.repository)) {
                                  unawaited(_runTripMenu(trip, action.name));
                                }
                              }
                            : null,
                      ),
                    ),
                    if (controller.canImportTrips)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Column(
                          children: [
                            const Divider(color: Colors.white24),
                            _LibraryImportTile(
                              key: const ValueKey('import-trip-items'),
                              icon: Icons.luggage_outlined,
                              title: '이전 여행에서 가져오기',
                              subtitle: '기존 여행의 준비물 재사용',
                              onCover: true,
                              onTap: canCreate ? _importFromLibrary : null,
                            ),
                          ],
                        ),
                      ),
                  ] else
                    tripStatus(
                      TripListStatus.library(
                        onPressed: canCreate ? _create : null,
                      ),
                    ),
                  if (controller.canCopyChecklist)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: _LibraryImportTile(
                        icon: Icons.copy_outlined,
                        title: '공유받은 목록 가져오기',
                        subtitle: '공유 링크로 준비물 추가',
                        onCover: hasTrips,
                        onTap: canCreate ? () => _receiveCopy() : null,
                      ),
                    ),
                  if (widget.sharedGateway != null)
                    ListTile(
                      key: const Key('shared-checklists-open'),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                      ),
                      leading: const Icon(Icons.group_outlined),
                      title: const Text('함께 챙기는 여행'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: controller.mutating ? null : _openSharedLists,
                    ),
                ],
              ],
            ),
          ),
        ),
      );
      AppBar emptyAppBar() => AppBar(
        backgroundColor: authInk,
        foregroundColor: Colors.white,
        titleSpacing: 20,
        scrolledUnderElevation: 0,
        title: const AuthWordmark(onPhoto: true),
        actions: [accountMenu(onCover: true), const SizedBox(width: 16)],
      );

      Widget tabPage({
        bool assistant = false,
        bool hasCover = false,
        AppBar? appBar,
        required Widget child,
      }) {
        final overCover = hasCover && selected != null;
        return Builder(
          builder: (context) {
            final color = TravelCoverTransitionScope.isVisibleOf(context)
                ? Colors.transparent
                : overCover
                ? const Color(0xff454d49)
                : paper.surface;
            final content = appBar == null
                ? child
                : Theme(
                    data: theme.copyWith(
                      colorScheme: paper,
                      progressIndicatorTheme: theme.progressIndicatorTheme
                          .copyWith(color: paper.primary),
                    ),
                    child: child,
                  );
            return ColoredBox(
              color: color,
              child: SafeArea(
                top: false,
                left: false,
                right: false,
                bottom: !overCover,
                child: Scaffold(
                  resizeToAvoidBottomInset: false,
                  backgroundColor: color,
                  appBar: appBar,
                  body: assistant
                      ? AssistantViewport(
                          reserved: MediaQuery.paddingOf(context).bottom,
                          child: content,
                        )
                      : content,
                ),
              ),
            );
          },
        );
      }

      Widget frame(Widget child) => PopScope(
        canPop: !controller.mutating && _tab == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop &&
              !packingModeActive &&
              !controller.mutating &&
              _tab != 0) {
            setState(() => _tab = 0);
          }
        },
        child: AssistantKeyboardBoundary(
          active: _tab == _chatTab,
          child: child,
        ),
      );

      return frame(
        Scaffold(
          extendBody: true,
          resizeToAvoidBottomInset: _tab != _chatTab,
          backgroundColor: paper.surface,
          body: TravelTabStack(
            index: _tab,
            coverTransitionPair: selected == null ? null : (0, _packingTab),
            transitionCover: selected == null
                ? null
                : PackingTabTransitionCover(
                    key: ValueKey(selected.id),
                    trip: selected,
                  ),
            pages: [
              tabPage(
                hasCover: true,
                appBar: selected == null ? emptyAppBar() : null,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (!hasTrips &&
                        (checkingTrips || controller.error != null))
                      statusBody(const SizedBox.shrink())
                    else
                      travelBody(true),
                    if (selected != null)
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        // The status strip only needs the physical top inset.
                        // Depending on padding here rebuilds every visited tab
                        // as the IME consumes and releases the bottom safe area.
                        height: MediaQuery.viewPaddingOf(context).top,
                        child: const IgnorePointer(
                          child: AnnotatedRegion<SystemUiOverlayStyle>(
                            value: SystemUiOverlayStyle.light,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Color(0x66000000),
                                    Color(0x16000000),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              tabPage(
                hasCover: true,
                appBar: selected == null ? emptyAppBar() : null,
                child: Theme(
                  data: theme.copyWith(
                    colorScheme: paper,
                    dividerColor: paper.outlineVariant,
                    dividerTheme: theme.dividerTheme.copyWith(
                      color: paper.outlineVariant,
                    ),
                  ),
                  child: selected == null
                      ? travelBody(false)
                      : AnnotatedRegion<SystemUiOverlayStyle>(
                          value: SystemUiOverlayStyle.light,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              _libraryBackdrop(selected),
                              if (_createdTrip
                                  case (id: final id, previous: final previous?)
                                  when id == selected.id)
                                TweenAnimationBuilder<double>(
                                  key: ValueKey(id),
                                  tween: Tween(begin: 1, end: 0),
                                  duration: _createdTripMotion,
                                  curve: Curves.easeInOutCubic,
                                  child: RepaintBoundary(
                                    child: _libraryBackdrop(previous),
                                  ),
                                  builder: (_, value, child) =>
                                      Opacity(opacity: value, child: child),
                                ),
                              const DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Color(0xcd192832),
                                      Color(0xea202825),
                                    ],
                                  ),
                                ),
                              ),
                              ListTileTheme(
                                data: const ListTileThemeData(
                                  textColor: Colors.white,
                                  iconColor: Color(0xffd1dad6),
                                ),
                                child: DefaultTextStyle.merge(
                                  style: const TextStyle(color: Colors.white),
                                  child: SafeArea(
                                    top: false,
                                    child: travelBody(false),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
              ),
              tabPage(
                hasCover: true,
                appBar: selected == null ? emptyAppBar() : null,
                child: selected == null
                    ? statusBody(
                        TripListStatus.packing(
                          onPressed: canCreate ? _create : null,
                        ),
                      )
                    : AnnotatedRegion<SystemUiOverlayStyle>(
                        value: SystemUiOverlayStyle.light,
                        child: Builder(
                          builder: (context) => Padding(
                            padding: EdgeInsets.only(
                              bottom: MediaQuery.paddingOf(context).bottom,
                            ),
                            child: MediaQuery.removePadding(
                              context: context,
                              removeBottom: true,
                              child: _TripDetail(
                                key: ValueKey(selected.id),
                                controller: controller,
                                trip: selected,
                                initialStage: _packingEntry?.$1 == selected.id
                                    ? _packingEntry!.$2
                                    : packingEntryStage(
                                        selected,
                                        today,
                                        _visitedStages[selected.id],
                                      ),
                                listFirst: true,
                                embedded: true,
                                onPackingModeChanged: (focused) {
                                  if (!mounted || !_sharedCurrent()) return;
                                  if (!focused &&
                                      _packingModeTripId != selected.id) {
                                    return;
                                  }
                                  setState(() {
                                    _packingModeTripId = focused
                                        ? selected.id
                                        : null;
                                  });
                                },
                                stageRequest: _packingEntry?.$1 == selected.id
                                    ? _packingEntry!.$3
                                    : null,
                                active: _tab == _packingTab,
                                today: today,
                                previousCover: _packingPreviousCover,
                                onChooseTrip:
                                    controller.trips.length > 1 &&
                                        !controller.mutating
                                    ? _chooseTrip
                                    : null,
                                onEdit: (detail) => _edit(detail.trip, detail),
                                onStageChanged: (stage) {
                                  if (_sharedCurrent()) {
                                    setState(
                                      () => _visitedStages[selected.id] = stage,
                                    );
                                  }
                                },
                                onDeleted: controller.load,
                                photos: widget.photos,
                                analysis: widget.analysis,
                                bundles: widget.bundles,
                                routes: widget.routes,
                                evidence: widget.evidence,
                                isSessionCurrent: widget.isSessionCurrent,
                                sharedGateway: widget.sharedGateway,
                              ),
                            ),
                          ),
                        ),
                      ),
              ),
              tabPage(
                child: RecordListPage(
                  session: controller,
                  evidence: widget.evidence,
                  embedded: true,
                  active: _tab == _recordsTab,
                  headerAction: accountMenu(onCover: true),
                  onBack: controller.mutating
                      ? null
                      : () => setState(() => _tab = 0),
                ),
              ),
              tabPage(
                assistant: true,
                appBar: selected == null ? emptyAppBar() : null,
                child:
                    selected != null &&
                        (_tab == _chatTab || _chatTripId == selected.id)
                    ? Column(
                        children: [
                          RepositoryStorageBanner(
                            repository: controller.repository,
                            isSessionCurrent: () => controller.active,
                            onResumed: controller.load,
                          ),
                          Expanded(
                            child: _assistantBody(
                              selected,
                              canWrite,
                              accountMenu(onCover: true),
                            ),
                          ),
                        ],
                      )
                    : selected == null
                    ? statusBody(
                        TripListStatus.assistant(
                          onPressed: canCreate ? _create : null,
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
          bottomNavigationBar: packingModeActive
              ? null
              : _FloatingTravelTabs(
                  selectedIndex: _tab,
                  overCover: tabOverCover,
                  onDestinationSelected: (index) {
                    if (controller.active &&
                        !controller.mutating &&
                        widget.isSessionCurrent?.call() != false &&
                        ModalRoute.of(context)?.isCurrent == true) {
                      FocusManager.instance.primaryFocus?.unfocus();
                      setState(() {
                        if (index == _chatTab) _chatTripId = selected?.id;
                        _tab = index;
                      });
                    }
                  },
                  destinations: [
                    NavigationDestination(
                      key: const Key('travel-home'),
                      icon: Icon(Icons.explore_outlined),
                      selectedIcon: Icon(Icons.explore),
                      tooltip: '여행 요약',
                      label: shortLabels ? '요약' : '여행 요약',
                    ),
                    const NavigationDestination(
                      key: Key('travel-library'),
                      icon: Icon(Icons.luggage_outlined),
                      selectedIcon: Icon(Icons.luggage_outlined),
                      label: '내 여행',
                    ),
                    const NavigationDestination(
                      key: Key('travel-packing'),
                      icon: Icon(Icons.checklist_rounded),
                      selectedIcon: Icon(Icons.checklist_rounded),
                      label: '준비물',
                    ),
                    NavigationDestination(
                      key: const Key('open-records'),
                      enabled: !controller.mutating,
                      icon: const Icon(Icons.history),
                      tooltip: '점검 기록',
                      label: shortLabels ? '기록' : '점검 기록',
                    ),
                    NavigationDestination(
                      key: const Key('travel-chat'),
                      icon: Icon(Icons.chat_bubble_outline),
                      selectedIcon: Icon(Icons.chat_bubble),
                      tooltip: '여행 도우미',
                      label: shortLabels ? '도우미' : '여행 도우미',
                    ),
                  ],
                ),
        ),
      );
    },
  );
}

class _LibraryImportTile extends StatelessWidget {
  const _LibraryImportTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onCover,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool onCover;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final ink = onCover ? Colors.white : colors.onSurface;
    final muted = onCover
        ? ListTileTheme.of(context).iconColor ?? Colors.white70
        : colors.onSurfaceVariant;
    final opacity = onTap == null ? .5 : 1.0;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      minTileHeight: 62,
      visualDensity: VisualDensity.compact,
      leading: Icon(icon, size: 22),
      title: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          color: ink.withValues(alpha: opacity),
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: theme.textTheme.bodySmall?.copyWith(
          color: muted.withValues(alpha: opacity),
        ),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}

class _FloatingTravelTabs extends StatelessWidget {
  const _FloatingTravelTabs({
    required this.selectedIndex,
    required this.overCover,
    required this.onDestinationSelected,
    required this.destinations,
  });

  final int selectedIndex;
  final bool overCover;
  final ValueChanged<int> onDestinationSelected;
  final List<Widget> destinations;

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 365;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 210);
    Color foreground(Set<WidgetState> states) {
      if (states.contains(WidgetState.disabled)) return const Color(0xffa3aaa6);
      return states.contains(WidgetState.selected)
          ? const Color(0xff212c27)
          : const Color(0xffedf1ee);
    }

    final chat = selectedIndex == _TripsPageState._chatTab;
    final tabs = SafeArea(
      maintainBottomViewPadding: chat,
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 3, 12, 5),
        child: Material(
          color: overCover && !narrow
              ? const Color(0xad39403d)
              : const Color(0xf0414945),
          shape: const StadiumBorder(
            side: BorderSide(color: Color(0x447d8982)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Stack(
              children: [
                Positioned.fill(
                  child: AnimatedAlign(
                    duration: duration,
                    curve: Curves.easeOutCubic,
                    alignment: AlignmentDirectional(
                      -1 + 2 * selectedIndex / (destinations.length - 1),
                      0,
                    ),
                    child: FractionallySizedBox(
                      widthFactor: 1 / destinations.length,
                      heightFactor: 1,
                      child: const DecoratedBox(
                        key: Key('travel-tab-capsule'),
                        decoration: ShapeDecoration(
                          color: Colors.white,
                          shape: StadiumBorder(),
                        ),
                      ),
                    ),
                  ),
                ),
                NavigationBarTheme(
                  data: NavigationBarTheme.of(context).copyWith(
                    iconTheme: WidgetStateProperty.resolveWith(
                      (s) => IconThemeData(size: 21, color: foreground(s)),
                    ),
                    labelTextStyle: WidgetStateProperty.resolveWith(
                      (s) => TextStyle(
                        fontSize: narrow ? 9.5 : 11,
                        fontWeight: FontWeight.w600,
                        color: foreground(s),
                      ),
                    ),
                  ),
                  child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.6,
                    child: NavigationBar(
                      selectedIndex: selectedIndex,
                      onDestinationSelected: onDestinationSelected,
                      animationDuration: duration,
                      labelPadding: const EdgeInsets.symmetric(vertical: 2),
                      height: 56,
                      elevation: 0,
                      backgroundColor: Colors.transparent,
                      indicatorColor: Colors.transparent,
                      surfaceTintColor: Colors.transparent,
                      destinations: destinations,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    // Clip only the portion occupied by the keyboard. Keep the full bar in
    // layout so the composer cannot be displaced a second time on dismissal.
    final bar = RepaintBoundary(child: tabs);
    return Builder(
      builder: (context) {
        final inset = chat ? AssistantInset.of(context) : 0.0;
        return IgnorePointer(
          ignoring: inset > 0,
          child: ExcludeSemantics(
            excluding: inset > 0,
            child: ClipRect(clipper: AssistantVisibleTabs(inset), child: bar),
          ),
        );
      },
    );
  }
}

ButtonStyle _coverActionStyle() => IconButton.styleFrom(
  foregroundColor: Colors.white,
  backgroundColor: Colors.black.withValues(alpha: .42),
  disabledForegroundColor: Colors.white54,
  disabledBackgroundColor: Colors.black26,
  minimumSize: const Size.square(48),
);

String _tripDeleteMessage(Trip trip) {
  final items = trip.itemCount == 0 ? '준비물' : '준비물 ${trip.itemCount}항목';
  return '$items, 출발·복귀 체크, 표지, 점검 사진과 판정, 도우미 대화가 삭제돼요. 되돌릴 수 없어요.\n\n'
      '저장한 기록과 그 안의 사진은 점검 기록에 남아요. 앨범 원본도 남아요.';
}

class _TripDetail extends StatefulWidget {
  const _TripDetail({
    super.key,
    required this.controller,
    required this.trip,
    required this.initialStage,
    required this.listFirst,
    required this.onStageChanged,
    required this.onEdit,
    this.photos,
    this.analysis,
    this.bundles,
    this.routes,
    this.evidence,
    this.isSessionCurrent,
    this.sharedGateway,
    this.embedded = false,
    this.onPackingModeChanged,
    this.stageRequest,
    this.active = true,
    this.today,
    this.previousCover,
    this.onChooseTrip,
    this.onDeleted,
  });
  final TripController controller;
  final Trip trip;
  final ChecklistStage initialStage;
  final bool listFirst;
  final ValueChanged<ChecklistStage> onStageChanged;
  final Future<void> Function(TripDetailController) onEdit;
  final PhotoCoordinator? photos;
  final AnalysisCoordinator? analysis;
  final BundleCoordinator? bundles;
  final RouteObserver<PageRoute<dynamic>>? routes;
  final RecordEvidenceCoordinator? evidence;
  final bool Function()? isSessionCurrent;
  final SharedChecklistGateway? sharedGateway;
  final bool embedded;
  final ValueChanged<bool>? onPackingModeChanged;
  final int? stageRequest;
  final bool active;
  final DateTime? today;
  final Trip? previousCover;
  final VoidCallback? onChooseTrip;
  final Future<void> Function()? onDeleted;
  @override
  State<_TripDetail> createState() => _TripDetailState();
}

enum _PhotoIntent { edit, editOnly, analyzeSaved, reviewCandidates, retrySave }

enum _PackingPhotoChoice { discover, compare, manage }

enum _PackingFilter { all, unchecked, completed }

typedef _PackingPhotoEditor = ({
  Completer<bool> result,
  BundleCoordinator coordinator,
  bool allowAnalysis,
});

typedef _PackingRemoval = ({
  PackingItem item,
  ChecklistStage stage,
  bool search,
  int index,
  String? heading,
});

class _TripDetailState extends State<_TripDetail>
    with RouteAware, SingleTickerProviderStateMixin {
  int _reviewGeneration = 0;
  ChecklistStage _observedStage = ChecklistStage.departure;
  bool _openingReview = false;
  bool _openingPhotoWorkflow = false;
  bool _openingPackingPhotoChoices = false;
  int _photoWorkflowGeneration = 0;
  _PackingPhotoEditor? _packingPhotoEditor;
  bool _packingPhotoPreviewOpen = false;
  bool _pushingChecklistPage = false;
  bool _searching = false;
  String _itemQuery = '';
  PackingCategory? _categoryFilter;
  var _packingFilter = _PackingFilter.all;
  double _stageSlide = 0;
  final _collapsedCategories = <PackingCategory>{};
  final _expandedCompleted = <ChecklistStage>{};
  final _photoToolsKey = GlobalKey(debugLabel: 'trip-photo-tools');
  final _packingHeaderKey = GlobalKey(debugLabel: 'packing-sticky-header');
  final _checklistScroll = ScrollController();
  static const _packingRemovalDuration = Duration(milliseconds: 180);
  _PackingRemoval? _packingRemoval;
  bool _collapsePackingRemoval = false;
  final _searchScroll = ScrollController();
  final _packingSearchText = TextEditingController();
  final _packingSearchFocus = FocusNode(debugLabel: 'packing-search');
  final _packingQuery = ValueNotifier('');
  bool _packingSearchVisible = false;
  double? _beforePackingSearch;
  late final _packingSearchMotion =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 260),
        reverseDuration: const Duration(milliseconds: 230),
      )..addStatusListener((status) {
        if (status == AnimationStatus.dismissed && !_searching) {
          _finishPackingSearch();
        }
      });

  Future<bool> _presentPackingPhotoEditor(
    BundleCoordinator coordinator,
    bool allowAnalysis,
  ) async {
    _endRecordNotice();
    final offset = _checklistScroll.hasClients ? _checklistScroll.offset : null;
    final editor = (
      result: Completer<bool>(),
      coordinator: coordinator,
      allowAnalysis: allowAnalysis,
    );
    setState(() => _packingPhotoEditor = editor);
    widget.onPackingModeChanged?.call(true);
    final analyze = await editor.result.future;
    if (!mounted) return false;
    setState(() {
      _packingPhotoEditor = null;
      _packingPhotoPreviewOpen = false;
    });
    widget.onPackingModeChanged?.call(false);
    if (offset != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_checklistScroll.hasClients) return;
        final position = _checklistScroll.position;
        final restored = offset.clamp(0.0, position.maxScrollExtent);
        if (restored != position.pixels) position.jumpTo(restored);
      });
    }
    return analyze;
  }

  void _finishPackingPhotoEditor([bool analyze = false]) {
    final result = _packingPhotoEditor?.result;
    if (result != null && !result.isCompleted) result.complete(analyze);
  }

  Future<void> _showPhotoTools([
    _PhotoIntent intent = _PhotoIntent.edit,
    BundlePurpose? purpose,
  ]) async {
    final bundles = widget.bundles;
    if (bundles != null) {
      if (_openingPhotoWorkflow) return;
      final workflowGeneration = ++_photoWorkflowGeneration;
      setState(() => _openingPhotoWorkflow = true);
      final trip = widget.trip.id, stage = _detail.stage;
      final reviewGeneration = _reviewGeneration;
      bool current() =>
          mounted &&
          widget.active &&
          widget.controller.active &&
          widget.isSessionCurrent?.call() != false &&
          !_detail.deleted &&
          widget.trip.id == trip &&
          _detail.stage == stage &&
          _reviewGeneration == reviewGeneration;
      try {
        Future<void> refreshItems() async {
          if (!current()) return;
          await widget.controller.load();
          if (current()) await _detail.load();
        }

        if (intent == _PhotoIntent.reviewCandidates) {
          await reviewOpenDiscovery(
            context,
            bundles,
            trip,
            tripName: widget.trip.name,
            onPushing: (pushing) => _pushingChecklistPage = pushing,
            isCurrent: current,
            onItemsAdded: refreshItems,
          );
          return;
        }
        if (intent == _PhotoIntent.edit || intent == _PhotoIntent.editOnly) {
          final allowAnalysis =
              intent != _PhotoIntent.editOnly &&
              bundles.openEnabled &&
              (stage == ChecklistStage.departure ||
                  _detail.targetItems.isNotEmpty);
          final analyze = await showBundleEditor(
            context,
            bundles,
            trip,
            stage,
            allowAnalysis: allowAnalysis,
            tripName: _detail.trip.name,
            onGuidePushing: (pushing) => _pushingChecklistPage = pushing,
            isCurrent: current,
            presentInline: widget.embedded
                ? () => _presentPackingPhotoEditor(bundles, allowAnalysis)
                : null,
          );
          if (!analyze) return;
        }
        if (intent == _PhotoIntent.analyzeSaved &&
            bundles.openOverview(trip, stage) == null) {
          await bundles.load(trip, stage);
        }
        if (!mounted || !current()) return;
        await runOpenAnalysis(
          context,
          bundles,
          trip,
          stage,
          purpose ??
              (stage == ChecklistStage.departure
                  ? BundlePurpose.discovery
                  : BundlePurpose.comparison),
          items: _detail.targetItems,
          allItems: _detail.items,
          tripName: widget.trip.name,
          onPushing: (pushing) => _pushingChecklistPage = pushing,
          retry: intent == _PhotoIntent.retrySave,
          isCurrent: current,
          onItemsAdded: refreshItems,
          onAnalysisSaved: (overview) =>
              _openReturnReview(expectedOpen: overview),
          onRequestStarted: () {
            if (mounted && _photoWorkflowGeneration == workflowGeneration) {
              setState(() => _openingPhotoWorkflow = false);
            }
          },
          onRequestFailed: () {
            final message = bundles.error;
            if (message == null || !current()) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(message),
                action: SnackBarAction(
                  label: '자세히',
                  onPressed: () {
                    if (current()) unawaited(_revealPhotoTools());
                  },
                ),
              ),
            );
          },
        );
      } finally {
        if (mounted && _photoWorkflowGeneration == workflowGeneration) {
          setState(() => _openingPhotoWorkflow = false);
        }
      }
      return;
    }
    await _revealPhotoTools();
  }

  Future<void> _openPackingPhotos() async {
    final bundles = widget.bundles;
    if (_detail.returning && _detail.targetItems.isEmpty) {
      await _showPhotoTools(_PhotoIntent.editOnly);
      return;
    }
    if (bundles?.openEnabled != true ||
        _detail.returning ||
        _detail.targetItems.isEmpty) {
      await _showPhotoTools();
      return;
    }
    if (_openingPackingPhotoChoices) return;
    _openingPackingPhotoChoices = true;
    try {
      final generation = _reviewGeneration;
      final navigator = Navigator.of(context);
      final paper = journeySheetColors(Theme.of(context).colorScheme);
      final route = TripFormSheetRoute<_PackingPhotoChoice>(
        builder: (sheetContext) => SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          '사진 점검',
                          style: tripFormTitleStyle(sheetContext),
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      tooltip: '닫기',
                      color: paper.onSurfaceVariant,
                      icon: const Icon(Icons.close, size: 21),
                    ),
                  ],
                ),
                for (final (choice, icon, title, subtitle) in const [
                  (
                    _PackingPhotoChoice.discover,
                    Icons.travel_explore_outlined,
                    '사진에서 준비물 찾기',
                    '사진 속 물건을 찾아 목록에 추가해요.',
                  ),
                  (
                    _PackingPhotoChoice.compare,
                    Icons.fact_check_outlined,
                    '기존 준비물과 대조',
                    '등록한 준비물이 사진에 있는지 확인해요.',
                  ),
                  (
                    _PackingPhotoChoice.manage,
                    Icons.photo_library_outlined,
                    '사진 관리',
                    '사진을 찍거나 추가·교체해요.',
                  ),
                ]) ...[
                  if (choice != _PackingPhotoChoice.discover)
                    Divider(height: 1, color: paper.outlineVariant),
                  ListTile(
                    key: Key('packing-photo-${choice.name}'),
                    contentPadding: EdgeInsets.zero,
                    textColor: paper.onSurface,
                    iconColor: paper.onSurfaceVariant,
                    leading: Icon(icon),
                    title: Text(title),
                    subtitle: Text(
                      subtitle,
                      style: Theme.of(sheetContext).textTheme.bodyMedium
                          ?.copyWith(color: paper.onSurfaceVariant),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(sheetContext).pop(choice),
                  ),
                ],
              ],
            ),
          ),
        ),
        capturedThemes: InheritedTheme.capture(
          from: context,
          to: navigator.context,
        ),
        backgroundColor: paper.surface,
        barrierLabel: MaterialLocalizations.of(context)
            .modalBarrierDismissLabel,
        fromCreateForm: false,
        reducedMotion: MediaQuery.disableAnimationsOf(context),
      );
      final choice = await navigator.push(route);
      await route.completed;
      if (!mounted ||
          !widget.active ||
          !widget.controller.active ||
          generation != _reviewGeneration ||
          choice == null) {
        return;
      }
      if (choice == _PackingPhotoChoice.manage) {
        await _showPhotoTools(_PhotoIntent.editOnly);
      } else {
        final hasSaved =
            bundles!
                .openOverview(widget.trip.id, _detail.stage)
                ?.set
                .photos
                .isNotEmpty ==
            true;
        await _showPhotoTools(
          hasSaved ? _PhotoIntent.analyzeSaved : _PhotoIntent.edit,
          choice == _PackingPhotoChoice.compare
              ? BundlePurpose.comparison
              : BundlePurpose.discovery,
        );
      }
    } finally {
      _openingPackingPhotoChoices = false;
    }
  }

  Widget? _photoFollowUp(BundleCoordinator bundles, bool enabled) {
    final tripId = widget.trip.id, stage = _detail.stage;
    final overview = bundles.openOverview(tripId, stage);
    final activity = bundles.activityFor(tripId, stage);
    final notice = bundles.noticeFor(tripId, stage);
    final candidates = _detail.returning
        ? 0
        : (bundles.pendingCandidateCount(tripId) ?? 0);
    final children = <Widget>[
      if (activity != null) ...[
        AnalysisActivityStatus(
          activity: activity,
          onCancel: () => bundles.cancelForTrip(tripId),
        ),
        if (activity.step == AnalysisStep.waiting &&
            (overview?.results.isNotEmpty == true || candidates > 0))
          const Text('재분석 중 · 이전 결과를 표시해요.'),
      ] else if (bundles.hasUnsavedOpenResultFor(tripId, stage))
        OutlinedButton.icon(
          onPressed: bundles.busy || _openingPhotoWorkflow
              ? null
              : () => _showPhotoTools(
                  _PhotoIntent.retrySave,
                  bundles.unsavedOpenPurposeFor(tripId, stage),
                ),
          icon: const Icon(Icons.refresh),
          label: const Text('받은 결과만 다시 저장'),
        )
      else if (candidates > 0)
        FilledButton.icon(
          key: const Key('pending-photo-review'),
          onPressed: enabled
              ? () => _showPhotoTools(_PhotoIntent.reviewCandidates)
              : null,
          icon: const Icon(Icons.playlist_add_check),
          label: Text('찾은 준비물 $candidates개 검토'),
        ),
      if (notice != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Semantics(liveRegion: true, child: Text(notice)),
        ),
      if (bundles.error case final error?
          when widget.embedded && notice == null)
        Semantics(liveRegion: true, child: Text(error)),
    ];
    if (children.isEmpty) return null;
    if (children.length == 1) return children.single;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  Future<void> _revealPhotoTools() async {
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

  final _thumbnailValidations = <String, Future<void>>{};
  List<MarkedItemPhoto> _markedPhotos(
    BundleCoordinator bundles,
    Map<int, String> qualifiers,
  ) => markedItemPhotos(
    overview: bundles.openOverview(widget.trip.id, _detail.stage),
    owner: widget.controller.ownerId,
    tripId: widget.trip.id,
    stage: _detail.stage,
    items: _detail.targetItems,
    qualifiers: qualifiers,
  );

  Future<void> _openItemPhoto(
    BundleCoordinator bundles,
    MarkedItemPhoto initial,
    int id,
    BuildContext? thumbnail,
  ) {
    final stage = _detail.stage, generation = bundles.contextGeneration;
    final originalSet = bundles
        .openOverview(widget.trip.id, stage)
        ?.set
        .contextKey;
    bool current() =>
        mounted &&
        widget.active &&
        widget.isSessionCurrent?.call() != false &&
        !_detail.deleted &&
        _detail.stage == stage &&
        bundles.current(generation) &&
        bundles.openOverview(widget.trip.id, stage)?.set.contextKey ==
            originalSet;
    final imageAnchor = GlobalKey();
    final reduced = MediaQuery.disableAnimationsOf(context);
    return showGeneralDialog<void>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      transitionDuration: reduced
          ? Duration.zero
          : const Duration(milliseconds: 320),
      transitionBuilder: (context, animation, _, child) => thumbnail == null
          ? FadeTransition(opacity: animation, child: child)
          : ItemPhotoTransition(
              animation: animation,
              thumbnail: thumbnail,
              imageAnchor: imageAnchor,
              photo: initial,
              itemId: id,
              isCurrent: current,
              files: bundles.photos.files,
              child: child,
            ),
      pageBuilder: (context, _, _) => ListenableBuilder(
        listenable: _changes,
        builder: (context, _) {
          final album = current()
              ? _markedPhotos(
                  bundles,
                  duplicateItemQualifiers(_detail.items),
                ).where((p) => p.photo.id == initial.photo.id).firstOrNull
              : null;
          if (album == null || !album.marks.containsKey(id)) {
            return AlertDialog(
              content: const Text('사진 근거가 바뀌었어요. 목록에서 다시 열어주세요.'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('목록으로'),
                ),
              ],
            );
          }
          return ItemPhotoReview(
            album: album,
            initialId: id,
            imageAnchor: imageAnchor,
            files: bundles.photos.files,
            canCheck:
                !widget.controller.mutating &&
                !(widget.photos?.busy ?? false) &&
                !_detail.loading &&
                storageCanWrite(widget.controller.repository),
            saveError: _detail.saveError,
            onCheck: (itemId, checked) async =>
                current() &&
                album.marks.containsKey(itemId) &&
                await _detail.setChecked(itemId, checked),
          );
        },
      ),
    );
  }

  late final _detail = TripDetailController(
    session: widget.controller,
    trip: widget.trip,
    isSessionCurrent: widget.isSessionCurrent,
  );
  int? _appliedStageRequest;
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
    _detail.changeStage(widget.initialStage);
    _appliedStageRequest = widget.stageRequest;
    _observedStage = _detail.stage;
    _detail.addListener(_analysisChanged);
    widget.photos?.addListener(_analysisChanged);
    if (widget.active) {
      unawaited(_detail.load());
      _analysisChanged();
    }
  }

  @override
  void didUpdateWidget(_TripDetail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trip.id != widget.trip.id || !widget.active) {
      _endRecordNotice();
    }
    if (oldWidget.active && !widget.active) {
      _leaveChecklist(notify: false);
    }
    if (!widget.embedded || !widget.active) return;
    if (!oldWidget.active ||
        !identical(oldWidget.trip, widget.trip) ||
        oldWidget.stageRequest != widget.stageRequest) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !widget.active || !widget.controller.active) return;
        if (_appliedStageRequest != widget.stageRequest) {
          _appliedStageRequest = widget.stageRequest;
          if (widget.stageRequest != null) _changeStage(widget.initialStage);
        }
        // The detail publishes its own confirmed Trip back to the session.
        // A different instance here came from an external edit or reload.
        if (!identical(_detail.trip, widget.trip)) {
          _detail.trip = widget.trip;
          unawaited(_detail.load());
        } else if (!_detail.hasLoaded &&
            !_detail.loading &&
            _detail.loadError == null) {
          unawaited(_detail.load());
        }
      });
    }
  }

  void _changeStage(ChecklistStage stage) {
    if (!widget.active || (widget.photos?.busy ?? false)) return;
    final before = _detail.stage;
    _detail.changeStage(stage);
    if (before != _detail.stage) {
      _stageSlide = stage == ChecklistStage.returning ? .035 : -.035;
      _packingFilter = _PackingFilter.all;
      if (_searching) _closeSearch();
      widget.onStageChanged(_detail.stage);
    }
  }

  void _openPackingSearch() {
    if (_packingSearchVisible) return;
    _beforePackingSearch = _checklistScroll.hasClients
        ? _checklistScroll.offset
        : null;
    _packingSearchText.clear();
    _packingQuery.value = '';
    setState(() {
      _searching = true;
      _packingSearchVisible = true;
    });
    widget.onPackingModeChanged?.call(true);
    if (MediaQuery.disableAnimationsOf(context)) {
      _packingSearchMotion.value = 1;
    } else {
      _packingSearchMotion.forward();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.active && _searching) {
        _packingSearchFocus.requestFocus();
      }
    });
  }

  void _closeSearch() {
    if (!_searching) return;
    if (widget.embedded) _packingSearchFocus.unfocus();
    setState(() {
      _searching = false;
      _itemQuery = '';
    });
    if (!widget.embedded) return;
    if (MediaQuery.disableAnimationsOf(context) ||
        _packingSearchMotion.isDismissed) {
      _packingSearchMotion.value = 0;
      if (_packingSearchVisible) _finishPackingSearch();
    } else {
      _packingSearchMotion.reverse();
    }
  }

  void _finishPackingSearch() {
    setState(() => _packingSearchVisible = false);
    widget.onPackingModeChanged?.call(false);
    final offset = _beforePackingSearch;
    _beforePackingSearch = null;
    if (offset == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _packingSearchVisible || !_checklistScroll.hasClients) {
        return;
      }
      final position = _checklistScroll.position;
      final restored = offset.clamp(0.0, position.maxScrollExtent);
      if (restored != position.pixels) position.jumpTo(restored);
    });
  }

  void _changePackingQuery(String value) {
    _packingQuery.value = value.trim().toLowerCase();
    if (_searchScroll.hasClients && _searchScroll.offset != 0) {
      _searchScroll.jumpTo(0);
    }
  }

  void _showStartOfPackingResults() {
    final header = _packingHeaderKey.currentContext?.findRenderObject();
    if (header is! RenderSliver || !_checklistScroll.hasClients) return;
    // A new filter should start just below the pinned controls, even if the
    // previous, longer list was scrolled well past them.
    final start = header.constraints.precedingScrollExtent + 1;
    if (_checklistScroll.offset > start) _checklistScroll.jumpTo(start);
  }

  void _setPackingCategory(PackingCategory? category) {
    if (!widget.active) return;
    if (_categoryFilter != category && !_packingSearchVisible) {
      _showStartOfPackingResults();
    }
    setState(() {
      _stageSlide = 0;
      _categoryFilter = category;
      if (category != null) _collapsedCategories.remove(category);
    });
  }

  void _analysisChanged() {
    if (!widget.active) return;
    if (_observedStage != _detail.stage ||
        (_categoryFilter != null &&
            !_detail.targetItems.any(
              (item) => item.category == _categoryFilter,
            ))) {
      _categoryFilter = null;
    }
    if (_observedStage != _detail.stage) {
      _finishPackingPhotoEditor();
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
    if (route?.isCurrent != true) _endRecordNotice();
    if (route is PageRoute<dynamic>) widget.routes?.subscribe(this, route);
  }

  @override
  void didPushNext() {
    if (widget.active && !_packingPhotoPreviewOpen && !_pushingChecklistPage) {
      _leaveChecklist();
    }
  }

  void _openPhotoEvidence(PackingItem item, String? qualifier) {
    final bundles = widget.bundles!;
    final trip = widget.trip;
    final stage = _detail.stage;
    final generation = _reviewGeneration;
    final bundleGeneration = bundles.contextGeneration;
    bool current() =>
        mounted &&
        widget.active &&
        widget.isSessionCurrent?.call() != false &&
        !_detail.deleted &&
        widget.trip.id == trip.id &&
        _detail.stage == stage &&
        _detail.targetItems.any((entry) => entry.id == item.id) &&
        _reviewGeneration == generation &&
        bundles.current(bundleGeneration);
    if (!current() ||
        _pushingChecklistPage ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    _pushingChecklistPage = true;
    try {
      unawaited(
        showOpenPhotoEvidence(
          context,
          coordinator: bundles,
          trip: trip,
          stage: stage,
          item: item,
          qualifier: qualifier,
          changes: _changes,
          isCurrent: current,
        ),
      );
    } finally {
      _pushingChecklistPage = false;
    }
  }

  void _leaveChecklist({bool notify = true}) {
    _finishPackingPhotoEditor();
    ++_reviewGeneration;
    _detail.invalidateReturnReviews();
    unawaited(widget.analysis?.cancelForTrip(widget.trip.id, notify: notify));
    unawaited(widget.bundles?.cancelForTrip(widget.trip.id, notify: notify));
  }

  @override
  void dispose() {
    _endRecordNotice();
    _finishPackingPhotoEditor();
    ++_reviewGeneration;
    _detail.invalidateReturnReviews();
    widget.routes?.unsubscribe(this);
    _detail.removeListener(_analysisChanged);
    widget.photos?.removeListener(_analysisChanged);
    if (widget.active) {
      unawaited(widget.analysis?.cancelForTrip(widget.trip.id, notify: false));
      unawaited(widget.bundles?.cancelForTrip(widget.trip.id, notify: false));
    }
    _detail.dispose();
    _checklistScroll.dispose();
    _searchScroll.dispose();
    _packingSearchText.dispose();
    _packingSearchFocus.dispose();
    _packingQuery.dispose();
    _packingSearchMotion.dispose();
    super.dispose();
  }

  Future<void> _editTrip() => widget.onEdit(_detail);
  Future<void> _deleteTrip() async {
    final deleted = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: false,
      builder: (_) => ConfirmationDialog(
        title: '여행을 삭제할까요?',
        subject: _detail.trip.name,
        confirmLabel: '여행 삭제',
        message: _tripDeleteMessage(_detail.trip),
        onConfirm: _detail.deleteTrip,
      ),
    );
    if (mounted && deleted == true) {
      if (widget.onDeleted case final reload?) {
        await reload();
      } else {
        Navigator.of(context).pop();
      }
    }
  }

  Future<void> _editItem(PackingItem item) => showPackingItemForm(
    context,
    (key) => RegistrationDialog(
      key: key,
      item: true,
      editing: true,
      returnOnly: item.isReturnOnly,
      initialName: item.name,
      initialQuantity: item.quantity,
      initialMemo: item.memo,
      initialCategory: item.category,
      onSaveItem: widget.controller.repository is PackingCategoryRepository
          ? (name, quantity, memo, category) =>
                _detail.updateItem(item.id, name, quantity, memo, category)
          : null,
      onResumeStorage: () => _resumeForSession(widget.controller),
      onSave: (name, quantity, memo) =>
          _detail.updateItem(item.id, name, quantity, memo),
    ),
  );
  Future<void> _deleteItem(PackingItem item, {_PackingRemoval? removal}) async {
    final navigator = Navigator.of(context);
    final animate = removal != null && !MediaQuery.disableAnimationsOf(context);
    final route = DialogRoute<bool>(
      context: context,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      barrierDismissible: false,
      builder: (_) => ConfirmationDialog(
        title: '준비물 삭제',
        message:
            '‘${item.name}’을 삭제할까요?\n'
            '이 준비물의 출발·복귀 체크도 함께 삭제되며 되돌릴 수 없습니다.'
            '${widget.embedded ? '\n저장한 점검 기록은 유지됩니다.' : ''}',
        onConfirm: () async {
          await _detail.deleteItem(item.id);
          if (animate &&
              mounted &&
              !_detail.items.any((i) => i.id == item.id)) {
            setState(() {
              _packingRemoval = removal;
              _collapsePackingRemoval = false;
            });
          }
        },
      ),
    );
    if (await navigator.push(route) != true || !animate) return;
    await route.completed;
    if (!mounted || _packingRemoval != removal) return;
    setState(() => _collapsePackingRemoval = true);
    await Future<void>.delayed(_packingRemovalDuration);
    if (mounted && _packingRemoval == removal) {
      setState(() => _packingRemoval = null);
    }
  }

  Future<void> _add() => showPackingItemForm(
    context,
    (key) => RegistrationDialog(
      key: key,
      item: true,
      returnOnly: _detail.returning,
      onResumeStorage: () => _resumeForSession(widget.controller),
      onCheckSavedList: () async {
        await _resumeForSession(widget.controller);
        return _detail.listRegistrationEntries();
      },
      onSave: _detail.addItem,
      onSaveItem: widget.controller.repository is PackingCategoryRepository
          ? _detail.addItem
          : null,
    ),
  );

  Future<void> _manageTargets() => pushOpenPreparation<void>(
    context,
    ReturnTargetsDialog(
      controller: _detail,
      onResumeStorage: () => _resumeForSession(widget.controller),
      onEdit: _editItem,
      onDelete: _deleteItem,
    ),
    onPushing: (pushing) => _pushingChecklistPage = pushing,
  );

  bool _reviewCurrent(int generation) =>
      mounted &&
      widget.active &&
      widget.controller.active &&
      widget.isSessionCurrent?.call() != false &&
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
          review.ownerId != widget.controller.ownerId ||
          review.tripId != widget.trip.id ||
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
      final bundles = widget.bundles;
      final files = (widget.photos ?? bundles?.photos)?.files;
      await pushOpenPreparation<bool>(
        context,
        ReturnReviewDialog(
          review: review,
          tripName: _detail.trip.name,
          onViewEvidence: (pageContext, snapshot, item, qualifier) async {
            if (!_reviewCurrent(selectedGeneration) ||
                ModalRoute.of(pageContext)?.isCurrent != true) {
              return null;
            }
            final bundleGeneration = bundles?.contextGeneration;
            bool current() =>
                _reviewCurrent(selectedGeneration) &&
                (bundles == null || bundles.current(bundleGeneration!));
            OpenResult? saved;
            await showOpenPhotoEvidence(
              pageContext,
              coordinator: bundles,
              files: files,
              trip: _detail.trip,
              stage: ChecklistStage.returning,
              item: item,
              qualifier: qualifier,
              changes: _changes,
              isCurrent: current,
              returnReview: snapshot,
              onVerdictSaved: (result) => saved = result,
            );
            final result = saved;
            if (result == null || !current()) return null;
            return _detail.refreshReturnReviewAfterVerdict(snapshot, result);
          },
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
        onPushing: (pushing) => _pushingChecklistPage = pushing,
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

  // A record notice belongs to this checklist, not to the shared messenger.
  // Wait for onVisible if another feature still owns the front of the queue.
  VoidCallback? _dismissRecordNotice;

  void _endRecordNotice() {
    final dismiss = _dismissRecordNotice;
    _dismissRecordNotice = null;
    if (dismiss != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => dismiss());
    }
  }

  Future<void> _saveRecord() async {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    final record = await Navigator.of(context).push(
      recordRoute<InspectionRecordDetail>(
        context,
        (_) => SaveRecordPage(detail: _detail, evidence: widget.evidence),
      ),
    );
    if (!mounted ||
        record == null ||
        !widget.active ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    var visible = false;
    var closed = false;
    late final ScaffoldFeatureController<SnackBar, SnackBarClosedReason> notice;
    void dismiss() {
      if (visible && !closed && messenger.mounted) notice.close();
    }

    _dismissRecordNotice = dismiss;
    notice = messenger.showSnackBar(
      SnackBar(
        onVisible: () {
          visible = true;
          if (_dismissRecordNotice != dismiss) dismiss();
        },
        content: Text('${stageLabel(record.summary.stage)} 기록을 저장했어요'),
        showCloseIcon: true,
        action: SnackBarAction(
          label: '기록 보기',
          onPressed: () {
            if (mounted && widget.controller.active) {
              Navigator.of(context).push(
                recordRoute<void>(
                  context,
                  (_) => RecordDetailPage(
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
    unawaited(
      notice.closed.then((_) {
        closed = true;
        if (_dismissRecordNotice == dismiss) _dismissRecordNotice = null;
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final inherited = Theme.of(context);
    final colors = journeySheetColors(inherited.colorScheme);
    final base = inherited;
    return Theme(
      data: base.copyWith(
        colorScheme: colors,
        checkboxTheme: CheckboxThemeData(
          shape: const CircleBorder(),
          side: BorderSide(color: colors.outline),
        ),
      ),
      child: widget.embedded
          ? Builder(builder: _buildPacking)
          : widget.listFirst
          ? Builder(builder: _buildChecklist)
          : Stack(
              fit: StackFit.expand,
              children: [
                ExcludeSemantics(
                  child: RepaintBoundary(
                    child: ClipRect(
                      child: ImageFiltered(
                        key: const Key('checklist-cover-blur'),
                        imageFilter: ImageFilter.blur(
                          sigmaX: 16,
                          sigmaY: 16,
                          tileMode: TileMode.clamp,
                        ),
                        child: TripCoverArtwork.forTrip(_detail.trip),
                      ),
                    ),
                  ),
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x9e121f29),
                        Color(0xc30c1820),
                        Color(0xe010181e),
                      ],
                      stops: [0, .53, 1],
                    ),
                  ),
                ),
                Builder(builder: _buildChecklist),
              ],
            ),
    );
  }

  Widget _buildPacking(BuildContext context) {
    return PopScope(
      canPop: !_packingSearchVisible,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || !_searching || !widget.active) return;
        // The enclosing Scaffold has already consumed the IME insets.
        if (View.of(context).viewInsets.bottom > 0) {
          _packingSearchFocus.unfocus();
        } else {
          _closeSearch();
        }
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedBuilder(
            animation: _packingSearchMotion,
            child: Builder(builder: _buildChecklist),
            builder: (_, child) => Offstage(
              offstage: _packingSearchMotion.isCompleted,
              child: ExcludeFocus(
                excluding: _packingSearchVisible,
                child: ExcludeSemantics(
                  excluding: _packingSearchVisible,
                  child: IgnorePointer(
                    ignoring: _packingSearchVisible,
                    child: FractionalTranslation(
                      translation: Offset(0, -.10 * _packingSearchMotion.value),
                      child: child,
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (_packingSearchVisible)
            AnimatedBuilder(
              animation: _packingSearchMotion,
              child: ValueListenableBuilder(
                valueListenable: _packingQuery,
                builder: (context, query, _) =>
                    _buildChecklist(context, packingQuery: query),
              ),
              builder: (_, child) {
                final progress = Curves.easeOutCubic.transform(
                  _packingSearchMotion.value,
                );
                return IgnorePointer(
                  ignoring: !_searching,
                  child: FractionalTranslation(
                    translation: Offset(0, .04 * (1 - progress)),
                    child: Opacity(opacity: progress, child: child),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildChecklist(
    BuildContext context, {
    String? packingQuery,
  }) => AnimatedBuilder(
    animation: _changes,
    builder: (context, _) {
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      final packing = widget.embedded;
      final search = packingQuery != null;
      final photoEditor = packing && !search ? _packingPhotoEditor : null;
      final photoMotion = MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 190);
      final itemQuery = packingQuery ?? _itemQuery;
      final sharedCoverVisible =
          packing && TravelCoverTransitionScope.isVisibleOf(context);
      final narrow = MediaQuery.sizeOf(context).width < 360;
      final largeActions =
          MediaQuery.textScalerOf(context).scale(14) > (narrow ? 17 : 19);
      final busy = widget.controller.mutating || (widget.photos?.busy ?? false);
      final canWrite =
          widget.active &&
          !busy &&
          _detail.hasLoaded &&
          !_detail.loading &&
          !_detail.deleted &&
          storageCanWrite(widget.controller.repository);
      final matches = _detail.visibleItems
          .where((item) {
            if (packing &&
                !(switch (_packingFilter) {
                  _PackingFilter.all => true,
                  _PackingFilter.unchecked => !item.isCheckedFor(_detail.stage),
                  _PackingFilter.completed => item.isCheckedFor(_detail.stage),
                })) {
              return false;
            }
            return itemQuery.isEmpty ||
                item.name.toLowerCase().contains(itemQuery) ||
                item.memo.toLowerCase().contains(itemQuery);
          })
          .toList(growable: false);
      final categoryCounts = <PackingCategory, int>{
        for (final item in _detail.targetItems) item.category: 0,
      };
      for (final item in matches) {
        categoryCounts.update(item.category, (count) => count + 1);
      }
      final categoryProgress = <PackingCategory, (int, int)>{};
      if (packing) {
        for (final item in _detail.targetItems) {
          final (done, total) = categoryProgress[item.category] ?? (0, 0);
          categoryProgress[item.category] = (
            done + (item.isCheckedFor(_detail.stage) ? 1 : 0),
            total + 1,
          );
        }
      }
      final visible = _categoryFilter == null
          ? matches
          : matches.where((item) => item.category == _categoryFilter).toList();
      final itemQualifiers = duplicateItemQualifiers(_detail.items);
      final bundles = widget.bundles;
      final openMode = bundles?.openEnabled == true;
      final set = bundles?.overview(widget.trip.id, _detail.stage)?.set;
      final marked = openMode
          ? _markedPhotos(bundles!, itemQualifiers)
          : <MarkedItemPhoto>[];
      final groupCompleted =
          !packing &&
          widget.listFirst &&
          itemQuery.isEmpty &&
          !_detail.onlyIncomplete &&
          marked.any((p) => p.marks.values.any((m) => m.box != null));
      final primaryItems = groupCompleted
          ? visible.where((item) => !item.isCheckedFor(_detail.stage))
          : visible;
      final completed = groupCompleted
          ? visible.where((item) => item.isCheckedFor(_detail.stage)).toList()
          : const <PackingItem>[];
      final rows = <Object>[];
      if ((packing || !widget.listFirst || _categoryFilter == null) &&
          _detail.targetItems.any(
            (item) => item.category != PackingCategory.unclassified,
          )) {
        final urgent = primaryItems
            .where(
              (item) => item.isImportant && !item.isCheckedFor(_detail.stage),
            )
            .toList();
        if (urgent.isNotEmpty) rows.addAll(['중요 미완료', ...urgent]);
        final byCategory = <PackingCategory, List<PackingItem>>{};
        for (final item in primaryItems) {
          if (urgent.contains(item)) continue;
          (byCategory[item.category] ??= []).add(item);
        }
        for (final category in PackingCategory.values) {
          final group = byCategory[category];
          if (group == null) continue;
          rows.add((category, group.length));
          if (search ||
              itemQuery.isNotEmpty ||
              !_collapsedCategories.contains(category)) {
            rows.addAll(group);
          }
        }
      } else {
        rows.addAll(primaryItems);
      }
      if (completed.isNotEmpty) {
        rows.add(_detail.stage);
        if (_expandedCompleted.contains(_detail.stage)) rows.addAll(completed);
      }
      final removal = _packingRemoval;
      final removingRow =
          packing &&
              removal != null &&
              removal.stage == _detail.stage &&
              removal.search == search &&
              !_detail.items.any((item) => item.id == removal.item.id)
          ? removal
          : null;
      if (removingRow != null) {
        rows.insert(removingRow.index.clamp(0, rows.length), removingRow.item);
      }
      final rowIndices = {
        for (final (index, row) in rows.indexed)
          if (row case final PackingItem item)
            ValueKey('item-row-${item.id}'): index,
      };
      final emptyDeparture =
          !_detail.returning &&
          _detail.targetItems.isEmpty &&
          widget.photos != null;
      _thumbnailValidations.removeWhere(
        (id, _) => !marked.any((p) => p.photo.id == id),
      );
      final hasPhotoShortcut =
          (packing || !widget.listFirst) && widget.photos != null;
      final showLowerGallery =
          !packing && (_detail.returning || !hasPhotoShortcut);
      final noReturnTargets = _detail.returning && _detail.targetItems.isEmpty;
      final canUsePhoto =
          canWrite &&
          !_openingPhotoWorkflow &&
          !(bundles?.busy ?? false) &&
          !(bundles?.hasUnsavedResult ?? false) &&
          bundles?.draft == null;
      final bundleMode = set?.isLegacy == false;
      final stagePhotos = set?.ownerId == widget.controller.ownerId
          ? set?.photos
          : null;
      final reviewGeneration = _reviewGeneration;
      final stageSelector = packing
          ? PackingStageControl(
              stage: _detail.stage,
              onChanged: busy || !_detail.hasLoaded ? null : _changeStage,
            )
          : ChecklistStageSelector(
              underline: !widget.listFirst,
              stage: _detail.stage,
              onChanged: busy || !_detail.hasLoaded ? null : _changeStage,
            );
      final savedPhotoAction =
          hasPhotoShortcut &&
          openMode &&
          bundles!.configured &&
          stagePhotos?.isNotEmpty == true &&
          (!_detail.returning || _detail.targetItems.isNotEmpty);
      final cover = TripCoverHeader(
        trip: _detail.trip,
        leading: IconButton(
          key: const ValueKey('trip-back'),
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: busy ? null : () => Navigator.of(context).maybePop(),
          style: _coverActionStyle(),
          icon: const Icon(Icons.arrow_back_ios_new, size: 20),
        ),
        actions: [
          RepositoryStorageAction(
            repository: widget.controller.repository,
            isSessionCurrent: () => widget.controller.active,
            onResumed: _detail.load,
          ),
          IconButton(
            key: const Key('trip-records'),
            tooltip: '이 여행 기록',
            style: _coverActionStyle(),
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
          const SizedBox(width: 8),
          PackingOptionsMenu(
            key: const Key('detail-menu'),
            style: _coverActionStyle(),
            active: canWrite && widget.active,
            selection: (widget.trip.id, _detail.stage),
            onSelected: (value) {
              if (value == 'add') {
                _add();
              } else if (value == 'search') {
                setState(() => _searching = true);
              } else if (value == 'targets') {
                _manageTargets();
              } else if (value == 'review') {
                _openReturnReview();
              } else if (value == 'photos') {
                _showPhotoTools(_PhotoIntent.analyzeSaved);
              } else if (value == 'edit') {
                _editTrip();
              } else if (value == 'collaborate') {
                final gateway = widget.sharedGateway;
                if (gateway != null) {
                  unawaited(
                    _publishTripChecklist(
                      context,
                      controller: widget.controller,
                      gateway: gateway,
                      trip: _detail.trip,
                      isCurrent: () =>
                          mounted &&
                          widget.controller.active &&
                          !_detail.deleted &&
                          widget.isSessionCurrent?.call() != false,
                    ),
                  );
                }
              } else if (value == 'share') {
                final stage = _detail.stage;
                final gateway = widget.sharedGateway;
                bool current() =>
                    mounted &&
                    widget.controller.active &&
                    widget.isSessionCurrent?.call() != false &&
                    !_detail.deleted &&
                    _detail.stage == stage;
                unawaited(
                  showChecklistShare(
                    context,
                    trip: _detail.trip,
                    stage: stage,
                    items: _detail.targetItems,
                    isCurrent: current,
                    onCollaborate: gateway == null
                        ? null
                        : () => _publishTripChecklist(
                            context,
                            controller: widget.controller,
                            gateway: gateway,
                            trip: _detail.trip,
                            isCurrent: current,
                          ),
                  ),
                );
              } else {
                _deleteTrip();
              }
            },
            options: [
              if (_detail.targetItems.isNotEmpty && !packing) ...[
                (
                  id: 'add',
                  label: _detail.returning ? '구입품 추가' : '준비물 추가',
                  icon: Icons.add,
                  group: PackingOptionGroup.inspection,
                  key: const Key('add-item'),
                  enabled: true,
                ),
                (
                  id: 'search',
                  label: '준비물 검색',
                  icon: Icons.search,
                  group: PackingOptionGroup.inspection,
                  key: const Key('checklist-search-open'),
                  enabled: true,
                ),
              ],
              if (_detail.returning &&
                  (packing || _detail.targetItems.isNotEmpty))
                (
                  id: 'targets',
                  label: '복귀 대상 관리',
                  icon: Icons.rule_outlined,
                  group: PackingOptionGroup.inspection,
                  key: const Key('return-targets-open'),
                  enabled: true,
                ),
              if (_detail.returning && _detail.targetItems.isNotEmpty)
                (
                  id: 'review',
                  label: '체크리스트 한 번에 확인',
                  icon: Icons.checklist_outlined,
                  group: PackingOptionGroup.inspection,
                  key: const Key('return-review-open'),
                  enabled: true,
                ),
              if (savedPhotoAction && !packing)
                (
                  id: 'photos',
                  label: _detail.returning ? '사진 대조' : '준비물 찾기',
                  icon: Icons.photo_camera_outlined,
                  group: PackingOptionGroup.inspection,
                  key: const Key('saved-photo-analysis'),
                  enabled: canUsePhoto,
                ),
              (
                id: 'edit',
                label: widget.controller.canPlanTrips ? '여행 정보 수정' : '여행 이름 수정',
                icon: Icons.edit_outlined,
                group: PackingOptionGroup.trip,
                key: null,
                enabled: true,
              ),
              (
                id: 'share',
                label: '체크리스트 공유',
                icon: Icons.share_outlined,
                group: PackingOptionGroup.trip,
                key: null,
                enabled: true,
              ),
              if (widget.sharedGateway != null)
                (
                  id: 'collaborate',
                  label: '동행자와 함께 체크',
                  icon: Icons.group_outlined,
                  group: PackingOptionGroup.trip,
                  key: null,
                  enabled: true,
                ),
              (
                id: 'delete',
                label: '여행 삭제',
                icon: Icons.delete_outline,
                group: PackingOptionGroup.danger,
                key: null,
                enabled: true,
              ),
            ],
          ),
        ],
      );
      final storageBanner = RepositoryStorageBanner(
        repository: widget.controller.repository,
        isSessionCurrent: () => widget.controller.active,
        onResumed: _detail.load,
      );
      final pinListTools =
          MediaQuery.sizeOf(context).height >= 600 &&
          (MediaQuery.textScalerOf(context).scale(16) < 23 ||
              (packing &&
                  (_packingSearchVisible ||
                      MediaQuery.viewInsetsOf(context).bottom == 0)));
      final hasCategories =
          _categoryFilter != null ||
          categoryCounts.keys.any((c) => c != PackingCategory.unclassified);
      final packingCategory = _detail.targetItems.isNotEmpty
          ? PackingCategoryMenu(
              key: const Key('checklist-category-menu'),
              counts: categoryCounts,
              selected: _categoryFilter,
              stage: _detail.stage,
              active: widget.active,
              onChanged: _setPackingCategory,
            )
          : null;
      final packingCategoryChip = _categoryFilter == null
          ? const SizedBox.shrink()
          : Align(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: search ? 1 : null,
              child: PackingCategoryClearChip(
                key: const Key('packing-category-clear'),
                category: _categoryFilter!,
                onClear: () => _setPackingCategory(null),
              ),
            );
      // Reserve space for the filters, first row, fixed actions and system
      // insets before deciding whether to show the expanded travel photo.
      final viewport = MediaQuery.sizeOf(context);
      final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
      final compactStart =
          packing &&
          pinListTools &&
          !search &&
          ((viewport.width < 365 &&
                  viewport.height <= 740 &&
                  textScale > 1.2) ||
              viewport.height - MediaQuery.viewPaddingOf(context).vertical <
                  540 + 220 * (textScale - 1).clamp(0, 1));
      final packingHeader = packing
          ? PackingTabHeader(
              trip: _detail.trip,
              today: widget.today!,
              previousCover: widget.previousCover,
              onChooseTrip: busy ? null : widget.onChooseTrip,
              actions: cover.actions,
            )
          : null;
      Widget packingProgress({bool compact = false}) => PackingProgress(
        stage: _detail.stage,
        total: _detail.targetItems.length,
        completed: _detail.completedCount,
        compact: compact,
      );
      final listTools = packing
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 4,
                          children: [
                            for (final (filter, label) in [
                              (
                                _PackingFilter.all,
                                '전체 ${_detail.targetItems.length}',
                              ),
                              (
                                _PackingFilter.unchecked,
                                '미확인 ${_detail.targetItems.length - _detail.completedCount}',
                              ),
                              (
                                _PackingFilter.completed,
                                '완료 ${_detail.completedCount}',
                              ),
                            ])
                              ChecklistFilterChip(
                                key: Key('packing-filter-${filter.name}'),
                                label: label,
                                condensed: true,
                                selected: _packingFilter == filter,
                                onSelected: (_) {
                                  if (_packingFilter == filter) return;
                                  _showStartOfPackingResults();
                                  setState(() {
                                    _stageSlide = 0;
                                    _packingFilter = filter;
                                  });
                                },
                              ),
                          ],
                        ),
                      ),
                      if (packingCategory != null) ...[
                        packingCategory,
                        IconButton(
                          key: const Key('checklist-search-open'),
                          tooltip: '준비물 검색',
                          onPressed: _openPackingSearch,
                          color: colors.onSurfaceVariant,
                          icon: const Icon(Icons.search),
                        ),
                      ],
                    ],
                  ),
                  if (MediaQuery.disableAnimationsOf(context))
                    packingCategoryChip
                  else
                    AnimatedSize(
                      duration: const Duration(milliseconds: 160),
                      alignment: Alignment.topLeft,
                      curve: Curves.easeOutCubic,
                      child: packingCategoryChip,
                    ),
                ],
              ),
            )
          : Padding(
              padding: EdgeInsets.symmetric(horizontal: pinListTools ? 16 : 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (!widget.listFirst)
                        _ChecklistCategoryMenu(
                          counts: categoryCounts,
                          selected: _categoryFilter,
                          onChanged: (category) => setState(() {
                            _categoryFilter = category;
                            if (category != null) {
                              _collapsedCategories.remove(category);
                            }
                          }),
                        ),
                      if (_detail.targetItems.isNotEmpty)
                        Wrap(
                          spacing: 8,
                          children: [
                            if (widget.listFirst)
                              ChecklistFilterChip(
                                key: const Key('filter-all'),
                                label: '전체 ${_detail.targetItems.length}',
                                selected: !_detail.onlyIncomplete,
                                onSelected: (_) => _detail.filter(false),
                              ),
                            if (!widget.listFirst)
                              Semantics(
                                selected: _detail.onlyIncomplete,
                                key: const Key('filter-incomplete'),
                                child: TextButton(
                                  onPressed: () =>
                                      _detail.filter(!_detail.onlyIncomplete),
                                  style: TextButton.styleFrom(
                                    foregroundColor: const Color(0xff326b85),
                                    textStyle: TextStyle(
                                      fontWeight: _detail.onlyIncomplete
                                          ? FontWeight.bold
                                          : FontWeight.w500,
                                      decoration: _detail.onlyIncomplete
                                          ? TextDecoration.underline
                                          : null,
                                    ),
                                  ),
                                  child: Text(
                                    '미완료 ${_detail.targetItems.length - _detail.completedCount}',
                                  ),
                                ),
                              )
                            else
                              ChecklistFilterChip(
                                key: const Key('filter-incomplete'),
                                label:
                                    '미완료 ${_detail.targetItems.length - _detail.completedCount}',
                                selected: _detail.onlyIncomplete,
                                onSelected: (_) => _detail.filter(true),
                              ),
                          ],
                        ),
                      if (widget.listFirst &&
                          _detail.targetItems.isNotEmpty &&
                          !_searching)
                        IconButton(
                          key: const Key('checklist-search-open'),
                          tooltip: '준비물 검색',
                          onPressed: () => setState(() => _searching = true),
                          icon: const Icon(Icons.search),
                        ),
                      if (widget.listFirst &&
                          _detail.returning &&
                          _detail.targetItems.isNotEmpty)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              key: const Key('return-targets-open'),
                              onPressed: canWrite ? _manageTargets : null,
                              tooltip: '복귀 대상 관리',
                              icon: const Icon(Icons.tune, size: 20),
                            ),
                            IconButton(
                              key: const Key('return-review-open'),
                              onPressed: canWrite
                                  ? () => _openReturnReview()
                                  : null,
                              tooltip: '체크리스트 한 번에 확인',
                              icon: const Icon(Icons.checklist, size: 22),
                            ),
                          ],
                        ),
                    ],
                  ),
                  if (!widget.listFirst)
                    const Divider(height: 1, thickness: 0.5),
                  if (hasCategories && widget.listFirst)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final category in <PackingCategory?>[
                            null,
                            ...PackingCategory.values.where(
                              categoryCounts.containsKey,
                            ),
                          ])
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 6),
                              child: ChoiceChip(
                                key: Key(
                                  'filter-category-${category?.name ?? 'all'}',
                                ),
                                selected: _categoryFilter == category,
                                showCheckmark: false,
                                side: BorderSide.none,
                                backgroundColor: widget.listFirst
                                    ? Colors.transparent
                                    : Colors.white.withValues(alpha: .07),
                                selectedColor: widget.listFirst
                                    ? colors.primaryContainer
                                    : colors.primary,
                                labelStyle: TextStyle(
                                  color:
                                      !widget.listFirst &&
                                          _categoryFilter == category
                                      ? colors.onPrimary
                                      : colors.onSurface,
                                ),
                                label: Text(
                                  category == null
                                      ? '모든 품목'
                                      : '${category.label} ${categoryCounts[category]}',
                                ),
                                onSelected: (_) =>
                                    setState(() => _categoryFilter = category),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            );
      final panelTitle = Row(
        children: [
          Expanded(
            child: Text(
              '${stageLabel(_detail.stage)} 체크리스트',
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontSize: 24, fontWeight: FontWeight.bold),
            ),
          ),
          if (_detail.targetItems.isNotEmpty)
            SizedBox.square(
              dimension: MediaQuery.textScalerOf(context)
                  .scale(43)
                  .clamp(43.0, 84.0),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned.fill(
                    child: ExcludeSemantics(
                      child: CircularProgressIndicator(
                        value:
                            _detail.completedCount / _detail.targetItems.length,
                        strokeWidth: 2.5,
                        backgroundColor: colors.outlineVariant,
                        color: const Color(0xff326b85),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(5),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${_detail.completedCount}/${_detail.targetItems.length}',
                        key: Key(
                          _detail.returning
                              ? 'return-progress'
                              : 'departure-progress',
                        ),
                        semanticsLabel:
                            '${stageLabel(_detail.stage)} 직접 체크 진행률 · ${_detail.completedCount} / ${_detail.targetItems.length} 완료',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
      final expandedPackingProgress = packing
          ? Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  stageSelector,
                  const SizedBox(height: 9),
                  packingProgress(),
                  const Divider(height: 1),
                ],
              ),
            )
          : null;
      final slivers = <Widget>[
        if (packingHeader != null && !search)
          SliverToBoxAdapter(
            child: compactStart ? const SizedBox.shrink() : packingHeader,
          ),
        SliverToBoxAdapter(child: storageBanner),
        if (!search && !pinListTools && expandedPackingProgress != null)
          SliverToBoxAdapter(child: expandedPackingProgress),
        if (!search)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, packing ? 0 : 4),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (packing)
                    const SizedBox.shrink()
                  else if (widget.listFirst)
                    stageSelector
                  else
                    Align(
                      alignment: Alignment.centerLeft,
                      child: stageSelector,
                    ),
                  if (!packing && hasPhotoShortcut && openMode)
                    if (_photoFollowUp(bundles!, canUsePhoto)
                        case final action?)
                      Align(alignment: Alignment.centerRight, child: action),
                  if (!pinListTools) listTools,
                ],
              ),
            ),
          ),
        SliverMainAxisGroup(
          slivers: [
            if (search)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          itemQuery.isNotEmpty
                              ? '검색 결과 ${visible.length}개'
                              : _packingFilter == _PackingFilter.all &&
                                    _categoryFilter == null
                              ? '전체 준비물 ${visible.length}개'
                              : '준비물 ${visible.length}개',
                          key: const Key('packing-search-count'),
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ),
                      if (_packingFilter != _PackingFilter.all)
                        ActionChip(
                          backgroundColor: colors.surfaceContainer,
                          shape: const StadiumBorder(),
                          side: BorderSide.none,
                          label: Text(
                            _packingFilter == _PackingFilter.completed
                                ? '완료'
                                : '미확인',
                          ),
                          avatar: const Icon(Icons.close, size: 15),
                          tooltip: '점검 상태 필터 해제',
                          onPressed: () => setState(() {
                            _packingFilter = _PackingFilter.all;
                          }),
                        ),
                      packingCategoryChip,
                    ],
                  ),
                ),
              )
            else if (packing && pinListTools)
              SliverLayoutBuilder(
                key: _packingHeaderKey,
                builder: (context, constraints) {
                  final collapsed =
                      compactStart || constraints.scrollOffset > .5;
                  return PinnedHeaderSliver(
                    child: ColoredBox(
                      color: colors.surface,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (!collapsed)
                            expandedPackingProgress!
                          else
                            TweenAnimationBuilder<double>(
                              tween: Tween(
                                begin: MediaQuery.disableAnimationsOf(context)
                                    ? 1
                                    : 0,
                                end: 1,
                              ),
                              duration: const Duration(milliseconds: 160),
                              curve: Curves.easeOutCubic,
                              builder: (context, value, child) =>
                                  Opacity(opacity: value, child: child),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  PackingCollapsedBar(
                                    tripName: _detail.trip.name,
                                    actions: cover.actions,
                                    onChooseTrip: busy
                                        ? null
                                        : widget.onChooseTrip,
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      16,
                                      7,
                                      16,
                                      0,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        PackingStageControl(
                                          pinned: true,
                                          stage: _detail.stage,
                                          onChanged: busy ? null : _changeStage,
                                        ),
                                        packingProgress(compact: true),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          listTools,
                          if (collapsed)
                            Divider(height: 1, color: colors.outlineVariant),
                        ],
                      ),
                    ),
                  );
                },
              )
            else if (pinListTools)
              PinnedHeaderSliver(
                child: ColoredBox(
                  color: widget.listFirst
                      ? colors.surface
                      : ChecklistPaperPanel.paper,
                  child: listTools,
                ),
              ),
            if (packing && !search && hasPhotoShortcut && openMode)
              if (_photoFollowUp(bundles!, canUsePhoto) case final followUp?)
                SliverToBoxAdapter(
                  child: Padding(
                    key: _photoToolsKey,
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: followUp,
                  ),
                ),
            if (!packing && _searching)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_searching)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: TextField(
                            key: const Key('checklist-search'),
                            autofocus: true,
                            textInputAction: TextInputAction.search,
                            decoration: InputDecoration(
                              labelText: '이름 또는 메모 검색',
                              prefixIcon: const Icon(Icons.search),
                              suffixIcon: IconButton(
                                tooltip: '검색 닫기',
                                onPressed: _closeSearch,
                                icon: const Icon(Icons.close),
                              ),
                            ),
                            onChanged: (value) => setState(() {
                              _itemQuery = value.trim().toLowerCase();
                            }),
                          ),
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
            if (search && rows.isEmpty && _detail.targetItems.isNotEmpty) ...[
              if (_detail.loadError == null)
                SliverToBoxAdapter(
                  child: PackingSearchEmpty(hasQuery: itemQuery.isNotEmpty),
                ),
            ] else if (rows.isEmpty &&
                noReturnTargets &&
                _detail.loadError == null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      Icon(
                        Icons.luggage_outlined,
                        size: 28,
                        color: colors.onSurfaceVariant,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '복귀 대상 준비물이 없어요',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '다시 가져갈 준비물을 선택하거나 여행 중 구매한 물건을 추가해 보세요.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextButton(
                        key: const Key('return-targets-open'),
                        onPressed: canWrite ? _manageTargets : null,
                        style: TextButton.styleFrom(
                          foregroundColor: colors.primary,
                          backgroundColor: colors.surfaceContainer,
                          minimumSize: const Size(0, 48),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.tune, size: 18),
                            SizedBox(width: 8),
                            Flexible(child: Text('복귀 대상 관리')),
                            SizedBox(width: 8),
                            Icon(Icons.chevron_right, size: 18),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else if (rows.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      if (!packing &&
                          _detail.targetItems.isEmpty &&
                          _detail.loadError == null) ...[
                        const TravelStamp(TravelMotif.suitcase, width: 96),
                        const SizedBox(height: 10),
                      ],
                      Text(
                        _detail.targetItems.isEmpty
                            ? (_detail.returning
                                  ? '복귀 대상 준비물이 없어요'
                                  : widget.photos != null
                                  ? '무엇을 챙겨갈까요?'
                                  : '무엇을 챙겨갈까요?\n준비물 이름과 수량을 등록해주세요.')
                            : itemQuery.isNotEmpty
                            ? '검색 결과가 없어요'
                            : packing
                            ? switch (_packingFilter) {
                                _PackingFilter.completed => '완료한 준비물이 없어요.',
                                _PackingFilter.unchecked => '미확인 준비물이 없어요.',
                                _PackingFilter.all => '해당하는 준비물이 없어요.',
                              }
                            : _categoryFilter != null
                            ? '${_categoryFilter!.label}에 미완료 준비물이 없어요.'
                            : '미완료 준비물이 없어요.\n전체 목록에서 체크를 해제할 수 있어요.',
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(16, packing ? 3 : 0, 16, 0),
                sliver: SliverList.separated(
                  itemCount: rows.length,
                  findItemIndexCallback: (key) => rowIndices[key],
                  separatorBuilder: (_, index) => packing
                      ? (rows[index] is PackingItem &&
                                rows[index + 1] is PackingItem
                            ? const SizedBox(height: 1)
                            : const SizedBox(height: 4))
                      : widget.listFirst
                      ? const Divider()
                      : const SizedBox.shrink(),
                  itemBuilder: (context, index) {
                    final row = rows[index];
                    if (row is ChecklistStage) {
                      final expanded = _expandedCompleted.contains(row);
                      return Semantics(
                        expanded: expanded,
                        child: ListTile(
                          key: const Key('checklist-completed-group'),
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            '${_detail.returning ? "회수 완료" : "준비 완료"} · ${completed.length}',
                          ),
                          trailing: Icon(
                            expanded ? Icons.expand_less : Icons.expand_more,
                          ),
                          onTap: () => setState(() {
                            if (expanded) {
                              _expandedCompleted.remove(row);
                            } else {
                              _expandedCompleted.add(row);
                            }
                          }),
                        ),
                      );
                    }
                    if (row case (
                      final PackingCategory category,
                      final int count,
                    )) {
                      if (search) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Semantics(
                            header: true,
                            child: Text(
                              '${category.label} · $count',
                              style: Theme.of(context).textTheme.labelLarge
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                        );
                      }
                      final expanded =
                          itemQuery.isNotEmpty ||
                          !_collapsedCategories.contains(category);
                      return Semantics(
                        expanded: expanded,
                        child: ListTile(
                          key: Key('category-${category.name}'),
                          dense: true,
                          minTileHeight: packing
                              ? 44
                              : widget.listFirst
                              ? 48
                              : 32,
                          titleTextStyle: Theme.of(context)
                              .textTheme
                              .labelMedium
                              ?.copyWith(color: colors.onSurfaceVariant),
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            packing
                                ? '${category.label} · ${categoryProgress[category]!.$1}/${categoryProgress[category]!.$2}'
                                : '${category.label} · $count',
                            style: packing
                                ? Theme.of(context).textTheme.labelLarge
                                      ?.copyWith(
                                        color: colors.onSurface,
                                        fontWeight: FontWeight.w700,
                                      )
                                : null,
                          ),
                          trailing: !widget.listFirst && expanded
                              ? null
                              : Icon(
                                  expanded
                                      ? Icons.expand_less
                                      : Icons.expand_more,
                                ),
                          onTap: itemQuery.isNotEmpty
                              ? null
                              : () => setState(() {
                                  if (expanded) {
                                    _collapsedCategories.add(category);
                                  } else {
                                    _collapsedCategories.remove(category);
                                  }
                                }),
                        ),
                      );
                    }
                    if (row is String) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Semantics(header: true, child: Text(row)),
                      );
                    }
                    final item = row as PackingItem;
                    final removing = removingRow?.item.id == item.id;
                    final evidencePhotos = marked
                        .where((p) => p.marks.containsKey(item.id))
                        .toList();
                    Widget tile({
                      String? photoStatus,
                      VoidCallback? onPhotoEvidence,
                    }) => ChecklistItemTile(
                      key: ValueKey(item.id),
                      item: item,
                      compact: packing || !widget.listFirst,
                      packing: packing,
                      packingActive:
                          widget.active &&
                          (search ? _searching : !_packingSearchVisible),
                      markedPhotoActions: [
                        if (packing)
                          for (final album in evidencePhotos)
                            if (album.marks[item.id]?.box != null)
                              (
                                photoId: album.photo.id,
                                number: album.number,
                                exists: bundles!.photos.files
                                    .objectFile(album.photo.id)
                                    .exists,
                                open: () => _openItemPhoto(
                                  bundles,
                                  album,
                                  item.id,
                                  null,
                                ),
                              ),
                      ],
                      photoStatus: photoStatus,
                      photoThumbnails: [
                        for (final album
                            in packing
                                ? const <MarkedItemPhoto>[]
                                : evidencePhotos)
                          Builder(
                            builder: (thumbnail) => ItemPhotoCrop(
                              key: ValueKey(
                                evidencePhotos.length == 1
                                    ? 'item-photo-${item.id}'
                                    : 'item-photo-${item.id}-${album.photo.id}',
                              ),
                              compact: !widget.listFirst,
                              photo: album.photo,
                              number: album.number,
                              name: album.marks[item.id]!.name,
                              box: album.marks[item.id]!.box,
                              color: album.marks[item.id]!.color,
                              image: ResizeImage(
                                FileImage(
                                  bundles!.photos.files.objectFile(
                                    album.photo.id,
                                  ),
                                ),
                                width: 512,
                                height: 512,
                                policy: ResizeImagePolicy.fit,
                              ),
                              validation: _thumbnailValidations.putIfAbsent(
                                album.photo.id,
                                () => bundles.photos.files.validateStored(
                                  album.photo,
                                ),
                              ),
                              onTap: () => _openItemPhoto(
                                bundles,
                                album,
                                item.id,
                                thumbnail,
                              ),
                            ),
                          ),
                      ],
                      onPhotoEvidence: onPhotoEvidence,
                      stage: _detail.stage,
                      importanceQualifier: itemQualifiers[item.id],
                      importanceSaving: _detail.savingImportantId == item.id,
                      importanceError: _detail.importantError(item.id),
                      importanceUnknown: _detail.importantUnknown(item.id),
                      onImportanceChanged:
                          canWrite && _detail.importantError(item.id) == null
                          ? (important) =>
                                _detail.setImportant(item.id, important)
                          : null,
                      onImportanceRetry: canWrite
                          ? () => _detail.retryImportant(item.id)
                          : null,
                      onChanged: canWrite
                          ? (checked) => _detail.setChecked(item.id, checked)
                          : null,
                      onEdit: canWrite ? () => _editItem(item) : null,
                      onDelete: canWrite && !removing
                          ? () {
                              if (!packing) {
                                _deleteItem(item);
                                return;
                              }
                              String? heading;
                              if (index > 0 &&
                                  (index == rows.length - 1 ||
                                      rows[index + 1] is! PackingItem)) {
                                final previous = rows[index - 1];
                                if (previous case (
                                  final PackingCategory category,
                                  final int count,
                                )) {
                                  final (done, total) =
                                      categoryProgress[category]!;
                                  heading =
                                      '${category.label} · ${search ? count : '$done/$total'}';
                                } else if (previous is String) {
                                  heading = previous;
                                }
                              }
                              _deleteItem(
                                item,
                                removal: (
                                  item: item,
                                  stage: _detail.stage,
                                  search: search,
                                  index: heading == null ? index : index - 1,
                                  heading: heading,
                                ),
                              );
                            }
                          : null,
                      analysisKindLabel: openMode ? '사진 대조 정보' : '사진 분석 종류',
                      onAnalysisKind:
                          canWrite &&
                              widget.analysis != null &&
                              !widget.analysis!.writing &&
                              !(widget.bundles?.busy ?? false) &&
                              !(widget.bundles?.hasUnsavedResult ?? false)
                          ? () async {
                              if (openMode) {
                                final profileTrip = widget.trip.id;
                                final profileStage = _detail.stage;
                                final generation = _reviewGeneration;
                                await showOpenProfileDialog(
                                  context,
                                  widget.bundles!,
                                  profileTrip,
                                  item,
                                  profileStage,
                                  tripName: widget.trip.name,
                                  onPushing: (pushing) =>
                                      _pushingChecklistPage = pushing,
                                  isCurrent: () =>
                                      mounted &&
                                      widget.active &&
                                      widget.controller.active &&
                                      profileTrip == widget.trip.id &&
                                      profileStage == _detail.stage &&
                                      generation == _reviewGeneration,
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
                              if (mounted) {
                                await widget.bundles?.refreshTrip(
                                  widget.trip.id,
                                );
                              }
                            }
                          : null,
                    );
                    final rowContent = Material(
                      key: packing ? null : ValueKey('item-row-${item.id}'),
                      color: colors.surface,
                      borderRadius: widget.listFirst
                          ? null
                          : BorderRadius.vertical(
                              top: index == 0 || rows[index - 1] is! PackingItem
                                  ? const Radius.circular(11)
                                  : Radius.zero,
                              bottom:
                                  index == rows.length - 1 ||
                                      rows[index + 1] is! PackingItem
                                  ? const Radius.circular(11)
                                  : Radius.zero,
                            ),
                      clipBehavior: widget.listFirst
                          ? Clip.none
                          : Clip.antiAlias,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (openMode)
                            OpenResultRow(
                              coordinator: widget.bundles!,
                              tripId: widget.trip.id,
                              stage: _detail.stage,
                              item: item,
                              openEvidence: () => _openPhotoEvidence(
                                item,
                                itemQualifiers[item.id],
                              ),
                              itemBuilder: (status, openEvidence) => tile(
                                photoStatus: status,
                                onPhotoEvidence: openEvidence,
                              ),
                            )
                          else
                            tile(),
                          if (!openMode && bundleMode)
                            BundleResultRow(
                              coordinator: widget.bundles!,
                              tripId: widget.trip.id,
                              stage: _detail.stage,
                              item: item,
                            )
                          else if (!openMode && widget.analysis != null)
                            AnalysisResultRow(
                              analysis: widget.analysis!,
                              tripId: widget.trip.id,
                              stage: _detail.stage,
                              item: item,
                              enabled: canWrite,
                            ),
                        ],
                      ),
                    );
                    if (!packing) return rowContent;
                    return KeyedSubtree(
                      key: ValueKey('item-row-${item.id}'),
                      child: removing
                          ? TweenAnimationBuilder<double>(
                              tween: Tween(
                                begin: 1,
                                end: _collapsePackingRemoval ? 0 : 1,
                              ),
                              duration: _packingRemovalDuration,
                              curve: Curves.easeInOut,
                              builder: (_, value, child) => ClipRect(
                                child: Align(
                                  alignment: Alignment.topCenter,
                                  heightFactor: value,
                                  child: Opacity(opacity: value, child: child),
                                ),
                              ),
                              child: IgnorePointer(
                                child: ExcludeSemantics(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      if (removingRow!.heading
                                          case final heading?)
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 10,
                                          ),
                                          child: Text(
                                            heading,
                                            style: Theme.of(context)
                                                .textTheme
                                                .labelLarge,
                                          ),
                                        ),
                                      rowContent,
                                    ],
                                  ),
                                ),
                              ),
                            )
                          : search
                          ? rowContent
                          : TweenAnimationBuilder<double>(
                              key: ValueKey((
                                _detail.stage,
                                _packingFilter,
                                _categoryFilter,
                              )),
                              tween: Tween(begin: 0, end: 1),
                              duration: MediaQuery.disableAnimationsOf(context)
                                  ? Duration.zero
                                  : const Duration(milliseconds: 150),
                              curve: Curves.easeOutCubic,
                              child: rowContent,
                              builder: (_, progress, child) =>
                                  FractionalTranslation(
                                    translation: Offset(
                                      _stageSlide * (1 - progress),
                                      0,
                                    ),
                                    child: Opacity(
                                      opacity: .78 + .22 * progress,
                                      child: child,
                                    ),
                                  ),
                            ),
                    );
                  },
                ),
              ),
            if (widget.listFirst && visible.isNotEmpty)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 20),
                  child: Divider(),
                ),
              ),
          ],
        ),
        if (!search && widget.bundles != null && (!packing || !openMode))
          SliverPadding(
            padding: showLowerGallery
                ? const EdgeInsets.fromLTRB(20, 36, 20, 24)
                : const EdgeInsets.symmetric(horizontal: 20),
            sliver: SliverToBoxAdapter(
              child: BundlePhotoSection(
                showGallery: showLowerGallery,
                key: _photoToolsKey,
                coordinator: widget.bundles!,
                tripId: widget.trip.id,
                tripName: _detail.trip.name,
                onGuidePushing: (pushing) => _pushingChecklistPage = pushing,
                stage: _detail.stage,
                enabled: canWrite,
              ),
            ),
          ),
        if (!search && widget.photos != null && widget.bundles == null)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
            sliver: SliverToBoxAdapter(
              child: PhotoSection(
                key: widget.bundles == null ? _photoToolsKey : null,
                photos: widget.photos!,
                session: widget.controller,
                trip: _detail.trip,
                stage: _detail.stage,
                enabled: canWrite,
              ),
            ),
          )
        else if (!search &&
            packing &&
            pinListTools &&
            _detail.targetItems.length >= 4)
          SliverLayoutBuilder(
            builder: (context, constraints) {
              final header = _packingHeaderKey.currentContext
                  ?.findRenderObject();
              if (header is! RenderSliver) {
                return const SliverToBoxAdapter(child: SizedBox(height: 24));
              }
              // Fill only the scroll range needed to reach the compact header.
              // A fixed spacer can leave a short list stuck with the cover
              // just offscreen, or add excess space after the last row.
              final needed =
                  header.constraints.precedingScrollExtent +
                  constraints.viewportMainAxisExtent +
                  2 -
                  constraints.precedingScrollExtent;
              return SliverToBoxAdapter(
                child: SizedBox(height: needed > 24 ? needed : 24),
              );
            },
          )
        else
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        if (!packing && openMode)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            sliver: SliverToBoxAdapter(
              child: OpenAnalysisSection(
                tripName: widget.trip.name,
                onPushing: (pushing) => _pushingChecklistPage = pushing,
                coordinator: widget.bundles!,
                tripId: widget.trip.id,
                stage: _detail.stage,
                items: _detail.targetItems,
                allItems: _detail.items,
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
        else if (!openMode && bundleMode)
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
        else if (!openMode && widget.analysis != null)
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
      ];
      if (search) {
        return Material(
          color: colors.surface,
          child: LayoutBuilder(
            builder: (context, bounds) => Column(
              children: [
                // Keep the field mounted during keyboard and window changes.
                // In a very short viewport, the header itself can scroll.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: bounds.maxHeight * .65,
                  ),
                  child: SingleChildScrollView(
                    primary: false,
                    child: PackingSearchHeader(
                      tripName: _detail.trip.name,
                      stage: '${stageLabel(_detail.stage)} 점검',
                      controller: _packingSearchText,
                      focus: _packingSearchFocus,
                      onChanged: _changePackingQuery,
                      onClear: () {
                        _packingSearchText.clear();
                        _changePackingQuery('');
                      },
                      onClose: _closeSearch,
                    ),
                  ),
                ),
                Expanded(
                  child: CustomScrollView(
                    key: const Key('packing-search-results'),
                    controller: _searchScroll,
                    slivers: slivers,
                  ),
                ),
              ],
            ),
          ),
        );
      }
      final scrollKey = ValueKey(
        'checklist-${_detail.trip.id}-${packing ? 'packing' : _detail.stage.name}',
      );
      final activity = bundles?.activityFor(widget.trip.id, _detail.stage);
      final scanning =
          activity?.step == AnalysisStep.waiting &&
          stagePhotos != null &&
          stagePhotos.isNotEmpty &&
          activity!.matchesPhotos(stagePhotos.map((p) => p.id));
      final photoButton = !hasPhotoShortcut
          ? null
          : TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xff326b85),
              ),
              key: Key(
                _detail.returning
                    ? 'return-photo-shortcut'
                    : 'departure-photo-shortcut',
              ),
              onPressed: canUsePhoto ? _showPhotoTools : null,
              icon: scanning
                  ? SizedBox.square(
                      dimension: 36,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(5),
                        child: ChecklistPhotoThumbnail(
                          key: ValueKey(stagePhotos.first.id),
                          photo: stagePhotos.first,
                          files: widget.photos!.files,
                          scanning: true,
                        ),
                      ),
                    )
                  : null,
              label: Text(
                stagePhotos?.isNotEmpty == true
                    ? '${stageLabel(_detail.stage)} 사진 · ${stagePhotos!.length}'
                    : _detail.returning
                    ? '복귀 사진'
                    : '사진으로 목록 만들기',
                textAlign: TextAlign.center,
              ),
            );
      final footer = packing
          ? Material(
              color: colors.surface,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                child: Row(
                  children: [
                    IconButton(
                      key: const Key('add-item'),
                      tooltip: _detail.returning ? '구입품 추가' : '준비물 추가',
                      onPressed: canWrite ? _add : null,
                      style: IconButton.styleFrom(
                        minimumSize: const Size.square(48),
                        backgroundColor: colors.surfaceContainer,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.add),
                    ),
                    const SizedBox(width: 8),
                    if (hasPhotoShortcut)
                      Expanded(
                        child: FilledButton.icon(
                          key: Key(
                            _detail.returning
                                ? 'return-photo-shortcut'
                                : 'departure-photo-shortcut',
                          ),
                          onPressed: canUsePhoto ? _openPackingPhotos : null,
                          icon: largeActions
                              ? null
                              : const Icon(
                                  Icons.photo_camera_outlined,
                                  size: 18,
                                ),
                          label: Text(
                            largeActions
                                ? (_detail.returning && !noReturnTargets
                                      ? '대조'
                                      : '사진')
                                : noReturnTargets
                                ? '사진 관리'
                                : _detail.returning
                                ? '사진 대조'
                                : '사진 점검',
                            semanticsLabel: noReturnTargets
                                ? '사진 관리'
                                : _detail.returning
                                ? '사진 대조'
                                : '사진 점검',
                            textAlign: TextAlign.center,
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: colors.primary,
                            foregroundColor: colors.onPrimary,
                            minimumSize: const Size(0, 48),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                          ),
                        ),
                      ),
                    if (hasPhotoShortcut) const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        key: const Key('save-record'),
                        onPressed: canWrite && _detail.targetItems.isNotEmpty
                            ? _saveRecord
                            : null,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        child: Text(
                          largeActions ? '기록' : '기록 저장',
                          semanticsLabel: '기록 저장',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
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
                minimum: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.controller.mutating ||
                        _detail.saveError != null ||
                        _detail.loadError != null) ...[
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          widget.controller.mutating
                              ? '저장 중…'
                              : _detail.saveError != null
                              ? '저장 실패 · 기존 체크 유지'
                              : '목록을 다시 불러와주세요',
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
                    ],
                    if (photoButton != null &&
                        (_detail.targetItems.isEmpty ||
                            MediaQuery.textScalerOf(context).scale(14) > 18))
                      photoButton,
                    if (_detail.targetItems.isNotEmpty)
                      Row(
                        children: [
                          if (photoButton != null &&
                              MediaQuery.textScalerOf(context).scale(14) <=
                                  18) ...[
                            Expanded(child: photoButton),
                            const SizedBox(width: 6),
                          ],
                          Expanded(
                            child: OutlinedButton.icon(
                              key: const Key('save-record'),
                              style: widget.listFirst
                                  ? null
                                  : OutlinedButton.styleFrom(
                                      backgroundColor: colors.primary,
                                      foregroundColor: colors.onPrimary,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(9),
                                      ),
                                    ),
                              onPressed: canWrite ? _saveRecord : null,
                              icon: widget.listFirst
                                  ? const Icon(
                                      Icons.bookmark_add_outlined,
                                      size: 20,
                                    )
                                  : null,
                              label: Text(
                                MediaQuery.textScalerOf(context).scale(14) > 18
                                    ? '기록 저장'
                                    : '점검 기록 저장',
                                semanticsLabel: '점검 기록 저장',
                              ),
                            ),
                          ),
                          if (widget.listFirst) const SizedBox(width: 10),
                          if (widget.listFirst)
                            IconButton.outlined(
                              key: const Key('add-item'),
                              tooltip: _detail.returning ? '구입품 추가' : '준비물 추가',
                              onPressed: canWrite ? _add : null,
                              icon: const Icon(Icons.add),
                              style: IconButton.styleFrom(
                                side: BorderSide(color: colors.outlineVariant),
                              ),
                            ),
                        ],
                      )
                    else
                      OutlinedButton.icon(
                        key: const Key('add-item'),
                        onPressed: canWrite ? _add : null,
                        icon: const Icon(Icons.add, size: 20),
                        label: Text(
                          _detail.returning
                              ? '구입품 추가'
                              : emptyDeparture
                              ? '직접 추가'
                              : '준비물 추가',
                        ),
                      ),
                  ],
                ),
              ),
            );
      final checklist = PopScope(
        canPop: !busy,
        child: Scaffold(
          backgroundColor:
              !sharedCoverVisible && (widget.listFirst || !_detail.hasLoaded)
              ? colors.surface
              : Colors.transparent,
          appBar: widget.listFirst && !packing
              ? AppBar(
                  leading: IconButton(
                    key: const ValueKey('trip-back'),
                    tooltip: MaterialLocalizations.of(context)
                        .backButtonTooltip,
                    icon: const BackButtonIcon(),
                    onPressed: busy
                        ? null
                        : () => Navigator.of(context).maybePop(),
                  ),
                  title: const Text('준비물 목록'),
                )
              : null,
          body: SafeArea(
            top: false,
            bottom: false,
            child: !_detail.hasLoaded
                ? ListView(
                    padding: EdgeInsets.zero,
                    children: [
                      ?packingHeader,
                      if (!widget.listFirst) cover,
                      storageBanner,
                      if (_detail.loading)
                        const Padding(
                          padding: EdgeInsets.all(32),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else
                        _Message(
                          text: _detail.loadError ?? '준비물을 불러오지 못했어요.',
                          action: '다시 시도',
                          onAction: _detail.load,
                        ),
                    ],
                  )
                : widget.listFirst
                ? CustomScrollView(
                    controller: _checklistScroll,
                    key: scrollKey,
                    slivers: packing
                        ? [
                            slivers.first,
                            SliverAnimatedOpacity(
                              opacity: photoEditor == null ? 1 : 0,
                              duration: photoMotion,
                              sliver: DecoratedSliver(
                                decoration: BoxDecoration(
                                  color: colors.surface,
                                ),
                                sliver: SliverMainAxisGroup(
                                  slivers: [
                                    ...slivers.skip(1),
                                    const SliverFillRemaining(
                                      hasScrollBody: false,
                                      child: SizedBox.shrink(),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ]
                        : slivers,
                  )
                : ChecklistPaperPanel(
                    cover: cover,
                    title: panelTitle,
                    slivers: slivers,
                    controller: _checklistScroll,
                    scrollKey: scrollKey,
                    footer: footer,
                    canDismiss: !busy,
                  ),
          ),
          bottomNavigationBar: _detail.hasLoaded && widget.listFirst
              ? packing && !search
                    ? AnimatedOpacity(
                        opacity: photoEditor == null ? 1 : 0,
                        duration: photoMotion,
                        child: footer,
                      )
                    : footer
              : null,
        ),
      );
      if (!packing || search) return checklist;
      return Stack(
        fit: StackFit.expand,
        children: [
          Offstage(
            offstage: photoEditor != null,
            child: ExcludeFocus(
              excluding: photoEditor != null,
              child: checklist,
            ),
          ),
          if (photoEditor != null)
            LayoutBuilder(
              builder: (context, size) => Column(
                children: [
                  ExcludeFocus(
                    child: IgnorePointer(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: size.maxHeight * .55,
                        ),
                        child: SingleChildScrollView(
                          primary: false,
                          child: packingHeader,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: ColoredBox(
                      key: const Key('packing-photo-content'),
                      color: colors.surface,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0.0, end: 1.0),
                        duration: photoMotion,
                        curve: Curves.easeOut,
                        builder: (_, opacity, child) =>
                            Opacity(opacity: opacity, child: child),
                        child: BundleEditorDialog(
                          coordinator: photoEditor.coordinator,
                          allowAnalysis: photoEditor.allowAnalysis,
                          onFinished: _finishPackingPhotoEditor,
                          onPreviewChanged: (open) {
                            if (_packingPhotoEditor == photoEditor) {
                              _packingPhotoPreviewOpen = open;
                            }
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    },
  );
}

class _ChecklistCategoryMenu extends StatelessWidget {
  const _ChecklistCategoryMenu({
    required this.counts,
    required this.selected,
    required this.onChanged,
  });
  final Map<PackingCategory, int> counts;
  final PackingCategory? selected;
  final ValueChanged<PackingCategory?> onChanged;

  @override
  Widget build(BuildContext context) {
    String label(PackingCategory? category) => category == null
        ? '모든 품목'
        : '${category.label} ${counts[category] ?? 0}';
    return PopupMenuButton<String>(
      key: const Key('checklist-category-menu'),
      tooltip: '카테고리 선택',
      initialValue: selected?.name ?? 'all',
      onSelected: (name) =>
          onChanged(name == 'all' ? null : PackingCategory.values.byName(name)),
      itemBuilder: (_) => [
        for (final category in [
          null,
          ...PackingCategory.values.where(counts.containsKey),
        ])
          CheckedPopupMenuItem(
            key: Key('filter-category-${category?.name ?? "all"}'),
            value: category?.name ?? 'all',
            checked: category == selected,
            child: Text(label(category)),
          ),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label(selected),
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
            const Icon(Icons.expand_more, size: 18),
          ],
        ),
      ),
    );
  }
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
