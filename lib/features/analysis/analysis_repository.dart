import '../trips/trip_models.dart';
import 'analysis_models.dart';

abstract interface class AnalysisRepository {
  Future<AnalysisOverview> getAnalysis(
    String ownerId,
    int tripId,
    ChecklistStage stage,
  );
  Future<void> setAnalysisKind(
    String ownerId,
    int tripId,
    int itemId,
    AnalysisKind? kind,
  );
  Future<AnalysisRequest> beginAnalysis(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    String requestId,
  );
  Future<void> publishAnalysis(
    AnalysisRequest request,
    AnalysisResponse response, {
    required bool Function() isCurrent,
  });
  Future<void> finishAnalysis(
    String ownerId,
    String requestId,
    AnalysisRunState state, {
    String? failureCode,
  });
  Future<void> interruptAnalyses(String ownerId);
  Future<void> setAnalysisVerdict(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    AnalysisItemResult expected,
    AnalysisVerdict? verdict,
  );
}
