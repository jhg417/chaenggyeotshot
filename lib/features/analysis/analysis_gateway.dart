import 'analysis_models.dart';

abstract interface class AnalysisGateway {
  bool get configured;
  Future<AnalysisResponse> analyze(AnalysisInput input);
}

class UnavailableAnalysisGateway implements AnalysisGateway {
  const UnavailableAnalysisGateway();
  @override
  bool get configured => false;
  @override
  Future<AnalysisResponse> analyze(AnalysisInput input) async =>
      throw const AnalysisFailure('AI_NOT_CONFIGURED');
}
