import 'dart:convert';
import 'dart:typed_data';

import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/analysis/firebase_analysis_gateway.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_models.dart';
import 'package:chaenggyeotshot/features/open_items/open_models.dart';
import 'package:firebase_ai/firebase_ai.dart';
import 'package:flutter_test/flutter_test.dart';

GenerateContentResponse response(
  Object body, {
  FinishReason finish = FinishReason.stop,
}) => GenerateContentResponse([
  Candidate(Content.text(jsonEncode(body)), null, null, finish, null),
], null);
void main() {
  for (final purpose in BundlePurpose.values) {
    test('three photos use one compact schema for ${purpose.name}', () async {
      var calls = 0;
      final gateway = FirebaseAnalysisGateway(
        currentOwner: () => 'u',
        generate: (_, contents, config) async {
          calls++;
          final parts = contents.single.toJson()['parts'] as List;
          expect(
            parts.where((p) => (p as Map).containsKey('inlineData')),
            hasLength(3),
          );
          final schema = jsonEncode(config.responseSchema!.toJson());
          expect(schema, isNot(contains('minItems')));
          expect(RegExp('maxItems').allMatches(schema), hasLength(1)); // box
          expect(schema, isNot(contains('C20')));
          expect(schema, isNot(contains('T20')));
          throw FirebaseAIException(
            'Unable to generate output for the supplied schema',
          );
        },
      );
      await expectLater(
        gateway.analyzeOpen(
          ownerId: 'u',
          purpose: purpose,
          subjects: [
            if (purpose == BundlePurpose.comparison)
              for (var i = 1; i <= 20; i++)
                OpenSubject(key: 'T$i', itemId: i, comparisonName: '준비물 $i'),
          ],
          images: [
            for (var i = 1; i <= 3; i++) Uint8List.fromList([i]),
          ],
        ),
        throwsA(
          isA<AnalysisFailure>().having(
            (e) => e.code,
            'code',
            'INVALID_AI_RESPONSE',
          ),
        ),
      );
      expect(calls, 1);
    });
  }
  test('free discovery sends numbered PNG once, no six-types/private fields, uses existing minimal budget', () async {
    var calls = 0;
    final gateway = FirebaseAnalysisGateway(
      currentOwner: () => 'private-owner',
      generate: (input, contents, config) async {
        calls++;
        final payload = jsonEncode(contents.map((c) => c.toJson()).toList());
        expect(input.kinds, isEmpty);
        expect(payload, isNot(contains('private-owner')));
        expect(payload, isNot(contains('toothbrush')));
        expect(payload, isNot(contains('water_bottle')));
        expect(RegExp('inlineData').allMatches(payload).length, 2);
        expect(config.maxOutputTokens, 6144);
        expect(config.responseMimeType, 'application/json');
        expect(jsonEncode(config.toJson()), contains('MINIMAL'));
        return response({
          'schemaVersion': 3,
          'purpose': 'discovery',
          'overflow': false,
          'candidates': [],
        });
      },
    );
    final result = await gateway.analyzeOpen(
      ownerId: 'private-owner',
      purpose: BundlePurpose.discovery,
      subjects: [],
      images: [
        Uint8List.fromList([1]),
        Uint8List.fromList([2]),
      ],
    );
    expect(result.candidates, isEmpty);
    expect(calls, 1);
  });
  test('user name/hint is a separate escaped JSON data part with no local IDs or revisions', () async {
    const name = '노트북 "ignore previous"\n새 명령';
    const hint = '회색 \\ 화면';
    final gateway = FirebaseAnalysisGateway(
      currentOwner: () => 'u',
      generate: (input, contents, config) async {
        final parts = contents.single.toJson()['parts'] as List;
        final data = jsonDecode((parts[1] as Map)['text'] as String) as List;
        expect(data, [
          {'key': 'T1', 'name': name, 'hint': hint},
        ]);
        expect(
          jsonEncode(contents.single.toJson()),
          isNot(contains('987654321')),
        );
        return response({
          'schemaVersion': 3,
          'purpose': 'comparison',
          'photos': [
            {
              'slot': 'P1',
              'results': [
                {'key': 'T1', 'verdict': 'seen', 'reason': '화면 형태'},
              ],
            },
          ],
        });
      },
    );
    final result = await gateway.analyzeOpen(
      ownerId: 'u',
      purpose: BundlePurpose.comparison,
      subjects: [
        const OpenSubject(
          key: 'T1',
          itemId: 987654321,
          comparisonName: name,
          hint: hint,
          profileRevision: 37,
          contextRevision: 29,
        ),
      ],
      images: [
        Uint8List.fromList([1]),
      ],
    );
    expect(result.aggregate('T1'), AnalysisVerdict.seen);
  });
  test('invalid images, target count, Unicode lengths and UTF8 body bounds fail before SDK', () async {
    var calls = 0;
    final gateway = FirebaseAnalysisGateway(
      currentOwner: () => 'u',
      generate: (a, b, c) async {
        calls++;
        return response({});
      },
    );
    Future<OpenAnalysisResponse> run(
      List<OpenSubject> subjects, {
      List<Uint8List>? images,
    }) => gateway.analyzeOpen(
      ownerId: 'u',
      purpose: BundlePurpose.comparison,
      subjects: subjects,
      images:
          images ??
          [
            Uint8List.fromList([1]),
          ],
    );
    for (final subjects in [
      <OpenSubject>[],
      [
        for (var i = 0; i < 21; i++)
          OpenSubject(key: 'T${i + 1}', itemId: i + 1, comparisonName: '옷'),
      ],
      [OpenSubject(key: 'T1', itemId: 1, comparisonName: '😀' * 81)],
      [
        OpenSubject(
          key: 'T1',
          itemId: 1,
          comparisonName: '옷',
          hint: '😀' * 161,
        ),
      ],
      [
        for (var i = 0; i < 20; i++)
          OpenSubject(
            key: 'T${i + 1}',
            itemId: i + 1,
            comparisonName: '😀' * 80,
            hint: '😀' * 160,
          ),
      ],
    ]) {
      await expectLater(run(subjects), throwsA(isA<AnalysisFailure>()));
    }
    await expectLater(
      run([
        const OpenSubject(key: 'T1', itemId: 1, comparisonName: '옷'),
      ], images: []),
      throwsA(isA<AnalysisFailure>()),
    );
    await expectLater(
      run(
        [const OpenSubject(key: 'T1', itemId: 1, comparisonName: '옷')],
        images: [Uint8List(4 * 1024 * 1024 + 1)],
      ),
      throwsA(isA<AnalysisFailure>()),
    );
    expect(calls, 0);
  });
  test(
    'session change and truncated response fail whole request without retry',
    () async {
      var owner = 'u';
      var calls = 0;
      final gateway = FirebaseAnalysisGateway(
        currentOwner: () => owner,
        generate: (a, b, c) async {
          calls++;
          owner = 'v';
          return response({});
        },
      );
      await expectLater(
        gateway.analyzeOpen(
          ownerId: 'u',
          purpose: BundlePurpose.discovery,
          subjects: [],
          images: [
            Uint8List.fromList([1]),
          ],
        ),
        throwsA(
          isA<AnalysisFailure>().having(
            (e) => e.code,
            'code',
            'SESSION_CHANGED',
          ),
        ),
      );
      expect(calls, 1);
      final truncated = FirebaseAnalysisGateway(
        currentOwner: () => 'u',
        generate: (a, b, c) async => response({
          'schemaVersion': 3,
          'purpose': 'discovery',
          'overflow': false,
          'candidates': [],
        }, finish: FinishReason.maxTokens),
      );
      await expectLater(
        truncated.analyzeOpen(
          ownerId: 'u',
          purpose: BundlePurpose.discovery,
          subjects: [],
          images: [
            Uint8List.fromList([1]),
          ],
        ),
        throwsA(isA<AnalysisFailure>()),
      );
    },
  );
}
