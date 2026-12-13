import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Android gives the end bounds and its interpolation curve before the first
/// animated inset reaches Flutter. Sample that clock instead of easing each
/// delayed inset again. A newer real inset always wins in the travel direction.
class AssistantImeMotion {
  AssistantImeMotion(this.startMs, this.durationMs, this.heights);

  final int startMs;
  final int durationMs;
  final Float64List heights;

  double _sample(double position) {
    final i = position.floor();
    final a = heights[i];
    return i == heights.length - 1
        ? a
        : a + (heights[i + 1] - a) * (position - i);
  }

  double heightAt(int nowMs, double live, double refreshRate) {
    final opening = heights.last > heights.first;
    if (nowMs < startMs ||
        nowMs >= startMs + durationMs ||
        refreshRate <= 0 ||
        (opening ? live >= heights.last : live <= heights.last)) {
      return live;
    }
    // IME surfaces can stall or reverse independently of the app. Locate the
    // observed inset on Android's own curve and never run ahead of the next
    // display interval, even if several framework callbacks were coalesced.
    final last = heights.length - 1;
    var i = 0;
    while (i < last &&
        (opening ? heights[i + 1] < live : heights[i + 1] > live)) {
      i++;
    }
    if (i == last) return live;
    final span = heights[i + 1] - heights[i];
    final observed =
        i + (span == 0 ? 0.0 : ((live - heights[i]) / span).clamp(0.0, 1.0));
    final atClock = (nowMs - startMs) * last / durationMs;
    if (atClock <= observed) return live;
    final frame = 1000 * last / (refreshRate * durationMs);
    final next = math.min(last.toDouble(), observed + frame);
    // Sample the middle of the presentation interval rather than covering
    // the editor when the system compositor is a frame behind.
    return _sample(math.min(atClock, (observed + next) / 2));
  }
}

/// Limit keyboard relayout to the chat viewport and the bar's visible edge.
/// The surrounding scaffolds and visited pages retain their resting geometry.
class AssistantKeyboardBoundary extends StatefulWidget {
  const AssistantKeyboardBoundary({
    super.key,
    required this.active,
    required this.child,
  });

  final bool active;
  final Widget child;

  @override
  State<AssistantKeyboardBoundary> createState() =>
      _AssistantKeyboardBoundaryState();
}

class _AssistantKeyboardBoundaryState extends State<AssistantKeyboardBoundary>
    with SingleTickerProviderStateMixin {
  static const _channel = EventChannel('stowloop/assistant_ime');
  late final _ticker = createTicker(_tick);
  StreamSubscription<dynamic>? _subscription;
  AssistantImeMotion? _motion;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _listen();
  }

  @override
  void didUpdateWidget(AssistantKeyboardBoundary oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _listen();
  }

  void _listen() {
    final enabled =
        widget.active &&
        Platform.isAndroid &&
        !MediaQuery.disableAnimationsOf(context);
    if (enabled && _subscription == null) {
      _subscription = _channel.receiveBroadcastStream().listen(
        _onMotion,
        onError: (Object _) => _onMotion(null),
        onDone: () => _onMotion(null),
      );
    } else if (!enabled && _subscription != null) {
      _subscription?.cancel();
      _subscription = null;
      _ticker.stop();
      _motion = null;
    }
  }

  void _onMotion(dynamic event) {
    if (!mounted || !widget.active) return;
    _ticker.stop();
    _motion = switch (event) {
      [int start, int duration, Float64List samples]
          when duration > 0 && samples.length > 1 =>
        AssistantImeMotion(start, duration, samples),
      _ => null,
    };
    // Request vsync before the next window metrics arrive. Only those
    // metrics move the editor. An interrupted motion settles on the live
    // inset even if Android doesn't send another metrics change.
    if (_motion != null) {
      _ticker.start();
    } else {
      setState(() {});
    }
  }

  void _tick(Duration _) {
    final motion = _motion!;
    if (DateTime.now().millisecondsSinceEpoch >=
        motion.startMs + motion.durationMs) {
      _ticker.stop();
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final live = media.viewInsets.bottom;
    final bottom = _motion?.heightAt(
      DateTime.now().millisecondsSinceEpoch,
      live * media.devicePixelRatio,
      View.of(context).display.refreshRate,
    );
    return AssistantInset(
      bottom: widget.active
          ? (bottom == null ? live : bottom / media.devicePixelRatio)
          : 0,
      child: MediaQuery(
        data: widget.active
            ? media.copyWith(
                padding: media.padding.copyWith(
                  bottom: media.viewPadding.bottom,
                ),
                viewInsets: media.viewInsets.copyWith(bottom: 0),
              )
            : media,
        child: widget.child,
      ),
    );
  }
}

class AssistantInset extends InheritedWidget {
  const AssistantInset({super.key, required this.bottom, required super.child});

  final double bottom;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AssistantInset>()!.bottom;

  @override
  bool updateShouldNotify(AssistantInset oldWidget) =>
      bottom != oldWidget.bottom;
}

class AssistantViewport extends StatelessWidget {
  const AssistantViewport({
    super.key,
    required this.reserved,
    required this.child,
  });

  // Scaffold supplies the measured floating bar height, including safe area.
  final double reserved;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bottom = AssistantInset.of(context);
    final extra = bottom > reserved ? bottom - reserved : 0.0;
    return Padding(
      padding: EdgeInsets.only(bottom: extra),
      child: AssistantOcclusion(extra: extra, child: child),
    );
  }
}

/// The viewport already removed this space. Do not broadcast it again as
/// a system inset to the text editor, its overlays and the message list.
class AssistantOcclusion extends InheritedWidget {
  const AssistantOcclusion({
    super.key,
    required this.extra,
    required super.child,
  });

  final double extra;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AssistantOcclusion>()?.extra ??
      MediaQuery.viewInsetsOf(context).bottom;

  // Checking the start of a drag must not subscribe the whole chat to IME
  // updates for the remainder of the conversation.
  static double read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AssistantOcclusion>()?.extra ??
      context
          .getInheritedWidgetOfExactType<MediaQuery>()!
          .data
          .viewInsets
          .bottom;

  @override
  bool updateShouldNotify(AssistantOcclusion oldWidget) =>
      extra != oldWidget.extra;
}

class AssistantVisibleTabs extends CustomClipper<Rect> {
  const AssistantVisibleTabs(this.inset);
  final double inset;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(
    0,
    0,
    size.width,
    (size.height - inset).clamp(0, size.height),
  );

  @override
  bool shouldReclip(AssistantVisibleTabs oldClipper) =>
      inset != oldClipper.inset;
}
