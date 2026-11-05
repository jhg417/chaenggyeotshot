import 'dart:convert';
import 'dart:typed_data';

import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/analysis/firebase_analysis_gateway.dart';
import 'package:firebase_ai/firebase_ai.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('bundle sends all numbered images once with strict schema2 and no private context', () async {
    var calls = 0;
    final gateway = FirebaseAnalysisGateway(
      currentOwner: () => 'private-owner',
      generate: (input, contents, config) async {
        calls++;
        final payload = jsonEncode(contents.map((c) => c.toJson()).toList());
        expect(payload, contains('P1'));
        expect(payload, contains('P2'));
        expect(payload, isNot(contains('private-owner')));
        expect(RegExp('inlineData').allMatches(payload).length, 2);
        expect(config.maxOutputTokens, 6144);
        return GenerateContentResponse([
          Candidate(
            Content.text(
              jsonEncode({
                'schemaVersion': 2,
                'photos': [
                  {
                    'slot': 'P1',
                    'results': [
                      {
                        'kind': 'toothbrush',
                        'verdict': 'seen',
                        'reason': '칫솔 모양',
                      },
                    ],
                  },
                  {
                    'slot': 'P2',
                    'results': [
                      {
                        'kind': 'toothbrush',
                        'verdict': 'not_seen',
                        'reason': '확인되지 않음',
                      },
                    ],
                  },
                ],
              }),
            ),
            null,
            null,
            FinishReason.stop,
            null,
          ),
        ], null);
      },
    );
    final result = await (gateway as dynamic).analyzeBundle(
      ownerId: 'private-owner',
      kinds: [AnalysisKind.toothbrush],
      images: [
        Uint8List.fromList([137, 80, 78, 71]),
        Uint8List.fromList([137, 80, 78, 71]),
      ],
    );
    expect(result.aggregate(AnalysisKind.toothbrush), AnalysisVerdict.seen);
    expect(calls, 1);
  });
  test('bundle rejects invalid images before generation and partial response as a whole', () async {
    var calls = 0;
    final gateway = FirebaseAnalysisGateway(
      currentOwner: () => 'u',
      generate: (input, contents, config) async {
        calls++;
        return GenerateContentResponse([
          Candidate(
            Content.text('{"schemaVersion":2,"photos":[]}'),
            null,
            null,
            FinishReason.stop,
            null,
          ),
        ], null);
      },
    );
    Future<void> run(List<Uint8List> images) async =>
        (gateway as dynamic).analyzeBundle(
          ownerId: 'u',
          kinds: [AnalysisKind.towel],
          images: images,
        );
    await expectLater(
      run([Uint8List(4 * 1024 * 1024 + 1)]),
      throwsA(isA<AnalysisFailure>()),
    );
    expect(calls, 0);
    await expectLater(
      run([
        Uint8List.fromList([1]),
      ]),
      throwsA(isA<AnalysisFailure>()),
    );
    expect(calls, 1);
  });
}
