import '../analysis/analysis_models.dart';
import '../photos/photo_models.dart';
import '../bundles/bundle_models.dart';
import '../open_items/open_models.dart';
import 'trip_models.dart';

typedef ReturnReviewVerdictStamp = ({String? verdict, int? updatedAt});

class ReturnCheckReview {
  ReturnCheckReview({
    required this.ownerId,
    required this.tripId,
    required List<PackingItem> items,
    required this.photo,
    required this.analysis,
    required this.fingerprint,
    this.bundleAnalysis,
    this.openAnalysis,
    this.contextFingerprint,
    this.openVerdictStamps = const {},
  }) : allItems = List.unmodifiable(items);

  final String ownerId;
  final int tripId;

  /// Includes excluded items so numbers match the original order in records.
  final List<PackingItem> allItems;
  late final List<PackingItem> items = List.unmodifiable(
    allItems.where((item) => item.returnTarget),
  );
  final StagePhoto? photo;
  final AnalysisOverview analysis;
  final String fingerprint;
  final BundleAnalysisOverview? bundleAnalysis;
  final OpenOverview? openAnalysis;
  final String? contextFingerprint;
  final Map<(int, int), ReturnReviewVerdictStamp> openVerdictStamps;

  bool acceptsSavedVerdict(ReturnCheckReview next, OpenResult saved) {
    final key = (saved.analysisId, saved.itemId);
    final expected = (
      verdict: saved.override?.key,
      updatedAt: saved.userUpdatedAtUtcMs,
    );
    final nextById = {for (final item in next.items) item.id: item};
    return ownerId == next.ownerId &&
        tripId == next.tripId &&
        contextFingerprint != null &&
        contextFingerprint == next.contextFingerprint &&
        items.length == next.items.length &&
        items.every(
          (item) => nextById[item.id]?.returnChecked == item.returnChecked,
        ) &&
        openVerdictStamps.containsKey(key) &&
        next.openVerdictStamps[key] == expected &&
        openVerdictStamps.length == next.openVerdictStamps.length &&
        openVerdictStamps.entries.every(
          (entry) =>
              entry.key == key ||
              next.openVerdictStamps[entry.key] == entry.value,
        );
  }
}

class ReturnReviewStaleException implements Exception {
  const ReturnReviewStaleException();
  String get message => '사진이나 준비물 목록이 바뀌었어요. 현재 상태에서 다시 확인해주세요.';
}

abstract interface class ReturnCheckReviewRepository {
  Future<ReturnCheckReview> prepareReturnReview(String ownerId, int tripId);
  Future<List<PackingItem>> applyReturnReview(
    ReturnCheckReview review,
    Map<int, bool> choices, {
    required bool Function() isCurrent,
  });
}
