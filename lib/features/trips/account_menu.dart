import 'package:flutter/material.dart';

import 'journey_style.dart';
import 'trip_anchored_menu.dart';

class AccountMenu extends StatefulWidget {
  const AccountMenu({
    super.key,
    required this.email,
    required this.onSignOut,
    required this.onCover,
  });

  final String email;
  final VoidCallback? onSignOut;
  final bool onCover;

  @override
  State<AccountMenu> createState() => _AccountMenuState();
}

class _AccountMenuState extends State<AccountMenu> {
  final _anchor = GlobalKey();
  TripAnchoredMenuRoute<bool>? _route;

  @override
  void didUpdateWidget(AccountMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.email != oldWidget.email || widget.onSignOut == null) {
      _route?.dismiss();
    }
  }

  @override
  void dispose() {
    _route?.dismiss();
    super.dispose();
  }

  Future<void> _open() async {
    final host = ModalRoute.of(context);
    if (_route != null || host?.isCurrent != true || widget.onSignOut == null) {
      return;
    }
    final navigator = Navigator.of(context);
    final email = widget.email;
    final route = TripAnchoredMenuRoute<bool>(
      anchor: _anchor,
      menuKey: const Key('account-actions'),
      label: '계정',
      preferredWidth: 276,
      showOutline: true,
      measureHeight: (context, width) =>
          16 +
          measureTripMenuRows(
            context,
            ['내 계정', email, '로그아웃'],
            Theme.of(context).textTheme.bodyMedium,
            width - 32,
          ),
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      reducedMotion: MediaQuery.disableAnimationsOf(context),
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      builder: (context) {
        final theme = Theme.of(context);
        final paper = journeySheetColors(theme.colorScheme);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '내 계정',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: paper.onSurface,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    email,
                    semanticsLabel: '로그인 계정 $email',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: paper.onSurfaceVariant,
                    ),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            Divider(
              height: 1,
              thickness: 1,
              indent: 16,
              endIndent: 16,
              color: paper.outlineVariant,
            ),
            Semantics(
              button: true,
              child: InkWell(
                onTap: () {
                  if (ModalRoute.isCurrentOf(context) == true) {
                    Navigator.pop(context, true);
                  }
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 50),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.logout_rounded,
                          size: 20,
                          color: paper.onSurface,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            '로그아웃',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: paper.onSurface,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
    setState(() => _route = route);
    final logout = await navigator.push(route);
    if (mounted &&
        !route.cancelled &&
        logout == true &&
        widget.email == email) {
      widget.onSignOut?.call();
    }
    await route.completed;
    if (mounted) setState(() => _route = null);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      key: _anchor,
      expanded: _route != null,
      child: IconButton(
        key: const Key('account-menu'),
        tooltip: '계정',
        onPressed: widget.onSignOut == null ? null : _open,
        style: IconButton.styleFrom(
          backgroundColor: widget.onCover
              ? Colors.transparent
              : colors.primaryContainer,
          foregroundColor: widget.onCover ? Colors.white : colors.onSurface,
          minimumSize: const Size.square(48),
        ),
        icon: Icon(
          Icons.person_outline,
          shadows: widget.onCover
              ? const [Shadow(color: Colors.black87, blurRadius: 4)]
              : null,
        ),
      ),
    );
  }
}
