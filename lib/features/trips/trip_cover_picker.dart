import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../travel_tools/travel_weather_service.dart';
import 'city_cover_service.dart';
import 'cover_destination_name.dart';
import 'journey_style.dart';
import 'trip_cover_data.dart';
import 'trip_create_form_widgets.dart';
import 'trip_models.dart';

class TripCoverPicker extends StatefulWidget {
  const TripCoverPicker({
    super.key,
    required this.place,
    required this.service,
    required this.selected,
    required this.enabled,
    required this.onChanged,
    required this.onPicking,
    this.destination = '',
    this.compact = false,
    this.creationLayout = false,
    this.onFindCity,
  });
  final WeatherPlace? place;
  final String destination;
  final CityCoverService service;
  final TripCoverData? selected;
  final bool enabled;
  final bool compact;
  final bool creationLayout;
  final ValueChanged<TripCoverData?> onChanged;
  final ValueChanged<bool> onPicking;
  final VoidCallback? onFindCity;

  @override
  State<TripCoverPicker> createState() => TripCoverPickerState();
}

typedef _CoverResult = ({TripCoverData? photo, bool findCity});
typedef _CityPhotos = ({List<TripCoverData> photos, bool failed});

class TripCoverPickerState extends State<TripCoverPicker> {
  late Future<_CityPhotos> _choices;
  bool _open = false;
  int _cityGeneration = 0;
  var _downloaded = <(Uri, String, String), TripCoverData>{};

  @override
  void didUpdateWidget(TripCoverPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.place?.id != widget.place?.id ||
        oldWidget.service != widget.service) {
      ++_cityGeneration;
      _downloaded = {};
      _choices = _load();
    }
  }

  Future<_CityPhotos> _load() async {
    final place = widget.place;
    final service = widget.service;
    final generation = _cityGeneration;
    final downloaded = _downloaded;
    final photos = <TripCoverData>[];
    var failed = false;
    final usedNames = <String>{};
    final usedImages = <Uri>{};
    bool current() => mounted && generation == _cityGeneration;
    Future<void> loadOptions(List<CityCoverChoice> options) async {
      for (
        var i = 0;
        i < options.length && photos.length < 3 && current();
        i += 3
      ) {
        final batch = await Future.wait(
          options
              .skip(i)
              .take(3)
              .where(
                (c) =>
                    !usedNames.contains(c.title) &&
                    !usedImages.contains(c.thumbnail),
              )
              .map((option) async {
                try {
                  final key = (option.thumbnail, option.credit, option.title);
                  final photo = downloaded[key] ?? await service.load(option);
                  return (option: option, photo: photo);
                } catch (_) {
                  failed = true;
                  return null;
                }
              }),
        );
        for (final loaded in batch.nonNulls) {
          if (photos.length == 3) break;
          if (usedNames.contains(loaded.option.title) ||
              usedImages.contains(loaded.option.thumbnail)) {
            continue;
          }
          usedNames.add(loaded.option.title);
          usedImages.add(loaded.option.thumbnail);
          downloaded[(
                loaded.option.thumbnail,
                loaded.option.credit,
                loaded.option.title,
              )] =
              loaded.photo;
          if (downloaded.length > 6) downloaded.remove(downloaded.keys.first);
          photos.add(loaded.photo);
        }
      }
    }

    if (place != null) {
      try {
        await loadOptions(await service.find(place));
      } catch (_) {
        failed = true;
      }
    }
    return (photos: photos, failed: failed);
  }

  @override
  void initState() {
    super.initState();
    _choices = _load();
  }

  Future<void> choose() async {
    if (_open || !widget.enabled) return;
    final place = widget.place;
    final service = widget.service;
    final generation = _cityGeneration;
    final selected = widget.selected;
    final destination = widget.destination;
    final choices = _choices;
    _open = true;
    if (widget.creationLayout) {
      FocusManager.instance.primaryFocus?.unfocus();
    } else {
      FocusScope.of(context).unfocus();
    }
    widget.onPicking(true);
    try {
      final navigator = Navigator.of(context);
      final parent = ModalRoute.of(context);
      final form = widget.creationLayout && parent is TripFormDialogRoute
          ? parent
          : null;
      final sheetKey = GlobalKey<_CoverSheetState>();
      final route = TripFormSheetRoute<_CoverResult>(
        capturedThemes: InheritedTheme.capture(
          from: context,
          to: navigator.context,
        ),
        backgroundColor: journeySheetColors(Theme.of(context).colorScheme)
            .surface,
        barrierLabel: MaterialLocalizations.of(context)
            .modalBarrierDismissLabel,
        fromCreateForm: form != null,
        reducedMotion: MediaQuery.disableAnimationsOf(context),
        canDismiss: () => sheetKey.currentState?._canDismiss() ?? true,
        builder: (_) => _CoverSheet(
          key: sheetKey,
          place: place,
          destination: destination,
          service: service,
          choices: choices,
          retry: () => mounted && generation == _cityGeneration
              ? _choices = _load()
              : choices,
          selected: selected,
          canFindCity: widget.onFindCity != null,
        ),
      );
      final result = await (form?.openSheet(route) ?? navigator.push(route));
      await route.completed;
      if (mounted && result != null && generation == _cityGeneration) {
        if (result.findCity) {
          widget.onFindCity?.call();
        } else {
          widget.onChanged(result.photo);
        }
      }
    } finally {
      _open = false;
      if (mounted) widget.onPicking(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final photo = widget.selected;
    final colors = Theme.of(context).colorScheme;
    if (widget.compact) {
      return TextButton.icon(
        key: const Key('choose-trip-cover'),
        onPressed: widget.enabled ? choose : null,
        style: TextButton.styleFrom(
          foregroundColor: Colors.white,
          backgroundColor: Colors.black45,
        ),
        icon: const Icon(Icons.photo_camera_outlined, size: 18),
        label: const Text('표지 변경'),
      );
    }
    if (widget.creationLayout) {
      return TripFormSwap(
        key: const Key('choose-trip-cover'),
        child: TripCreationOption(
          key: ValueKey(photo != null),
          leading: const SizedBox(
            width: 36,
            child: Icon(Icons.add_photo_alternate_outlined),
          ),
          title: photo == null ? '표지 고르기' : '여행 표지',
          subtitle: photo != null
              ? '선택한 사진 변경하기'
              : widget.onFindCity == null
              ? '내 사진 넣기'
              : '여행지 사진 또는 내 사진',
          onTap: widget.enabled ? choose : null,
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: colors.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: const Key('choose-trip-cover'),
          leading: SizedBox(
            width: 56,
            height: 48,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: photo == null
                  ? ColoredBox(
                      color: colors.primaryContainer,
                      child: Icon(
                        Icons.landscape_outlined,
                        color: colors.primary,
                      ),
                    )
                  : Image.memory(
                      photo.bytes,
                      fit: BoxFit.cover,
                      semanticLabel: '선택한 여행 표지',
                    ),
            ),
          ),
          title: Text(photo == null ? '표지 고르기' : '표지 변경'),
          subtitle: widget.place != null && photo == null
              ? FutureBuilder<_CityPhotos>(
                  future: _choices,
                  builder: (context, snapshot) {
                    final city = widget.place!.name;
                    final count = snapshot.data?.photos.length ?? 0;
                    return Text(
                      snapshot.connectionState != ConnectionState.done
                          ? '$city 관광지 사진 찾는 중…'
                          : count > 0
                          ? '$city 관광지 사진 $count장 보기'
                          : '기본 표지 · 여행지와 무관한 예시 사진',
                    );
                  },
                )
              : Text(
                  photo == null
                      ? (widget.onFindCity == null
                            ? '기본 표지'
                            : '여행지로 찾기 · 내 사진 넣기')
                      : photo.credit.isEmpty
                      ? '내 사진'
                      : photo.landmarkName ?? '현재 여행 표지',
                ),
          trailing: const Icon(Icons.chevron_right),
          onTap: widget.enabled ? choose : null,
        ),
      ),
    );
  }
}

class _CoverSheet extends StatefulWidget {
  const _CoverSheet({
    super.key,
    required this.place,
    required this.destination,
    required this.service,
    required this.choices,
    required this.retry,
    required this.selected,
    required this.canFindCity,
  });

  final WeatherPlace? place;
  final String destination;
  final CityCoverService service;
  final Future<_CityPhotos> choices;
  final Future<_CityPhotos> Function() retry;
  final bool canFindCity;
  final TripCoverData? selected;

  @override
  State<_CoverSheet> createState() => _CoverSheetState();
}

const _coverAspectRatio = 4 / 5;
const _coverRadius = 16.0;

class _CoverSheetState extends State<_CoverSheet> {
  late Future<_CityPhotos> _choices = widget.choices;
  final _gridBounds = GlobalKey();
  final _decodeFailures = <TripCoverData>{};
  TripCoverData? _selected;
  TripCoverData? _preview;
  Alignment _previewOrigin = Alignment.center;
  bool _picking = false;
  bool _galleryFailed = false;
  bool _finishing = false;

  bool _isCurrent(TripCoverData photo) =>
      identical(photo, widget.selected) ||
      (photo.credit.isNotEmpty && photo.credit == widget.selected?.credit);

  bool _canDismiss() {
    if (_picking || _finishing) return false;
    if (_preview == null) return true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _preview != null) setState(() => _preview = null);
    });
    return false;
  }

  void _finish(TripCoverData? photo, {bool findCity = false}) {
    if (_finishing || ModalRoute.of(context)?.isCurrent != true) return;
    _finishing = true;
    Navigator.pop(context, (photo: photo, findCity: findCity));
  }

  Future<void> _gallery() async {
    if (_picking || _finishing) return;
    setState(() {
      _picking = true;
      _galleryFailed = false;
    });
    try {
      final photo = await widget.service.pickGallery();
      if (mounted && photo != null) _finish(photo);
    } catch (_) {
      if (mounted) setState(() => _galleryFailed = true);
    } finally {
      if (mounted && !_finishing) setState(() => _picking = false);
    }
  }

  void _openPreview(TripCoverData photo, BuildContext tile) {
    final body = _gridBounds.currentContext?.findRenderObject() as RenderBox?;
    final card = tile.findRenderObject() as RenderBox?;
    final center = card == null || body == null
        ? null
        : card.localToGlobal(card.size.center(Offset.zero), ancestor: body);
    setState(() {
      _preview = photo;
      if (center != null && body!.size.width > 0 && body.size.height > 0) {
        _previewOrigin = Alignment(
          (2 * center.dx / body.size.width - 1).clamp(-1.0, 1.0),
          (2 * center.dy / body.size.height - 1).clamp(-1.0, 1.0),
        );
      }
    });
  }

  void _decodeFailed(TripCoverData photo) {
    if (!mounted || _decodeFailures.contains(photo)) return;
    setState(() {
      _decodeFailures.add(photo);
      if (identical(_selected, photo)) _selected = null;
    });
  }

  Widget _photos(
    AsyncSnapshot<_CityPhotos> snapshot,
    List<TripCoverData> photos,
    TripCoverData? selected,
    ColorScheme colors,
    Duration motion,
  ) {
    final data = snapshot.data;
    final loading =
        widget.place != null &&
        snapshot.connectionState != ConnectionState.done;
    final noRecommendations = data?.photos.isNotEmpty != true;
    final skeletons = loading ? math.max(0, 2 - photos.length) : 0;
    final count = photos.length + skeletons;
    final canChoose = !_picking && !_finishing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (count > 0)
          for (var index = 0; index < count; index += 2) ...[
            if (index > 0) const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var cell = index; cell < index + 2; cell++) ...[
                  if (cell != index) const SizedBox(width: 10),
                  Expanded(
                    child: cell >= count
                        ? const SizedBox.shrink()
                        : cell >= photos.length
                        ? AspectRatio(
                            key: ValueKey('cover-skeleton-$cell'),
                            aspectRatio: _coverAspectRatio,
                            child: _CoverPlaceholder(colors: colors),
                          )
                        : _CoverTile(
                            key: ValueKey(photos[cell]),
                            photo: photos[cell],
                            index: cell,
                            colors: colors,
                            duration: motion,
                            current: _isCurrent(photos[cell]),
                            selected: identical(selected, photos[cell]),
                            enabled:
                                canChoose &&
                                !_decodeFailures.contains(photos[cell]),
                            onSelect: () =>
                                setState(() => _selected = photos[cell]),
                            onPreview: (tile) =>
                                _openPreview(photos[cell], tile),
                            onDecodeFailed: () => _decodeFailed(photos[cell]),
                          ),
                  ),
                ],
              ],
            ),
          ],
        if (loading)
          Semantics(
            liveRegion: true,
            child: const Padding(
              padding: EdgeInsets.only(top: 7),
              child: Text('표지 사진 불러오는 중…'),
            ),
          )
        else if (widget.place != null &&
            (noRecommendations || data?.failed == true))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              children: [
                Text(
                  data?.failed != true
                      ? '이 여행지의 표지 사진이 아직 없어요.'
                      : noRecommendations
                      ? '여행지 사진을 불러오지 못했어요.'
                      : '일부 사진을 불러오지 못했어요.',
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
                if (noRecommendations)
                  Text(
                    '기본 표지에는 여행지와 무관한 예시 사진이 표시돼요.',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colors.onSurfaceVariant),
                  ),
                if (data?.failed == true)
                  TextButton(
                    onPressed: !canChoose
                        ? null
                        : () => setState(() {
                            _choices = widget.retry();
                          }),
                    child: const Text('다시 시도'),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<_CityPhotos>(future: _choices, builder: _buildSheet);

  Widget _buildSheet(
    BuildContext context,
    AsyncSnapshot<_CityPhotos> snapshot,
  ) {
    final theme = Theme.of(context);
    final colors = journeySheetColors(theme.colorScheme);
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    final preview = _preview;
    final canChoose = !_picking && !_finishing;
    final recommended = snapshot.data?.photos ?? const <TripCoverData>[];
    final saved = widget.selected;
    final photos = [
      if (saved != null && !recommended.any(_isCurrent)) saved,
      ...recommended,
    ];
    TripCoverData? visible(TripCoverData? draft) {
      if (draft == null) return null;
      for (final candidate in photos) {
        if (identical(candidate, draft) ||
            (_isCurrent(draft) && _isCurrent(candidate))) {
          return candidate;
        }
      }
      return null;
    }

    final selected = visible(_selected);
    final photo = preview == null ? selected : visible(preview);
    final actionEnabled =
        canChoose && photo != null && !_decodeFailures.contains(photo);
    final place = widget.place;
    final showLocation = place != null || widget.destination.trim().isNotEmpty;
    return PopScope(
      canPop: preview == null && !_picking,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _preview != null) setState(() => _preview = null);
      },
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 10),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final content = ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: constraints.maxHeight * .91,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        if (preview != null) ...[
                          IconButton(
                            tooltip: '표지 목록으로',
                            onPressed: canChoose
                                ? () => setState(() => _preview = null)
                                : null,
                            icon: const Icon(Icons.arrow_back, size: 21),
                            color: colors.onSurfaceVariant,
                            style: IconButton.styleFrom(
                              minimumSize: const Size.square(48),
                              visualDensity: VisualDensity.standard,
                            ),
                          ),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: Text(
                              preview == null ? '여행 표지 고르기' : '사진 미리보기',
                              style: tripFormTitleStyle(context),
                            ),
                          ),
                        ),
                        if (preview == null)
                          IconButton(
                            tooltip: '닫기',
                            onPressed: canChoose
                                ? () => Navigator.pop(context)
                                : null,
                            icon: const Icon(Icons.close),
                            color: colors.onSurfaceVariant,
                          ),
                      ],
                    ),
                    Flexible(
                      child: Stack(
                        key: _gridBounds,
                        fit: StackFit.loose,
                        children: [
                          ExcludeFocus(
                            excluding: preview != null,
                            child: ExcludeSemantics(
                              excluding: preview != null,
                              child: IgnorePointer(
                                ignoring: preview != null,
                                child: SingleChildScrollView(
                                  key: const Key('cover-grid-scroll'),
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      if (showLocation) ...[
                                        CoverDestinationName.forPicker(
                                          plan: TripPlan(
                                            destination: widget.destination,
                                            weatherPlace: place,
                                          ),
                                          color: colors.onSurface,
                                        ),
                                        if (place != null)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              top: 3,
                                            ),
                                            child: Text(
                                              '${place.name} 추천 표지',
                                              style: theme.textTheme.bodySmall
                                                  ?.copyWith(
                                                    color:
                                                        colors.onSurfaceVariant,
                                                  ),
                                            ),
                                          ),
                                        const SizedBox(height: 12),
                                      ],
                                      if (place == null && widget.canFindCity)
                                        TripCreationOption(
                                          leading: const Icon(
                                            Icons.place_outlined,
                                          ),
                                          title: '여행지 선택하고 관광지 사진 보기',
                                          subtitle: '여행지를 먼저 검색해요',
                                          onTap: canChoose
                                              ? () => _finish(
                                                  null,
                                                  findCity: true,
                                                )
                                              : null,
                                        ),
                                      _photos(
                                        snapshot,
                                        photos,
                                        selected,
                                        colors,
                                        motion,
                                      ),
                                      const SizedBox(height: 8),
                                      TripCreationOption(
                                        leading: const Icon(
                                          Icons.photo_library_outlined,
                                        ),
                                        title: '내 사진 넣기',
                                        subtitle: '앨범에서 원하는 사진 선택',
                                        onTap: canChoose ? _gallery : null,
                                      ),
                                      if (_galleryFailed)
                                        Text(
                                          '사진을 열지 못했어요. 다시 시도해주세요.',
                                          style: TextStyle(
                                            color: colors.onSurfaceVariant,
                                          ),
                                        ),
                                      ListTile(
                                        contentPadding: EdgeInsets.zero,
                                        minTileHeight: 52,
                                        visualDensity: VisualDensity.compact,
                                        horizontalTitleGap: 12,
                                        leading: const Icon(
                                          Icons.landscape_outlined,
                                          color: journeyCardInk,
                                          size: 22,
                                        ),
                                        title: Text(
                                          '기본 표지 사용',
                                          style: theme.textTheme.titleSmall
                                              ?.copyWith(color: journeyCardInk),
                                        ),
                                        trailing: const Icon(
                                          Icons.chevron_right,
                                          size: 20,
                                          color: journeyCardMutedInk,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),
                                        onTap: canChoose
                                            ? () => _finish(null)
                                            : null,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Positioned.fill(
                            child: AnimatedSwitcher(
                              duration: motion,
                              switchInCurve: Curves.easeOutCubic,
                              switchOutCurve: Curves.easeIn,
                              transitionBuilder: (child, animation) =>
                                  FadeTransition(
                                    opacity: animation,
                                    child: ScaleTransition(
                                      scale: Tween(
                                        begin: .86,
                                        end: 1.0,
                                      ).animate(animation),
                                      alignment: _previewOrigin,
                                      child: child,
                                    ),
                                  ),
                              layoutBuilder: (current, previous) => Stack(
                                fit: StackFit.expand,
                                children: [
                                  for (final outgoing in previous)
                                    IgnorePointer(
                                      child: ExcludeSemantics(child: outgoing),
                                    ),
                                  ?current,
                                ],
                              ),
                              child: preview == null
                                  ? null
                                  : _CoverPreview(
                                      key: ValueKey(preview),
                                      photo: preview,
                                      colors: colors,
                                      onDecodeFailed: () =>
                                          _decodeFailed(preview),
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 5),
                    TweenAnimationBuilder<Color?>(
                      duration: motion,
                      tween: ColorTween(
                        end: actionEnabled
                            ? colors.primary
                            : colors.secondaryContainer,
                      ),
                      curve: Curves.easeOutCubic,
                      child: Text(preview == null ? '선택한 표지 사용' : '이 사진 선택'),
                      builder: (_, background, label) => FilledButton(
                        key: const Key('cover-apply'),
                        style: FilledButton.styleFrom(
                          backgroundColor: background,
                          disabledBackgroundColor: background,
                          foregroundColor: colors.onPrimary,
                          disabledForegroundColor: colors.onSurfaceVariant,
                          minimumSize: const Size(0, 48),
                        ),
                        onPressed: actionEnabled
                            ? () {
                                if (preview == null) {
                                  _finish(photo);
                                } else {
                                  setState(() {
                                    _selected = photo;
                                    _preview = null;
                                  });
                                }
                              }
                            : null,
                        child: label,
                      ),
                    ),
                  ],
                ),
              ),
            );
            if (motion == Duration.zero) return content;
            return AnimatedSize(
              duration: motion,
              alignment: Alignment.bottomCenter,
              curve: Curves.easeOutCubic,
              child: content,
            );
          },
        ),
      ),
    );
  }
}

String _coverLabel(TripCoverData photo) =>
    photo.landmarkName ?? (photo.credit.isEmpty ? '내 사진' : '저장한 여행 표지');

class _CoverTile extends StatelessWidget {
  const _CoverTile({
    super.key,
    required this.photo,
    required this.index,
    required this.colors,
    required this.duration,
    required this.current,
    required this.selected,
    required this.enabled,
    required this.onSelect,
    required this.onPreview,
    required this.onDecodeFailed,
  });

  final TripCoverData photo;
  final int index;
  final ColorScheme colors;
  final Duration duration;
  final bool current;
  final bool selected;
  final bool enabled;
  final VoidCallback onSelect;
  final ValueChanged<BuildContext> onPreview;
  final VoidCallback onDecodeFailed;

  @override
  Widget build(BuildContext context) {
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 21;
    final name = _coverLabel(photo);
    return AspectRatio(
      key: ValueKey('cover-tile-$index'),
      aspectRatio: _coverAspectRatio,
      child: Material(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(_coverRadius),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _CoverPhoto(
              photo: photo,
              colors: colors,
              duration: duration,
              onDecodeFailed: onDecodeFailed,
            ),
            if (current)
              Align(
                alignment: Alignment.topLeft,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(6, 6, 27, 0),
                  child: _PhotoCaption(text: '현재 표지', colors: colors),
                ),
              ),
            if (photo.landmarkName != null && !largeText)
              Align(
                alignment: Alignment.bottomLeft,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(6, 0, 48, 7),
                  child: _PhotoCaption(text: name, colors: colors),
                ),
              ),
            if (selected || duration != Duration.zero)
              IgnorePointer(
                child: AnimatedContainer(
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(_coverRadius),
                    border: Border.all(
                      color: selected ? colors.primary : Colors.transparent,
                      width: 3,
                    ),
                  ),
                ),
              ),
            if (selected || duration != Duration.zero)
              Positioned(
                top: 7,
                right: 7,
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: selected ? 1 : 0,
                    duration: duration,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: colors.primary,
                        border: Border.all(color: colors.onPrimary, width: 1.5),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Icon(
                          Icons.check,
                          color: colors.onPrimary,
                          size: 15,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Semantics(
              button: true,
              enabled: enabled,
              selected: selected,
              label: current ? '$name, 현재 표지' : name,
              onTap: enabled ? onSelect : null,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  key: ValueKey('cover-select-$index'),
                  excludeFromSemantics: true,
                  onTap: enabled ? onSelect : null,
                ),
              ),
            ),
            if (enabled)
              Positioned(
                right: 0,
                bottom: 0,
                child: IconButton(
                  key: ValueKey('cover-preview-$index'),
                  tooltip: '$name 확대',
                  icon: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.primary.withValues(alpha: .89),
                      shape: BoxShape.circle,
                    ),
                    child: const Padding(
                      padding: EdgeInsets.all(7),
                      child: Icon(Icons.open_in_full, size: 15),
                    ),
                  ),
                  style: IconButton.styleFrom(
                    foregroundColor: Colors.white,
                    minimumSize: const Size.square(48),
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.standard,
                    tapTargetSize: MaterialTapTargetSize.padded,
                  ),
                  onPressed: () => onPreview(context),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PhotoCaption extends StatelessWidget {
  const _PhotoCaption({required this.text, required this.colors});
  final String text;
  final ColorScheme colors;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: .89),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Text(
          text,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: colors.onPrimary),
        ),
      ),
    ),
  );
}

class _CoverPhoto extends StatelessWidget {
  const _CoverPhoto({
    required this.photo,
    required this.colors,
    required this.duration,
    required this.onDecodeFailed,
  });

  final TripCoverData photo;
  final ColorScheme colors;
  final Duration duration;
  final VoidCallback onDecodeFailed;

  @override
  Widget build(BuildContext context) => Image.memory(
    photo.bytes,
    fit: BoxFit.cover,
    excludeFromSemantics: true,
    frameBuilder: (_, child, frame, synchronous) {
      if (synchronous || duration == Duration.zero && frame != null) {
        return child;
      }
      return Stack(
        fit: StackFit.expand,
        children: [
          _CoverPlaceholder(colors: colors),
          TweenAnimationBuilder<double>(
            duration: duration,
            tween: Tween(begin: 0, end: frame == null ? 0 : 1),
            builder: (_, opacity, child) =>
                Opacity(opacity: opacity, child: child),
            child: child,
          ),
        ],
      );
    },
    errorBuilder: (_, _, _) {
      WidgetsBinding.instance.addPostFrameCallback((_) => onDecodeFailed());
      return _CoverPlaceholder(colors: colors, failed: true);
    },
  );
}

class _CoverPlaceholder extends StatelessWidget {
  const _CoverPlaceholder({required this.colors, this.failed = false});
  final ColorScheme colors;
  final bool failed;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: colors.surfaceContainer,
      borderRadius: BorderRadius.circular(_coverRadius),
    ),
    child: Center(
      child: Icon(
        failed ? Icons.broken_image_outlined : Icons.image_outlined,
        color: colors.onSurfaceVariant,
        semanticLabel: failed ? '이 사진을 표시하지 못했어요' : null,
      ),
    ),
  );
}

class _CoverPreview extends StatelessWidget {
  const _CoverPreview({
    super.key,
    required this.photo,
    required this.colors,
    required this.onDecodeFailed,
  });

  final TripCoverData photo;
  final ColorScheme colors;
  final VoidCallback onDecodeFailed;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: colors.surface,
    child: LayoutBuilder(
      builder: (context, bounds) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          children: [
            Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: math.min(
                    320,
                    math.max(160, (bounds.maxHeight - 46) * _coverAspectRatio),
                  ),
                ),
                child: AspectRatio(
                  aspectRatio: _coverAspectRatio,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(_coverRadius),
                    child: _CoverPhoto(
                      photo: photo,
                      colors: colors,
                      duration: Duration.zero,
                      onDecodeFailed: onDecodeFailed,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Center(
              child: Text(_coverLabel(photo), textAlign: TextAlign.center),
            ),
            if (photo.credit.isNotEmpty)
              TextButton(
                onPressed: () => showCoverCredit(context, photo.credit),
                child: const Text('사진 출처'),
              ),
          ],
        ),
      ),
    ),
  );
}

Future<void> showCoverCredit(BuildContext context, String credit) =>
    showDialog<void>(
      context: context,
      useRootNavigator: false,
      builder: (dialog) => AlertDialog(
        title: const Text('표지 사진 출처'),
        content: SingleChildScrollView(child: SelectableText(credit)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('닫기'),
          ),
        ],
      ),
    );
