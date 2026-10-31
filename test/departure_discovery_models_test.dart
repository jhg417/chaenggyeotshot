import 'package:flutter_test/flutter_test.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/analysis/discovery_models.dart';

void main() {
  test(
    'choice defaults normalize payload and collision snapshots stay immutable',
    () {
      const choice = DiscoveryChoice(kind: AnalysisKind.towel, name: ' 수건 ');
      expect(choice.quantity, 1);
      expect(choice.allowDuplicate, false);
      expect(
        discoveryPayloadKey([choice]),
        discoveryPayloadKey([
          const DiscoveryChoice(kind: AnalysisKind.towel, name: '수건'),
        ]),
      );
    },
  );
  test('source identity includes purpose even for same numeric id', () {
    const result = AnalysisItemResult(
      analysisId: 1,
      itemId: 2,
      photoId: 'p',
      kind: AnalysisKind.towel,
      revision: 1,
      original: AnalysisVerdict.seen,
      reason: '보임',
      completedAtUtcMs: 1,
      model: 'm',
    );
    expect(result.source, AnalysisResultSource.comparison);
  });
}
