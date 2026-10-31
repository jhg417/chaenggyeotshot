import 'dart:convert';

import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('strict results are mapped by kind rather than result order', () {
    final result = parseAnalysisResponse(
      '{"schemaVersion":1,"results":[{"kind":"charger","verdict":"uncertain","reason":"가려짐"},{"kind":"toothbrush","verdict":"seen","reason":"칫솔 형태"}]}',
      [AnalysisKind.toothbrush, AnalysisKind.charger],
    );
    expect(
      result.findings[AnalysisKind.toothbrush]!.verdict,
      AnalysisVerdict.seen,
    );
    expect(
      result.findings[AnalysisKind.charger]!.verdict,
      AnalysisVerdict.uncertain,
    );
  });

  test(
    'missing duplicate unknown and invalid values never become not seen',
    () {
      for (final results in [
        <Object?>[],
        [
          {'kind': 'toothbrush', 'verdict': 'seen', 'reason': '보임'},
          {'kind': 'toothbrush', 'verdict': 'seen', 'reason': '보임'},
        ],
        [
          {'kind': 'towel', 'verdict': 'seen', 'reason': '보임'},
        ],
        [
          {'kind': 'toothbrush', 'verdict': 'done', 'reason': '보임'},
        ],
        [
          {'kind': 'toothbrush', 'verdict': 'seen', 'reason': '긴' * 121},
        ],
        [
          {'kind': 'toothbrush', 'verdict': 'seen', 'reason': 42},
        ],
      ]) {
        expect(
          () => parseAnalysisResponse(
            jsonEncode({'schemaVersion': 1, 'results': results}),
            [AnalysisKind.toothbrush],
          ),
          throwsA(isA<AnalysisFailure>()),
        );
      }
      for (final text in [
        'not json',
        '{"schemaVersion":2,"results":[]}',
        ' ' * 32769,
      ]) {
        expect(
          () => parseAnalysisResponse(text, [AnalysisKind.toothbrush]),
          throwsA(isA<AnalysisFailure>()),
        );
      }
    },
  );
}
