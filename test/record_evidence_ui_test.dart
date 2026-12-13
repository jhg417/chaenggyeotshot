import 'dart:io';

import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_coordinator.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_files.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_models.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_widgets.dart';
import 'package:chaenggyeotshot/features/records/record_pages.dart';
import 'package:chaenggyeotshot/features/records/save_record_dialog.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_detail_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  for (final entry in {'ready': '후보 검토 대기', 'applied': '목록 추가 완료'}.entries) {
    testWidgets('stored discovery ${entry.key} displays its successful state', (
      t,
    ) async {
      final f = await _fixture(t);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RecordEvidencePanel(
              evidence: RecordEvidence(
                format: 1,
                photoStatus: RecordPhotoStatus.none,
                discoveryState: entry.key,
              ),
              evidenceError: false,
              session: f.session,
            ),
          ),
        ),
      );
      expect(find.text('저장 당시 출발 생성 상태: ${entry.value}'), findsOneWidget);
      expect(find.textContaining('요청 없음'), findsNothing);
    });
  }
  testWidgets(
    'record deletion remains accessible at 320px text two and keyboard 300px',
    (t) async {
      final f = await _fixture(t);
      final saved = await t.runAsync(
        () => f.db.saveInspectionRecord(
          'alice',
          f.trip.id,
          ChecklistStage.departure,
          'delete-layout',
        ),
      );
      await t.pumpWidget(
        MaterialApp(
          home: RecordDetailPage(
            session: f.session,
            recordId: saved!.summary.id,
          ),
        ),
      );
      await _drain(t);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('record-detail-menu')));
      await t.pumpAndSettle();
      await t.binding.setSurfaceSize(const Size(320, 568));
      t.platformDispatcher.textScaleFactorTestValue = 2;
      t.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(() async {
        await t.binding.setSurfaceSize(null);
        t.platformDispatcher.clearTextScaleFactorTestValue();
        t.view.resetViewInsets();
      });
      await t.tap(find.text('기록 삭제'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(
        find.widgetWithText(FilledButton, '삭제').hitTestable(),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(TextButton, '취소').hitTestable(),
        findsOneWidget,
      );
      await t.tap(find.widgetWithText(TextButton, '취소'));
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(
        (await t.runAsync(() => f.db.listInspectionRecords('alice')))!.records,
        hasLength(1),
      );
    },
  );

  testWidgets(
    'record without saved photos or verdicts has no evidence shortcut',
    (t) async {
      final f = await _fixture(t);
      await _open(t, f);
      await _saveAndDrain(
        t,
        f.session,
        find.byKey(const Key('record-confirm-save')),
      );
      await t.pumpAndSettle();
      final summary = (await t.runAsync(
        () => f.db.listInspectionRecords('alice'),
      ))!.records.single;
      await t.pumpWidget(
        MaterialApp(
          home: RecordDetailPage(
            session: f.session,
            recordId: summary.id,
            evidence: f.evidence,
          ),
        ),
      );
      await _drain(t);
      await t.pumpAndSettle();
      expect(find.text('수건'), findsOneWidget);
      expect(find.textContaining('유효 사진 판정'), findsNothing);
      expect(find.byKey(const Key('record-evidence-shortcut')), findsNothing);
      expect(find.byType(Checkbox), findsNothing);
      expect(
        (await t.runAsync(() => f.db.listItems('alice', f.trip.id)))!
            .single
            .departureChecked,
        isFalse,
      );
      expect(
        (await t.runAsync(() => f.db.listInspectionRecords('alice')))!
            .records
            .length,
        1,
      );
    },
  );

  testWidgets('duplicate frozen names keep stable references when filtering', (
    t,
  ) async {
    final f = await _fixture(t);
    await t.runAsync(() async {
      await f.db.updateItem('alice', f.trip.id, f.item.id, '수건', 1, '욕실 선반');
      await f.db.setDepartureChecked('alice', f.trip.id, f.item.id, true);
      await f.db.addItem('alice', f.trip.id, '수건', 1, '가방 안');
    });
    await _open(t, f);
    expect(find.text('수건 · 가방 안'), findsOneWidget);
    await _saveAndDrain(
      t,
      f.session,
      find.byKey(const Key('record-confirm-save')),
    );
    final summary = (await t.runAsync(
      () => f.db.listInspectionRecords('alice'),
    ))!.records.single;
    await t.pumpWidget(
      MaterialApp(
        home: RecordDetailPage(
          session: f.session,
          recordId: summary.id,
          evidence: f.evidence,
        ),
      ),
    );
    await _drain(t);
    await t.pumpAndSettle();
    expect(find.text('수건 · 항목 1'), findsOneWidget);
    expect(find.text('수건 · 항목 2'), findsOneWidget);
    await t.tap(find.byKey(const Key('record-filter-incomplete')));
    await t.pumpAndSettle();
    expect(find.text('수건 · 항목 1'), findsNothing);
    expect(find.text('수건 · 항목 2'), findsOneWidget);
    await t.tap(find.byKey(const Key('record-filter-all')));
    await t.pumpAndSettle();
    expect(find.text('수건 · 항목 1'), findsOneWidget);
    expect(find.text('수건 · 항목 2'), findsOneWidget);
    expect(find.byType(Checkbox), findsNothing);
  });

  testWidgets(
    'legacy unavailable photo notice is visible before opening evidence',
    (t) async {
      final f = await _fixture(t, photo: true);
      final saved = (await t.runAsync(() async {
        final draft = await f.db.prepareRecordEvidence(
          'alice',
          f.trip.id,
          ChecklistStage.departure,
        );
        return f.db.saveInspectionRecordEvidence(
          draft,
          'unavailable-legacy',
          photoStatus: RecordPhotoStatus.omittedUnavailable,
          isCurrent: () => true,
        );
      }))!;
      await t.pumpWidget(
        MaterialApp(
          home: RecordDetailPage(
            session: f.session,
            recordId: saved.summary.id,
            evidence: f.evidence,
          ),
        ),
      );
      await _drain(t);
      await t.pumpAndSettle();
      expect(find.text('기록 사진 제외 · 보관 불가'), findsOneWidget);
      expect(find.text('사진 판정: 확인됨'), findsNothing);
      await t.tap(find.byKey(const Key('record-evidence-shortcut')));
      await t.pumpAndSettle();
      expect(
        find.text(recordPhotoLabel(RecordPhotoStatus.omittedUnavailable)),
        findsOneWidget,
      );
      expect(find.text('확인됨'), findsOneWidget);
    },
  );

  for (final entry in {
    AnalysisRunState.cancelled: '취소',
    AnalysisRunState.interrupted: '중단',
    AnalysisRunState.discarded: '입력 변경으로 폐기',
    AnalysisRunState.failed: '실패',
  }.entries) {
    testWidgets(
      'collapsed record preserves ${entry.key.name} request state and prior verdict',
      (t) async {
        final f = await _fixture(t, photo: true);
        final saved = (await t.runAsync(() async {
          await f.db.beginAnalysis(
            'alice',
            f.trip.id,
            ChecklistStage.departure,
            'later',
          );
          await f.db.finishAnalysis(
            'alice',
            'later',
            entry.key,
            failureCode: 'CANCELLED',
          );
          final draft = await f.db.prepareRecordEvidence(
            'alice',
            f.trip.id,
            ChecklistStage.departure,
          );
          return f.db.saveInspectionRecordEvidence(
            draft,
            'state-${entry.key.name}',
            photoStatus: RecordPhotoStatus.omittedUnavailable,
            isCurrent: () => true,
          );
        }))!;
        await t.pumpWidget(
          MaterialApp(
            home: RecordDetailPage(
              session: f.session,
              recordId: saved.summary.id,
              evidence: f.evidence,
            ),
          ),
        );
        await _drain(t);
        await t.pumpAndSettle();
        expect(find.text('저장 당시 대조 상태: ${entry.value}'), findsOneWidget);
        expect(find.text('저장 당시 분석 실패 · 직접 체크 기록은 유지돼요.'), findsNothing);
        expect(
          saved.evidence!.results[f.item.id]!.original,
          AnalysisVerdict.seen,
        );
        expect(saved.items.single.departureChecked, isFalse);
      },
    );
  }

  testWidgets(
    'stored effective verdict stays separate from original and is read only',
    (t) async {
      await t.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: RecordAiResultView(
              result: RecordAiResult(
                itemId: 7,
                state: RecordAiResultState.result,
                kindKey: 'old_kind',
                kindLabel: '당시 종류',
                mappingRevision: 2,
                source: AnalysisResultSource.comparison,
                sourceLocalId: 4,
                original: AnalysisVerdict.seen,
                reason: '사진에서 확인한 당시 근거',
                override: AnalysisVerdict.uncertain,
                userUpdatedAtUtcMs: 1000,
                completedAtUtcMs: 500,
                model: 'stored-model',
                catalogVersion: 'old',
                promptVersion: 'old-prompt',
                schemaVersion: 1,
              ),
            ),
          ),
        ),
      );
      expect(find.text('사진 판정: 판단 불확실 · 사용자 수정'), findsOneWidget);
      expect(find.textContaining('사진에서 확인한 당시 근거'), findsNothing);
      await t.tap(find.text('판정 상세'));
      await t.pumpAndSettle();
      expect(find.text('원래 AI: 확인됨'), findsOneWidget);
      expect(find.textContaining('stored-model'), findsNothing);
      await t.tap(find.text('분석 정보'));
      await t.pumpAndSettle();
      expect(find.textContaining('stored-model'), findsOneWidget);
      expect(find.textContaining('당시 종류'), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing);
      expect(find.text('원래 값 복원'), findsNothing);
      expect(find.text('재분석'), findsNothing);
    },
  );
  testWidgets('unmapped and unanalyzed never become negative findings', (
    t,
  ) async {
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              RecordAiResultView(
                result: RecordAiResult(
                  itemId: 1,
                  state: RecordAiResultState.unmapped,
                ),
              ),
              RecordAiResultView(
                result: RecordAiResult(
                  itemId: 2,
                  state: RecordAiResultState.unanalyzed,
                  kindKey: 'towel',
                  kindLabel: '수건',
                  mappingRevision: 1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('사진 판정: 종류 미지정 / 지원 외'), findsOneWidget);
    expect(find.text('사진 판정: 미분석'), findsOneWidget);
    expect(find.textContaining('확인되지 않음'), findsNothing);
  });
  testWidgets(
    'changed snapshot requires fresh summary and a second explicit save',
    (t) async {
      final f = await _fixture(t);
      await _open(t, f);
      await t.runAsync(
        () => f.db.setDepartureChecked('alice', f.trip.id, f.item.id, true),
      );
      await _saveAndDrain(
        t,
        f.session,
        find.byKey(const Key('record-confirm-save')),
      );
      await t.pumpAndSettle();
      expect(
        (await t.runAsync(() => f.db.listInspectionRecords('alice')))!.records,
        isEmpty,
      );
      expect(find.textContaining('최신 요약을 확인'), findsOneWidget);
      expect(find.text('완료 1개 · 미완료 0개'), findsOneWidget);
      await _saveAndDrain(
        t,
        f.session,
        find.byKey(const Key('record-confirm-save')),
      );
      await t.pumpAndSettle();
      expect(
        (await t.runAsync(() => f.db.listInspectionRecords('alice')))!
            .records
            .length,
        1,
      );
    },
  );
  testWidgets(
    'missing source photo offers explicit omission and preserves AI text',
    (t) async {
      final f = await _fixture(t, photo: true);
      await _open(t, f);
      await _saveAndDrain(
        t,
        f.session,
        find.byKey(const Key('record-confirm-save')),
      );
      await t.pumpAndSettle();
      expect(find.text('사진 제외하고 저장'), findsOneWidget);
      expect(
        (await t.runAsync(() => f.db.listInspectionRecords('alice')))!.records,
        isEmpty,
      );
      await t.ensureVisible(find.text('사진 제외하고 저장'));
      await _saveAndDrain(t, f.session, find.text('사진 제외하고 저장'));
      await t.pumpAndSettle();
      final saved = await t.runAsync(() async {
        final summary = (await f.db.listInspectionRecords('alice'))
            .records
            .single;
        return f.db.getInspectionRecord('alice', summary.id);
      });
      expect(saved!.evidence!.photoStatus, RecordPhotoStatus.omittedByUser);
      expect(
        saved.evidence!.results[f.item.id]!.original,
        AnalysisVerdict.seen,
      );
      expect(saved.items.single.departureChecked, isFalse);
      await t.runAsync(
        () =>
            f.db.updateItem('alice', f.trip.id, f.item.id, '현재 이름', 5, '현재 메모'),
      );
      await t.pumpWidget(
        MaterialApp(
          home: RecordDetailPage(
            session: f.session,
            recordId: saved.summary.id,
            evidence: f.evidence,
          ),
        ),
      );
      await _drain(t);
      await t.pumpAndSettle();
      expect(find.text('수건'), findsOneWidget);
      expect(find.text('현재 이름'), findsNothing);
      expect(find.text('기록 사진 제외 · 사용자 선택'), findsOneWidget);
      expect(find.text('사진 판정: 확인됨'), findsNothing);
      await t.ensureVisible(find.byKey(const Key('record-evidence-shortcut')));
      await t.tap(find.byKey(const Key('record-evidence-shortcut')));
      await t.pumpAndSettle();
      expect(find.text('수건 · 1개'), findsOneWidget);
      expect(find.text('확인됨'), findsOneWidget);
      await t.ensureVisible(find.text('수건 · 1개'));
      await t.pumpAndSettle();
      await t.tap(find.text('수건 · 1개'));
      await t.pumpAndSettle();
      expect(find.textContaining('합성 근거'), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing);
    },
  );
  testWidgets(
    'legacy and attachment errors keep checks and deletion accessible',
    (t) async {
      final f = await _fixture(t);
      final saved = await t.runAsync(
        () => f.db.saveInspectionRecord(
          'alice',
          f.trip.id,
          ChecklistStage.departure,
          'old',
        ),
      );
      await t.pumpWidget(
        MaterialApp(
          home: RecordDetailPage(
            session: f.session,
            recordId: saved!.summary.id,
          ),
        ),
      );
      await _drain(t);
      await t.pumpAndSettle();
      expect(find.text('기존 체크 기록 · 사진/AI 미포함'), findsOneWidget);
      expect(find.text('수건'), findsOneWidget);
      expect(find.byIcon(Icons.radio_button_unchecked), findsOneWidget);
      await t.tap(find.byKey(const Key('record-detail-menu')));
      await t.pumpAndSettle();
      await t.tap(find.text('기록 삭제'));
      await t.pumpAndSettle();
      expect(find.textContaining('보관 사진·판정도 삭제'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, '삭제'), findsOneWidget);
      await t.tap(find.text('취소'));
      await t.pumpAndSettle();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RecordEvidencePanel(
              evidence: null,
              evidenceError: true,
              session: f.session,
            ),
          ),
        ),
      );
      expect(find.textContaining('기록 첨부를 읽을 수 없어요'), findsOneWidget);
      expect(find.text('기존 체크 기록 · 사진/AI 미포함'), findsNothing);
    },
  );
  testWidgets('save actions accessible at 320px text two and keyboard 300px', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(320, 568));
    t.platformDispatcher.textScaleFactorTestValue = 2;
    t.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(() async {
      await t.binding.setSurfaceSize(null);
      t.platformDispatcher.clearTextScaleFactorTestValue();
      t.view.resetViewInsets();
    });
    final f = await _fixture(t);
    await _open(t, f, manual: true);
    expect(t.takeException(), isNull);
    await t.ensureVisible(find.byKey(const Key('record-confirm-save')));
    await t.pumpAndSettle();
    expect(
      find.byKey(const Key('record-confirm-save')).hitTestable(),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(FilledButton, '취소').hitTestable(),
      findsOneWidget,
    );
    await t.tap(find.widgetWithText(FilledButton, '취소'));
    await t.pumpAndSettle();
    expect(find.byType(SaveRecordPage), findsNothing);
  });
}

class _Fixture {
  _Fixture(
    this.root,
    this.db,
    this.trip,
    this.item,
    this.session,
    this.detail,
    this.evidence,
  );
  final Directory root;
  final SqliteTripRepository db;
  final Trip trip;
  final PackingItem item;
  final TripController session;
  final TripDetailController detail;
  final RecordEvidenceCoordinator evidence;
}

Future<_Fixture> _fixture(WidgetTester t, {bool photo = false}) async {
  final f = (await t.runAsync(() async {
    final root = await Directory.systemTemp.createTemp('record-ui-');
    final db = await SqliteTripRepository.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    final trip = await db.createTrip('alice', '여행');
    final item = await db.addItem('alice', trip.id, '수건', 1, '');
    if (photo) {
      final pending = PendingPhotoRequest(
        token: 'a' * 48,
        ownerId: 'alice',
        tripId: trip.id,
        stage: ChecklistStage.departure,
        source: PhotoSource.gallery,
        startedAtUtcMs: 10,
      );
      await db.beginPhotoRequest(pending);
      await db.commitPhoto(
        pending,
        StagePhoto(
          id: pending.token,
          ownerId: 'alice',
          tripId: trip.id,
          stage: pending.stage,
          source: pending.source,
          addedAtUtcMs: 10,
          utcOffsetMinutes: 540,
          info: const PhotoImageInfo(
            mimeType: 'image/png',
            byteLength: 20,
            width: 1,
            height: 1,
          ),
        ),
      );
      await db.setAnalysisKind('alice', trip.id, item.id, AnalysisKind.towel);
      final run = await db.beginAnalysis(
        'alice',
        trip.id,
        ChecklistStage.departure,
        'run',
      );
      await db.publishAnalysis(
        run,
        AnalysisResponse({
          AnalysisKind.towel: const AnalysisFinding(
            AnalysisVerdict.seen,
            '합성 근거',
          ),
        }),
        isCurrent: () => true,
      );
    }
    final session = TripController(ownerId: 'alice', repository: db);
    final detail = TripDetailController(session: session, trip: trip);
    await detail.load();
    return _Fixture(
      root,
      db,
      trip,
      item,
      session,
      detail,
      RecordEvidenceCoordinator(
        repository: db,
        files: RecordEvidenceFiles(PhotoFileStore(root)),
      ),
    );
  }))!;
  addTearDown(() async {
    await t.pumpWidget(const SizedBox.shrink());
    var cleaned = false;
    f.evidence.cleanup().whenComplete(() => cleaned = true);
    for (var i = 0; i < 200 && !cleaned; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1)),
      );
      await t.pump();
    }
    expect(cleaned, isTrue);
    await t.runAsync(() async {
      f.evidence.dispose();
      f.detail.dispose();
      f.session.dispose();
      await f.db.close();
      await f.root.delete(recursive: true);
    });
  });
  return f;
}

Future<void> _open(WidgetTester t, _Fixture f, {bool manual = false}) async {
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => SaveRecordPage(
                  detail: f.detail,
                  evidence: manual ? null : f.evidence,
                ),
              ),
            ),
            child: const Text('열기'),
          ),
        ),
      ),
    ),
  );
  await t.tap(find.text('열기'));
  await _drain(t);
  await t.pumpAndSettle();
}

Future<void> _drain(WidgetTester t, {bool Function()? actionPending}) async {
  for (var frame = 0; frame < 300; frame++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await t.pump(const Duration(milliseconds: 10));
    final pending =
        (actionPending?.call() ?? false) ||
        find.byType(CircularProgressIndicator).evaluate().isNotEmpty ||
        find.text('저장 요약을 확인하는 중…').evaluate().isNotEmpty ||
        find.text('기록 저장 중…').evaluate().isNotEmpty;
    if (!pending) return;
  }
  fail('Record UI did not finish its observable read/save operation.');
}

Future<void> _saveAndDrain(
  WidgetTester tester,
  TripController session,
  Finder button,
) async {
  await tester.tap(button);
  await _drain(tester, actionPending: () => session.mutating);
}
