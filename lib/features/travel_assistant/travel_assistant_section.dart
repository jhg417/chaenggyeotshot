import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../travel_tools/travel_weather_card.dart' show TravelWeatherBrief;
import 'assistant_header.dart';
import 'assistant_keyboard.dart';
import 'assistant_send_options.dart';
import 'assistant_widgets.dart';
import '../analysis/analysis_models.dart';
import '../trips/journey_style.dart' show journeySheetColors;
import '../trips/trip_models.dart';
import 'travel_assistant_gateway.dart';
import 'travel_chat_store.dart';

export 'travel_assistant_gateway.dart' show TravelAssistantGateway;

class TravelAssistantSection extends StatefulWidget {
  const TravelAssistantSection({
    super.key,
    required this.gateway,
    required this.ownerId,
    required this.destination,
    required this.schedule,
    required this.weather,
    required this.items,
    required this.isCurrent,
    required this.onAdd,
    this.store,
    this.tripId,
    this.canWrite = true,
    this.forecastQuestion = false,
    this.tripName = '',
    this.brief,
  }) : assert(store == null || tripId != null);

  final TravelAssistantGateway? gateway;
  final TravelChatStore? store;
  final int? tripId;
  final String ownerId, destination, schedule, weather;
  final List<PackingItem> items;
  final bool Function() isCurrent;
  final Future<void> Function(String name) onAdd;
  final bool canWrite, forecastQuestion;
  final String tripName;
  final TravelWeatherBrief? brief;

  @override
  State<TravelAssistantSection> createState() => _TravelAssistantSectionState();
}

class _TravelAssistantSectionState extends State<TravelAssistantSection> {
  static const _weatherQuestion = '이 날씨에 맞는 옷차림과 챙기면 좋을 준비물을 알려주세요.';
  final _question = TextEditingController();
  final _scroll = ScrollController(keepScrollOffset: false);
  final _added = <String>{};
  List<TravelChatTurn> _turns = [];
  TravelChatTurn? _unsaved;
  PageRoute<bool>? _options;
  List<String> _selectedNames = const [];
  String? _failedAdd, _arrivingId;
  String? _sentQuestion, _status, _adding;
  bool _loading = false, _loadFailed = false, _saving = false;
  int _generation = 0;
  bool _retryQuestion = false;
  double _pull = 0;
  bool _coverRevealed = false;
  bool _dragStartedAtTop = false;

  void _setCover({required bool revealed}) {
    _coverRevealed = revealed;
    AssistantCoverChange(collapsed: !revealed).dispatch(context);
  }

  // Only a deliberate pull starting at the top reveals the photograph.
  // A jump to the latest turn, IME resize or a ballistic bounce must not.
  bool _onScroll(ScrollNotification event) {
    if (event.depth != 0 ||
        event.metrics.axis != Axis.vertical ||
        _turns.isEmpty ||
        _sentQuestion != null) {
      return false;
    }
    if (event is ScrollStartNotification) {
      _pull = 0;
      _dragStartedAtTop =
          event.dragDetails != null &&
          event.metrics.extentBefore <= .5 &&
          AssistantOcclusion.read(context) == 0;
    } else if (event is OverscrollNotification && event.dragDetails != null) {
      _pull -= event.overscroll;
    } else if (event is ScrollUpdateNotification && event.dragDetails != null) {
      _pull -= event.scrollDelta ?? 0;
    } else if (event is ScrollEndNotification) {
      if (!_coverRevealed &&
          _dragStartedAtTop &&
          _pull >= 52 &&
          event.metrics.extentBefore <= .5) {
        _setCover(revealed: true);
      } else if (_coverRevealed && _pull <= -32) {
        _setCover(revealed: false);
      }
      _dragStartedAtTop = false;
      _pull = 0;
    }
    return false;
  }

  bool _current(int generation) =>
      mounted && generation == _generation && widget.isCurrent();

  bool get _canAsk =>
      widget.gateway != null &&
      widget.canWrite &&
      !_loading &&
      !_loadFailed &&
      !_saving &&
      _unsaved == null &&
      _sentQuestion == null &&
      _adding == null &&
      _options == null;

  @override
  void initState() {
    super.initState();
    if (widget.forecastQuestion) _question.text = _weatherQuestion;
    _load();
  }

  @override
  void didUpdateWidget(TravelAssistantSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ownerId != widget.ownerId ||
        oldWidget.tripId != widget.tripId ||
        oldWidget.store != widget.store) {
      _dismissOptions();
      _selectedNames = const [];
      _generation++;
      _turns = [];
      _coverRevealed = false;
      _dragStartedAtTop = false;
      _pull = 0;
      _added.clear();
      _arrivingId = null;
      _failedAdd = null;
      _retryQuestion = false;
      _adding = null;
      _sentQuestion = null;
      _unsaved = null;
      _saving = false;
      _status = null;
      _loadFailed = false;
      _loading = false;
      _question.text = widget.forecastQuestion ? _weatherQuestion : '';
      _load();
    } else {
      if (!identical(oldWidget.items, widget.items)) {
        if (_selectedNames.isNotEmpty &&
            !listEquals(_selectedNames, _itemNames)) {
          _selectedNames = const [];
        }
        final saved = widget.items
            .map((e) => normalizeTravelItemName(e.name))
            .toSet();
        _added.retainAll(saved);
      }
      if (widget.forecastQuestion &&
          (!oldWidget.forecastQuestion ||
              oldWidget.weather != widget.weather) &&
          _question.text.isEmpty) {
        _question.text = _weatherQuestion;
      }
    }
  }

  void _dismissOptions() {
    final route = _options;
    _options = null;
    if (route != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route.isActive) route.navigator?.removeRoute(route);
      });
    }
  }

  @override
  void dispose() {
    _dismissOptions();
    _scroll.dispose();
    _question.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final store = widget.store;
    if (store == null) return;
    final generation = ++_generation;
    _loading = true;
    _loadFailed = false;
    try {
      final turns = await store.loadChat(widget.ownerId, widget.tripId!);
      if (_current(generation)) {
        setState(() => _turns = List.of(turns));
        if (turns.isNotEmpty) {
          _setCover(revealed: false);
          _showLatest();
        }
      }
    } catch (_) {
      if (_current(generation)) setState(() => _loadFailed = true);
    } finally {
      if (_current(generation)) setState(() => _loading = false);
    }
  }

  void _showLatest({bool onlyIfFollowing = false}) {
    if (onlyIfFollowing &&
        _scroll.hasClients &&
        _scroll.position.extentAfter > 80) {
      return;
    }
    final generation = _generation;
    void reveal(int remaining) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            generation != _generation ||
            !_scroll.hasClients ||
            _scroll.position.isScrollingNotifier.value) {
          return;
        }
        final position = _scroll.position;
        if (position.extentAfter <= .5) return;
        _scroll.jumpTo(position.maxScrollExtent);
        // Lazily built, variable-height replies can refine the estimate.
        if (remaining > 0) reveal(remaining - 1);
      });
    }

    reveal(3);
  }

  List<String> get _itemNames =>
      List<String>.unmodifiable(widget.items.take(20).map((item) => item.name));

  // Preview and direct send share the same bounds and complete-turn selection.
  TravelAssistantInput? Function(List<String>) _snapshotDraft() {
    final trip = widget;
    final question = _question.text.trim();
    final history = [
      for (final turn in _turns) (question: turn.question, advice: turn.advice),
    ];
    return (names) {
      if (question.isEmpty) return null;
      try {
        return TravelAssistantInput(
          ownerId: trip.ownerId,
          question: question,
          destination: trip.destination,
          schedule: trip.schedule,
          weather: trip.weather,
          itemNames: names,
        ).withRecentHistory(history);
      } on AnalysisFailure {
        return null;
      }
    };
  }

  Future<void> _showOptions() async {
    if (!_canAsk || !widget.isCurrent()) return;
    final generation = _generation;
    final itemNames = _itemNames;
    final preview = _snapshotDraft();
    FocusManager.instance.primaryFocus?.unfocus();
    final page = AssistantSendOptions(
      tripName: widget.tripName,
      question: _question.text.trim(),
      fields: [
        if (widget.destination.isNotEmpty) ('여행지', widget.destination),
        if (widget.schedule.isNotEmpty) ('일정', widget.schedule),
        if (widget.weather.isNotEmpty) ('날씨', widget.weather),
      ],
      items: itemNames,
      itemCount: widget.items.length,
      historyCount: _turns.length,
      includeItems: _selectedNames.isNotEmpty,
      preview: (include) => preview(include ? itemNames : const []),
    );
    final route = PageRouteBuilder<bool>(
      transitionDuration: assistantMotion(context, 240),
      reverseTransitionDuration: assistantMotion(context, 190),
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (_, animation, _, child) {
        final ease = animation.drive(CurveTween(curve: Curves.easeOutCubic));
        return FadeTransition(
          opacity: ease,
          child: SlideTransition(
            position: ease.drive(
              Tween(begin: const Offset(.04, 0), end: Offset.zero),
            ),
            child: child,
          ),
        );
      },
    );
    setState(() => _options = route);
    // Commit the pending focus change before Navigator remembers this route's
    // focus. Otherwise cancelling can reopen an already dismissed keyboard.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || generation != _generation) return;
    if (!_current(generation) ||
        !widget.canWrite ||
        ModalRoute.isCurrentOf(context) != true) {
      setState(() => _options = null);
      return;
    }
    final include = await Navigator.of(context).push(route);
    if (!mounted || generation != _generation) return;
    setState(() {
      _options = null;
      if (include != null && widget.isCurrent() && widget.canWrite) {
        _selectedNames = include && listEquals(itemNames, _itemNames)
            ? itemNames
            : const [];
      }
    });
  }

  Future<void> _ask() async {
    final gateway = widget.gateway;
    if (!_canAsk ||
        gateway == null ||
        _question.text.trim().isEmpty ||
        !widget.isCurrent() ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    final buildInput = _snapshotDraft();
    final input = buildInput(_selectedNames);
    if (input == null) {
      setState(() {
        _status = '보낼 내용이 너무 길어요. 준비물 포함을 해제하거나 질문을 줄여주세요.';
        _retryQuestion = false;
      });
      _showLatest();
      return;
    }
    final generation = ++_generation;
    final question = input.question;
    FocusManager.instance.primaryFocus?.unfocus();
    _setCover(revealed: false);
    setState(() {
      _selectedNames = const [];
      _sentQuestion = question;
      _retryQuestion = false;
      _status = null;
    });
    _showLatest();
    try {
      final advice = await gateway
          .askTravelAssistant(input)
          .timeout(const Duration(seconds: 40));
      if (!_current(generation)) return;
      final random = Random.secure();
      final id = List.generate(
        16,
        (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      setState(() {
        _sentQuestion = null;
        _arrivingId = id;
        _unsaved = TravelChatTurn(id: id, question: question, advice: advice);
      });
      _showLatest(onlyIfFollowing: true);
      await _save();
    } on TimeoutException {
      if (_current(generation)) {
        setState(() {
          _status = '답변 대기 시간이 지났어요.';
          _retryQuestion = true;
        });
      }
    } catch (error) {
      if (_current(generation)) {
        setState(() {
          final code = error is AnalysisFailure ? error.code : 'NETWORK_ERROR';
          _retryQuestion = const {
            'NETWORK_ERROR',
            'INVALID_AI_RESPONSE',
            'ANALYSIS_TIMEOUT',
            'RATE_LIMITED',
          }.contains(code);
          _status = switch (code) {
            'NETWORK_ERROR' => '답변을 받지 못했어요. 네트워크 연결을 확인해 주세요.',
            'BLOCKED' => '이 질문에는 답변할 수 없어요. 질문을 바꿔 주세요.',
            'INVALID_INPUT' => '질문과 전송할 정보를 확인해 주세요.',
            'INVALID_AI_RESPONSE' => '답변이 완전하지 않아 표시할 수 없어요.',
            'ANALYSIS_TIMEOUT' => '답변 대기 시간이 지났어요.',
            _ => error is AnalysisFailure ? error.message : '답변을 받지 못했어요.',
          };
        });
      }
    } finally {
      if (_current(generation) && _sentQuestion != null) {
        setState(() => _sentQuestion = null);
        _showLatest(onlyIfFollowing: true);
      }
    }
  }

  Future<void> _save() async {
    final turn = _unsaved;
    final generation = _generation;
    if (turn == null || _saving || !_current(generation)) return;
    if (!widget.canWrite) {
      setState(() => _status = '답변을 아직 저장하지 못했어요.');
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.store?.saveChat(
        widget.ownerId,
        widget.tripId!,
        turn,
        () => _current(generation) && widget.canWrite,
      );
      if (!_current(generation)) return;
      setState(() {
        _turns.add(turn);
        _unsaved = null;
        _question.clear();
        _status = null;
      });
      _showLatest(onlyIfFollowing: true);
    } catch (_) {
      if (_current(generation)) {
        setState(() => _status = '답변을 아직 저장하지 못했어요. 다시 저장하면 이 문답을 이어갈 수 있어요.');
      }
    } finally {
      if (_current(generation)) setState(() => _saving = false);
    }
  }

  void _cancel() => setState(() {
    _generation++;
    _sentQuestion = null;
    _status = '기다리기를 중단했어요. 전송한 질문은 서비스에서 계속 처리할 수 있어요.';
  });

  Future<void> _add(String name) async {
    if (!_canAdd || !widget.isCurrent()) return;
    final generation = _generation;
    final key = normalizeTravelItemName(name);
    setState(() {
      _adding = key;
      _failedAdd = null;
    });
    try {
      await widget.onAdd(name);
      if (_current(generation)) setState(() => _added.add(key));
    } catch (_) {
      if (_current(generation)) {
        setState(() => _failedAdd = key);
      }
    } finally {
      if (_current(generation)) setState(() => _adding = null);
    }
  }

  bool get _canAdd =>
      widget.canWrite &&
      _options == null &&
      _adding == null &&
      _sentQuestion == null &&
      !_saving &&
      _unsaved == null;

  @override
  Widget build(BuildContext context) {
    final c = journeySheetColors(Theme.of(context).colorScheme);
    return ColoredBox(
      color: c.surface,
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(child: _history()),
            if (widget.gateway == null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'AI 연결을 설정하면 여행 준비 질문을 보낼 수 있어요.',
                  style: TextStyle(color: c.onSurfaceVariant),
                ),
              )
            else ...[
              TextButton.icon(
                key: const Key('assistant-send-options'),
                onPressed: _canAsk ? _showOptions : null,
                style: TextButton.styleFrom(
                  foregroundColor: c.onSurfaceVariant,
                  textStyle: Theme.of(context).textTheme.bodySmall,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  minimumSize: const Size(48, 40),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.tune_rounded, size: 16),
                label: Text(
                  _selectedNames.isEmpty
                      ? 'Google AI에 보내는 정보'
                      : 'Google AI에 보내는 정보 · 준비물 ${_selectedNames.length}개 포함',
                  textAlign: TextAlign.center,
                ),
              ),
              RepaintBoundary(
                child: AssistantComposer(
                  question: _question,
                  onTap: () {
                    if (_coverRevealed) _setCover(revealed: false);
                  },
                  readOnly: _sentQuestion != null || _unsaved != null,
                  onAsk: _canAsk ? _ask : null,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _history() {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(semanticsLabel: '대화 불러오는 중'),
      );
    }
    if (_loadFailed) {
      return Center(
        child: TextButton.icon(
          onPressed: () {
            setState(() {
              _load();
            });
          },
          style: TextButton.styleFrom(
            foregroundColor: journeySheetColors(Theme.of(context).colorScheme)
                .primary,
          ),
          icon: const Icon(Icons.refresh),
          label: const Text('대화를 불러오지 못했어요. 다시 불러오기'),
        ),
      );
    }
    final existing = widget.items
        .map((item) => normalizeTravelItemName(item.name))
        .toSet();
    final pending = _unsaved;
    final count = _turns.length + (pending == null ? 0 : 1);
    final initial = count == 0 && _sentQuestion == null && _status == null;
    final weather = widget.brief;
    return Column(
      children: [
        if (!initial && weather != null)
          AssistantWeatherLine(
            key: ValueKey(weather),
            brief: weather,
            forecast: widget.forecastQuestion,
          ),
        Expanded(
          key: const ValueKey('assistant-history-viewport'),
          child: NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: ListView.builder(
              key: const Key('travel-chat-history'),
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                20,
                initial || weather == null ? 22 : 8,
                20,
                12,
              ),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              itemCount: count + 2,
              itemBuilder: (_, index) {
                if (index == 0) {
                  return initial || weather == null
                      ? _intro(initial, existing)
                      : const SizedBox.shrink();
                }
                if (index == count + 1) return _activity(pending);
                final turn = index > _turns.length
                    ? pending!
                    : _turns[index - 1];
                return _turn(turn, existing);
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _intro(bool initial, Set<String> existing) {
    final theme = Theme.of(context);
    final type = theme.textTheme;
    final c = journeySheetColors(theme.colorScheme);
    final tips = widget.brief?.tips;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (initial) ...[
          Text(
            '무엇을 더 챙길까요?',
            style: type.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: -.5,
              color: c.onSurface,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            tips != null && tips.isNotEmpty
                ? widget.forecastQuestion
                      ? '선택한 예보에 맞춰 준비해 보세요.'
                      : '현지 날씨와 여행지에 맞춰 준비해 보세요.'
                : '궁금한 준비물이나 짐 싸는 방법을 물어보세요.',
            style: type.bodyMedium?.copyWith(color: c.onSurfaceVariant),
          ),
          const SizedBox(height: 18),
        ],
        if (widget.weather.trim().isNotEmpty) ...[
          AssistantWeather(
            brief: widget.brief,
            weather: widget.weather,
            forecast: widget.forecastQuestion,
          ),
          const SizedBox(height: 22),
        ],
        if (initial && tips != null && tips.isNotEmpty) ...[
          Text(
            '추천 준비물',
            style: type.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          AssistantSuggestionGroup(
            children: [
              for (final tip in tips)
                _suggestion(tip.name, tip.reason, existing),
            ],
          ),
          const SizedBox(height: 16),
        ],
        if (initial && widget.gateway != null)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (label, question) in const [
                  ('빠뜨리기 쉬운 준비물', '빠뜨리기 쉬운 준비물이 있을까?'),
                  ('짐 가볍게 싸기', '짐을 가볍게 챙기려면?'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: c.primary,
                        side: BorderSide(color: c.outlineVariant),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                      ),
                      onPressed: () => _question.value = TextEditingValue(
                        text: question,
                        selection: TextSelection.collapsed(
                          offset: question.length,
                        ),
                      ),
                      child: Text(label),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _suggestion(String name, String reason, Set<String> existing) {
    final id = normalizeTravelItemName(name);
    return AssistantSuggestionRow(
      name: name,
      reason: reason,
      busy: _adding == id,
      failed: _failedAdd == id,
      inList: existing.contains(id),
      added: _added.contains(id),
      onAdd: _canAdd ? () => _add(name) : null,
    );
  }

  Widget _activity(TravelChatTurn? pending) {
    final c = journeySheetColors(Theme.of(context).colorScheme);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_sentQuestion case final q?) ...[
          _QuestionBubble(q),
          Row(
            children: [
              SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: c.primary,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(child: Text('답변을 준비하고 있어요.')),
            ],
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _cancel,
              style: TextButton.styleFrom(foregroundColor: c.primary),
              child: const Text('기다리기 중단'),
            ),
          ),
        ],
        if (_status case final status?)
          Semantics(
            liveRegion: true,
            child: Text(status, style: TextStyle(color: c.onSurfaceVariant)),
          ),
        if (_retryQuestion)
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              style: FilledButton.styleFrom(
                backgroundColor: c.surfaceContainer,
                foregroundColor: c.primary,
              ),
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('다시 시도'),
              onPressed: _canAsk ? _ask : null,
            ),
          ),
        if (pending != null)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              style: TextButton.styleFrom(foregroundColor: c.primary),
              onPressed: !_saving && widget.canWrite ? _save : null,
              child: Text(_saving ? '문답 저장 중' : '문답 다시 저장'),
            ),
          ),
      ],
    );
  }

  Widget _turn(TravelChatTurn turn, Set<String> existing) {
    final theme = Theme.of(context);
    final c = journeySheetColors(theme.colorScheme);
    return Column(
      key: ValueKey(turn.id),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _QuestionBubble(turn.question),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: turn.id == _arrivingId ? 0 : 1, end: 1),
          onEnd: () {
            if (_arrivingId == turn.id) _arrivingId = null;
          },
          duration: assistantMotion(context, 180),
          curve: Curves.easeOut,
          builder: (_, value, child) => Opacity(opacity: value, child: child),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                label: '여행 도우미의 답변',
                child: Text(
                  turn.advice.answer,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: c.onSurface,
                    height: 1.55,
                  ),
                ),
              ),
              if (turn.advice.suggestions.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text(
                  '준비물에 추가',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: c.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                AssistantSuggestionGroup(
                  children: [
                    for (final tip in turn.advice.suggestions)
                      _suggestion(tip.name, tip.reason, existing),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

class _QuestionBubble extends StatelessWidget {
  const _QuestionBubble(this.question);
  final String question;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: Container(
        margin: const EdgeInsetsDirectional.only(start: 28, bottom: 22),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: const BoxDecoration(
          color: Color(0xffe9edef),
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(18),
            topRight: Radius.circular(18),
            bottomLeft: Radius.circular(18),
            bottomRight: Radius.circular(4),
          ),
        ),
        child: Semantics(
          label: '내 질문',
          child: Text(
            question,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              color: journeySheetColors(Theme.of(context).colorScheme)
                  .onSurface,
              height: 1.45,
            ),
          ),
        ),
      ),
    );
  }
}
