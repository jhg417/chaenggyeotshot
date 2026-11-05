import 'package:flutter_test/flutter_test.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_models.dart';

void main() {
  test(
    'stale reference preserves source verdict but is excluded from valid count',
    () {
      final evidence = RecordEvidence(
        format: 3,
        photoStatus: RecordPhotoStatus.none,
        results: {
          1: const RecordAiResult(
            itemId: 1,
            state: RecordAiResultState.stale,
            origin: RecordResultOrigin.openComparison,
            comparisonName: '노트북',
            comparisonHint: '은색',
            original: AnalysisVerdict.seen,
            override: AnalysisVerdict.uncertain,
          ),
          2: const RecordAiResult(
            itemId: 2,
            state: RecordAiResultState.result,
            origin: RecordResultOrigin.legacySingle,
            original: AnalysisVerdict.seen,
          ),
        },
      );
      expect(evidence.resultCount, 1);
      expect(evidence.staleCount, 1);
      expect(evidence.results[1]!.effective, AnalysisVerdict.uncertain);
      expect(evidence.results[1]!.comparisonName, '노트북');
      expect(evidence.results[2]!.origin, RecordResultOrigin.legacySingle);
    },
  );
}
