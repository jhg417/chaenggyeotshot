import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_models.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_widgets.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

void main() {
  testWidgets(
    'archive shows ordered omitted photos and distinguishes raw AI from original aggregate',
    (tester) async {
      final session = TripController(
        ownerId: 'alice',
        repository: _UnusedRepository(),
      );
      addTearDown(session.dispose);
      final result = RecordAiResult(
        itemId: 1,
        state: RecordAiResultState.result,
        original: AnalysisVerdict.seen,
        override: AnalysisVerdict.uncertain,
        bundle: RecordBundleItemEvidence(
          aggregationVersion: 'any_seen_v1',
          findings: [
            const RecordPhotoFinding(
              slot: 'P1',
              photoId: 'a',
              kindKey: 'towel',
              verdict: AnalysisVerdict.seen,
              reason: '접힌 수건',
            ),
            const RecordPhotoFinding(
              slot: 'P2',
              photoId: 'b',
              kindKey: 'towel',
              verdict: AnalysisVerdict.notSeen,
              reason: '수건이 보이지 않음',
            ),
            const RecordPhotoFinding(
              slot: 'P3',
              photoId: 'c',
              kindKey: 'towel',
              verdict: AnalysisVerdict.uncertain,
              reason: '천이 가려짐',
            ),
          ],
        ),
      );
      final evidence = RecordEvidence(
        format: 2,
        photoStatus: RecordPhotoStatus.omittedByUser,
        bundle: RecordBundleAttachment(
          setId: '1' * 48,
          confirmedAtUtcMs: 1000,
          utcOffsetMinutes: 540,
          photos: [
            for (final id in ['a', 'b', 'c'])
              RecordBundlePhoto(
                status: RecordPhotoStatus.omittedByUser,
                photo: StagePhoto(
                  id: id * 48,
                  ownerId: 'alice',
                  tripId: 1,
                  stage: ChecklistStage.departure,
                  source: PhotoSource.gallery,
                  addedAtUtcMs: 1000,
                  utcOffsetMinutes: 540,
                  info: const PhotoImageInfo(
                    mimeType: 'image/png',
                    byteLength: 10,
                    width: 1,
                    height: 1,
                  ),
                ),
              ),
          ],
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  RecordEvidencePanel(
                    evidence: evidence,
                    evidenceError: false,
                    session: session,
                  ),
                  RecordAiResultView(result: result),
                ],
              ),
            ),
          ),
        ),
      );
      expect(find.text('기록 당시 사진 3장 중 0장 보관'), findsOneWidget);
      expect(find.textContaining('사진 2 · 파일 제외'), findsOneWidget);
      await tester.ensureVisible(find.text('판정 상세'));
      await tester.tap(find.text('판정 상세'));
      await tester.pumpAndSettle();
      expect(find.text('원래 묶음 판정: 확인됨'), findsOneWidget);
      expect(find.textContaining('사진 2 · 원래 AI: 확인되지 않음'), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}

class _UnusedRepository implements TripRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
