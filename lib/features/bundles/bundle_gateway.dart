import 'dart:typed_data';

import '../analysis/analysis_models.dart';
import 'bundle_models.dart';

/// One generation for the entire ordered set. Database identities stay local.
abstract interface class BundleAnalysisGateway {
  bool get configured;
  Future<BundleAnalysisResponse> analyzeBundle({
    required String ownerId,
    required List<AnalysisKind> kinds,
    required List<Uint8List> images,
  });
}
