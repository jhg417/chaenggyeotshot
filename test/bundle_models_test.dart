import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_models.dart';

void main() {
  String body(List<Map<String, Object>> photos) =>
      jsonEncode({'schemaVersion': 2, 'photos': photos});
  Map<String, Object> row(String slot, String verdict) => {
    'slot': slot,
    'results': [
      {'kind': 'towel', 'verdict': verdict, 'reason': '수건 형태'},
    ],
  };
  test(
    'strict schema2 uses every photo and seen then uncertain then notSeen',
    () {
      for (final pair in [
        ('seen', 'not_seen', AnalysisVerdict.seen),
        ('uncertain', 'not_seen', AnalysisVerdict.uncertain),
        ('not_seen', 'not_seen', AnalysisVerdict.notSeen),
      ]) {
        final result = parseBundleAnalysisResponse(
          body([row('P1', pair.$1), row('P2', pair.$2)]),
          ['P1', 'P2'],
          [AnalysisKind.towel],
        );
        expect(result.aggregate(AnalysisKind.towel), pair.$3);
        expect(result.photoFindings.length, 2);
      }
    },
  );
  test('missing duplicate unknown and extra fields fail completely', () {
    for (final photos in [
      [row('P1', 'seen')],
      [row('P1', 'seen'), row('P1', 'not_seen')],
      [row('P1', 'seen'), row('P3', 'seen')],
      [
        {...row('P1', 'seen'), 'count': 2},
        row('P2', 'seen'),
      ],
    ]) {
      expect(
        () => parseBundleAnalysisResponse(
          body(photos),
          ['P1', 'P2'],
          [AnalysisKind.towel],
        ),
        throwsA(isA<AnalysisFailure>()),
      );
    }
    expect(
      () => parseBundleAnalysisResponse(
        body([row('P1', 'seen')]),
        ['P1'],
        [AnalysisKind.towel, AnalysisKind.charger],
      ),
      throwsA(isA<AnalysisFailure>()),
    );
    expect(
      () => parseBundleAnalysisResponse(
        body([
          {
            'slot': 'P1',
            'results': [
              {'kind': 'towel', 'verdict': 'seen', 'reason': '가' * 121},
            ],
          },
        ]),
        ['P1'],
        [AnalysisKind.towel],
      ),
      throwsA(isA<AnalysisFailure>()),
    );
  });
  test('schema version must be an integer, not floating point', () {
    expect(
      () => parseBundleAnalysisResponse(
        jsonEncode({
          'schemaVersion': 2.0,
          'photos': [row('P1', 'seen')],
        }),
        ['P1'],
        [AnalysisKind.towel],
      ),
      throwsA(isA<AnalysisFailure>()),
    );
  });
}
