import 'package:flutter/material.dart';

import 'trip_models.dart';
import 'cover_destination_name.dart';
import 'journey_style.dart';
import 'trip_controller.dart';
import 'trip_cover_data.dart';

String? travelCountdown(TripPlan plan, DateTime today) {
  final toStart = plan.daysUntilStart(today);
  final toEnd = plan.daysUntilEnd(today);
  if (toStart == null || toEnd == null) return null;
  if (toStart > 0) return 'D-$toStart';
  if (toStart == 0) return 'D-DAY';
  return toEnd >= 0 ? '여행 중' : '여행 종료';
}

class TripCoverScope extends InheritedWidget {
  const TripCoverScope({
    super.key,
    required this.session,
    required super.child,
  });
  final TripController session;
  @override
  bool updateShouldNotify(TripCoverScope old) => session != old.session;
}

// A local decoration keyed by the trip, independent of any checklist photos.
class TripCoverArtwork extends StatefulWidget {
  const TripCoverArtwork({
    super.key,
    required this.tripId,
    this.hasCover = false,
    this.onJourneySummary = false,
  });
  TripCoverArtwork.forTrip(
    Trip trip, {
    super.key,
    this.onJourneySummary = false,
  }) : tripId = trip.id,
       hasCover = trip.coverCredit != null;
  final int tripId;
  final bool hasCover;
  final bool onJourneySummary;
  @override
  State<TripCoverArtwork> createState() => _TripCoverArtworkState();
}

class _TripCoverArtworkState extends State<TripCoverArtwork> {
  (TripController?, int, int?)? _key;
  Future<TripCoverData?>? _photo;
  @override
  Widget build(BuildContext context) {
    if (!widget.hasCover) return _fallback(context);
    final scope = context.dependOnInheritedWidgetOfExactType<TripCoverScope>();
    final session = scope?.session;
    final key = (session, widget.tripId, session?.coverRevision(widget.tripId));
    if (_key != key) {
      _key = key;
      _photo = session?.loadCover(widget.tripId);
    }
    return FutureBuilder<TripCoverData?>(
      key: ValueKey(key),
      future: _photo,
      builder: (context, snapshot) {
        final cover = snapshot.data;

        if (cover != null) {
          return Image.memory(
            cover.bytes,
            fit: BoxFit.cover,
            excludeFromSemantics: true,
            frameBuilder: widget.onJourneySummary
                ? (context, child, frame, synchronous) {
                    if (synchronous ||
                        MediaQuery.disableAnimationsOf(context)) {
                      return frame == null ? _fallback(context) : child;
                    }
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        _fallback(context),
                        TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0, end: frame == null ? 0 : 1),
                          duration: const Duration(milliseconds: 170),
                          child: child,
                          builder: (_, opacity, child) =>
                              Opacity(opacity: opacity, child: child),
                        ),
                      ],
                    );
                  }
                : null,
            errorBuilder: (context, _, _) => _fallback(context),
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          if (widget.onJourneySummary) return _fallback(context);
          return ColoredBox(
            color: Theme.of(context).colorScheme.surfaceContainer,
          );
        }
        return _fallback(context);
      },
    );
  }

  Widget _fallback(BuildContext context) => Image.asset(
    widget.tripId.isOdd
        ? 'assets/trip_covers/dusk-coast.jpg'
        : 'assets/trip_covers/coastal-hills.png',
    fit: BoxFit.cover,
    excludeFromSemantics: true,
    errorBuilder: (context, _, _) =>
        ColoredBox(color: Theme.of(context).colorScheme.primary),
  );
}

class TripCoverHeader extends StatelessWidget {
  const TripCoverHeader({
    super.key,
    required this.trip,
    required this.leading,
    required this.actions,
  });

  final Trip trip;
  final Widget leading;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final largeText = MediaQuery.textScalerOf(context).scale(24) > 32;
        final compact =
            constraints.maxWidth <= 360 ||
            MediaQuery.sizeOf(context).height < 700 ||
            largeText;
        final (destination, code) = journeyDestination(trip.plan);
        final dates = journeyDates(trip.plan);
        final timing = travelCountdown(trip.plan, DateTime.now());
        Widget title(Color color) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CoverDestinationName(trip: trip, fontSize: compact ? 30 : 38),
            Semantics(
              header: true,
              child: Text(
                trip.name,
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: color,
                  fontSize: compact ? 21 : 24,
                  height: 1.15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (destination.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  children: [
                    if (RegExp(r'^[A-Z]{2}$').hasMatch(code)) ...[
                      JourneyCountryFlag(code: code, width: 18, height: 13),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        destination,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: color,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (dates != null)
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text(
                  [dates, ?timing].join(' · '),
                  style: theme.textTheme.bodyMedium?.copyWith(color: color),
                ),
              ),
          ],
        );
        final cover = Stack(
          children: [
            Positioned.fill(
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (bounds) => const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.white, Colors.white, Colors.transparent],
                  stops: [0, .64, 1],
                ).createShader(bounds),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    TripCoverArtwork.forTrip(
                      trip,
                      key: ValueKey('trip-cover-header-${trip.id}'),
                    ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0x300d1b27),
                            Colors.transparent,
                            Color(0x9913202a),
                          ],
                          stops: [0, .42, 1],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                14,
                MediaQuery.paddingOf(context).top + (compact ? 4 : 8),
                14,
                compact ? 10 : 12,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [leading, const Spacer(), ...actions]),
                  SizedBox(height: largeText ? 28 : (compact ? 52 : 112)),
                  if (!largeText)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      child: title(Colors.white),
                    ),
                ],
              ),
            ),
          ],
        );
        if (!largeText) return cover;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            cover,
            Padding(
              padding: const EdgeInsets.fromLTRB(19, 0, 19, 12),
              child: title(Colors.white),
            ),
          ],
        );
      },
    );
  }
}

class TripCoverShelf extends StatefulWidget {
  const TripCoverShelf({
    super.key,
    required this.trips,
    required this.selectedTripId,
    required this.onSelected,
    required this.visitedStages,
    required this.onOpen,
    required this.tripMenu,
    required this.today,
    this.hasRecord,
    this.createdTripId,
    this.creationMotion = Duration.zero,
    this.onOpenRecord,
    this.onContinue,
  });

  final List<Trip> trips;
  final int selectedTripId;
  final ValueChanged<int> onSelected;
  final Map<int, ChecklistStage> visitedStages;
  final void Function(Trip trip, ChecklistStage stage)? onOpen;
  final void Function(Trip trip, ChecklistStage stage)? onContinue;
  final Widget Function(Trip trip) tripMenu;
  final DateTime today;
  final Future<bool> Function(int tripId)? hasRecord;
  final ValueChanged<Trip>? onOpenRecord;
  final int? createdTripId;
  final Duration creationMotion;

  @override
  State<TripCoverShelf> createState() => _TripCoverShelfState();
}

class _TripCoverShelfState extends State<TripCoverShelf> {
  int get _selectedIndex =>
      widget.trips.indexWhere((trip) => trip.id == widget.selectedTripId);
  // Extra covers on either end keep the neighboring card visible while wrapping.
  static const _edgeSlots = 2;
  int _tripIndex(int slot) => (slot - _edgeSlots) % widget.trips.length;
  late int _page = _selectedIndex;
  late final _controller = PageController(
    initialPage: _page + _edgeSlots,
    viewportFraction: .86,
    keepPage: false,
  );

  bool _movingToNewTrip = false;

  @override
  void didUpdateWidget(TripCoverShelf oldWidget) {
    super.didUpdateWidget(oldWidget);
    final target = _selectedIndex;
    if (_page == target && oldWidget.trips.length == widget.trips.length) {
      return;
    }
    _page = target;
    final reveal =
        widget.createdTripId == widget.selectedTripId &&
        oldWidget.createdTripId != widget.createdTripId &&
        !MediaQuery.disableAnimationsOf(context);
    _movingToNewTrip = reveal;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || _selectedIndex != target || !_controller.hasClients) {
        return;
      }
      var page = target + _edgeSlots;
      if (!reveal) {
        _controller.jumpToPage(page);
        return;
      }
      final current = _controller.page!.round();
      final count = widget.trips.length;
      for (final neighbor in [page - count, page + count]) {
        if (neighbor >= 0 &&
            neighbor < count + _edgeSlots * 2 &&
            (neighbor - current).abs() < (page - current).abs()) {
          page = neighbor;
        }
      }
      await _controller.animateToPage(
        page,
        duration: widget.creationMotion,
        curve: Curves.easeOutCubic,
      );
      if (mounted) _movingToNewTrip = false;
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool _settled(ScrollNotification event) {
    if (event.depth != 0 || !_controller.hasClients) return false;
    if (event is ScrollStartNotification && event.dragDetails != null) {
      _movingToNewTrip = false;
    }
    if (event is! ScrollEndNotification) return false;
    final slot = _controller.page!.round();
    final canonical = _tripIndex(slot) + _edgeSlots;
    if (slot != canonical) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _controller.hasClients &&
            !_controller.position.isScrollingNotifier.value &&
            _controller.page!.round() == slot &&
            canonical == _selectedIndex + _edgeSlots) {
          _controller.jumpToPage(canonical);
        }
      });
    }
    return false;
  }

  void _step(int direction) {
    if (!_controller.hasClients) return;
    final index = _controller.page!.round() + direction;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.jumpToPage(index);
    } else {
      _controller.animateToPage(
        index,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
    }
  }

  Widget _cover(Trip trip, {int? edgeSlot}) {
    final card = _TripCoverCard(
      key: ValueKey(
        edgeSlot == null
            ? 'trip-card-${trip.id}'
            : 'trip-edge-$edgeSlot-${trip.id}',
      ),
      trip: trip,
      today: widget.today,
      lastStage: widget.visitedStages[trip.id],
      menu: widget.tripMenu(trip),
      onOpen: widget.onOpen == null
          ? null
          : () => widget.onOpen!(trip, ChecklistStage.departure),
    );

    if (trip.id != widget.createdTripId ||
        MediaQuery.disableAnimationsOf(context)) {
      return card;
    }
    return TweenAnimationBuilder<double>(
      key: card.key,
      duration: widget.creationMotion,
      tween: Tween(begin: 0, end: 1),
      curve: Curves.easeOutCubic,
      child: card,
      builder: (_, value, child) => Opacity(
        opacity: .65 + value * .35,
        child: Transform.scale(scale: .98 + value * .02, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final trips = widget.trips;
    final trip = trips[_page];
    final multiple = trips.length > 1;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            MediaQuery.sizeOf(context).height < 700 ||
            MediaQuery.textScalerOf(context).scale(24) > 32;
        final height =
            (MediaQuery.sizeOf(context).height * (compact ? .43 : .51)).clamp(
              245.0,
              450.0,
            );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: height,
              child: multiple
                  ? NotificationListener<ScrollNotification>(
                      onNotification: _settled,
                      child: PageView.builder(
                        key: const ValueKey('trip-carousel'),
                        controller: _controller,
                        padEnds: true,
                        allowImplicitScrolling: true,
                        itemCount: trips.length + _edgeSlots * 2,
                        onPageChanged: (slot) {
                          final index = _tripIndex(slot);
                          if (_movingToNewTrip || _page == index) return;
                          setState(() => _page = index);
                          widget.onSelected(trips[index].id);
                        },
                        itemBuilder: (context, index) => AnimatedPadding(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 180),
                          padding: EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: _tripIndex(index) == _page ? 0 : 10,
                          ),
                          child: _cover(
                            trips[_tripIndex(index)],
                            edgeSlot:
                                index < _edgeSlots ||
                                    index >= trips.length + _edgeSlots
                                ? index
                                : null,
                          ),
                        ),
                      ),
                    )
                  : Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: _cover(trip),
                    ),
            ),
            if (multiple)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    color: Colors.white,
                    disabledColor: Colors.white38,
                    tooltip: '이전 여행 표지',
                    onPressed: () => _step(-1),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Text(
                    '${_page + 1} / ${trips.length}',
                    style: const TextStyle(color: Colors.white),
                  ),
                  IconButton(
                    color: Colors.white,
                    disabledColor: Colors.white38,
                    tooltip: '다음 여행 표지',
                    onPressed: () => _step(1),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              )
            else
              const SizedBox(height: 24),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: _ContinueTrip(
                key: ValueKey(trip.id),
                trip: trip,
                schedule: JourneySchedule(trip.plan, widget.today),
                lastStage: widget.visitedStages[trip.id],
                hasRecord: widget.hasRecord,
                onOpenRecord: widget.onOpenRecord == null
                    ? null
                    : () => widget.onOpenRecord!(trip),
                onOpen: (widget.onContinue ?? widget.onOpen) == null
                    ? null
                    : (stage) =>
                          (widget.onContinue ?? widget.onOpen)!(trip, stage),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _TripCoverCard extends StatelessWidget {
  const _TripCoverCard({
    super.key,
    required this.trip,
    required this.today,
    required this.lastStage,
    required this.menu,
    required this.onOpen,
  });

  final Trip trip;
  final DateTime today;
  final ChecklistStage? lastStage;
  final Widget menu;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final largeText = MediaQuery.textScalerOf(context).scale(24) > 32;
    final countdown = travelCountdown(trip.plan, today);
    final dates = journeyDates(trip.plan);
    return ClipRRect(
      borderRadius: BorderRadius.circular(21),
      child: Stack(
        children: [
          Positioned.fill(child: TripCoverArtwork.forTrip(trip)),
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Color(0xd6101a20)],
                  stops: [.47, 1],
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: onOpen,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 21),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if ((countdown != null || lastStage != null) &&
                          !largeText)
                        Padding(
                          padding: const EdgeInsets.only(right: 46),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: const Color(0xe622282c),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              child: Text(
                                countdown ??
                                    (lastStage == ChecklistStage.returning
                                        ? '최근 복귀 점검'
                                        : '최근 출발 점검'),
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                      Expanded(
                        child: Align(
                          alignment: Alignment.bottomLeft,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Expanded(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (!largeText)
                                      CoverDestinationName(trip: trip),
                                    Flexible(
                                      child: Text(
                                        trip.name,
                                        maxLines: largeText ? 3 : 4,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.headlineMedium
                                            ?.copyWith(
                                              fontSize: largeText ? 22 : 23,
                                              height: 1.16,
                                              fontWeight: FontWeight.w700,
                                              color: Colors.white,
                                            ),
                                      ),
                                    ),
                                    if (dates != null && !largeText)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 5),
                                        child: Text(
                                          dates,
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(color: Colors.white),
                                        ),
                                      ),
                                  ],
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
          ),
          Positioned(top: 4, right: 4, child: menu),
        ],
      ),
    );
  }
}

class _ContinueTrip extends StatefulWidget {
  const _ContinueTrip({
    super.key,
    required this.trip,
    required this.schedule,
    required this.lastStage,
    required this.hasRecord,
    required this.onOpenRecord,
    required this.onOpen,
  });

  final Trip trip;
  final JourneySchedule schedule;
  final ChecklistStage? lastStage;
  final Future<bool> Function(int tripId)? hasRecord;
  final VoidCallback? onOpenRecord;
  final ValueChanged<ChecklistStage>? onOpen;

  int get departureRemaining => trip.departureItemCount - trip.completedCount;
  int get returnRemaining => trip.returnItemCount - trip.returnCompletedCount;
  bool get finished =>
      schedule.phase == JourneyPhase.ended &&
      departureRemaining == 0 &&
      returnRemaining == 0;

  @override
  State<_ContinueTrip> createState() => _ContinueTripState();
}

class _ContinueTripState extends State<_ContinueTrip> {
  Future<bool>? _record;

  @override
  void initState() {
    super.initState();
    _readRecord();
  }

  @override
  void didUpdateWidget(_ContinueTrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.finished != widget.finished ||
        oldWidget.hasRecord != widget.hasRecord) {
      _readRecord();
    }
  }

  void _readRecord() {
    _record = widget.finished ? widget.hasRecord?.call(widget.trip.id) : null;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.finished) {
      return FutureBuilder<bool>(
        future: _record,
        builder: (context, snapshot) {
          final hasRecord =
              snapshot.connectionState == ConnectionState.done &&
              snapshot.data == true;
          final hasItems =
              widget.trip.departureItemCount + widget.trip.returnItemCount > 0;
          return _card(
            context,
            title: hasRecord
                ? '여행 기록 보기'
                : hasItems
                ? '점검 완료'
                : '점검할 준비물 없음',
            subtitle: widget.trip.name,
            icon: hasRecord ? Icons.history : Icons.checklist_rounded,
            onTap: hasRecord ? widget.onOpenRecord : null,
          );
        },
      );
    }

    final phase = widget.schedule.phase;
    final stage = switch (phase) {
      JourneyPhase.upcoming ||
      JourneyPhase.departureDay => ChecklistStage.departure,
      JourneyPhase.returnDay => ChecklistStage.returning,
      JourneyPhase.away when widget.schedule.daysToEnd == 1 =>
        ChecklistStage.returning,
      JourneyPhase.away when widget.departureRemaining > 0 =>
        ChecklistStage.departure,
      JourneyPhase.away when widget.trip.returnItemCount > 0 =>
        ChecklistStage.returning,
      JourneyPhase.ended when widget.returnRemaining > 0 =>
        ChecklistStage.returning,
      JourneyPhase.unscheduled => widget.lastStage ?? ChecklistStage.departure,
      _ => ChecklistStage.departure,
    };
    final returning = stage == ChecklistStage.returning;
    final remaining = returning
        ? widget.returnRemaining
        : widget.departureRemaining;
    final total = returning
        ? widget.trip.returnItemCount
        : widget.trip.departureItemCount;
    final label = returning ? '복귀' : '출발';
    final status = remaining > 0
        ? '$label 준비물 $remaining개 남음'
        : total == 0
        ? (returning ? '복귀 점검 대상 없음' : '등록된 출발 준비물 없음')
        : '$label 준비물 확인 완료';
    final detail =
        returning &&
            widget.departureRemaining > 0 &&
            phase != JourneyPhase.unscheduled
        ? '출발 미확인 ${widget.departureRemaining}개'
        : widget.trip.name;
    return _card(
      context,
      title: returning ? '복귀 점검하기' : '출발 준비 이어가기',
      subtitle: '$status · $detail',
      icon: returning
          ? Icons.flight_land_rounded
          : Icons.flight_takeoff_rounded,
      onTap: widget.onOpen == null ? null : () => widget.onOpen!(stage),
    );
  }

  Widget _card(
    BuildContext context, {
    required String title,
    required String subtitle,
    required IconData icon,
    required VoidCallback? onTap,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const ValueKey('continue-trip'),
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              CircleAvatar(
                radius: 21,
                backgroundColor: colors.primaryContainer,
                foregroundColor: colors.primary,
                child: Icon(icon, size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              if (onTap != null)
                Icon(
                  Icons.chevron_right_rounded,
                  color: colors.onSurfaceVariant,
                )
              else
                const SizedBox(width: 24),
            ],
          ),
        ),
      ),
    );
  }
}
