import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../features/trips/trip_cover_picker.dart' show showCoverCredit;
import '../features/trips/trip_cover_widgets.dart';
import '../features/trips/trip_models.dart';

/// The cover belongs to the navigation header. Record evidence stays in the list.
class TripSheetHeader extends StatelessWidget {
  const TripSheetHeader({
    super.key,
    required this.trip,
    required this.title,
    required this.onBack,
    this.scope,
    this.eyebrow,
    this.onChooseTrip,
    this.action,
    this.showTrip = false,
    this.compact = false,
  });
  final Trip? trip;
  final String title;
  final String? scope, eyebrow;
  final VoidCallback? onBack, onChooseTrip;
  final Widget? action;
  final bool showTrip, compact;

  @override
  Widget build(BuildContext context) {
    final current = trip;
    final colors = Theme.of(context).colorScheme;
    final artwork = TripCoverArtwork(
      tripId: current?.id ?? 0,
      hasCover: current?.coverCredit != null,
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Stack(
        children: [
          Positioned.fill(child: artwork),
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x260c1720),
                    Color(0xaf18262f),
                    Color(0xff22282c),
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(12, 4, 12, compact ? 4 : 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: MaterialLocalizations.of(context)
                            .backButtonTooltip,
                        onPressed: onBack,
                        style: IconButton.styleFrom(
                          backgroundColor: const Color(0xaa25333b),
                          foregroundColor: Colors.white,
                        ),
                        icon: const Icon(
                          Icons.arrow_back_ios_new_rounded,
                          size: 20,
                        ),
                      ),
                      Expanded(
                        child: compact && showTrip && current != null
                            ? _TripSelector(
                                trip: current,
                                onChoose: onChooseTrip,
                              )
                            : Text(
                                scope ?? '',
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                      ),
                      if (action case final menu?)
                        menu
                      else
                        const SizedBox(width: 48),
                    ],
                  ),
                  if (!compact) ...[
                    SizedBox(height: showTrip ? 8 : 16),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        children: [
                          if (showTrip && current != null) ...[
                            Container(
                              width: 44,
                              height: 44,
                              padding: const EdgeInsets.all(1.5),
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white70,
                              ),
                              child: ClipOval(
                                child: TripCoverArtwork(
                                  tripId: current.id,
                                  hasCover: current.coverCredit != null,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                          ],
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (eyebrow != null)
                                  Text(
                                    eyebrow!,
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 12,
                                    ),
                                  ),
                                Semantics(
                                  header: true,
                                  child: Text(
                                    title,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: showTrip ? 22 : 30,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (showTrip && current != null)
                                  _TripSelector(
                                    trip: current,
                                    onChoose: onChooseTrip,
                                  ),
                              ],
                            ),
                          ),
                          if (showTrip &&
                              current?.coverCredit?.isNotEmpty == true)
                            IconButton(
                              tooltip: '표지 사진 출처',
                              onPressed: () => showCoverCredit(
                                context,
                                current!.coverCredit!,
                              ),
                              icon: Icon(
                                Icons.info_outline,
                                color: colors.surface,
                                size: 18,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TripSelector extends StatelessWidget {
  const _TripSelector({required this.trip, required this.onChoose});
  final Trip trip;
  final VoidCallback? onChoose;
  @override
  Widget build(BuildContext context) => InkWell(
    key: const Key('choose-chat-trip'),
    onTap: onChoose,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            trip.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 13),
          ),
        ),
        if (onChoose != null)
          const Icon(Icons.expand_more, size: 18, color: Colors.white),
      ],
    ),
  );
}
