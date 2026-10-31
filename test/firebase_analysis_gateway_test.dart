import 'dart:convert';
import 'dart:typed_data';

import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/analysis/firebase_analysis_gateway.dart';
import 'package:firebase_ai/firebase_ai.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  AnalysisInput input() => AnalysisInput(
    ownerId: 'private-uid',
    kinds: [AnalysisKind.toothbrush],
    image: Uint8List.fromList([137, 80, 78, 71]),
  );
  test(
    'default model uses Flash-Lite and MINIMAL without selection options',
    () async {
      expect(analysisModel, 'gemini-3.5-flash-lite');
      final gateway = FirebaseAnalysisGateway(
        currentOwner: () => 'private-uid',
        generate: (input, contents, config) async {
          expect(config.thinkingConfig!.thinkingLevel, ThinkingLevel.minimal);
          expect(config.thinkingConfig!.includeThoughts, isFalse);
          expect(config.maxOutputTokens, 4096);
          expect(config.responseMimeType, 'application/json');
          return GenerateContentResponse([
            Candidate(
              Content.text(
                '{"schemaVersion":1,"results":[{"kind":"toothbrush","verdict":"seen","reason":"칫솔 모양"}]}',
              ),
              null,
              null,
              FinishReason.stop,
              null,
            ),
          ], null);
        },
      );
      await gateway.analyze(input());
    },
  );
  test('SDK payload contains image and canonical kinds but no local owner or trip context', () async {
    String? payload;
    final gateway = FirebaseAnalysisGateway(
      currentOwner: () => 'private-uid',
      generate: (input, contents, config) async {
        payload = jsonEncode(contents.map((c) => c.toJson()).toList());
        expect(config.responseMimeType, 'application/json');
        expect(config.responseSchema, isNotNull);
        return GenerateContentResponse([
          Candidate(
            Content.text(
              '{"schemaVersion":1,"results":[{"kind":"toothbrush","verdict":"seen","reason":"칫솔 모양"}]}',
            ),
            null,
            null,
            FinishReason.stop,
            null,
          ),
        ], null);
      },
    );
    final result = await gateway.analyze(input());
    expect(
      result.findings[AnalysisKind.toothbrush]!.verdict,
      AnalysisVerdict.seen,
    );
    expect(payload, contains('image/png'));
    expect(payload, contains('toothbrush'));
    expect(payload, isNot(contains('private-uid')));
    expect(payload, isNot(contains('tripId')));
  });

  test('account mismatch blocks SDK call and SDK failure is sanitized without retry', () async {
    var uid = 'another-user';
    var calls = 0;
    final gateway = FirebaseAnalysisGateway(
      currentOwner: () => uid,
      generate: (input, contents, config) async {
        calls++;
        throw QuotaExceeded('secret raw provider response');
      },
    );
    await expectLater(
      () => gateway.analyze(input()),
      throwsA(
        isA<AnalysisFailure>().having((e) => e.code, 'code', 'SESSION_CHANGED'),
      ),
    );
    expect(calls, 0);
    uid = 'private-uid';
    await expectLater(
      () => gateway.analyze(input()),
      throwsA(
        isA<AnalysisFailure>()
            .having((e) => e.code, 'code', 'RATE_LIMITED')
            .having((e) => e.message, 'message', isNot(contains('secret'))),
      ),
    );
    expect(calls, 1);
  });
}
