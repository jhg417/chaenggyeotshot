import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Keeps the same scrollable and checklist state while the paper panel moves.
class ChecklistPaperPanel extends StatefulWidget {
  const ChecklistPaperPanel({
    super.key,
    required this.cover,
    required this.title,
    required this.slivers,
    required this.footer,
    required this.canDismiss,
    required this.controller,
    required this.scrollKey,
  });

  static const paper = Colors.white;
  final Widget cover;
  final Widget title;
  final List<Widget> slivers;
  final Widget footer;
  final bool canDismiss;
  final ScrollController controller;
  final Key scrollKey;

  @override
  State<ChecklistPaperPanel> createState() => _ChecklistPaperPanelState();
}

class _ChecklistPaperPanelState extends State<ChecklistPaperPanel>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(vsync: this);
  bool _open = true;
  bool _entered = false;
  double _offset = 0;
  double _drag = 0;
  double _travel = 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.value = _open ? 1 : 0;
    } else if (!_entered) {
      _motion.animateTo(
        1,
        duration: const Duration(milliseconds: 340),
        curve: Curves.easeOutCubic,
      );
    }
    _entered = true;
  }

  Future<void> _settle(bool open) async {
    if (!_open) return;
    if (!widget.canDismiss) open = true;
    if (!open) FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _open = open);
    final target = open ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.value = target;
    } else {
      try {
        await _motion
            .animateTo(
              target,
              duration: Duration(
                milliseconds: (240 * (target - _motion.value).abs()).round(),
              ),
              curve: Curves.easeOutCubic,
            )
            .orCancel;
      } on TickerCanceled {
        return;
      }
    }
    if (open || !mounted) return;
    final route = ModalRoute.of(context);
    if (widget.canDismiss && route?.isCurrent == true) {
      await Navigator.of(context).maybePop();
    }
    if (mounted && route?.isActive == true) {
      setState(() => _open = true);
      _settle(true);
    }
  }

  void _rememberOffset() {
    if (_open && widget.controller.hasClients) {
      _offset = widget.controller.offset;
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    return Column(
      children: [
        Expanded(
          child: CustomScrollView(
            controller: widget.controller,
            key: widget.scrollKey,
            slivers: [
              SliverToBoxAdapter(child: widget.cover),
              SliverLayoutBuilder(
                builder: (context, constraints) {
                  final gap = math.max(
                    0.0,
                    constraints.viewportMainAxisExtent -
                        constraints.precedingScrollExtent +
                        _offset -
                        48 -
                        safeBottom,
                  );
                  final enabled = _open && widget.canDismiss;
                  return SliverToBoxAdapter(
                    child: AnimatedBuilder(
                      animation: _motion,
                      builder: (context, handle) => Padding(
                        padding: EdgeInsets.only(
                          top: gap * (1 - _motion.value),
                        ),
                        child: handle,
                      ),
                      child: Material(
                        color: ChecklistPaperPanel.paper,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(18),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onVerticalDragStart: !enabled
                              ? null
                              : (_) {
                                  _rememberOffset();
                                  _motion.stop();
                                  _drag = 0;
                                  _travel = math.max(100, gap);
                                },
                          onVerticalDragUpdate: !enabled
                              ? null
                              : (event) {
                                  final delta = event.primaryDelta ?? 0;
                                  _drag += delta;
                                  if (_open &&
                                      _motion.value == 1 &&
                                      delta < 0 &&
                                      widget.controller.hasClients) {
                                    final position = widget.controller.position;
                                    widget.controller.jumpTo(
                                      (position.pixels - delta).clamp(
                                        position.minScrollExtent,
                                        position.maxScrollExtent,
                                      ),
                                    );
                                    return;
                                  }
                                  _motion.value =
                                      (_motion.value - delta / _travel).clamp(
                                        0,
                                        1,
                                      );
                                },
                          onVerticalDragCancel: !enabled
                              ? null
                              : () => _settle(true),
                          onVerticalDragEnd: !enabled
                              ? null
                              : (event) {
                                  final speed = event.primaryVelocity ?? 0;
                                  _settle(
                                    speed.abs() > 500
                                        ? speed < 0
                                        : _drag.abs() > 52
                                        ? _drag < 0
                                        : _open,
                                  );
                                },
                          child: Stack(
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  10,
                                  16,
                                  0,
                                ),
                                child: Column(
                                  children: [
                                    Container(
                                      width: 36,
                                      height: 4,
                                      decoration: BoxDecoration(
                                        color: const Color(0xffa6afaa),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                    ),
                                    const SizedBox(height: 9),
                                    widget.title,
                                  ],
                                ),
                              ),
                              Positioned(
                                top: 0,
                                left: 0,
                                right: 0,
                                height: 48,
                                child: TextButton(
                                  key: const Key('checklist-sheet-handle'),
                                  style: TextButton.styleFrom(
                                    padding: EdgeInsets.zero,
                                  ),
                                  onPressed: !enabled
                                      ? null
                                      : () {
                                          _rememberOffset();
                                          _settle(false);
                                        },
                                  child: Semantics(
                                    label: '점검 목록 닫고 이전 화면으로',
                                    child: const SizedBox.expand(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              AnimatedBuilder(
                animation: _motion,
                child: DecoratedSliver(
                  decoration: const BoxDecoration(
                    color: ChecklistPaperPanel.paper,
                  ),
                  sliver: SliverMainAxisGroup(
                    slivers: [
                      ...widget.slivers,
                      const SliverFillRemaining(
                        hasScrollBody: false,
                        child: SizedBox.shrink(),
                      ),
                    ],
                  ),
                ),
                builder: (context, child) => SliverOffstage(
                  offstage: !_open && _motion.value == 0,
                  sliver: child!,
                ),
              ),
              if (!_open)
                SliverToBoxAdapter(
                  child: ColoredBox(
                    color: ChecklistPaperPanel.paper,
                    child: SizedBox(height: safeBottom),
                  ),
                ),
            ],
          ),
        ),
        SizeTransition(
          sizeFactor: _motion,
          child: ExcludeFocus(
            excluding: !_open,
            child: IgnorePointer(ignoring: !_open, child: widget.footer),
          ),
        ),
      ],
    );
  }
}
