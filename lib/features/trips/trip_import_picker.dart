import 'package:flutter/material.dart';

import '../storage/storage_failure.dart';
import 'item_review_labels.dart';
import 'journey_style.dart';
import 'trip_create_form_widgets.dart';
import 'trip_controller.dart';
import 'trip_import_models.dart';
import 'trip_models.dart';
import 'trip_repository.dart';

/// Only hide source identifiers when a complete UI list proves the name unique.
bool tripSourceNeedsNumber(Trip trip, Iterable<Trip>? knownTrips) {
  if (knownTrips == null) return true;
  final sameName = knownTrips.where((other) => other.name == trip.name);
  return sameName.length != 1 || sameName.single.id != trip.id;
}

/// A confirmed selection is independent of the picker's editable draft.
class TripImportSelection {
  TripImportSelection({
    required this.source,
    required List<PackingItem> selectedItems,
  }) : selectedItems = List<PackingItem>.unmodifiable(selectedItems);

  final TripImportSource source;
  final List<PackingItem> selectedItems;
}

Future<TripImportSelection?> showTripImportSheet(
  BuildContext context, {
  required WidgetBuilder builder,
}) async {
  final navigator = Navigator.of(context);
  final parent = ModalRoute.of(context);
  final form = parent is TripFormDialogRoute<Trip> ? parent : null;
  final route = TripFormSheetRoute<TripImportSelection>(
    builder: builder,
    capturedThemes: InheritedTheme.capture(
      from: context,
      to: navigator.context,
    ),
    backgroundColor: journeySheetColors(Theme.of(context).colorScheme).surface,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    fromCreateForm: form != null,
    reducedMotion: MediaQuery.disableAnimationsOf(context),
  );
  if (form != null) return form.openSheet(route);
  final selection = await navigator.push(route);
  await route.completed;
  return selection;
}

class TripImportPicker extends StatefulWidget {
  const TripImportPicker({
    super.key,
    required this.controller,
    this.initialSelection,
    this.refreshOnOpen = false,
    this.isSessionCurrent,
    this.onResumeStorage,
  });

  final TripController controller;
  final TripImportSelection? initialSelection;
  final bool refreshOnOpen;
  final bool Function()? isSessionCurrent;
  final Future<void> Function()? onResumeStorage;

  @override
  State<TripImportPicker> createState() => _TripImportPickerState();
}

class _TripImportPickerState extends State<TripImportPicker> {
  List<Trip>? _trips;
  TripImportSource? _source;
  final _selected = <int>{};
  final _sourceScroll = PageStorageBucket();
  bool _confirmingChange = false;
  int? _loadingSourceId;
  bool _loading = false;
  bool _sourceUsable = true;
  bool _storageFailed = false;
  int? _failedSourceId;
  String? _error;
  String? _notice;
  int _generation = 0;
  ModalRoute<dynamic>? _route;

  bool get _sessionCurrent =>
      mounted &&
      widget.controller.active &&
      widget.isSessionCurrent?.call() != false;
  bool get _current => _active && _route?.isCurrent != false;
  bool get _active => _sessionCurrent && _route?.isActive != false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route ??= ModalRoute.of(context);
  }

  @override
  void initState() {
    super.initState();
    _source = widget.initialSelection?.source;
    _selected.addAll(
      widget.initialSelection?.selectedItems.map((item) => item.id) ?? [],
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_active) return;
      if (widget.refreshOnOpen && _source != null) {
        _loadSource(_source!.trip.id, preserve: true);
      } else if (_source == null) {
        _loadTrips();
      }
    });
  }

  Future<void> _loadTrips() async {
    if (!_active || _loading) return;
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _loadingSourceId = null;
      _error = null;
      _failedSourceId = null;
    });
    try {
      final trips = await widget.controller.listImportTrips();
      if (!_active || generation != _generation) return;
      setState(() {
        _trips = List<Trip>.of(trips)..sort((a, b) => b.id.compareTo(a.id));
        _storageFailed = false;
      });
    } catch (failure) {
      if (!_active || generation != _generation) return;
      setState(() {
        _error = _message(failure);
        _storageFailed =
            failure is! RegistrationException &&
            failure is! TripAccessException;
      });
    } finally {
      if (_active && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  String _message(Object failure) => failure is RegistrationException
      ? failure.message
      : failure is TripAccessException
      ? '이전 여행을 찾지 못했어요. 다른 여행을 선택해주세요.'
      : StorageFailure.classify(failure).message;

  bool _sameValues(PackingItem a, PackingItem b) =>
      a.id == b.id &&
      a.name == b.name &&
      a.quantity == b.quantity &&
      a.memo == b.memo;

  Future<void> _loadSource(int tripId, {bool preserve = false}) async {
    if (!_active || _loading) return;
    final generation = ++_generation;
    final oldSelected = preserve
        ? _source?.items
                  .where((item) => _selected.contains(item.id))
                  .toList() ??
              <PackingItem>[]
        : <PackingItem>[];
    setState(() {
      _loading = true;
      _loadingSourceId = tripId;
      _error = null;
      _notice = null;
    });
    var emptied = false;
    try {
      final source = await widget.controller.prepareTripImport(tripId);
      if (!_active || generation != _generation) return;
      final items = List<PackingItem>.of(source.items)
        ..sort((a, b) => a.id.compareTo(b.id));
      if (items.isEmpty && !preserve && _source == null) {
        emptied = true;
        setState(() {
          _trips = _trips
              ?.map((trip) => trip.id == tripId ? source.trip : trip)
              .toList(growable: false);
          _failedSourceId = null;
          _storageFailed = false;
          _notice = '이 여행에는 가져올 준비물이 없어요.';
        });
        return;
      }
      final kept = <int>{};
      var changed = 0;
      var deleted = 0;
      for (final old in oldSelected) {
        final latest = items.where((item) => item.id == old.id).firstOrNull;
        if (latest == null) {
          deleted++;
        } else if (_sameValues(old, latest)) {
          kept.add(old.id);
        } else {
          changed++;
        }
      }
      setState(() {
        _source = TripImportSource(trip: source.trip, items: items);
        _sourceUsable = true;
        _storageFailed = false;
        _failedSourceId = null;
        _selected
          ..clear()
          ..addAll(kept);
        if (preserve) {
          _notice =
              '다시 불러왔어요. ${kept.length}개 선택을 유지했어요.'
              '${changed > 0 ? ' 내용이 바뀐 $changed개는 선택을 해제했어요.' : ''}'
              '${deleted > 0 ? ' 삭제된 $deleted개는 제외했어요.' : ''}';
        }
      });
    } catch (failure) {
      if (!_active || generation != _generation) return;
      setState(() {
        _sourceUsable = false;
        _error = _message(failure);
        _storageFailed =
            failure is! RegistrationException &&
            failure is! TripAccessException;
        _failedSourceId = tripId;
      });
    } finally {
      if (_active && generation == _generation) {
        setState(() {
          _loading = false;
          _loadingSourceId = null;
        });
        if (emptied) await _loadTrips();
      }
    }
  }

  Future<void> _retryRead() async {
    if (!_current || _loading) return;
    final sourceId = _failedSourceId;
    if (_storageFailed && widget.onResumeStorage != null) {
      final generation = ++_generation;
      setState(() => _loading = true);
      try {
        await widget.onResumeStorage!();
        if (!_active || generation != _generation) return;
        setState(() => _storageFailed = false);
      } catch (failure) {
        if (_active && generation == _generation) {
          setState(() => _error = _message(failure));
        }
        return;
      } finally {
        if (_active && generation == _generation) {
          setState(() => _loading = false);
        }
      }
    }
    if (!_active) return;
    if (sourceId != null) {
      await _loadSource(sourceId, preserve: _source?.trip.id == sourceId);
    } else {
      await _loadTrips();
    }
  }

  Future<void> _changeSource({bool discardSelection = false}) async {
    if (!_current || _loading) return;
    if (_selected.isNotEmpty && !discardSelection) {
      setState(() => _confirmingChange = !_confirmingChange);
      return;
    }
    setState(() {
      _confirmingChange = false;
      _source = null;
      _selected.clear();
      _sourceUsable = true;
      _notice = null;
    });
    await _loadTrips();
  }

  void _useSelection() {
    if (!_current || _loading || !_sourceUsable || _selected.isEmpty) return;
    Navigator.of(context).pop(
      TripImportSelection(
        source: _source!,
        selectedItems: _source!.items
            .where((item) => _selected.contains(item.id))
            .toList(growable: false),
      ),
    );
  }

  void _close() {
    if (_current) Navigator.of(context).pop();
  }

  Widget _header(String title, {VoidCallback? onBack}) {
    final theme = Theme.of(context);
    final paper = journeySheetColors(theme.colorScheme);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
      child: Row(
        children: [
          if (_source != null)
            IconButton(
              key: const Key('trip-import-change-source'),
              tooltip: '여행 선택으로 돌아가기',
              onPressed: onBack,
              color: paper.onSurfaceVariant,
              icon: const Icon(Icons.arrow_back, size: 21),
            ),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: tripFormTitleStyle(context)),
            ),
          ),
          IconButton(
            key: const Key('trip-import-close'),
            tooltip: '가져오기 창 닫기',
            onPressed: _close,
            color: paper.onSurfaceVariant,
            icon: const Icon(Icons.close, size: 21),
          ),
        ],
      ),
    );
  }

  Widget _readFailure() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(liveRegion: true, child: Text(_error!)),
      TextButton(
        key: const Key('trip-import-read-retry'),
        onPressed: _loading ? null : _retryRead,
        child: Text(
          _storageFailed && widget.onResumeStorage != null
              ? '자료 검사·다시 불러오기'
              : '다시 불러오기',
        ),
      ),
    ],
  );

  Widget _sourceStep(List<Trip>? knownTrips, double maxHeight) {
    final theme = Theme.of(context);
    final paper = journeySheetColors(theme.colorScheme);
    final caption = theme.textTheme.bodySmall?.copyWith(
      color: journeyCardMutedInk,
    );
    // Import copies every persisted packing row, including return-only and
    // excluded rows. The owner-scoped count covers that same set.
    final available = (_trips ?? const <Trip>[])
        .where((trip) => trip.itemCount > 0)
        .toList(growable: false);
    final status = Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_trips == null && _error == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Semantics(
                liveRegion: true,
                child: Text('이전 여행을 불러오는 중…', style: caption),
              ),
            ),
          if (_error != null) _readFailure(),
          if (_notice != null && available.isNotEmpty && _error == null)
            Semantics(liveRegion: true, child: Text(_notice!, style: caption)),
          if (_trips != null &&
              available.isEmpty &&
              !_loading &&
              _error == null) ...[
            const SizedBox(height: 8),
            Text('가져올 준비물이 있는 여행이 없어요.', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text('다른 여행에 준비물을 추가하면 이곳에서 가져올 수 있어요.', style: caption),
          ],
        ],
      ),
    );
    return ConstrainedBox(
      key: const ValueKey('import-sources'),
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight * .65),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _header('이전 여행에서 가져오기'),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Text('준비물을 가져올 여행을 선택하세요.', style: caption),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: SizedBox(
              height: 2,
              child: _loading
                  ? LinearProgressIndicator(color: paper.primary)
                  : null,
            ),
          ),
          Flexible(
            child: PageStorage(
              bucket: _sourceScroll,
              child: ListView.separated(
                key: const PageStorageKey('trip-import-source-scroll'),
                primary: false,
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                itemCount: available.length + 1,
                separatorBuilder: (_, index) => index == 0
                    ? const SizedBox.shrink()
                    : Divider(height: 1, color: paper.outlineVariant),
                itemBuilder: (context, index) {
                  if (index == 0) return status;
                  final trip = available[index - 1];
                  final date = _sourceDates(trip.plan);
                  final details = [
                    ?date,
                    if (tripSourceNeedsNumber(trip, knownTrips))
                      '여행 #${trip.id}',
                  ];
                  return ListTile(
                    key: Key('trip-import-source-${trip.id}'),
                    contentPadding: EdgeInsets.zero,
                    minTileHeight: 58,
                    horizontalTitleGap: 12,
                    title: Text(
                      trip.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: journeyCardInk,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: details.isEmpty
                        ? null
                        : Text(details.join(' · '), style: caption),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${trip.itemCount}개',
                          style: caption?.copyWith(
                            fontSize: (caption.fontSize ?? 12) + 1,
                            fontWeight: FontWeight.w600,
                            color: paper.onSurfaceVariant,
                          ),
                          semanticsLabel: '준비물 ${trip.itemCount}개',
                        ),
                        const SizedBox(width: 8),
                        const Icon(
                          Icons.chevron_right,
                          size: 20,
                          color: journeyCardMutedInk,
                        ),
                      ],
                    ),
                    onTap: _loading || _confirmingChange
                        ? null
                        : () => _loadSource(trip.id),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  String? _sourceDates(TripPlan plan) {
    final localizations = MaterialLocalizations.of(context);
    return journeyDates(plan) ??
        switch ((plan.startDate, plan.endDate)) {
          (final start?, _) => '출발 ${localizations.formatShortDate(start)}',
          (_, final end?) => '복귀 ${localizations.formatShortDate(end)}',
          _ => null,
        };
  }

  Widget _itemStep(
    TripImportSource source,
    List<Trip>? knownTrips,
    double height,
  ) {
    final theme = Theme.of(context);
    final paper = journeySheetColors(theme.colorScheme);
    final caption = theme.textTheme.bodySmall?.copyWith(
      color: journeyCardMutedInk,
    );
    final total = source.items.length;
    final selected = _selected.length;
    final allSelected = total > 0 && selected == total;
    final canSelect = !_loading && _sourceUsable && !_confirmingChange;
    final qualifiers = duplicateItemQualifiers(source.items);
    final trip = source.trip;
    final tripLabel = tripSourceNeedsNumber(trip, knownTrips)
        ? '${trip.name} · 여행 #${trip.id}'
        : trip.name;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final checkboxTheme = theme.checkboxTheme.copyWith(
      fillColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return states.contains(WidgetState.selected)
              ? paper.outlineVariant
              : Colors.transparent;
        }
        return states.contains(WidgetState.selected)
            ? paper.primary
            : Colors.transparent;
      }),
      checkColor: WidgetStatePropertyAll(paper.onPrimary),
      side: WidgetStateBorderSide.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return BorderSide.none;
        return BorderSide(
          color: states.contains(WidgetState.disabled)
              ? paper.outlineVariant
              : paper.onSurfaceVariant,
        );
      }),
    );
    final progressStyle = caption?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final countWidth = TextPainter(
      text: TextSpan(text: '$total/$total개 선택', style: progressStyle),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final countSize = countWidth.width.ceilToDouble();
    countWidth.dispose();

    return ConstrainedBox(
      key: const ValueKey('import-items'),
      constraints: BoxConstraints(maxHeight: height),
      child: Theme(
        data: theme.copyWith(colorScheme: paper, checkboxTheme: checkboxTheme),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: height * .55),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _header(
                      '가져올 준비물 선택',
                      onBack: _loading ? null : _changeSource,
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.luggage_outlined,
                                size: 18,
                                color: paper.primary,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  tripLabel,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    color: journeyCardInk,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text('준비물 $total개', style: caption),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text('이름·수량·메모만 가져와요.', style: caption),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: CheckboxListTile(
                        key: const Key('trip-import-select-all'),
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                        minTileHeight: 48,
                        tristate: true,
                        value: selected == 0
                            ? false
                            : allSelected
                            ? true
                            : null,
                        onChanged: canSelect && total > 0
                            ? (_) {
                                if (!_current) return;
                                setState(() {
                                  if (allSelected) {
                                    _selected.clear();
                                  } else {
                                    _selected.addAll(
                                      source.items.map((item) => item.id),
                                    );
                                  }
                                });
                              }
                            : null,
                        title: Text(
                          '전체 선택',
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: journeyCardInk,
                          ),
                        ),
                        secondary: SizedBox(
                          width: countSize,
                          child: _selectionLabel(
                            '$selected/$total개 선택',
                            style: progressStyle,
                            alignment: AlignmentDirectional.centerEnd,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Divider(height: 1, color: paper.outlineVariant),
            Flexible(
              child: ListView.builder(
                key: const Key('trip-import-picker-scroll'),
                primary: false,
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
                itemCount: total + 1,
                itemBuilder: (_, index) {
                  if (index == 0) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_loading) const LinearProgressIndicator(),
                        if (_error != null) _readFailure(),
                        if (_notice != null)
                          Semantics(liveRegion: true, child: Text(_notice!)),
                        if (total == 0) const Text('이 여행에는 준비물이 없어요.'),
                      ],
                    );
                  }
                  final item = source.items[index - 1];
                  final checked = _selected.contains(item.id);
                  final qualifier = qualifiers[item.id];
                  final details = [
                    ?qualifier,
                    if (item.memo.isNotEmpty && qualifier != item.memo)
                      item.memo,
                    if (item.isReturnOnly) '이전 여행 복귀 전용',
                  ];
                  return Material(
                    type: MaterialType.canvas,
                    color: checked ? paper.surfaceContainer : paper.surface,
                    animationDuration: reducedMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 145),
                    child: CheckboxListTile(
                      key: Key('trip-import-item-${item.id}'),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                      minTileHeight: 48,
                      value: checked,
                      onChanged: canSelect
                          ? (value) {
                              if (!_current) return;
                              setState(() {
                                if (value == true) {
                                  _selected.add(item.id);
                                } else {
                                  _selected.remove(item.id);
                                }
                              });
                            }
                          : null,
                      title: Text(
                        item.name,
                        semanticsLabel:
                            '${item.name} ${item.quantity}개, 새 여행에 가져오기',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: journeyCardInk,
                        ),
                      ),
                      secondary: ExcludeSemantics(
                        child: Text('${item.quantity}개', style: caption),
                      ),
                      subtitle: details.isEmpty
                          ? null
                          : Text(details.join('\n'), style: caption),
                    ),
                  );
                },
              ),
            ),
            Divider(height: 1, color: paper.outlineVariant),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: height * (_confirmingChange ? .42 : .34),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
                child: _confirmingChange
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              '선택한 준비물 ${_selected.length}개를 해제하고 다른 여행을 고를까요?',
                              style: caption,
                            ),
                          ),
                          OverflowBar(
                            alignment: MainAxisAlignment.end,
                            spacing: 8,
                            children: [
                              TextButton(
                                onPressed: _changeSource,
                                child: const Text('취소'),
                              ),
                              FilledButton(
                                key: const Key(
                                  'trip-import-confirm-source-change',
                                ),
                                onPressed: () =>
                                    _changeSource(discardSelection: true),
                                style: FilledButton.styleFrom(
                                  backgroundColor: paper.primary,
                                  foregroundColor: paper.onPrimary,
                                ),
                                child: const Text('다른 여행 선택'),
                              ),
                            ],
                          ),
                        ],
                      )
                    : _importAction(
                        paper,
                        enabled: canSelect && selected > 0,
                        selected: selected,
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _importAction(
    ColorScheme paper, {
    required bool enabled,
    required int selected,
  }) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(
        end: enabled ? paper.primary : paper.secondaryContainer,
      ),
      duration: reducedMotion
          ? Duration.zero
          : const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      child: _selectionLabel(
        selected == 0 ? '가져올 준비물을 선택하세요' : '선택한 준비물 $selected개 가져오기',
        alignment: AlignmentDirectional.center,
      ),
      builder: (_, color, label) => SizedBox(
        width: double.infinity,
        child: FilledButton(
          key: const Key('trip-import-use-selection'),
          onPressed: enabled ? _useSelection : null,
          style: FilledButton.styleFrom(
            minimumSize: const Size(48, 48),
            foregroundColor: paper.onPrimary,
            disabledForegroundColor: paper.onSurfaceVariant,
          ).copyWith(backgroundColor: WidgetStatePropertyAll(color)),
          child: label,
        ),
      ),
    );
  }

  Widget _selectionLabel(
    String label, {
    TextStyle? style,
    required AlignmentDirectional alignment,
  }) {
    final text = Text(
      label,
      key: ValueKey(label),
      style: style,
      textAlign: alignment == AlignmentDirectional.center
          ? TextAlign.center
          : TextAlign.end,
    );
    if (MediaQuery.disableAnimationsOf(context)) return text;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 170),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: animation.drive(
            Tween(begin: const Offset(0, .12), end: Offset.zero),
          ),
          child: child,
        ),
      ),
      layoutBuilder: (current, previous) => Stack(
        alignment: alignment,
        children: [
          for (final child in previous) ExcludeSemantics(child: child),
          ?current,
        ],
      ),
      child: text,
    );
  }

  @override
  Widget build(BuildContext context) {
    final source = _source;
    final knownTrips = (_loading && _loadingSourceId == null) || _error != null
        ? null
        : _trips ??
              (widget.controller.hasLoaded &&
                      !widget.controller.loading &&
                      widget.controller.error == null
                  ? widget.controller.trips
                  : null);
    final media = MediaQuery.of(context);
    // Material reserves 48 px for its handle above this content.
    final maxHeight = (media.size.height * .84 - 48).clamp(0.0, 720.0);
    return PopScope<TripImportSelection>(
      canPop: source == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && source != null) _changeSource();
      },
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          key: const Key('trip-import-picker-dialog'),
          constraints: BoxConstraints(maxWidth: 440, maxHeight: maxHeight),
          child: LayoutBuilder(
            builder: (_, bounds) {
              final step = source == null
                  ? _sourceStep(knownTrips, bounds.maxHeight)
                  : _itemStep(source, knownTrips, bounds.maxHeight);
              return TripImportSheetMotion(
                reviewing: source != null,
                child: step,
              );
            },
          ),
        ),
      ),
    );
  }
}
