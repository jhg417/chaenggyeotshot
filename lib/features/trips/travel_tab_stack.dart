import 'package:flutter/material.dart';

class TravelCoverTransitionScope extends InheritedWidget {
  const TravelCoverTransitionScope({
    super.key,
    required this.sharedCoverVisible,
    required super.child,
  });

  final bool sharedCoverVisible;

  static bool isVisibleOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<TravelCoverTransitionScope>()
          ?.sharedCoverVisible ??
      false;

  @override
  bool updateShouldNotify(TravelCoverTransitionScope oldWidget) =>
      sharedCoverVisible != oldWidget.sharedCoverVisible;
}

/// Lazily mounts the travel tabs. During a fade only the selected tab
/// receives touches, focus and accessibility actions.
class TravelTabStack extends StatefulWidget {
  const TravelTabStack({
    super.key,
    required this.index,
    required this.pages,
    this.coverTransitionPair,
    this.transitionCover,
  });

  final int index;
  final List<Widget> pages;
  final (int, int)? coverTransitionPair;
  final Widget? transitionCover;

  @override
  State<TravelTabStack> createState() => _TravelTabStackState();
}

class _TravelTabStackState extends State<TravelTabStack>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
    value: 1,
  );
  late final _visited = {widget.index};
  late List<double> _from = List.generate(
    widget.pages.length,
    (i) => i == widget.index ? 1.0 : 0.0,
  );
  bool _coverTransition = false;
  int _outgoing = 0;
  double _outgoingOpacity = 1;
  double _initialCoverScale = 1;

  double _weight(int i, int target) {
    final t = Curves.easeOut.transform(_motion.value);
    return _from[i] * (1 - t) + (i == target ? t : 0.0);
  }

  double _coverWeight(int i, int target) {
    final t = _motion.value;
    if (_outgoing == target) {
      return i == target
          ? _outgoingOpacity +
                (1 - _outgoingOpacity) * Curves.easeOut.transform(t)
          : 0;
    }
    if (i == _outgoing && t < .43) {
      return _outgoingOpacity * (1 - Curves.easeIn.transform(t / .43));
    }
    if (i == target && t > .47) {
      return Curves.easeOutCubic.transform((t - .47) / .53);
    }
    return 0;
  }

  double _coverScale(int target) {
    final end = target == widget.coverTransitionPair?.$1 ? 1.18 : 1.0;
    return _initialCoverScale +
        (end - _initialCoverScale) * Curves.easeInOut.transform(_motion.value);
  }

  @override
  void didUpdateWidget(TravelTabStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index == widget.index) return;
    final continuingCover = _coverTransition && _motion.isAnimating;
    final oldCoverScale = continuingCover ? _coverScale(oldWidget.index) : null;
    _from = List.generate(
      _from.length,
      (i) => continuingCover
          ? _coverWeight(i, oldWidget.index)
          : _weight(i, oldWidget.index),
    );
    final pair = widget.coverTransitionPair;
    final betweenCovers =
        pair != null &&
        ((oldWidget.index == pair.$1 && widget.index == pair.$2) ||
            (oldWidget.index == pair.$2 && widget.index == pair.$1));
    _coverTransition =
        widget.transitionCover != null && (betweenCovers || continuingCover);
    if (_coverTransition) {
      _outgoing = oldWidget.index;
      for (var i = 0; i < _from.length; i++) {
        if (_from[i] > _from[_outgoing]) _outgoing = i;
      }
      _outgoingOpacity = _from[_outgoing];
      _initialCoverScale =
          oldCoverScale ?? (oldWidget.index == pair?.$1 ? 1.18 : 1);
    }
    _visited.add(widget.index);
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.value = 1;
    } else {
      _motion.duration = Duration(milliseconds: _coverTransition ? 310 : 180);
      _motion.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: _motion,
      builder: (_, _) {
        double sum = 0;
        final layers = <Widget>[];
        final cover = !reduced && _coverTransition && _motion.value < 1;
        if (cover) {
          layers.add(
            Positioned.fill(
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: ClipRect(
                    child: Transform.scale(
                      scale: _coverScale(widget.index),
                      alignment: Alignment.topCenter,
                      child: widget.transitionCover,
                    ),
                  ),
                ),
              ),
            ),
          );
        }
        for (var i = 0; i < widget.pages.length; ++i) {
          if (!_visited.contains(i)) continue;
          final active = widget.index == i;
          final weight = reduced
              ? (active ? 1.0 : 0.0)
              : cover
              ? _coverWeight(i, widget.index)
              : _weight(i, widget.index);
          sum += weight;
          // Composite opaque pages without letting the scaffold background
          // flash through between them, including when a fade is interrupted.
          layers.add(
            Offstage(
              key: ValueKey(i),
              offstage: !active && weight == 0,
              child: Opacity(
                key: ValueKey('travel-page-opacity-$i'),
                opacity: cover
                    ? weight
                    : sum == 0
                    ? 0
                    : weight / sum,
                child: IgnorePointer(
                  ignoring: !active,
                  child: ExcludeSemantics(
                    excluding: !active,
                    child: ExcludeFocus(
                      excluding: !active,
                      child: TickerMode(
                        enabled: active,
                        child: HeroMode(
                          enabled: active,
                          child: TravelCoverTransitionScope(
                            sharedCoverVisible:
                                cover &&
                                (i == widget.coverTransitionPair?.$1 ||
                                    i == widget.coverTransitionPair?.$2),
                            child: Transform.translate(
                              offset: Offset(
                                0,
                                cover && i == widget.coverTransitionPair?.$2
                                    ? 12 * (1 - weight)
                                    : 0,
                              ),
                              child: widget.pages[i],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }
        return Stack(fit: StackFit.expand, children: layers);
      },
    );
  }
}
