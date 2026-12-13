import 'dart:io';

import 'package:flutter/material.dart';

import 'package:flutter/services.dart';

import '../photos/evidence_photo_controls.dart';
import '../trips/journey_route_painter.dart';
import '../trips/trip_anchored_menu.dart';
import '../trips/trip_controller.dart';
import '../trips/trip_cover_data.dart';
import '../photos/photo_models.dart';
import '../trips/trip_models.dart';
import '../trips/confirmation_dialog.dart';
import 'inspection_record.dart';
import 'record_controller.dart';
import 'record_evidence_coordinator.dart';
import 'record_evidence_models.dart';
import 'record_evidence_widgets.dart';
import 'record_style.dart';
import '../storage/storage_widgets.dart';

class RecordListPage extends StatefulWidget {
  const RecordListPage({
    super.key,
    required this.session,
    this.tripId,
    this.evidence,
    this.embedded = false,
    this.active = true,
    this.headerAction,
    this.onBack,
  });
  final TripController session;
  final int? tripId;
  final RecordEvidenceCoordinator? evidence;
  final bool embedded;
  final bool active;
  final Widget? headerAction;
  final VoidCallback? onBack;
  @override
  State<RecordListPage> createState() => _RecordListPageState();
}

class _RecordListPageState extends State<RecordListPage>
    with SingleTickerProviderStateMixin {
  late final _controller = RecordController(
    session: widget.session,
    tripId: widget.tripId,
    evidence: widget.evidence,
  )..load();
  late final _changes = Listenable.merge([_controller, widget.session]);
  late final _filterMotion = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 160),
  );
  int _filterRevision = 0;
  // The image cache owns the pixels. Retain only recent, verified record
  // references for rows remounted during a filter change or a quick scroll.
  final _previews = <int, _PreviewData>{};

  Future<void> _applyFilter(Future<void> Function() change) async {
    final revision = ++_filterRevision;
    await change();
    if (mounted &&
        revision == _filterRevision &&
        !_controller.loading &&
        !MediaQuery.disableAnimationsOf(context)) {
      _filterMotion.forward(from: .88);
    }
  }

  @override
  void didUpdateWidget(RecordListPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session ||
        oldWidget.evidence != widget.evidence) {
      _previews.clear();
    }
    if (widget.active && !oldWidget.active) _controller.load();
  }

  @override
  void dispose() {
    _controller.dispose();
    _filterMotion.dispose();
    super.dispose();
  }

  bool _openingRecord = false;

  Future<void> _open(InspectionRecordSummary record) async {
    if (_openingRecord) return;
    _openingRecord = true;
    try {
      final deleted = await Navigator.of(context).push<int>(
        recordRoute(
          context,
          (_) => RecordDetailPage(
            session: widget.session,
            recordId: record.id,
            evidence: widget.evidence,
          ),
        ),
      );
      if (mounted && deleted != null) _controller.removeCommitted(deleted);
    } finally {
      _openingRecord = false;
    }
  }

  Future<void> _delete(InspectionRecordSummary record) => showDialog<void>(
    context: context,
    useRootNavigator: false,
    barrierDismissible: false,
    builder: (_) => ConfirmationDialog(
      title: '기록 삭제',
      message: recordDeleteMessage(record),
      onConfirm: () => _controller.delete(record.id),
    ),
  );
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _changes,
    builder: (context, _) {
      final busy = widget.session.mutating;
      final records = _controller.records;
      final order = {
        for (final (index, record) in records.indexed) record.id: index,
      };
      final firstDate = records.isEmpty ? null : _savedLocalTime(records.first);
      final selectedTrip = widget.session.trips
          .where((trip) => trip.id == _controller.tripId)
          .firstOrNull;
      final canChoose = widget.tripId == null && !busy;
      return PopScope(
        canPop: !busy,
        child: Scaffold(
          backgroundColor: Colors.white,
          body: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: _RecordsHeader(
                  year: firstDate?.year,
                  session: widget.session,
                  trip: selectedTrip,
                  scope: _controller.tripId == null
                      ? '전체 여행'
                      : selectedTrip?.name ?? '이 여행',
                  trips: canChoose ? widget.session.trips : const [],
                  selectedTripId: _controller.tripId,
                  onChoose: (id) =>
                      _applyFilter(() => _controller.changeTrip(id)),
                  onBack: busy
                      ? null
                      : widget.onBack ?? () => Navigator.of(context).maybePop(),
                  action: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      RepositoryStorageAction(
                        repository: widget.session.repository,
                        isSessionCurrent: () => widget.session.active,
                        onResumed: _controller.load,
                      ),
                      ?widget.headerAction,
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: ColoredBox(
                  color: recordCharcoal,
                  child: Container(
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(24),
                      ),
                    ),
                    height: 16,
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: RepositoryStorageBanner(
                  repository: widget.session.repository,
                  isSessionCurrent: () => widget.session.active,
                  onResumed: _controller.load,
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      if (firstDate != null) _MonthHeading(date: firstDate),
                      Wrap(
                        spacing: 4,
                        children: [
                          for (final stage in [null, ...ChecklistStage.values])
                            RecordFilterButton(
                              key: Key(
                                'history-filter-${stage?.name ?? 'all'}',
                              ),
                              label: stage == null ? '전체' : stageLabel(stage),
                              selected: _controller.stage == stage,
                              onPressed: busy
                                  ? null
                                  : () {
                                      if (_controller.stage != stage) {
                                        _applyFilter(
                                          () => _controller.changeStage(stage),
                                        );
                                      }
                                    },
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (_controller.error != null)
                SliverToBoxAdapter(
                  child: RecordError(
                    message: _controller.error!,
                    retry: busy ? null : _controller.load,
                  ),
                ),
              if (records.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _controller.loading && !_controller.hasLoaded
                      ? const Center(child: CircularProgressIndicator())
                      : _controller.error != null
                      ? const Center(child: Text('기록을 확인하지 못했어요'))
                      : _EmptyRecordList(
                          filtered:
                              _controller.stage != null ||
                              _controller.tripId != null,
                          onClear: busy
                              ? null
                              : _controller.stage != null
                              ? () => _controller.changeStage(null)
                              : !canChoose || _controller.tripId == null
                              ? null
                              : () => _controller.changeTrip(null),
                        ),
                )
              else
                SliverFadeTransition(
                  opacity: _filterMotion,
                  sliver: SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    sliver: SliverList.builder(
                      itemCount: records.length,
                      findChildIndexCallback: (key) =>
                          key is ValueKey<int> ? order[key.value] : null,
                      itemBuilder: (context, index) {
                        final record = records[index];
                        final date = _savedLocalTime(record);
                        final previous = index == 0
                            ? date
                            : _savedLocalTime(records[index - 1]);
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          key: ValueKey(record.id),
                          children: [
                            if (date.year != previous.year ||
                                date.month != previous.month)
                              Padding(
                                padding: const EdgeInsets.only(top: 18),
                                child: _MonthHeading(
                                  date: date,
                                  withYear: true,
                                ),
                              ),
                            _JournalEntry(
                              key: Key('record-${record.id}'),
                              record: record,
                              session: widget.session,
                              evidence: widget.evidence,
                              previews: _previews,
                              showDate:
                                  index == 0 ||
                                  !DateUtils.isSameDay(previous, date),
                              endsDay:
                                  index == records.length - 1 ||
                                  !DateUtils.isSameDay(
                                    date,
                                    _savedLocalTime(records[index + 1]),
                                  ),
                              onOpen: busy ? null : () => _open(record),
                              onDelete:
                                  busy ||
                                      !storageCanWrite(
                                        widget.session.repository,
                                      )
                                  ? null
                                  : () => _delete(record),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              if (_controller.nextCursor != null)
                SliverToBoxAdapter(
                  child: TextButton(
                    onPressed:
                        busy || _controller.loading || _controller.loadingMore
                        ? null
                        : _controller.loadMore,
                    child: Text(_controller.loadingMore ? '불러오는 중…' : '더 보기'),
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ),
        ),
      );
    },
  );
}

class _RecordsHeader extends StatelessWidget {
  const _RecordsHeader({
    required this.year,
    required this.session,
    required this.trip,
    required this.scope,
    required this.trips,
    required this.selectedTripId,
    required this.onChoose,
    required this.onBack,
    required this.action,
  });

  final int? year, selectedTripId;
  final TripController session;
  final Trip? trip;
  final String scope;
  final List<Trip> trips;
  final ValueChanged<int?> onChoose;
  final VoidCallback? onBack;
  final Widget action;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light,
    child: ColoredBox(
      color: recordCharcoal,
      child: Stack(
        children: [
          Positioned.fill(
            child: _RecordHeaderCover(session: session, trip: trip),
          ),
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 21),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      IconButton(
                        onPressed: onBack,
                        tooltip: MaterialLocalizations.of(context)
                            .backButtonTooltip,
                        color: Colors.white,
                        icon: const Icon(
                          Icons.arrow_back_ios_new_rounded,
                          size: 20,
                        ),
                      ),
                      Expanded(
                        child: trips.isEmpty
                            ? Text(
                                scope,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white),
                              )
                            : _RecordTripSelector(
                                label: scope,
                                trips: trips,
                                selectedTripId: selectedTripId,
                                onChoose: onChoose,
                              ),
                      ),
                      action,
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 10, 8, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (year != null)
                          Text.rich(
                            TextSpan(
                              style: const TextStyle(color: Color(0xffe0e4e2)),
                              children: [
                                TextSpan(
                                  text: '$year',
                                  style: const TextStyle(
                                    fontFamily: 'serif',
                                    fontSize: 24,
                                    height: 1.08,
                                  ),
                                ),
                                const TextSpan(
                                  text: '년',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        const SizedBox(height: 3),
                        Semantics(
                          header: true,
                          child: const Text(
                            '점검 기록',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 30,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(height: 3),
                        const Text(
                          '떠나고, 돌아온 순간들.',
                          style: TextStyle(
                            color: Color(0xffd9dfdd),
                            fontSize: 13,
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
  );
}

class _RecordHeaderCover extends StatelessWidget {
  const _RecordHeaderCover({required this.session, required this.trip});

  final TripController session;
  final Trip? trip;

  @override
  Widget build(BuildContext context) {
    final id = trip?.coverCredit == null ? null : trip?.id;
    final revision = id == null ? null : session.coverRevision(id);
    return ClipRect(
      child: FutureBuilder<TripCoverData?>(
        future: id == null ? null : session.loadCover(id),
        builder: (context, snapshot) {
          final cover = snapshot.connectionState == ConnectionState.done
              ? snapshot.data
              : null;
          return AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 210),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeIn,
            layoutBuilder: (current, previous) =>
                Stack(fit: StackFit.expand, children: [...previous, ?current]),
            child: cover == null
                ? const SizedBox.expand(key: ValueKey('record-header-charcoal'))
                : Stack(
                    key: ValueKey((id, revision)),
                    fit: StackFit.expand,
                    children: [
                      Image.memory(
                        cover.bytes,
                        fit: BoxFit.cover,
                        alignment: const Alignment(0, -.25),
                        excludeFromSemantics: true,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: [0, .28, .6, 1],
                            colors: [
                              Color(0xb322282c),
                              Color(0x4d22282c),
                              Color(0x6922282c),
                              recordCharcoal,
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
          );
        },
      ),
    );
  }
}

class _RecordTripSelector extends StatefulWidget {
  const _RecordTripSelector({
    required this.label,
    required this.trips,
    required this.selectedTripId,
    required this.onChoose,
  });

  final String label;
  final List<Trip> trips;
  final int? selectedTripId;
  final ValueChanged<int?> onChoose;

  @override
  State<_RecordTripSelector> createState() => _RecordTripSelectorState();
}

class _RecordTripSelectorState extends State<_RecordTripSelector> {
  final _anchor = GlobalKey();
  TripAnchoredMenuRoute<int>? _route;

  @override
  void dispose() {
    _route?.dismiss();
    super.dispose();
  }

  Future<void> _open() async {
    final host = ModalRoute.of(context);
    if (_route != null || host?.isCurrent != true) return;
    final nav = Navigator.of(context);
    final selection = widget.selectedTripId ?? 0;
    final details = tripChoiceDetails(widget.trips);
    final choices = [
      (0, '전체 여행'),
      for (final trip in widget.trips)
        (trip.id, [trip.name, ?details[trip.id]].join('\n')),
    ];
    final route = TripAnchoredMenuRoute<int>(
      anchor: _anchor,
      menuKey: const Key('record-trip-picker'),
      label: '기록 여행 선택',
      preferredWidth: 268,
      showOutline: true,
      reducedMotion: MediaQuery.disableAnimationsOf(context),
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      themes: InheritedTheme.capture(from: context, to: nav.context),
      measureHeight: (context, width) =>
          12 +
          measureTripMenuRows(
            context,
            choices.map((row) => row.$2),
            Theme.of(context).textTheme.bodyLarge,
            width - 64,
          ),
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (id, name) in choices)
            ListTile(
              key: ValueKey(('record-trip-scope', id)),
              selected: selection == id,
              selectedColor: recordColors(context).onSurface,
              selectedTileColor: recordColors(context).surfaceContainer,
              title: Text(name),
              trailing: const SizedBox(width: 20),
              leading: Icon(
                id == selection
                    ? Icons.check_rounded
                    : id == 0
                    ? Icons.layers_outlined
                    : Icons.luggage_outlined,
                size: 20,
              ),
              onTap: () => nav.pop(id),
            ),
        ],
      ),
    );
    setState(() => _route = route);
    final id = await nav.push(route);
    await route.completed;
    if (!mounted) return;
    setState(() => _route = null);
    if (!route.cancelled &&
        host?.isCurrent == true &&
        id != null &&
        id != selection &&
        (id == 0 || widget.trips.any((trip) => trip.id == id))) {
      widget.onChoose(id == 0 ? null : id);
    }
  }

  @override
  Widget build(BuildContext context) => TextButton(
    key: _anchor,
    onPressed: _open,
    style: TextButton.styleFrom(
      foregroundColor: Colors.white,
      minimumSize: const Size(48, 48),
      padding: const EdgeInsets.symmetric(horizontal: 6),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Flexible(
          child: AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 150),
            child: Text(
              widget.label,
              key: ValueKey(widget.label),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ),
        const SizedBox(width: 3),
        Icon(_route == null ? Icons.expand_more : Icons.expand_less, size: 18),
      ],
    ),
  );
}

class _RecordDeleteMenu extends StatefulWidget {
  const _RecordDeleteMenu({
    super.key,
    required this.label,
    required this.onDelete,
    this.onDark = false,
  });
  final String label;
  final VoidCallback? onDelete;
  final bool onDark;

  @override
  State<_RecordDeleteMenu> createState() => _RecordDeleteMenuState();
}

class _RecordDeleteMenuState extends State<_RecordDeleteMenu> {
  final _anchor = GlobalKey();
  TripAnchoredMenuRoute<bool>? _route;

  @override
  void dispose() {
    _route?.dismiss();
    super.dispose();
  }

  Future<void> _open() async {
    if (_route != null || widget.onDelete == null) return;
    final host = ModalRoute.of(context);
    final nav = Navigator.of(context);
    final route = TripAnchoredMenuRoute<bool>(
      anchor: _anchor,
      menuKey: const Key('record-delete-menu'),
      label: widget.label,
      preferredWidth: 208,
      showOutline: true,
      measureHeight: (context, width) =>
          12 +
          measureTripMenuRows(
            context,
            ['기록 삭제'],
            Theme.of(context).textTheme.bodyLarge,
            width - 62,
          ),
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      reducedMotion: MediaQuery.disableAnimationsOf(context),
      themes: InheritedTheme.capture(from: context, to: nav.context),
      builder: (context) => ListTile(
        leading: const Icon(Icons.delete_outline_rounded),
        iconColor: recordColors(context).error,
        textColor: recordColors(context).error,
        title: const Text('기록 삭제'),
        onTap: () => nav.pop(true),
      ),
    );
    _route = route;
    final choice = await nav.push(route);
    await route.completed;
    _route = null;
    if (mounted &&
        host?.isCurrent == true &&
        !route.cancelled &&
        choice == true) {
      widget.onDelete?.call();
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
    key: _anchor,
    tooltip: widget.label,
    onPressed: widget.onDelete == null ? null : _open,
    color: widget.onDark
        ? Colors.white
        : recordColors(context).onSurfaceVariant,
    icon: const Icon(Icons.more_horiz, size: 21),
  );
}

DateTime _savedLocalTime(InspectionRecordSummary record) =>
    DateTime.fromMillisecondsSinceEpoch(
      record.savedAtUtcMs,
      isUtc: true,
    ).add(Duration(minutes: record.savedOffsetMinutes));

class _MonthHeading extends StatelessWidget {
  const _MonthHeading({required this.date, this.withYear = false});
  final DateTime date;
  final bool withYear;
  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      '${withYear ? '${date.year}년 ' : ''}${date.month}월',
      style: Theme.of(context).textTheme.titleMedium
          ?.copyWith(fontWeight: FontWeight.w800),
    ),
  );
}

class _JournalEntry extends StatelessWidget {
  const _JournalEntry({
    super.key,
    required this.record,
    required this.session,
    required this.evidence,
    required this.previews,
    required this.showDate,
    required this.endsDay,
    required this.onOpen,
    required this.onDelete,
  });
  final InspectionRecordSummary record;
  final TripController session;
  final RecordEvidenceCoordinator? evidence;
  final Map<int, _PreviewData> previews;
  final bool showDate, endsDay;
  final VoidCallback? onOpen, onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = recordColors(context);
    final time = _savedLocalTime(record);
    final clock =
        '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    final attachment = record.evidenceSummary;
    final allSaved =
        attachment != null &&
        attachment.photoCount > 0 &&
        attachment.photoCount == attachment.savedPhotoCount;
    final note = record.evidenceError
        ? '기록 첨부 읽기 오류'
        : (attachment?.format == 2 || attachment?.format == 3) &&
              attachment!.photoCount == 0 &&
              attachment.photoStatus == RecordPhotoStatus.none
        ? ''
        : allSaved
        ? '사진 ${attachment.photoCount}장'
        : recordAttachmentLabel(attachment);
    final preview =
        !record.evidenceError &&
        attachment != null &&
        (attachment.savedPhotoCount > 0 ||
            attachment.photoStatus == RecordPhotoStatus.saved);
    final rowInset = preview ? 12.0 : 8.0;
    const pointCenter = 24.0;
    const weekdays = ['월요일', '화요일', '수요일', '목요일', '금요일', '토요일', '일요일'];
    return Material(
      color: Colors.white,
      child: InkWell(
        onTap: onOpen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(vertical: rowInset),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 56,
                    child: !showDate
                        ? null
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  time.day.toString().padLeft(2, '0'),
                                  style: const TextStyle(
                                    fontFamily: 'serif',
                                    fontSize: 37,
                                    height: 1,
                                  ),
                                ),
                              ),
                              Text(
                                weekdays[time.weekday - 1],
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                  ),
                  Expanded(
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        if (!showDate || !endsDay)
                          Positioned(
                            top: showDate ? pointCenter : -rowInset,
                            bottom: endsDay ? null : -rowInset,
                            height: endsDay ? pointCenter + rowInset : null,
                            left: 4.5,
                            child: SizedBox(
                              width: 1,
                              child: ColoredBox(color: colors.outlineVariant),
                            ),
                          ),
                        Positioned(
                          top: pointCenter - 3,
                          left: 2,
                          child: Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: colors.onSurfaceVariant,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(left: 18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Wrap(
                                      spacing: 6,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Icon(
                                          recordStageIcon(record.stage),
                                          size: 17,
                                          color: colors.onSurfaceVariant,
                                        ),
                                        Text(
                                          '${stageLabel(record.stage)} 점검',
                                          style: theme.textTheme.labelLarge
                                              ?.copyWith(
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                        Text(
                                          clock,
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                color: colors.onSurfaceVariant,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  _RecordDeleteMenu(
                                    key: Key('record-menu-${record.id}'),
                                    label: _recordMenuLabel(record),
                                    onDelete: onDelete,
                                  ),
                                ],
                              ),
                              Text(
                                record.tripName,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 6),
                              SizedBox(
                                width: double.infinity,
                                child: Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: [
                                    Text(
                                      '직접 체크 ${record.completedCount}/${record.targetCount}',
                                      style: theme.textTheme.bodyMedium,
                                    ),
                                    Text(
                                      '${(record.progress * 100).round()}%',
                                      style: theme.textTheme.labelLarge,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 6),
                              RecordProgressLine(value: record.progress),
                              if (note.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(
                                    note,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: record.evidenceError
                                          ? theme.colorScheme.error
                                          : recordColors(context)
                                                .onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              if (!record.sourceTripExists)
                                Text(
                                  '삭제된 여행의 기록',
                                  style: theme.textTheme.bodySmall,
                                ),
                              if (preview && evidence != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: _RecordPreview(
                                    key: ValueKey((
                                      session,
                                      evidence,
                                      record.id,
                                    )),
                                    session: session,
                                    record: record,
                                    evidence: evidence!,
                                    cache: previews,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (endsDay) Divider(height: 1, color: colors.outlineVariant),
          ],
        ),
      ),
    );
  }
}

typedef _PreviewData = ({String path, StagePhoto photo, int number});

class _RecordPreview extends StatefulWidget {
  const _RecordPreview({
    super.key,
    required this.cache,
    required this.session,
    required this.record,
    required this.evidence,
  });
  final TripController session;
  final InspectionRecordSummary record;
  final RecordEvidenceCoordinator evidence;
  final Map<int, _PreviewData> cache;
  @override
  State<_RecordPreview> createState() => _RecordPreviewState();
}

class _RecordPreviewState extends State<_RecordPreview> {
  late final _path = _load();
  bool get _current =>
      mounted && widget.session.active && widget.evidence.active;

  Future<_PreviewData?> _load() async {
    if (!_current) return null;
    final record = await widget.session.repository.getInspectionRecord(
      widget.session.ownerId,
      widget.record.id,
    );
    if (!_current) return null;
    final evidence = record.evidence;
    if (record.evidenceError ||
        evidence == null ||
        record.summary.id != widget.record.id ||
        record.summary.sourceTripId != widget.record.sourceTripId ||
        record.summary.stage != widget.record.stage) {
      throw const FormatException();
    }
    final photo = evidence.bundle?.photos
        .where((entry) => entry.status == RecordPhotoStatus.saved)
        .firstOrNull;
    final source = photo?.photo ?? evidence.photo;
    if (source == null ||
        source.ownerId != widget.session.ownerId ||
        source.tripId != record.summary.sourceTripId ||
        source.stage != record.summary.stage) {
      throw const FormatException();
    }
    final path = photo != null
        ? await widget.evidence.bundlePhotoPath(photo)
        : await widget.evidence.photoPath(evidence);
    final number = photo == null
        ? 1
        : evidence.bundle!.photos.indexOf(photo) + 1;
    if (!_current) return null;
    final preview = (path: path, photo: source, number: number);
    final cache = widget.cache;
    cache.remove(widget.record.id);
    if (cache.length >= 60) cache.remove(cache.keys.first);
    cache[widget.record.id] = preview;
    return preview;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _path,
    initialData: widget.cache[widget.record.id],
    builder: (context, snapshot) {
      if (!_current) return const SizedBox.shrink();
      Widget failed() {
        widget.cache.remove(widget.record.id);
        return Text(
          '기록 사진을 불러올 수 없어요.',
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: recordColors(context).onSurfaceVariant),
        );
      }

      if (snapshot.hasError) return failed();
      final preview = snapshot.data;
      const height = 138.0;
      if (preview == null) {
        return const RecordPhotoPlaceholder(height: height, radius: 10);
      }
      return Image(
        image: ResizeImage(
          FileImage(File(preview.path)),
          width: 512,
          height: 512,
          policy: ResizeImagePolicy.fit,
        ),
        width: double.infinity,
        height: height,
        fit: BoxFit.contain,
        semanticLabel: '저장 당시 점검 사진 크게 보기',
        errorBuilder: (_, _, _) => failed(),
        frameBuilder: (context, child, frame, synchronous) => ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            onTap: () {
              if (!_current) return;
              Navigator.of(context).push<void>(
                recordRoute(
                  context,
                  (_) => RecordPhotoPage(
                    path: preview.path,
                    photo: preview.photo,
                    session: widget.session,
                    number: preview.number,
                  ),
                ),
              );
            },
            child: RecordPhotoFrame(
              height: height,
              ready: frame != null,
              cached: synchronous,
              child: child,
            ),
          ),
        ),
      );
    },
  );
}

class _EmptyRecordList extends StatelessWidget {
  const _EmptyRecordList({required this.filtered, this.onClear});
  final bool filtered;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          Icons.history_rounded,
          size: 36,
          color: recordColors(context).onSurfaceVariant,
        ),
        const SizedBox(height: 12),
        Text(
          filtered ? '선택한 범위에 점검 기록이 없어요.' : '아직 남겨둔 점검 기록이 없어요.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 6),
        if (filtered && onClear != null)
          TextButton(onPressed: onClear, child: const Text('필터 해제'))
        else
          const Text('출발 또는 복귀 점검을 기록으로 남겨보세요.', textAlign: TextAlign.center),
      ],
    ),
  );
}

class RecordDetailPage extends StatefulWidget {
  const RecordDetailPage({
    super.key,
    required this.session,
    required this.recordId,
    this.evidence,
  });
  final TripController session;
  final int recordId;
  final RecordEvidenceCoordinator? evidence;
  @override
  State<RecordDetailPage> createState() => _RecordDetailPageState();
}

class _RecordDetailPageState extends State<RecordDetailPage> {
  late final _controller = RecordDetailController(
    session: widget.session,
    recordId: widget.recordId,
    evidence: widget.evidence,
  )..load();
  late final _changes = Listenable.merge([_controller, widget.session]);
  bool _onlyIncomplete = false;
  final _scroll = ScrollController();
  bool _openingEvidence = false;
  final _photoReads = RecordPhotoReads();

  @override
  void dispose() {
    _scroll.dispose();
    _photoReads.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _showEvidence(InspectionRecordDetail record) async {
    if (_openingEvidence || !widget.session.active) return;
    _openingEvidence = true;
    try {
      await Navigator.of(context).push<void>(
        recordRoute(
          context,
          (_) => _RecordEvidencePage(
            record: record,
            session: widget.session,
            evidence: widget.evidence,
            reads: _photoReads,
          ),
        ),
      );
    } finally {
      _openingEvidence = false;
    }
  }

  Future<void> _delete() async {
    final record = _controller.record;
    if (record == null) return;
    final deleted = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: false,
      builder: (_) => ConfirmationDialog(
        title: '기록 삭제',
        message: recordDeleteMessage(record.summary),
        onConfirm: _controller.delete,
      ),
    );
    if (mounted && deleted == true) Navigator.of(context).pop(widget.recordId);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _changes,
    builder: (context, _) {
      final busy = widget.session.mutating;
      final record = _controller.record;
      return PopScope(
        canPop: !busy,
        child: Scaffold(
          backgroundColor: Colors.white,
          appBar: recordAppBar(
            context,
            '점검 기록 상세',
            actions: [
              RepositoryStorageAction(
                repository: widget.session.repository,
                isSessionCurrent: () => widget.session.active,
                onResumed: _controller.load,
              ),
              if (record != null)
                _RecordDeleteMenu(
                  key: const Key('record-detail-menu'),
                  label: _recordMenuLabel(record.summary),
                  onDark: true,
                  onDelete: busy || !storageCanWrite(widget.session.repository)
                      ? null
                      : _delete,
                ),
            ],
          ),
          body: record == null
              ? _controller.loading
                    ? const Center(child: CircularProgressIndicator())
                    : Center(
                        child: RecordError(
                          message: _controller.error ?? '기록을 불러오지 못했어요',
                          retry: busy ? null : _controller.load,
                        ),
                      )
              : _body(context, record, busy),
        ),
      );
    },
  );

  Widget _body(BuildContext context, InspectionRecordDetail record, bool busy) {
    final summary = record.summary;
    final evidence = record.evidence;
    final hasEvidence =
        evidence != null &&
        evidence.format != 0 &&
        (evidence.photo != null ||
            (evidence.bundle?.photos.isNotEmpty ?? false) ||
            evidence.resultCount > 0 ||
            evidence.staleCount > 0 ||
            evidence.comparisonState != 'not_requested' ||
            !const {
              'not_requested',
              'not_applicable',
            }.contains(evidence.discoveryState));
    final names = _recordItemNames(record);
    final targets = record.targets;
    final visible = _onlyIncomplete
        ? targets.where((item) => !item.isCheckedFor(summary.stage)).toList()
        : targets;
    final stage = stageLabel(summary.stage);
    return CustomScrollView(
      controller: _scroll,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                RepositoryStorageBanner(
                  repository: widget.session.repository,
                  isSessionCurrent: () => widget.session.active,
                  onResumed: _controller.load,
                ),
                if (_controller.error != null)
                  RecordError(
                    message: _controller.error!,
                    retry: busy ? null : _controller.load,
                  ),
                _SavedCheckSummary(record: summary),
                const SizedBox(height: 20),
                if (record.evidenceError ||
                    evidence == null ||
                    evidence.format == 0)
                  RecordEvidencePanel(
                    evidence: evidence,
                    evidenceError: record.evidenceError,
                    session: widget.session,
                    coordinator: widget.evidence,
                  ),
                if (!hasEvidence &&
                    !record.evidenceError &&
                    evidence?.photoStatus == RecordPhotoStatus.none &&
                    evidence?.format != 0)
                  Text(
                    '사진 없는 점검 기록',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: recordColors(context).onSurfaceVariant,
                    ),
                  ),
                if (hasEvidence && !record.evidenceError)
                  Card(
                    margin: EdgeInsets.zero,
                    color: recordColors(context).surfaceContainer,
                    shadowColor: Colors.transparent,
                    surfaceTintColor: Colors.transparent,
                    child: ListTile(
                      key: const Key('record-evidence-shortcut'),
                      leading: const Icon(Icons.photo_library_outlined),
                      title: const Text('기록 당시 사진 및 AI 판정'),
                      subtitle: ListenableBuilder(
                        listenable: _photoReads,
                        builder: (context, _) => Text(
                          [
                            _photoReads.label(evidence),
                            if (evidence.resultCount + evidence.staleCount > 0)
                              '저장 당시 판정',
                          ].join(' · '),
                        ),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _showEvidence(record),
                    ),
                  ),
                if (evidence != null && !record.evidenceError) ...[
                  for (final (label, state) in [
                    ('대조', evidence.comparisonState),
                    ('출발 생성', evidence.discoveryState),
                  ])
                    if (const {
                      'failed',
                      'cancelled',
                      'interrupted',
                      'discarded',
                    }.contains(state))
                      Text(
                        '저장 당시 $label 상태: ${recordAnalysisStateLabel(state)}',
                      ),
                  if (evidence.comparisonState == 'pending' ||
                      evidence.discoveryState == 'pending')
                    const Text('저장 당시 새 결과가 아직 확정되지 않았어요.'),
                  if (evidence.staleCount > 0 || evidence.catalogChanged)
                    const Text('지난 분석 포함 · 사진·AI 상세에서 확인해주세요.'),
                  for (final status in {
                    evidence.photoStatus,
                    ...?evidence.bundle?.photos.map((photo) => photo.status),
                  })
                    if (status == RecordPhotoStatus.omittedByUser)
                      const Text('기록 사진 제외 · 사용자 선택')
                    else if (status == RecordPhotoStatus.omittedUnavailable)
                      const Text('기록 사진 제외 · 보관 불가'),
                ],
                _RecordPhotoReadNotes(reads: _photoReads),
                const SizedBox(height: 20),
                Semantics(
                  header: true,
                  child: Text(
                    '$stage 점검 항목',
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: [
                    RecordFilterButton(
                      key: const Key('record-filter-all'),
                      label: '전체 ${summary.targetCount}',
                      selected: !_onlyIncomplete,
                      onPressed: () => setState(() => _onlyIncomplete = false),
                    ),
                    RecordFilterButton(
                      key: const Key('record-filter-incomplete'),
                      label: '미완료 ${summary.incompleteCount}',
                      selected: _onlyIncomplete,
                      onPressed: () => setState(() => _onlyIncomplete = true),
                    ),
                  ],
                ),
                if (_onlyIncomplete && visible.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text('미완료 준비물이 없어요'),
                  ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          sliver: SliverList.builder(
            itemCount: visible.length,
            itemBuilder: (_, index) {
              final item = visible[index];
              return _RecordItem(
                item: item,
                displayName: names[item.id]!,
                stage: summary.stage,
                target: true,
              );
            },
          ),
        ),
        if (record.items.length > targets.length)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            sliver: SliverToBoxAdapter(
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(
                  '점검 대상 외 ${record.items.length - targets.length}항목',
                ),
                children: [
                  for (final item in record.items)
                    if (!item.isTargetFor(summary.stage))
                      _RecordItem(
                        item: item,
                        displayName: names[item.id]!,
                        stage: summary.stage,
                        target: false,
                      ),
                ],
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: SizedBox(height: 16 + MediaQuery.paddingOf(context).bottom),
        ),
      ],
    );
  }
}

class _RecordEvidencePage extends StatefulWidget {
  const _RecordEvidencePage({
    required this.record,
    required this.session,
    required this.evidence,
    required this.reads,
  });
  final InspectionRecordDetail record;
  final TripController session;
  final RecordEvidenceCoordinator? evidence;
  final RecordPhotoReads reads;

  @override
  State<_RecordEvidencePage> createState() => _RecordEvidencePageState();
}

class _RecordEvidencePageState extends State<_RecordEvidencePage> {
  int _position = 0;

  @override
  Widget build(BuildContext context) {
    final record = widget.record;
    final summary = record.summary;
    final evidence = record.evidence!;
    final photos = evidence.bundle?.photos;
    final selectedPhoto = photos?.elementAtOrNull(_position)?.photo;
    final names = _recordItemNames(record);
    final matched = <int, RecordPhotoFinding>{};
    if (selectedPhoto != null) {
      for (final result in evidence.results.values) {
        if (result.state != RecordAiResultState.result) continue;
        final finding = result.bundle?.findings
            .where((entry) => entry.photoId == selectedPhoto.id)
            .firstOrNull;
        if (finding != null) matched[result.itemId] = finding;
      }
    }
    final rows = [
      for (final item in record.items)
        if (evidence.results[item.id] case final result?) (item, result),
    ];
    Widget row(PackingItem item, RecordAiResult result) => RecordAiResultView(
      key: ValueKey(item.id),
      result: result,
      itemLabel: '${names[item.id]} · ${item.quantity}개',
      finding: matched[item.id],
    );
    final theme = Theme.of(context);
    final colors = recordColors(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: colors.onSurfaceVariant,
    );
    return Scaffold(
      backgroundColor: colors.surface,
      appBar: recordAppBar(context, '기록 당시 사진 및 AI 판정'),
      body: ListenableBuilder(
        listenable: widget.session,
        builder: (context, _) {
          if (!widget.session.active) return const SizedBox.shrink();
          return SafeArea(
            top: false,
            child: Column(
              children: [
                Expanded(
                  child: Theme(
                    data: theme.copyWith(
                      colorScheme: colors,
                      dividerColor: Colors.transparent,
                      expansionTileTheme: ExpansionTileThemeData(
                        iconColor: colors.onSurfaceVariant,
                        collapsedIconColor: colors.onSurfaceVariant,
                        shape: const Border(),
                        collapsedShape: const Border(),
                      ),
                    ),
                    child: ListView(
                      key: const Key('record-evidence-scroll'),
                      padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
                      children: [
                        Text(
                          '${summary.tripName} · ${stageLabel(summary.stage)} 기록',
                          style: muted,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '점검의 순간',
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          recordTime(summary).replaceFirst(' ', ' · '),
                          style: muted,
                        ),
                        const SizedBox(height: 18),
                        if (photos != null && photos.length > 1) ...[
                          EvidencePhotoControl(
                            numbers: List.generate(photos.length, (i) => i + 1),
                            selected: _position + 1,
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 200),
                            optionKey: (number) =>
                                Key('record-evidence-photo-${number - 1}'),
                            onSelected: (number) {
                              if (number != _position + 1) {
                                setState(() => _position = number - 1);
                              }
                            },
                          ),
                          const SizedBox(height: 12),
                        ],
                        RecordEvidencePanel(
                          evidence: evidence,
                          evidenceError: false,
                          session: widget.session,
                          coordinator: widget.evidence,
                          onPhotoReadChanged: widget.reads.report,
                          selectedPhotoIndex: _position,
                        ),
                        if (matched.isNotEmpty) ...[
                          const SizedBox(height: 20),
                          Text(
                            '사진 ${_position + 1}의 AI 판정',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          for (final (item, result) in rows)
                            if (matched.containsKey(item.id)) row(item, result),
                        ] else if (selectedPhoto != null &&
                            evidence.resultCount > 0)
                          const Text('이 사진에 연결된 판정이 없어요.'),
                        if (matched.length < rows.length) ...[
                          const SizedBox(height: 18),
                          Text(
                            matched.isEmpty ? '준비물별 기록' : '그 외 준비물 기록',
                            style: theme.textTheme.titleSmall,
                          ),
                          for (final (item, result) in rows)
                            if (!matched.containsKey(item.id))
                              row(item, result),
                        ],
                        const SizedBox(height: 22),
                        RecordPhotoDetails(
                          evidence: evidence,
                          position: _position,
                          reads: widget.reads,
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.primary,
                        foregroundColor: colors.onPrimary,
                        minimumSize: const Size(0, 48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('기록으로 돌아가기'),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _RecordPhotoReadNotes extends StatelessWidget {
  const _RecordPhotoReadNotes({required this.reads});
  final RecordPhotoReads reads;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: reads,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final number in reads.failedNumbers.toList()..sort())
          Text('기록 사진 $number · 읽기 오류'),
      ],
    ),
  );
}

String _recordMenuLabel(InspectionRecordSummary record) =>
    '${record.tripName} · ${stageLabel(record.stage)} · ${recordTime(record).split(' (UTC').first} 기록 메뉴';

class _SavedCheckSummary extends StatelessWidget {
  const _SavedCheckSummary({required this.record});
  final InspectionRecordSummary record;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: recordColors(context).onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(
              recordStageIcon(record.stage),
              size: 18,
              color: recordColors(context).onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text('${stageLabel(record.stage)} 점검 기록', style: muted),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Semantics(
          header: true,
          child: Text(
            record.tripName,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(recordTime(record), style: muted),
        if (!record.sourceTripExists) Text('삭제된 여행의 기록', style: muted),
        const SizedBox(height: 22),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 12,
          runSpacing: 4,
          children: [
            Text(
              '${stageLabel(record.stage)} 직접 점검 ${record.completedCount}/${record.targetCount}개',
              style: theme.textTheme.titleMedium,
            ),
            if (record.targetCount > 0)
              Text(
                '${(record.progress * 100).round()}%',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
          ],
        ),
        if (record.targetCount > 0) ...[
          const SizedBox(height: 6),
          SizedBox(
            height: 52,
            child: CustomPaint(
              painter: JourneyRoutePainter.record(record.progress),
            ),
          ),
        ] else
          const SizedBox(height: 4),
        Text(
          record.targetCount == 0
              ? '점검 대상 없음'
              : record.incompleteCount == 0
              ? '모든 점검 대상 확인 완료'
              : '미완료 준비물 ${record.incompleteCount}개',
          style: muted,
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.info_outline,
              size: 17,
              color: recordColors(context).onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text('저장 당시의 점검 상태예요. 현재 준비물 상태와 다를 수 있어요.', style: muted),
            ),
          ],
        ),
      ],
    );
  }
}

Map<int, String> _recordItemNames(InspectionRecordDetail record) {
  final counts = <String, int>{};
  for (final item in record.items) {
    counts.update(item.name, (count) => count + 1, ifAbsent: () => 1);
  }
  return {
    for (final (index, item) in record.items.indexed)
      item.id: counts[item.name]! > 1
          ? '${item.name} · 항목 ${index + 1}'
          : item.name,
  };
}

class _RecordItem extends StatelessWidget {
  const _RecordItem({
    required this.item,
    required this.displayName,
    required this.stage,
    required this.target,
  });
  final PackingItem item;
  final String displayName;
  final ChecklistStage stage;
  final bool target;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(
          !target
              ? Icons.remove_circle_outline
              : item.isCheckedFor(stage)
              ? Icons.check_circle
              : Icons.radio_button_unchecked,
          semanticLabel: !target
              ? '점검 대상 외'
              : item.isCheckedFor(stage)
              ? '${stageLabel(stage)} 확인 완료'
              : '${stageLabel(stage)} 미확인',
        ),
        title: Text(displayName),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!target)
              Text(
                stage == ChecklistStage.departure
                    ? '복귀 전용 · 출발 대상 아님'
                    : '복귀 대상 제외',
              ),
            if (item.isReturnOnly)
              const Text('여행 중 추가 · 복귀 전용')
            else if (stage == ChecklistStage.returning)
              Text(
                '당시 출발 · ${item.departureChecked ? '확인' : '미확인'}',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: recordColors(context).onSurfaceVariant),
              ),
            if (item.memo.isNotEmpty) Text(item.memo),
          ],
        ),
        trailing: Text('${item.quantity}개'),
      ),
    ],
  );
}

class RecordError extends StatelessWidget {
  const RecordError({super.key, required this.message, this.retry});
  final String message;
  final VoidCallback? retry;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          message,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
        TextButton(onPressed: retry, child: const Text('다시 불러오기')),
      ],
    ),
  );
}

String recordDeleteMessage(InspectionRecordSummary record) {
  final evidence = record.evidenceSummary;
  // Format 1 stored a single photo status without the multi-photo count.
  final count =
      evidence?.photoStatus == RecordPhotoStatus.saved && evidence?.format == 1
      ? 1
      : evidence?.savedPhotoCount ?? 0;
  final photos = record.evidenceError ? '기록 사진 수 확인 불가' : '기록 사진 $count장';
  return '${record.tripName} · ${stageLabel(record.stage)} · ${recordTime(record)}\n'
      '기록 #${record.id} · 직접 체크 ${record.completedCount}/${record.targetCount} · $photos\n\n'
      '이 기록을 삭제할까요?\n이 기록의 보관 사진·판정도 삭제됩니다. 현재 여행·준비물·출발·복귀 체크·사진과 다른 기록은 유지됩니다. 되돌릴 수 없습니다.';
}
