import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_models.dart';
import 'package:chaenggyeotshot/features/records/record_pages.dart';
import 'package:chaenggyeotshot/features/records/inspection_record.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_widgets.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

void main() {
  RecordEvidence savedPhotos() => RecordEvidence(
    format: 3,
    photoStatus: RecordPhotoStatus.saved,
    comparisonState: 'failed',
    comparisonFailureCode: 'timeout',
    bundle: RecordBundleAttachment(
      setId: '1' * 48,
      confirmedAtUtcMs: 1000,
      utcOffsetMinutes: 540,
      photos: [
        for (final id in ['a', 'b', 'c'])
          RecordBundlePhoto(
            token: id * 48,
            status: RecordPhotoStatus.saved,
            photo: StagePhoto(
              id: id * 48,
              ownerId: 'alice',
              tripId: 1,
              stage: ChecklistStage.returning,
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
  test('archive reports only observed failures, once per saved photo', () {
    final reads = RecordPhotoReads();
    addTearDown(reads.dispose);
    final evidence = savedPhotos();
    const preview = RecordPhotoRead.thumbnail;
    const zoom = RecordPhotoRead.zoom;
    expect(reads.label(evidence), '기록 사진 3장');
    reads.report(1, preview, RecordReadState.loading);
    expect(reads.label(evidence, selected: 1), '기록 사진을 불러오는 중');
    reads.report(1, preview, RecordReadState.failed);
    reads.report(1, zoom, RecordReadState.failed);
    expect(reads.label(evidence), '기록 사진 3장 · 1장 읽기 불가');
    reads.report(2, preview, RecordReadState.failed);
    reads.report(3, preview, RecordReadState.failed);
    expect(reads.label(evidence), '기록 사진 3장 · 모두 읽기 불가');
    for (var i = 1; i <= 3; i++) {
      reads.report(i, preview, RecordReadState.readable);
    }
    expect(reads.label(evidence), '기록 사진 3장 · 1장 읽기 불가');
    reads.report(1, zoom, RecordReadState.readable);
    expect(reads.label(evidence), '기록 당시 사진 · 3장 보관');
    expect(evidence.bundle!.savedCount, 3);
    expect(
      reads.label(
        RecordEvidence(format: 3, photoStatus: RecordPhotoStatus.none),
      ),
      '사진 없는 점검 기록',
    );
  });

  testWidgets('live access belongs to photo details, not the saved analysis', (
    tester,
  ) async {
    final session = TripController(
      ownerId: 'alice',
      repository: _ArchiveRepository(),
    );
    final reads = RecordPhotoReads();
    addTearDown(session.dispose);
    addTearDown(reads.dispose);
    final evidence = savedPhotos();
    const preview = RecordPhotoRead.thumbnail;
    reads.report(1, preview, RecordReadState.readable);
    reads.report(2, preview, RecordReadState.failed);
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
                  selectedPhotoIndex: 1,
                ),
                RecordPhotoDetails(
                  evidence: evidence,
                  position: 1,
                  reads: reads,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('저장 당시 대조 상태: 실패'), findsOneWidget);
    expect(find.text('기록 사진 3장 · 1장 읽기 불가'), findsOneWidget);
    expect(find.text('사진 2 · 읽기 불가'), findsNothing);
    await tester.ensureVisible(find.text('당시 사진 정보'));
    await tester.tap(find.text('당시 사진 정보'));
    await tester.pumpAndSettle();
    expect(find.text('사진 1 · 정상'), findsOneWidget);
    expect(find.text('사진 2 · 읽기 불가'), findsOneWidget);
    expect(find.text('사진 3 · 미확인'), findsOneWidget);
    expect(find.text('사진 2 · 앨범'), findsOneWidget);
    expect(find.textContaining('앱 추가 시각'), findsOneWidget);
    expect(find.textContaining('묶음 확정 시각'), findsOneWidget);
    reads.report(2, preview, RecordReadState.loading);
    await tester.pump();
    expect(find.text('사진 2 · 불러오는 중'), findsOneWidget);
    reads.report(2, preview, RecordReadState.readable);
    reads.report(3, preview, RecordReadState.readable);
    await tester.pump();
    expect(find.text('사진 2 · 정상'), findsOneWidget);
    expect(find.text('기록 당시 사진 · 3장 보관'), findsOneWidget);
    expect(find.text('저장 당시 대조 상태: 실패'), findsOneWidget);
    expect(find.text('분석 실패는 물품이 없다는 판정이 아니에요.'), findsOneWidget);
  });

  testWidgets(
    'archive shows ordered omitted photos and distinguishes raw AI from original aggregate',
    (tester) async {
      final repository = _ArchiveRepository();
      final session = TripController(ownerId: 'alice', repository: repository);
      addTearDown(session.dispose);
      final result = RecordAiResult(
        itemId: 1,
        state: RecordAiResultState.result,
        original: AnalysisVerdict.seen,
        override: AnalysisVerdict.uncertain,
        bundle: RecordBundleItemEvidence(
          aggregationVersion: 'any_seen_v1',
          findings: [
            RecordPhotoFinding(
              slot: 'P1',
              photoId: 'a' * 48,
              kindKey: 'towel',
              verdict: AnalysisVerdict.seen,
              reason: '접힌 수건',
            ),
            RecordPhotoFinding(
              slot: 'P2',
              photoId: 'b' * 48,
              kindKey: 'towel',
              verdict: AnalysisVerdict.notSeen,
              reason: '수건이 보이지 않음',
            ),
            RecordPhotoFinding(
              slot: 'P3',
              photoId: 'c' * 48,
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
        results: {1: result},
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

      // With no image files, a photo's frozen observations must still work.
      repository.saved = InspectionRecordDetail(
        summary: const InspectionRecordSummary(
          id: 7,
          sourceTripId: 1,
          tripName: '이전 여행',
          stage: ChecklistStage.departure,
          savedAtUtcMs: 1000,
          savedOffsetMinutes: 540,
          totalItemCount: 1,
          targetCount: 1,
          completedCount: 0,
          sourceTripExists: false,
        ),
        items: const [
          PackingItem(id: 1, tripId: 1, name: '수건', quantity: 2, memo: ''),
        ],
        evidence: evidence,
      );
      await tester.pumpWidget(
        MaterialApp(home: RecordDetailPage(session: session, recordId: 7)),
      );
      await tester.pumpAndSettle();
      final shortcut = find.byKey(const Key('record-evidence-shortcut'));
      await tester.ensureVisible(shortcut);
      await tester.tap(shortcut);
      await tester.pumpAndSettle();
      expect(find.text('판단 불확실 1개'), findsOneWidget);
      expect(find.text('확인됨'), findsOneWidget);
      expect(find.text('사진 확대 보기'), findsNothing);
      await tester.tap(find.byKey(const Key('record-evidence-photo-1')));
      await tester.pumpAndSettle();
      expect(find.text('사진 2의 AI 판정'), findsOneWidget);
      expect(find.text('확인되지 않음'), findsOneWidget);
      expect(find.text('판단 불확실 1개'), findsOneWidget);
      final row = find.text('수건 · 2개');
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text('수건이 보이지 않음'), findsOneWidget);
      expect(find.text('접힌 수건'), findsNothing);
      expect(find.text('사용자 수정: 판단 불확실'), findsOneWidget);
      expect(find.text('기록 전체 · 원래 묶음 판정: 확인됨'), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing);
      expect(find.text('판정 수정'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}

class _ArchiveRepository implements TripRepository {
  late final InspectionRecordDetail saved;

  @override
  Future<InspectionRecordDetail> getInspectionRecord(
    String ownerId,
    int recordId,
  ) async => saved;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
