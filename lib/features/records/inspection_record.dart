import '../trips/trip_models.dart';
import 'record_evidence_models.dart';

class InspectionRecordSummary {
  const InspectionRecordSummary({
    required this.id,
    required this.sourceTripId,
    required this.tripName,
    required this.stage,
    required this.savedAtUtcMs,
    required this.savedOffsetMinutes,
    required this.totalItemCount,
    required this.targetCount,
    required this.completedCount,
    required this.sourceTripExists,
    this.evidenceSummary,
    this.evidenceError = false,
  });
  final int id,
      sourceTripId,
      savedAtUtcMs,
      savedOffsetMinutes,
      totalItemCount,
      targetCount,
      completedCount;
  final String tripName;
  final ChecklistStage stage;
  final bool sourceTripExists;
  final RecordEvidenceSummary? evidenceSummary;
  final bool evidenceError;
  int get incompleteCount => targetCount - completedCount;
  double get progress => targetCount == 0 ? 0 : completedCount / targetCount;
}

class InspectionRecordDetail {
  InspectionRecordDetail({
    required this.summary,
    required List<PackingItem> items,
    this.evidence,
    this.evidenceError = false,
  }) : items = List.unmodifiable(items);
  final InspectionRecordSummary summary;
  final List<PackingItem> items;
  final RecordEvidence? evidence;
  final bool evidenceError;
  List<PackingItem> get targets => items
      .where((item) => item.isTargetFor(summary.stage))
      .toList(growable: false);
}

class RecordCursor {
  const RecordCursor(this.savedAtUtcMs, this.id);
  final int savedAtUtcMs, id;
}

class RecordPage {
  RecordPage({required List<InspectionRecordSummary> records, this.nextCursor})
    : records = List.unmodifiable(records);
  final List<InspectionRecordSummary> records;
  final RecordCursor? nextCursor;
}

String stageLabel(ChecklistStage stage) =>
    stage == ChecklistStage.departure ? '출발' : '복귀';
String recordTime(InspectionRecordSummary record) {
  final date = DateTime.fromMillisecondsSinceEpoch(
    record.savedAtUtcMs,
    isUtc: true,
  ).add(Duration(minutes: record.savedOffsetMinutes));
  String pad(int value) => value.toString().padLeft(2, '0');
  final offset = record.savedOffsetMinutes;
  return '${date.year}.${pad(date.month)}.${pad(date.day)} ${pad(date.hour)}:${pad(date.minute)} (UTC${offset < 0 ? '-' : '+'}${pad(offset.abs() ~/ 60)}:${pad(offset.abs() % 60)})';
}
