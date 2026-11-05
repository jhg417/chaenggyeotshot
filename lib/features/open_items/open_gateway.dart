import 'dart:typed_data';

import '../bundles/bundle_models.dart';
import 'open_models.dart';

abstract interface class OpenAnalysisGateway {
  bool get configured;
  Future<OpenAnalysisResponse> analyzeOpen({
    required String ownerId,
    required BundlePurpose purpose,
    required List<OpenSubject> subjects,
    required List<Uint8List> images,
  });
}
