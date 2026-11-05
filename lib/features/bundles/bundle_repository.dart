import '../analysis/analysis_models.dart';
import '../analysis/discovery_models.dart';
import '../photos/photo_models.dart';
import '../trips/trip_models.dart';
import 'bundle_models.dart';

abstract interface class BundleRepository {
  Future<BundlePhotoSet> getPhotoSet(
    String ownerId,
    int tripId,
    ChecklistStage stage,
  );
  Future<BundlePhotoSet> publishPhotoSet(
    BundlePhotoSet expected,
    String editKey,
    List<StagePhoto> photos, {
    required bool Function() isCurrent,
  });
  Future<PendingPhotoSetRequest?> getPendingPhotoSetRequest();
  Future<void> savePendingPhotoSetRequest(
    PendingPhotoSetRequest request, {
    required bool Function() isCurrent,
  });
  Future<void> cancelPendingPhotoSetRequest(String ownerId, String editKey);
  Future<Set<String>> protectedBundlePhotoIds();
  Future<BundleAnalysisRequest> beginBundleAnalysis(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    String requestId,
    BundlePurpose purpose,
  );
  Future<void> publishBundleAnalysis(
    BundleAnalysisRequest request,
    BundleAnalysisResponse response, {
    required bool Function() isCurrent,
  });
  Future<void> finishBundleAnalysis(
    String ownerId,
    String requestId,
    AnalysisRunState state, {
    String? failureCode,
  });
  Future<void> interruptBundleAnalyses(String ownerId);
  Future<BundleAnalysisOverview> getBundleAnalysis(
    String ownerId,
    int tripId,
    ChecklistStage stage,
  );
  Future<void> setBundleVerdict(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    BundleItemResult expected,
    AnalysisVerdict? verdict, {
    required bool Function() isCurrent,
  });
  Future<BundleDiscoveryReview?> getBundleDiscoveryReview(
    String ownerId,
    int tripId,
  );
  Future<DiscoveryReceipt> applyBundleDiscovery(
    BundleDiscoveryReview review,
    List<BundleDiscoveryChoice> choices, {
    required bool Function() isCurrent,
  });
}
