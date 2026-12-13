import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const authInk = Color(0xff29343a);
const _logo = 'assets/branding/app_logo.png';

class BrandSplash extends StatelessWidget {
  const BrandSplash({super.key});

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light,
    child: Scaffold(
      backgroundColor: authInk,
      body: Center(
        child: Image.asset(
          _logo,
          width: 144,
          height: 144,
          semanticLabel: '챙겼샷',
        ),
      ),
    ),
  );
}

class AuthWordmark extends StatelessWidget {
  const AuthWordmark({super.key, this.onPhoto = false});
  final bool onPhoto;

  @override
  Widget build(BuildContext context) {
    final size = onPhoto ? 38.0 : 32.0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(size * .25),
          child: Image.asset(
            _logo,
            width: size,
            height: size,
            excludeFromSemantics: true,
          ),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            '챙겼샷',
            style: TextStyle(
              color: onPhoto ? Colors.white : authInk,
              fontSize: onPhoto ? 22 : 19,
              fontWeight: FontWeight.w800,
              letterSpacing: -.6,
            ),
          ),
        ),
      ],
    );
  }
}

class AuthBrandHeader extends StatelessWidget {
  const AuthBrandHeader({
    super.key,
    required this.paused,
    required this.height,
    required this.compact,
  });
  final bool paused, compact;
  final double height;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Stack(
      children: [
        Positioned.fill(
          child: RepaintBoundary(child: _Landscapes(paused: paused)),
        ),
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x990f1a22),
                  Color(0x670f1a22),
                  Color(0x160f1a22),
                  Color(0x200f1a22),
                  Color(0xd3152028),
                ],
                stops: [0, .20, .39, .48, 1],
              ),
            ),
          ),
        ),
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: height),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              24,
              top + (compact ? 8 : 18),
              24,
              compact ? 38 : 56,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const AuthWordmark(onPhoto: true),
                Padding(
                  padding: EdgeInsets.only(top: compact ? 8 : 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (!compact) ...[
                        Text(
                          'There & back again.',
                          style: TextStyle(
                            fontFamily: 'serif',
                            fontStyle: FontStyle.italic,
                            fontSize: MediaQuery.sizeOf(context).width < 360
                                ? 30
                                : 37,
                            height: 1.12,
                            letterSpacing: -1.15,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      Text(
                        '떠나는 순간부터, 돌아오는 순간까지.',
                        style: TextStyle(
                          fontSize: compact ? 14 : 15,
                          fontWeight: FontWeight.w500,
                          height: 1.45,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: 26,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
            ),
          ),
        ),
      ],
    );
  }
}

// Only the incoming image fades. The previous full frame remains opaque
// until the new asset is decoded and the transition has finished.
class _Landscapes extends StatefulWidget {
  const _Landscapes({required this.paused});
  final bool paused;

  @override
  State<_Landscapes> createState() => _LandscapesState();
}

class _LandscapesState extends State<_Landscapes>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _photos = [
    ('paris', Alignment(.4, -.45)),
    ('coast', Alignment(0, -.28)),
    ('lake', Alignment.center),
    ('istanbul', Alignment(.3, -.26)),
    ('night', Alignment.center),
    ('village', Alignment(-.25, -.2)),
    ('bridge', Alignment.center),
  ];
  static int _last = math.Random().nextInt(_photos.length);
  int _current = _last = (_last + 1) % _photos.length;
  int? _next;
  Timer? _timer;
  bool _active = false;
  bool _visible = true;
  bool _decoding = false;
  int _width = 0;
  late final AnimationController _fade =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 850),
      )..addStatusListener((status) {
        if (status != AnimationStatus.completed) return;
        setState(() {
          _last = _current = _next!;
          _next = null;
        });
        _fade.reset();
        _schedule();
      });

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _visible =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _width = math.min(
      1440,
      (MediaQuery.sizeOf(context).width *
              MediaQuery.devicePixelRatioOf(context))
          .ceil(),
    );
    _active =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true) &&
        !MediaQuery.disableAnimationsOf(context) &&
        MediaQuery.viewInsetsOf(context).bottom == 0;
    _schedule();
  }

  @override
  void didUpdateWidget(_Landscapes oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.paused != widget.paused) _schedule();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _visible = state == AppLifecycleState.resumed;
    _schedule();
  }

  bool get _canPlay => _active && _visible && !widget.paused;
  void _schedule() {
    if (!_canPlay) {
      _timer?.cancel();
      _timer = null;
      if (_next != null) _fade.stop();
    } else if (_next != null) {
      if (!_fade.isAnimating) _fade.forward();
    } else if (!_decoding) {
      _timer ??= Timer(const Duration(seconds: 7), _advance);
    }
  }

  ImageProvider _image(int index) => ResizeImage(
    AssetImage('assets/auth/${_photos[index].$1}.jpg'),
    width: _width,
  );

  Future<void> _advance() async {
    _timer = null;
    _decoding = true;
    final next = (_current + 1) % _photos.length;
    var failed = false;
    await precacheImage(
      _image(next),
      context,
      onError: (_, _) => failed = true,
    );
    if (!mounted) return;
    _decoding = false;
    if (_canPlay && !failed) setState(() => _next = next);
    _schedule();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _fade.dispose();
    super.dispose();
  }

  Widget _frame(int index) => Image(
    key: ValueKey(_photos[index].$1),
    image: _image(index),
    fit: BoxFit.cover,
    alignment: _photos[index].$2,
    gaplessPlayback: true,
    excludeFromSemantics: true,
    errorBuilder: (_, _, _) => const ColoredBox(color: authInk),
  );

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: authInk,
    child: Stack(
      fit: StackFit.expand,
      children: [
        _frame(_current),
        if (_next case final next?)
          FadeTransition(
            opacity: _fade.drive(CurveTween(curve: Curves.easeInOut)),
            child: _frame(next),
          ),
      ],
    ),
  );
}
