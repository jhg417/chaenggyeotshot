import 'analysis_models.dart';
import 'discovery_models.dart';

abstract interface class DepartureDiscoveryRepository {
  Future<DiscoveryRequest> beginDiscovery(
    String ownerId,
    int tripId,
    String requestId,
  );
  Future<void> publishDiscovery(
    DiscoveryRequest request,
    AnalysisResponse response, {
    required bool Function() isCurrent,
  });
  Future<void> finishDiscovery(
    String ownerId,
    String requestId,
    DiscoveryState state, {
    String? failureCode,
  });
  Future<void> interruptDiscoveries(String ownerId);
  Future<DiscoveryReview?> getDiscoveryReview(String ownerId, int tripId);
  Future<DiscoveryReceipt> applyDiscovery(
    DiscoveryReview review,
    List<DiscoveryChoice> choices, {
    required bool Function() isCurrent,
  });
}
