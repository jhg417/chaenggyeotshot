import 'dart:typed_data';

import '../bundles/bundle_gateway.dart';
import '../bundles/bundle_models.dart';
import '../open_items/open_gateway.dart';
import '../open_items/open_models.dart';
import 'analysis_models.dart';

abstract interface class AnalysisGateway {
  bool get configured;
  Future<AnalysisResponse> analyze(AnalysisInput input);
}

class UnavailableAnalysisGateway
    implements AnalysisGateway, BundleAnalysisGateway, OpenAnalysisGateway {
  const UnavailableAnalysisGateway();
  @override
  bool get configured => false;
  @override
  Future<AnalysisResponse> analyze(AnalysisInput input) async =>
      throw const AnalysisFailure('AI_NOT_CONFIGURED');

  @override
  Future<BundleAnalysisResponse> analyzeBundle({
    required String ownerId,
    required List<AnalysisKind> kinds,
    required List<Uint8List> images,
  }) async => throw const AnalysisFailure('AI_NOT_CONFIGURED');

  @override
  Future<OpenAnalysisResponse> analyzeOpen({
    required String ownerId,
    required BundlePurpose purpose,
    required List<OpenSubject> subjects,
    required List<Uint8List> images,
  }) async => throw const AnalysisFailure('AI_NOT_CONFIGURED');
}
