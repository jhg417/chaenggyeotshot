import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_models.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_widgets.dart';

void main() {
  testWidgets(
    'stale free discovery clearly labels previous photos and original proposed name',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RecordAiResultView(
                result: RecordAiResult(
                  itemId: 1,
                  state: RecordAiResultState.stale,
                  origin: RecordResultOrigin.openDiscovery,
                  comparisonName: '내 검은 겉옷',
                  originalName: '재킷',
                  comparisonHint: '검정',
                  original: AnalysisVerdict.seen,
                  override: AnalysisVerdict.uncertain,
                  bundle: RecordBundleItemEvidence(
                    aggregationVersion: 'any_seen_v1',
                    findings: [
                      RecordPhotoFinding(
                        slot: 'P2',
                        photoId: 'a' * 48,
                        kindKey: 'C1',
                        verdict: AnalysisVerdict.seen,
                        reason: '접힌 겉옷',
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('지난 분석 · 저장 당시 사진·대조 정보와 일치하지 않아요.'), findsOneWidget);
      await tester.tap(find.text('판정 상세'));
      await tester.pumpAndSettle();
      expect(find.text('원래 AI 제안 이름: 재킷'), findsOneWidget);
      expect(find.text('당시 대조 이름: 내 검은 겉옷'), findsOneWidget);
      expect(find.textContaining('이전 분석 사진 2'), findsOneWidget);
      expect(find.text('출처: 자유 품목 · 출발 사진 목록 생성'), findsOneWidget);
      expect(find.textContaining('any_seen_v1'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('legacy format3 item preserves its past analysis source', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: RecordAiResultView(
              result: RecordAiResult(
                itemId: 1,
                state: RecordAiResultState.result,
                origin: RecordResultOrigin.legacySingle,
                kindLabel: '칫솔',
                original: AnalysisVerdict.seen,
                reason: '칫솔 형태',
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('판정 상세'));
    await tester.pumpAndSettle();
    expect(find.text('출처: 지난 분석 · 단일 사진'), findsOneWidget);
    expect(find.text('당시 종류: 칫솔'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
