import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../widgets/travel_stamp.dart';
import '../storage/storage_failure.dart';
import '../travel_tools/travel_weather_service.dart';
import 'trip_controller.dart';
import 'trip_import_models.dart';
import 'trip_import_picker.dart';
import 'trip_models.dart';
import 'city_cover_service.dart';
import 'trip_cover_data.dart';
import 'trip_cover_widgets.dart';
import 'trip_cover_picker.dart';
import 'trip_create_form_widgets.dart';
import 'journey_style.dart';
import 'trip_plan_fields.dart';
import 'trip_repository.dart';

class TripCreateDialog extends StatefulWidget {
  const TripCreateDialog({
    super.key,
    required this.controller,
    required this.onResumeStorage,
    this.initialImportSelection,
    this.editTrip,
    this.onEditSave,
    this.weatherService,
    this.coverService = const CityCoverService(),
    this.onDestinationConfirmed,
    this.isSessionCurrent,
  });

  final TripController controller;
  final Future<void> Function() onResumeStorage;
  final TripImportSelection? initialImportSelection;
  final Trip? editTrip;
  final Future<Trip> Function(String name, TripPlan plan)? onEditSave;
  final TravelWeatherService? weatherService;
  final CityCoverService coverService;
  final ValueChanged<WeatherPlace>? onDestinationConfirmed;
  final bool Function()? isSessionCurrent;

  @override
  State<TripCreateDialog> createState() => _TripCreateDialogState();
}

class _TripCreateDialogState extends State<TripCreateDialog> {
  final _form = GlobalKey<FormState>();
  final _destination = TextEditingController();
  Timer? _searchTimer;
  int _searchGeneration = 0;
  final _coverPicker = GlobalKey<TripCoverPickerState>();
  final _destinationFocus = FocusNode();
  bool _openCoverAfterCity = false;
  bool _coverChanged = false;
  bool _coverReadFailed = false;
  TripCoverData? _originalCover;
  final _name = TextEditingController();
  TripPlan _plan = const TripPlan();
  WeatherPlace? _place;
  WeatherPlace? _restoredOriginalPlace;
  bool _weatherDisconnected = false;
  List<WeatherPlace> _places = const [];
  String? _destinationIssue;
  bool _locating = false;
  TripCoverData? _cover;
  bool _pickingCover = false;
  bool _skipDestination = false;
  TripImportSelection? _selection;
  TripImportRequest? _request;
  Trip? _savedTrip;
  ModalRoute<dynamic>? _route;
  bool _busy = false;
  bool _stale = false;
  bool _storageFailed = false;
  bool _unknownImport = false;
  bool _canRetryRequest = false;
  bool _unknownEmpty = false;
  bool _listChecked = false;
  bool _duplicateAcknowledged = false;
  bool _deleted = false;
  List<String>? _savedEntries;
  String? _error;
  int _operation = 0;

  bool get _sessionCurrent =>
      mounted &&
      widget.controller.active &&
      widget.isSessionCurrent?.call() != false;
  bool get _current => _active && _route?.isCurrent != false;
  bool get _active => _sessionCurrent && _route?.isActive != false;
  bool get _inputLocked =>
      _busy ||
      _pickingCover ||
      _unknownImport ||
      _deleted ||
      _savedTrip != null;

  @override
  void initState() {
    super.initState();
    _selection = widget.initialImportSelection;
    if (widget.editTrip case final trip?) {
      _name.text = trip.name;
      _plan = trip.plan;
      _destination.text = trip.plan.destination;
      _skipDestination = true;
      if (trip.coverCredit != null) _loadOriginal(trip);
      _place = trip.plan.weatherPlace;
      _weatherDisconnected = trip.plan.weatherDisconnected;
      if (_place == null &&
          !_weatherDisconnected &&
          trip.plan.destination.contains(',')) {
        _restoreConfirmedCity(trip.plan.destination);
      }
    }
  }

  Future<void> _restoreConfirmedCity(String label) async {
    final generation = _searchGeneration;
    final service = widget.weatherService;
    if (service == null) return;
    try {
      final places = await service.findPlaces(label);
      if (!_active ||
          _pickingCover ||
          _busy ||
          generation != _searchGeneration) {
        return;
      }
      final matches = places.where((place) => place.label == label);
      if (matches.length == 1) {
        setState(() {
          _restoredOriginalPlace = _place = matches.single;
        });
      }
    } catch (_) {
      // The saved text and cover stay available offline.
    }
  }

  Future<void> _loadOriginal(Trip trip) async {
    final pending = widget.controller.loadCover(trip.id);
    if (pending == null) return;
    try {
      final photo = await pending;
      if (!_active) return;
      setState(() {
        _originalCover = photo;
        if (_coverChanged) {
          _coverChanged = !_isOriginalCover(_cover, trip);
        } else {
          _cover = photo;
        }
        _coverReadFailed = photo == null;
      });
    } catch (_) {
      if (_active) setState(() => _coverReadFailed = true);
    }
  }

  bool _isOriginalCover(TripCoverData? draft, Trip trip) {
    if (draft == null) return trip.coverCredit == null;
    final original = _originalCover;
    return original != null &&
        original.credit == draft.credit &&
        listEquals(original.bytes, draft.bytes);
  }

  TripPlan get _draftPlan => TripPlan(
    destination: _plan.destination,
    startDate: _plan.startDate,
    endDate: _plan.endDate,
    weatherPlace: _place,
    weatherDisconnected:
        _place == null &&
        _weatherDisconnected &&
        _plan.destination.trim().isNotEmpty,
    newCover: widget.editTrip == null || _coverChanged ? _cover : null,
    removeCover: widget.editTrip != null && _coverChanged && _cover == null,
  );

  bool get _hasEditChanges {
    final trip = widget.editTrip!;
    final saved = trip.plan;
    final restored = _restoredOriginalPlace;
    final baseline = restored == null
        ? saved
        : TripPlan(
            destination: saved.destination,
            weatherPlace: restored,
            startDate: saved.startDate,
            endDate: saved.endDate,
          );
    return _name.text.trim() != trip.name.trim() ||
        _draftPlan != baseline ||
        _coverChanged;
  }

  Future<void> _leaveEdit() async {
    if (!_current || _inputLocked) return;
    final navigator = Navigator.of(context);
    if (_hasEditChanges) {
      final colors = journeySheetColors(Theme.of(context).colorScheme);
      final discard = await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (dialog) => AlertDialog(
          backgroundColor: colors.surface,
          title: const Text('변경사항을 버릴까요?'),
          content: const Text('저장하지 않은 여행 정보가 사라져요.'),
          actions: [
            TextButton(
              style: TextButton.styleFrom(foregroundColor: colors.onSurface),
              onPressed: () => Navigator.of(dialog).pop(false),
              child: const Text('계속 수정'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colors.primary,
                foregroundColor: colors.onPrimary,
              ),
              onPressed: () => Navigator.of(dialog).pop(true),
              child: const Text('나가기'),
            ),
          ],
        ),
      );
      if (discard != true || !_current || _inputLocked) return;
    }
    navigator.pop();
  }

  void _findCityForCover() {
    if (!_current) return;
    setState(() {
      _openCoverAfterCity = true;
      _scheduleSearch(_destination.text.trim());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_current) return;
      _destinationFocus.requestFocus();
      _destination.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _destination.text.length,
      );
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route ??= ModalRoute.of(context);
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _destinationFocus.dispose();
    _destination.dispose();
    _name.dispose();
    super.dispose();
  }

  String _newRequestId() {
    final random = Random.secure();
    return List.generate(
      24,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  Future<void> _pick({bool refresh = false}) async {
    if (!_current || _inputLocked || _unknownEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final generation = ++_operation;
    final selection = await showTripImportSheet(
      context,
      builder: (_) => TripImportPicker(
        controller: widget.controller,
        initialSelection: _selection,
        refreshOnOpen: refresh,
        isSessionCurrent: () => _active,
        onResumeStorage: widget.onResumeStorage,
      ),
    );
    if (!_active || generation != _operation || selection == null) return;
    setState(() {
      _selection = selection;
      _request = null;
      _stale = false;
      _error = null;
    });
  }

  void _applyReceipt(TripImportReceipt receipt) {
    if (!_active) return;
    if (receipt.isDeleted) {
      setState(() {
        _deleted = true;
        _unknownImport = false;
        _error = '이 요청으로 만든 여행은 이미 삭제되었어요. 여행 목록에서 다시 시작해주세요.';
      });
    } else {
      _receiveTrip(receipt.trip!);
    }
  }

  void _receiveTrip(Trip trip) {
    if (!_active) return;
    setState(() {
      _savedTrip = trip;
      _unknownImport = false;
      _unknownEmpty = false;
      _canRetryRequest = false;
      _error = null;
    });
    if (_current) _openSavedTrip();
  }

  void _openSavedTrip() {
    if (!_current || _savedTrip == null) return;
    if (_place case final place?) widget.onDestinationConfirmed?.call(place);
    Navigator.of(context).pop<Trip>(_savedTrip!);
  }

  void _failed(Object failure, {required bool importing}) {
    final storage = failure is RegistrationException
        ? null
        : StorageFailure.classify(failure, write: true);
    setState(() {
      _error = failure is RegistrationException
          ? failure.message
          : failure is TripAccessException
          ? '현재 계정의 여행을 확인하지 못했어요.'
          : storage!.message;
      _storageFailed = storage != null;
      if (failure is TripImportStaleException) {
        _stale = true;
        _request = null;
      }
      final uncertain =
          storage?.resultUncertain == true ||
          storage?.cause == StorageFailureCause.resultUnknown;
      if (importing) {
        _unknownImport = uncertain;
        _canRetryRequest = false;
      } else if (uncertain && widget.editTrip == null) {
        _unknownEmpty = true;
        _listChecked = false;
        _duplicateAcknowledged = false;
        _savedEntries = null;
      }
    });
  }

  bool get _needsDestinationChoice =>
      widget.weatherService != null &&
      _plan.destination.trim().isNotEmpty &&
      _place == null &&
      !_skipDestination;

  void _scheduleSearch(String destination) {
    _searchTimer?.cancel();
    final generation = ++_searchGeneration;
    _place = null;
    _places = const [];
    _skipDestination = false;
    _destinationIssue = null;
    if (_coverChanged && _cover?.credit.isNotEmpty == true) {
      _cover = _originalCover;
      _coverChanged = false;
    }
    final original = widget.editTrip?.plan;
    if (original != null &&
        !_openCoverAfterCity &&
        destination == original.destination.trim()) {
      _place = original.weatherPlace ?? _restoredOriginalPlace;
      _weatherDisconnected = original.weatherDisconnected;
      _skipDestination = true;
      _locating = false;
      return;
    }
    final service = widget.weatherService;
    _locating = service != null && destination.characters.length >= 2;
    if (!_locating || service == null) return;
    _searchTimer = Timer(const Duration(milliseconds: 350), () async {
      if (!_active || generation != _searchGeneration) return;
      try {
        final places = await service.findPlaces(destination);
        if (!_active || generation != _searchGeneration) return;
        final exact = resolveWeatherPlace(
          destination,
          places,
          preferExact: true,
        );
        if (_openCoverAfterCity &&
            exact != null &&
            destination == exact.label &&
            _current) {
          _selectDestination(exact);
          return;
        }
        setState(() {
          _places = [?exact, ...places.where((p) => p.id != exact?.id)];
          _destinationIssue = places.isEmpty ? '검색 결과가 없어요.' : null;
          _locating = false;
        });
      } catch (_) {
        if (!_active || generation != _searchGeneration) return;
        setState(() {
          _destinationIssue = '여행지를 검색하지 못했어요.';
          _locating = false;
        });
      }
    });
  }

  void _selectDestination(WeatherPlace? place) {
    FocusScope.of(context).unfocus();
    _searchTimer?.cancel();
    ++_searchGeneration;
    setState(() {
      _place = place;
      _skipDestination = place == null;
      _weatherDisconnected = place == null;
      _locating = false;
      _places = const [];
      _destinationIssue = null;
      _request = null;
      if (place != null) {
        final label = place.label;
        _destination.value = TextEditingValue(
          text: label,
          selection: TextSelection.collapsed(offset: label.length),
        );
        _plan = TripPlan(
          destination: label,
          startDate: _plan.startDate,
          endDate: _plan.endDate,
        );
      }
    });
    // Only a user's city selection opens the optional cover sheet. Restoring an
    // existing city on entry leaves the edit form in place.
    _openCoverAfterCity = false;
    if (place != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_current || _place?.id != place.id) return;
        final picker = _coverPicker.currentContext;
        if (picker != null) {
          Scrollable.ensureVisible(
            picker,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          );
        }
        _coverPicker.currentState?.choose();
      });
    }
  }

  Future<void> _save() async {
    if (!_current ||
        _busy ||
        _pickingCover ||
        _deleted ||
        _stale ||
        _savedTrip != null) {
      return;
    }
    if (_unknownImport && !_canRetryRequest) return;
    if (_unknownEmpty && (!_listChecked || !_duplicateAcknowledged)) return;
    if (_needsDestinationChoice) return;
    final plan = _draftPlan;
    if (widget.editTrip != null && (!_hasEditChanges || !plan.isValid)) return;
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final generation = ++_operation;
    final selection = _selection;
    final importing = selection != null;
    setState(() {
      _busy = true;
      _error = null;
      _canRetryRequest = false;
    });
    try {
      if (selection != null) {
        _request ??= TripImportRequest(
          ownerId: widget.controller.ownerId,
          requestId: _newRequestId(),
          name: _name.text.trim(),
          plan: plan,
          sourceTripId: selection.source.trip.id,
          selectedItems: selection.selectedItems,
        );
      }
      if (_storageFailed) {
        await widget.onResumeStorage();
        if (!_active || generation != _operation) return;
      }
      if (widget.editTrip case final trip?) {
        final updated =
            await (widget.onEditSave?.call(_name.text, plan) ??
                widget.controller.renameTrip(trip.id, _name.text, plan: plan));
        if (_active && generation == _operation) _receiveTrip(updated);
      } else if (importing) {
        final receipt = await widget.controller.createTripFromImport(
          _request!,
          isCurrent: () => _active && generation == _operation,
        );
        if (!_active || generation != _operation) return;
        _applyReceipt(receipt);
      } else {
        final trip = await widget.controller.createTrip(
          _name.text.trim(),
          plan: plan,
        );
        if (!_active || generation != _operation) return;
        _receiveTrip(trip);
      }
    } catch (failure) {
      if (_active && generation == _operation) {
        _failed(failure, importing: importing);
      }
    } finally {
      if (_active && generation == _operation) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _checkImport() async {
    if (!_current || _busy || !_unknownImport || _request == null) return;
    final generation = ++_operation;
    setState(() {
      _busy = true;
      _canRetryRequest = false;
      _error = null;
    });
    try {
      if (_storageFailed) {
        await widget.onResumeStorage();
        if (!_active || generation != _operation) return;
      }
      final receipt = await widget.controller.findTripImport(
        _request!,
        isCurrent: () => _active && generation == _operation,
      );
      if (!_active || generation != _operation) return;
      if (receipt == null) {
        setState(() {
          _canRetryRequest = true;
          _storageFailed = false;
          _error = '저장 결과가 없음을 확인했어요. 같은 입력으로 다시 저장할 수 있어요.';
        });
      } else {
        _applyReceipt(receipt);
      }
    } catch (failure) {
      if (_active && generation == _operation) {
        setState(() {
          _storageFailed = failure is! RegistrationException;
          _error = failure is RegistrationException
              ? failure.message
              : StorageFailure.classify(failure).message;
        });
      }
    } finally {
      if (_active && generation == _operation) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _checkEmptyList() async {
    if (!_current || _busy) return;
    final generation = ++_operation;
    setState(() => _busy = true);
    try {
      if (_storageFailed) {
        await widget.onResumeStorage();
        if (!_active || generation != _operation) return;
      }
      final entries = await widget.controller.listRegistrationEntries();
      if (!_active || generation != _operation) return;
      setState(() {
        _savedEntries = entries;
        _listChecked = true;
        _storageFailed = false;
        _error = null;
      });
    } catch (failure) {
      if (_active && generation == _operation) {
        setState(() => _error = StorageFailure.classify(failure).message);
      }
    } finally {
      if (_active && generation == _operation) {
        setState(() => _busy = false);
      }
    }
  }

  Widget? _destinationStatus() {
    if (!_needsDestinationChoice) return null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_places.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _locating
                    ? '여행지 검색 중…'
                    : _destinationIssue ?? '나라 또는 도시 이름을 두 글자 이상 입력해주세요.',
              ),
            ),
          ),
        if (_places.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Material(
              key: const Key('destination-results'),
              color: Theme.of(context).colorScheme.surface,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final place in _places) ...[
                    if (place != _places.first) const Divider(height: 1),
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                      ),
                      key: ValueKey('destination-option-${place.id}'),
                      trailing: const Icon(Icons.chevron_right, size: 18),
                      title: Text(place.name),
                      subtitle: Text(
                        place.isCountry
                            ? '국가'
                            : [
                                if (place.region.isNotEmpty &&
                                    place.region != place.name)
                                  place.region,
                                if (place.country.isNotEmpty) place.country,
                              ].join(' · '),
                      ),
                      onTap: _inputLocked
                          ? null
                          : () => _selectDestination(place),
                    ),
                  ],
                ],
              ),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: _inputLocked ? null : () => _selectDestination(null),
            child: const Text('날씨 연결 없이 입력한 이름 사용'),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: widget.editTrip == null
        ? travelFormTheme(context)
        : _editTheme(context),
    child: Builder(builder: _buildForm),
  );

  ThemeData _editTheme(BuildContext context) {
    final theme = Theme.of(context);
    const ink = Color(0xff252c30);
    return theme.copyWith(
      colorScheme: theme.colorScheme.copyWith(primary: ink, onSurface: ink),
      inputDecorationTheme: theme.inputDecorationTheme.copyWith(
        errorMaxLines: 6,
      ),
    );
  }

  Widget _buildForm(BuildContext context) {
    final selection = _selection;
    final trip = widget.editTrip;
    final editing = trip != null;
    final paper = journeySheetColors(Theme.of(context).colorScheme);
    final creationAction = FilledButton.styleFrom(
      backgroundColor: paper.primary,
      foregroundColor: paper.onPrimary,
      disabledBackgroundColor: paper.surfaceContainer,
      disabledForegroundColor: paper.onSurfaceVariant,
    );
    void closeCreation() {
      if (_current && !_busy && !_pickingCover) Navigator.of(context).pop();
    }

    final saveEnabled =
        !_busy &&
        !_pickingCover &&
        !_deleted &&
        _savedTrip == null &&
        !_stale &&
        !_needsDestinationChoice &&
        _name.text.trim().isNotEmpty &&
        (!editing || (_hasEditChanges && _draftPlan.isValid)) &&
        (!_unknownImport || _canRetryRequest) &&
        (!_unknownEmpty || (_listChecked && _duplicateAcknowledged));
    final coverPicker = TripCoverPicker(
      key: _coverPicker,
      compact: editing,
      creationLayout: !editing,
      place: _place,
      destination: _destination.text,
      service: widget.coverService,
      selected: _cover,
      onFindCity: widget.weatherService == null ? null : _findCityForCover,
      enabled: !_inputLocked && !_unknownEmpty,
      onPicking: (value) {
        if (_active) {
          setState(() => _pickingCover = value);
        }
      },
      onChanged: (value) {
        if (_active) {
          setState(() {
            _coverChanged = trip == null || !_isOriginalCover(value, trip);
            _cover = value;
            _request = null;
          });
        }
      },
    );
    final nameField = TextFormField(
      key: const Key('trip-name'),
      controller: _name,
      enabled: !_inputLocked,
      decoration: const InputDecoration(hintText: '예: 서울 주말 여행'),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      textInputAction: TextInputAction.done,
      onFieldSubmitted: (_) => _save(),
      onChanged: (_) => setState(() => _request = null),
      validator: (value) => value!.trim().isEmpty ? '여행 이름을 입력해주세요.' : null,
    );
    final fields = Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TripCreationField(label: '여행 이름', isRequired: true, child: nameField),
          if (widget.controller.canPlanTrips)
            TripPlanFields(
              plan: _plan,
              editing: editing,
              creationLayout: true,
              confirmedCountry: _place?.country,
              enabled: !_inputLocked,
              destinationController: _destination,
              destinationFocus: _destinationFocus,
              destinationConfirmed: _place != null,
              destinationStatus: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ?_destinationStatus(),
                  if (_coverReadFailed && !_coverChanged)
                    const Text(
                      '기존 표지 미리보기를 열지 못했어요. 새 표지를 선택하거나 그대로 저장할 수 있어요.',
                    ),
                ],
              ),
              onChanged: (update) => setState(() {
                final updated = update(_plan);
                if (updated.destination.trim() != _plan.destination.trim()) {
                  _scheduleSearch(updated.destination.trim());
                }
                _plan = updated;
                _request = null;
              }),
            ),
          if (!editing && widget.controller.canPlanTrips) ...[
            const SizedBox(height: 10),
            coverPicker,
          ],
          SizedBox(height: editing ? 12 : 4),
          if (widget.editTrip == null &&
              widget.controller.canImportTrips &&
              !_unknownEmpty &&
              (selection != null ||
                  !widget.controller.hasLoaded ||
                  widget.controller.loading ||
                  widget.controller.error != null ||
                  widget.controller.trips.isNotEmpty))
            TripFormSwap(
              child: selection == null
                  ? TripCreationOption(
                      key: const Key('trip-import-open'),
                      leading: const SizedBox(
                        width: 36,
                        child: Icon(Icons.playlist_add),
                      ),
                      title: '이전 여행에서 가져오기',
                      subtitle: '기존 준비물 목록 재사용',
                      onTap: _inputLocked ? null : _pick,
                    )
                  : Column(
                      key: ValueKey((
                        selection.source.trip.id,
                        selection.selectedItems.length,
                      )),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TripCreationOption(
                          leading: const SizedBox(
                            width: 36,
                            child: Icon(Icons.playlist_add_check),
                          ),
                          title:
                              '원본: ${selection.source.trip.name}${tripSourceNeedsNumber(selection.source.trip, widget.controller.hasLoaded && !widget.controller.loading && widget.controller.error == null ? widget.controller.trips : null) ? ' · 여행 #${selection.source.trip.id}' : ''}',
                          subtitle:
                              '가져올 준비물 ${selection.selectedItems.length}개',
                          showArrow: false,
                        ),
                        Text(
                          '완료 체크와 중요 별표는 새로 시작해요.',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: journeyCardMutedInk),
                        ),
                        Wrap(
                          spacing: 8,
                          children: [
                            TextButton(
                              key: const Key('trip-import-edit-selection'),
                              onPressed: _inputLocked ? null : _pick,
                              style: TextButton.styleFrom(
                                foregroundColor: paper.primary,
                              ),
                              child: const Text('선택 수정'),
                            ),
                            TextButton(
                              key: const Key('trip-import-clear-selection'),
                              style: TextButton.styleFrom(
                                foregroundColor: paper.onSurfaceVariant,
                              ),
                              onPressed: _inputLocked
                                  ? null
                                  : () => setState(() {
                                      _selection = null;
                                      _request = null;
                                      _stale = false;
                                      _error = null;
                                    }),
                              child: const Text('가져오기 해제'),
                            ),
                          ],
                        ),
                      ],
                    ),
            ),
          if (_busy)
            LinearProgressIndicator(
              color: editing ? null : paper.primary,
              backgroundColor: editing ? null : paper.surfaceContainer,
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ),
          if (_stale)
            TextButton(
              key: const Key('trip-import-refresh-selection'),
              onPressed: _inputLocked ? null : () => _pick(refresh: true),
              child: const Text('다시 불러오기'),
            ),
          if (_unknownImport && !_deleted) ...[
            const Text('저장됐을 수 있어요. 입력을 유지한 채 같은 요청의 결과를 먼저 확인해주세요.'),
            TextButton(
              key: const Key('trip-import-check-result'),
              onPressed: _busy ? null : _checkImport,
              child: const Text('저장 결과 확인'),
            ),
          ],
          if (_unknownEmpty) ...[
            const Text('저장됐을 수 있어요. 목록에서 확인한 뒤, 필요한 경우 새로 등록해주세요.'),
            TextButton(
              key: const Key('registration-check-list'),
              onPressed: _busy ? null : _checkEmptyList,
              child: const Text('목록 확인'),
            ),
            if (_savedEntries != null) ...[
              const Text('현재 저장 목록 · 같은 이름도 별도 등록일 수 있어요.'),
              if (_savedEntries!.isEmpty) const Text('조회한 목록에 항목이 없어요.'),
              for (final entry in _savedEntries!) Text('• $entry'),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() => _savedEntries = null),
                child: const Text('입력으로 돌아가기'),
              ),
            ],
            if (_listChecked)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _duplicateAcknowledged,
                onChanged: _busy
                    ? null
                    : (value) =>
                          setState(() => _duplicateAcknowledged = value!),
                title: const Text('새 요청으로 등록하며 중복될 수 있음을 확인했어요'),
              ),
          ],
          const SizedBox(height: 16),
          if (_savedTrip != null) ...[
            const Text('여행을 저장했어요. 같은 여행을 이어서 열 수 있어요.'),
            FilledButton(
              key: const Key('trip-create-open-saved'),
              onPressed: _busy ? null : _openSavedTrip,
              style: editing ? null : creationAction,
              child: const Text('저장한 여행 열기'),
            ),
            TextButton(
              onPressed: _busy
                  ? null
                  : () {
                      if (_current) Navigator.of(context).pop();
                    },
              child: const Text('여행 목록으로'),
            ),
          ] else if (_deleted)
            FilledButton(
              onPressed: () {
                if (_current) Navigator.of(context).pop();
              },
              style: editing ? null : creationAction,
              child: const Text('여행 목록으로'),
            )
          else if (!editing)
            TweenAnimationBuilder<Color?>(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              tween: ColorTween(
                end: saveEnabled ? paper.primary : paper.secondaryContainer,
              ),
              child: Text(
                _busy
                    ? '저장 중…'
                    : _canRetryRequest
                    ? '같은 요청으로 다시 저장'
                    : _unknownEmpty
                    ? '새로 등록'
                    : '여행 만들기',
              ),
              builder: (_, background, child) => FilledButton(
                key: const Key('trip-create-save'),
                onPressed: saveEnabled ? _save : null,
                style: creationAction.copyWith(
                  backgroundColor: WidgetStatePropertyAll(background!),
                ),
                child: child,
              ),
            ),
        ],
      ),
    );
    if (trip == null) {
      return PopScope(
        canPop: !_busy && !_pickingCover,
        child: Dialog(
          backgroundColor: paper.surface,
          surfaceTintColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 24,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            const title = '새 여행 만들기';
                            final style = tripFormTitleStyle(context);
                            final measurement = TextPainter(
                              text: TextSpan(text: title, style: style),
                              textDirection: Directionality.of(context),
                              textScaler: MediaQuery.textScalerOf(context),
                              maxLines: 1,
                            )..layout(maxWidth: constraints.maxWidth);
                            final wrap = measurement.didExceedMaxLines;
                            measurement.dispose();
                            return Semantics(
                              header: true,
                              child: Text(
                                wrap ? '새 여행\n만들기' : title,
                                semanticsLabel: title,
                                style: style,
                              ),
                            );
                          },
                        ),
                      ),
                      IconButton(
                        key: const Key('trip-create-close'),
                        tooltip: '새 여행 창 닫기',
                        color: paper.onSurfaceVariant,
                        onPressed: _busy || _pickingCover
                            ? null
                            : closeCreation,
                        icon: const Icon(Icons.close, size: 21),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    key: const Key('trip-create-scroll'),
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                    child: fields,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final mq = MediaQuery.of(context);
    final caption = _place?.name ?? _plan.destination.trim();
    final keyboard = mq.viewInsets.bottom > 0;
    final compact =
        mq.size.width < 360 ||
        mq.size.height < 680 ||
        mq.textScaler.scale(16) > 22;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final header = Stack(
      children: [
        Positioned.fill(
          child: _TripEditArtwork(tripId: trip.id, cover: _cover),
        ),
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x6b151b20),
                  Color(0x00151b20),
                  Color(0xee20262b),
                ],
                stops: [0, .42, 1],
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(16, mq.padding.top + 6, 16, 27),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconButton.filled(
                    tooltip: '취소',
                    onPressed: _inputLocked ? null : _leaveEdit,
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.black45,
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.arrow_back_ios_new, size: 19),
                  ),
                  Expanded(
                    child: Text(
                      '여행 정보 수정',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 48),
                ],
              ),
              SizedBox(
                height: keyboard
                    ? 8
                    : compact
                    ? (mq.size.height * .11).clamp(32.0, 104.0)
                    : (mq.size.height * .17).clamp(50.0, 164.0),
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      caption,
                      key: const Key('trip-edit-destination-caption'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  if (widget.controller.canPlanTrips) coverPicker,
                ],
              ),
            ],
          ),
        ),
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: Container(
            height: 14,
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
          ),
        ),
      ],
    );
    return PopScope<Trip>(
      canPop: !_inputLocked && !_hasEditChanges,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_leaveEdit());
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          top: false,
          bottom: false,
          child: SingleChildScrollView(
            key: const Key('trip-create-scroll'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
                  child: fields,
                ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: _savedTrip != null
            ? null
            : Padding(
                padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
                child: SafeArea(
                  top: false,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: paper.surface,
                      border: Border(
                        top: BorderSide(color: paper.outlineVariant),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                      child: TweenAnimationBuilder<Color?>(
                        duration: reducedMotion
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        curve: Curves.easeOutCubic,
                        tween: ColorTween(
                          end: saveEnabled
                              ? paper.primary
                              : paper.secondaryContainer,
                        ),
                        child: Text(_busy ? '저장 중…' : '변경사항 저장'),
                        builder: (_, background, label) => FilledButton.icon(
                          key: const Key('trip-create-save'),
                          onPressed: saveEnabled ? _save : null,
                          style: creationAction.copyWith(
                            minimumSize: const WidgetStatePropertyAll(
                              Size.fromHeight(48),
                            ),
                            backgroundColor: WidgetStatePropertyAll(
                              background!,
                            ),
                          ),
                          icon: const Icon(Icons.check),
                          label: label!,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

class _TripEditArtwork extends StatefulWidget {
  const _TripEditArtwork({required this.tripId, required this.cover});

  final int tripId;
  final TripCoverData? cover;

  @override
  State<_TripEditArtwork> createState() => _TripEditArtworkState();
}

class _TripEditArtworkState extends State<_TripEditArtwork> {
  MemoryImage? _visible;
  int _decode = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _prepareCover();
  }

  @override
  void didUpdateWidget(_TripEditArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cover != widget.cover) _prepareCover();
  }

  void _prepareCover() {
    final request = ++_decode;
    final cover = widget.cover;
    if (cover == null) {
      _visible = null;
      return;
    }
    final provider = MemoryImage(cover.bytes);
    if (provider == _visible) return;
    var failed = false;
    unawaited(
      precacheImage(provider, context, onError: (_, _) => failed = true).then((
        _,
      ) {
        if (mounted && request == _decode && !failed) {
          setState(() => _visible = provider);
        }
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cover = _visible;
    final artwork = cover == null
        ? TripCoverArtwork(tripId: widget.tripId)
        : Image(
            key: ValueKey(cover),
            image: cover,
            fit: BoxFit.cover,
            excludeFromSemantics: true,
          );
    if (MediaQuery.disableAnimationsOf(context)) return artwork;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 260),
      switchInCurve: Curves.easeOutCubic,
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [...previous, ?current]),
      transitionBuilder: (child, animation) => AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (_, child) => Opacity(
          opacity: animation.status == AnimationStatus.reverse
              ? 1
              : animation.value,
          child: child,
        ),
      ),
      child: artwork,
    );
  }
}
