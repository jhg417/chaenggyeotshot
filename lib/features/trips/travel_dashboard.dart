import 'package:flutter/material.dart';

import 'first_journey.dart';
import 'journey_home.dart';
import 'journey_style.dart';
import 'trip_models.dart';
export 'trip_cover_widgets.dart' show travelCountdown;

String? travelDates(TripPlan plan) {
  final start = plan.startDate;
  final end = plan.endDate;
  if (start == null || end == null) return null;
  return '${start.year}. ${start.month}. ${start.day}. – ${end.year}. ${end.month}. ${end.day}.';
}

Trip? chooseDashboardTrip(List<Trip> trips, int? selectedId, DateTime today) {
  final selected = trips.where((trip) => trip.id == selectedId).firstOrNull;
  if (selected != null) return selected;
  final active = trips
      .where((trip) => (trip.plan.daysUntilEnd(today) ?? -1) >= 0)
      .toList();
  active.sort((a, b) {
    final order = a.plan
        .daysUntilStart(today)!
        .compareTo(b.plan.daysUntilStart(today)!);
    return order == 0 ? b.id.compareTo(a.id) : order;
  });
  return active.firstOrNull ?? trips.lastOrNull;
}

class TravelDashboard extends StatelessWidget {
  const TravelDashboard({
    super.key,
    required this.trip,
    required this.today,
    required this.onCreate,
    required this.onChoose,
    required this.onEdit,
    required this.onOpen,
    required this.initialStage,
    required this.tripMenu,
    this.onOpenList,
    this.onOpenCover,
    this.onRecords,
    this.onLatestRecord,
    this.accountMenu,
    this.loading = false,
    this.readFailed = false,
    this.buildOverview,
    this.tools = const [],
  });

  final Trip? trip;
  final DateTime today;
  final VoidCallback? onCreate;
  final VoidCallback? onChoose;
  final VoidCallback? onEdit;
  final ValueChanged<ChecklistStage>? onOpenList;
  final ValueChanged<ChecklistStage>? onOpenCover;
  final VoidCallback? onRecords;
  final VoidCallback? onLatestRecord;
  final ValueChanged<ChecklistStage>? onOpen;
  final ChecklistStage initialStage;
  final Widget? tripMenu;
  final Widget? accountMenu;
  final bool loading;
  final bool readFailed;
  final Widget Function(Widget cover)? buildOverview;
  final List<Widget> tools;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final trip = this.trip;
    if (trip == null && !loading && !readFailed) {
      return FirstJourney(
        key: const Key('travel-dashboard'),
        onCreate: onCreate,
      );
    }
    return Padding(
      padding: trip == null
          ? const EdgeInsets.fromLTRB(20, 10, 20, 24)
          : tools.isEmpty
          ? EdgeInsets.zero
          : const EdgeInsets.only(bottom: 24),
      child: Column(
        key: const Key('travel-dashboard'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (trip == null) ...[
            Semantics(
              header: true,
              child: Text('여행 요약', style: theme.textTheme.headlineLarge),
            ),
            const SizedBox(height: 16),
            if (loading) const Center(child: CircularProgressIndicator()),
          ] else ...[
            JourneyHome(
              trip: trip,
              menu: tripMenu,
              buildOverview: buildOverview,
              accountMenu: accountMenu,
              onChooseTrip: onChoose,
              initialStage: initialStage,
              today: today,
              dates: journeyDates(trip.plan),
              onOpen: onOpen,
              onOpenList: onOpenList,
              onOpenCover: onOpenCover,
              onRecords: onRecords,
              onLatestRecord: onLatestRecord,
              onSchedule: onEdit,
            ),
            if (tools.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(
                  spacing: 4,
                  runSpacing: 2,
                  children: [
                    for (final tool in tools)
                      OutlinedButtonTheme(
                        data: OutlinedButtonThemeData(
                          style: theme.outlinedButtonTheme.style?.copyWith(
                            side: const WidgetStatePropertyAll(BorderSide.none),
                          ),
                        ),
                        child: tool,
                      ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
