import '../analysis/analysis_models.dart';
import '../photos/photo_models.dart';
import '../bundles/bundle_models.dart';
import '../open_items/open_models.dart';
import 'trip_models.dart';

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
  }) : items = List.unmodifiable(items);

  final String ownerId;
  final int tripId;
  final List<PackingItem> items;
  final StagePhoto? photo;
  final AnalysisOverview analysis;
  final String fingerprint;
  final BundleAnalysisOverview? bundleAnalysis;
  final OpenOverview? openAnalysis;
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
