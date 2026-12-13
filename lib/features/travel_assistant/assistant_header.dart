import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'assistant_keyboard.dart';
import '../trips/journey_cover_widgets.dart';
import '../trips/journey_style.dart';
import '../trips/trip_cover_picker.dart' show showCoverCredit;
import '../trips/trip_models.dart';

/// The chat owns conversation state. Only explicit actions reveal the cover.
class AssistantCoverChange extends Notification {
  const AssistantCoverChange({required this.collapsed});
  final bool collapsed;
}

/// Keeps the cover outside the item/history futures so a refresh or keyboard
/// resize does not reload the image, move the draft, or replace the chat.
class AssistantFrame extends StatefulWidget {
  const AssistantFrame({
    super.key,
    required this.trip,
    required this.onBack,
    required this.onChooseTrip,
    required this.action,
    required this.child,
  });
  final Trip trip;
  final VoidCallback? onBack, onChooseTrip;
  final Widget action, child;

  @override
  State<AssistantFrame> createState() => _AssistantFrameState();
}

class _AssistantFrameState extends State<AssistantFrame> {
  bool _collapsed = false;

  @override
  void didUpdateWidget(AssistantFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trip.id != widget.trip.id ||
        oldWidget.trip.plan != widget.trip.plan) {
      _collapsed = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final trip = widget.trip;
    final theme = Theme.of(context);
    final colors = journeySheetColors(theme.colorScheme);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final top = MediaQuery.paddingOf(context).top;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final credit = trip.coverCredit;
    final hasCredit = credit != null && credit.isNotEmpty;
    final photoHeight = (MediaQuery.sizeOf(context).height * .19).clamp(
      132.0,
      184.0,
    );
    final expanded = top + photoHeight + (scale - 1).clamp(0.0, 2.0) * 52;
    final bar = 56.0 + (scale - 1).clamp(0.0, 2.0) * 16;
    final collapsed = top + bar;
    // Resizing a compact conversation must not reconstruct the photograph,
    // title and action widgets for each pixel of keyboard movement.
    final header = Builder(
      builder: (context) {
        final extent = context
            .dependOnInheritedWidgetOfExactType<_HeaderExtent>()!;
        final compact = extent.compact;
        final ime = extent.ime;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light,
          child: ColoredBox(
            color: colors.primary,
            child: TweenAnimationBuilder<double>(
              duration: reduce
                  ? Duration.zero
                  : const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              tween: Tween(end: compact ? 1 : 0),
              child: AnimatedSwitcher(
                duration: reduce
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                child: SizedBox.expand(
                  key: ValueKey(trip.id),
                  child: trip.coverCredit == null
                      ? ColoredBox(color: colors.primary)
                      : JourneyCoverBackdrop(
                          trip: trip,
                          coverHeight: expanded * .73,
                        ),
                ),
              ),
              builder: (context, progress, photo) {
                final t = progress < ime ? ime : progress;
                final height = expanded * (1 - t) + collapsed * t;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: expanded + 24,
                      child: Opacity(
                        opacity: 1 - t,
                        child: RepaintBoundary(child: photo),
                      ),
                    ),
                    if (trip.coverCredit != null)
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: height + 24,
                        child: Opacity(
                          opacity: 1 - t,
                          child: const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Color(0x5522282c),
                                  Color(0x2222282c),
                                  Color(0x9922282c),
                                  Color(0xcc22282c),
                                ],
                                stops: [0, .35, .78, 1],
                              ),
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      top: top + 4,
                      left: 8,
                      right: 8,
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: MaterialLocalizations.of(context)
                                .backButtonTooltip,
                            onPressed: widget.onBack,
                            color: Colors.white,
                            style: IconButton.styleFrom(
                              backgroundColor: const Color(0x7725333b),
                            ),
                            icon: const Icon(
                              Icons.arrow_back_ios_new_rounded,
                              size: 20,
                            ),
                          ),
                          const Spacer(),
                          if (hasCredit)
                            IconButton(
                              tooltip: '표지 사진 출처',
                              onPressed: () => showCoverCredit(context, credit),
                              color: Colors.white,
                              icon: const Icon(Icons.info_outline, size: 20),
                            ),
                          widget.action,
                        ],
                      ),
                    ),
                    if (t < .5)
                      Positioned(
                        top: 0,
                        height: height - 48,
                        left: 20,
                        right: 20,
                        child: Align(
                          alignment: Alignment.bottomLeft,
                          child: Opacity(
                            opacity: 1 - t * 2,
                            child: Text(
                              '여행 도우미',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.headlineSmall?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -.5,
                              ),
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      top: height - 48 - (bar - 56) * t / 2 - 4,
                      left: 20 + 40 * t,
                      right: 20 + (hasCredit ? 90 : 44) * t,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: InkWell(
                          key: const Key('choose-chat-trip'),
                          onTap: widget.onChooseTrip,
                          borderRadius: BorderRadius.circular(12),
                          child: SizedBox(
                            height: 48,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    trip.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w500,
                                        ),
                                  ),
                                ),
                                if (widget.onChooseTrip != null)
                                  const Padding(
                                    padding: EdgeInsets.only(left: 4),
                                    child: Icon(
                                      Icons.expand_more_rounded,
                                      color: Colors.white,
                                      size: 20,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      // Other layers enter and leave during collapse. Keep the
                      // editor, composition and chat scroll attached throughout.
                      key: const ValueKey('assistant-content'),
                      top: height,
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Material(
                        color: colors.surface,
                        clipBehavior: Clip.antiAlias,
                        borderRadius: BorderRadius.vertical(
                          top: Radius.circular(24 * (1 - t)),
                        ),
                        child: NotificationListener<AssistantCoverChange>(
                          onNotification: (event) {
                            if (_collapsed != event.collapsed) {
                              setState(() => _collapsed = event.collapsed);
                            }
                            return true;
                          },
                          child: widget.child,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final keyboard = AssistantOcclusion.of(context);
        final available = constraints.maxHeight + keyboard;
        final compact =
            _collapsed || available < 470 || (scale > 1.3 && available < 640);
        final ime = reduce && keyboard > 0
            ? 1.0
            : (keyboard / (expanded - collapsed)).clamp(0.0, 1.0);

        return _HeaderExtent(compact: compact, ime: ime, child: header);
      },
    );
  }
}

class _HeaderExtent extends InheritedWidget {
  const _HeaderExtent({
    required this.compact,
    required this.ime,
    required super.child,
  });
  final bool compact;
  final double ime;

  @override
  bool updateShouldNotify(_HeaderExtent oldWidget) =>
      compact != oldWidget.compact || ime != oldWidget.ime;
}
