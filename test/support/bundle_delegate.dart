import 'package:chaenggyeotshot/features/bundles/bundle_repository.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_models.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/analysis/discovery_models.dart';

class BundleDelegate implements BundleRepository {
  BundleDelegate(this.inner);
  final BundleRepository inner;
  @override
  Future<BundlePhotoSet> getPhotoSet(
    String uid,
    int trip,
    ChecklistStage stage,
  ) => inner.getPhotoSet(uid, trip, stage);
  @override
  Future<BundlePhotoSet> publishPhotoSet(
    BundlePhotoSet expected,
    String key,
    List<StagePhoto> photos, {
    required bool Function() isCurrent,
  }) => inner.publishPhotoSet(expected, key, photos, isCurrent: isCurrent);
  @override
  Future<PendingPhotoSetRequest?> getPendingPhotoSetRequest() =>
      inner.getPendingPhotoSetRequest();
  @override
  Future<void> savePendingPhotoSetRequest(
    PendingPhotoSetRequest request, {
    required bool Function() isCurrent,
  }) => inner.savePendingPhotoSetRequest(request, isCurrent: isCurrent);
  @override
  Future<void> cancelPendingPhotoSetRequest(String uid, String key) =>
      inner.cancelPendingPhotoSetRequest(uid, key);
  @override
  Future<Set<String>> protectedBundlePhotoIds() =>
      inner.protectedBundlePhotoIds();
  @override
  Future<BundleAnalysisRequest> beginBundleAnalysis(
    String uid,
    int trip,
    ChecklistStage stage,
    String key,
    BundlePurpose purpose,
  ) => inner.beginBundleAnalysis(uid, trip, stage, key, purpose);
  @override
  Future<void> publishBundleAnalysis(
    BundleAnalysisRequest request,
    BundleAnalysisResponse response, {
    required bool Function() isCurrent,
  }) => inner.publishBundleAnalysis(request, response, isCurrent: isCurrent);
  @override
  Future<void> finishBundleAnalysis(
    String uid,
    String key,
    AnalysisRunState state, {
    String? failureCode,
  }) => inner.finishBundleAnalysis(uid, key, state, failureCode: failureCode);
  @override
  Future<void> interruptBundleAnalyses(String uid) =>
      inner.interruptBundleAnalyses(uid);
  @override
  Future<BundleAnalysisOverview> getBundleAnalysis(
    String uid,
    int trip,
    ChecklistStage stage,
  ) => inner.getBundleAnalysis(uid, trip, stage);
  @override
  Future<void> setBundleVerdict(
    String uid,
    int trip,
    ChecklistStage stage,
    BundleItemResult result,
    AnalysisVerdict? verdict, {
    required bool Function() isCurrent,
  }) => inner.setBundleVerdict(
    uid,
    trip,
    stage,
    result,
    verdict,
    isCurrent: isCurrent,
  );
  @override
  Future<BundleDiscoveryReview?> getBundleDiscoveryReview(
    String uid,
    int trip,
  ) => inner.getBundleDiscoveryReview(uid, trip);
  @override
  Future<DiscoveryReceipt> applyBundleDiscovery(
    BundleDiscoveryReview review,
    List<BundleDiscoveryChoice> choices, {
    required bool Function() isCurrent,
  }) => inner.applyBundleDiscovery(review, choices, isCurrent: isCurrent);
}
