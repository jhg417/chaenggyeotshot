import '../analysis/analysis_models.dart';
import '../bundles/bundle_models.dart';
import '../trips/trip_models.dart';
import 'open_models.dart';

abstract interface class OpenRepository {
  Future<List<OpenProfile>> getOpenProfiles(
    String ownerId,
    int tripId,
    ChecklistStage stage,
  );
  Future<OpenProfile> saveOpenProfile(
    String ownerId,
    int tripId,
    int itemId,
    String comparisonName, {
    String hint = '',
    bool Function()? isCurrent,
  });
  Future<OpenRequest> beginOpenAnalysis(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    String requestId,
    BundlePurpose purpose, {
    List<int>? itemIds,
    List<OpenProfile>? expectedProfiles,
    String? expectedPhotoContextKey,
  });
  Future<void> publishOpenAnalysis(
    OpenRequest request,
    OpenAnalysisResponse response, {
    required bool Function() isCurrent,
  });
  Future<void> finishOpenAnalysis(
    String ownerId,
    String requestId,
    AnalysisRunState state, {
    String? failureCode,
  });
  Future<void> interruptOpenAnalyses(String ownerId);
  Future<OpenOverview> getOpenAnalysis(
    String ownerId,
    int tripId,
    ChecklistStage stage,
  );
  Future<void> setOpenVerdict(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    OpenResult expected,
    AnalysisVerdict? verdict, {
    required bool Function() isCurrent,
  });
  Future<OpenReview?> getOpenDiscoveryReview(String ownerId, int tripId);
  Future<OpenReceipt> applyOpenDiscovery(
    OpenReview review,
    List<OpenChoice> choices, {
    required bool Function() isCurrent,
  });
}
