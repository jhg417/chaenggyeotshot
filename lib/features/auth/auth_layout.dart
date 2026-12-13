import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'auth_brand_header.dart';

const authMuted = Color(0xff606b72);

ThemeData _authTheme(BuildContext context) {
  final base = Theme.of(context);
  const border = OutlineInputBorder(
    borderRadius: BorderRadius.all(Radius.circular(14)),
    borderSide: BorderSide.none,
  );
  return base.copyWith(
    colorScheme: base.colorScheme.copyWith(
      primary: authInk,
      onPrimary: Colors.white,
      onSurface: authInk,
      onSurfaceVariant: authMuted,
      surface: Colors.white,
    ),
    textTheme: base.textTheme.apply(bodyColor: authInk, displayColor: authInk),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: authInk,
      selectionHandleColor: authInk,
      selectionColor: Color(0x3029343a),
    ),
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      filled: true,
      fillColor: const Color(0xfff3f5f5),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      prefixIconColor: authMuted,
      suffixIconColor: authMuted,
      labelStyle: const TextStyle(color: authMuted, fontSize: 15),
      helperStyle: const TextStyle(color: authMuted, fontSize: 13),
      floatingLabelStyle: const TextStyle(color: authInk),
      border: border,
      enabledBorder: border,
      disabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: const BorderSide(color: Color(0xff859096)),
      ),
      errorMaxLines: 6,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        foregroundColor: Colors.white,
        backgroundColor: authInk,
        disabledBackgroundColor: const Color(0xffe6e9ea),
        disabledForegroundColor: const Color(0xff536068),
        minimumSize: const Size(48, 54),
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: authInk,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      ),
    ),
  );
}

class AuthHeading extends StatelessWidget {
  const AuthHeading(this.title, this.description, {super.key});
  final String title, description;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(
        header: true,
        label: title,
        excludeSemantics: true,
        child: DefaultTextStyle(
          style: TextStyle(
            color: authInk,
            fontSize: MediaQuery.sizeOf(context).width < 360 ? 23 : 25,
            fontWeight: FontWeight.w800,
            height: 1.25,
            letterSpacing: -.8,
          ),
          // Let large Korean headings wrap at word boundaries.
          child: MediaQuery.textScalerOf(context).scale(24) > 28
              ? Wrap(
                  spacing: 7,
                  children: [for (final word in title.split(' ')) Text(word)],
                )
              : Text(title),
        ),
      ),
      const SizedBox(height: 6),
      Text(
        description,
        style: const TextStyle(color: authMuted, fontSize: 15, height: 1.45),
      ),
    ],
  );
}

class AuthLayout extends StatefulWidget {
  const AuthLayout({
    super.key,
    required this.onBack,
    required this.busy,
    required this.child,
  });
  final VoidCallback? onBack;
  final bool busy;
  final Widget child;
  @override
  State<AuthLayout> createState() => _AuthLayoutState();
}

class _AuthLayoutState extends State<AuthLayout> {
  bool _focused = false;
  final _loginScroll = ScrollController(keepScrollOffset: false);

  @override
  void dispose() {
    _loginScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final login = widget.onBack == null;
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom > 0;
    final compact = keyboard || media.size.height < 670;
    final margin = media.size.width < 360 ? 20.0 : 26.0;
    final height = keyboard
        ? 0.0
        : compact
        ? 146.0
        : (media.size.height - media.padding.bottom - 414).clamp(220.0, 530.0);
    final reduce = media.disableAnimations;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: login ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Theme(
        data: _authTheme(context),
        child: Scaffold(
          backgroundColor: Colors.white,
          body: SafeArea(
            top: !login,
            child: TweenAnimationBuilder<double>(
              key: ValueKey(login),
              tween: Tween(begin: reduce ? 1 : 0, end: 1),
              duration: reduce
                  ? Duration.zero
                  : const Duration(milliseconds: 235),
              curve: Curves.easeOutCubic,
              builder: (_, t, child) => Stack(
                children: [
                  Transform.translate(
                    offset: Offset((1 - t) * (login ? -16 : 16), 0),
                    child: Opacity(opacity: .68 + .32 * t, child: child),
                  ),
                  // Keep scrolling text out of the clock/cutout area without
                  // covering the edge-to-edge photograph at rest.
                  if (login && media.padding.top > 0)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: media.padding.top,
                      child: IgnorePointer(
                        child: ListenableBuilder(
                          listenable: _loginScroll,
                          builder: (_, _) {
                            final offset =
                                _loginScroll.hasClients &&
                                    _loginScroll.position.hasPixels
                                ? _loginScroll.offset
                                : 0.0;
                            return ColoredBox(
                              color: authInk.withValues(
                                alpha: (offset / media.padding.top).clamp(0, 1),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                ],
              ),
              child: SingleChildScrollView(
                controller: login ? _loginScroll : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (login)
                      AuthBrandHeader(
                        paused: widget.busy || _focused,
                        height: height,
                        compact: compact,
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            IconButton(
                              tooltip: MaterialLocalizations.of(context)
                                  .backButtonTooltip,
                              onPressed: widget.busy ? null : widget.onBack,
                              icon: const BackButtonIcon(),
                            ),
                            const Expanded(
                              child: Center(child: AuthWordmark()),
                            ),
                            const SizedBox(width: 48),
                          ],
                        ),
                      ),
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520),
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            margin,
                            login
                                ? 4
                                : compact
                                ? 14
                                : 36,
                            margin,
                            compact ? 10 : 22,
                          ),
                          child: Focus(
                            canRequestFocus: false,
                            onFocusChange: (focused) {
                              if (mounted && _focused != focused) {
                                setState(() => _focused = focused);
                              }
                            },
                            child: AutofillGroup(child: widget.child),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
