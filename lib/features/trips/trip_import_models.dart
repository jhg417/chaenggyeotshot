import 'dart:convert';

import 'trip_models.dart';
import 'trip_repository.dart' show RegistrationException;

class TripImportSource {
  TripImportSource({required this.trip, required List<PackingItem> items})
    : items = List<PackingItem>.unmodifiable(items);

  final Trip trip;
  final List<PackingItem> items;
}

class TripImportRequest {
  TripImportRequest({
    required this.ownerId,
    required this.requestId,
    required String name,
    required this.sourceTripId,
    required List<PackingItem> selectedItems,
    this.plan = const TripPlan(),
  }) : name = name.trim(),
       selectedItems = List<PackingItem>.unmodifiable(
         List<PackingItem>.of(selectedItems)
           ..sort((a, b) => a.id.compareTo(b.id)),
       );

  final String ownerId;
  final String requestId;
  final String name;
  final int sourceTripId;
  final List<PackingItem> selectedItems;
  final TripPlan plan;

  String get payload => jsonEncode([
    name,
    sourceTripId,
    [
      for (final item in selectedItems)
        [item.id, item.name, item.quantity, item.memo],
    ],
    if (!plan.isEmpty)
      [
        plan.destination.trim(),
        plan.startDateKey,
        plan.endDateKey,
        ?plan.weatherSelection,
      ],
  ]);
}

class TripImportReceipt {
  const TripImportReceipt.saved(Trip this.trip);
  const TripImportReceipt.deleted() : trip = null;

  final Trip? trip;
  bool get isDeleted => trip == null;
}

class TripImportStaleException extends RegistrationException {
  const TripImportStaleException()
    : super('이전 여행의 준비물 정보가 바뀌었어요. 선택한 준비물을 다시 확인해주세요.');
}
