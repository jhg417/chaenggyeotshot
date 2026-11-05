import 'dart:typed_data';

import 'package:chaenggyeotshot/features/analysis/analysis_gateway.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_coordinator.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_models.dart';
import 'package:chaenggyeotshot/features/open_items/open_gateway.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('disabled Firebase retains the open protocol while refusing all generation paths', () async {
    const unavailable = UnavailableAnalysisGateway();
    final bundle = bundleGateway(unavailable);
    expect(bundle, isNotNull);
    expect(bundle, isA<OpenAnalysisGateway>());
    expect(bundle!.configured, isFalse);
    final failure = throwsA(
      isA<AnalysisFailure>().having((e) => e.code, 'code', 'AI_NOT_CONFIGURED'),
    );
    await expectLater(
      unavailable.analyze(
        AnalysisInput(ownerId: 'u', kinds: [], image: Uint8List(0)),
      ),
      failure,
    );
    await expectLater(
      bundle.analyzeBundle(ownerId: 'u', kinds: [], images: []),
      failure,
    );
    await expectLater(
      (bundle as OpenAnalysisGateway).analyzeOpen(
        ownerId: 'u',
        purpose: BundlePurpose.discovery,
        subjects: [],
        images: [],
      ),
      failure,
    );
  });
}
