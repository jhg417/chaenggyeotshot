import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/records/inspection_record.dart';
import 'package:chaenggyeotshot/features/records/record_controller.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_coordinator.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_files.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_models.dart';
import 'package:chaenggyeotshot/features/records/record_pages.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_widgets.dart';
import 'package:chaenggyeotshot/features/records/save_record_dialog.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_detail_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  testWidgets(
    'timeline keeps photo height and reuses the verified thumbnail across filters',
    (tester) async {
      final fixture = await _fixture(tester, itemCount: 1, validPhoto: true);
      final attempt = RecordSaveAttempt(
        session: fixture.session,
        tripId: fixture.trip.id,
        stage: ChecklistStage.departure,
        evidence: fixture.evidence,
      );
      final record = (await tester.runAsync(attempt.save))!;
      attempt.dispose();
      await tester.pumpWidget(
        MaterialApp(
          home: RecordListPage(
            session: fixture.session,
            evidence: fixture.evidence,
          ),
        ),
      );
      final placeholder = find.byType(RecordPhotoPlaceholder);
      final image = find.bySemanticsLabel('저장 당시 점검 사진 크게 보기');
      for (var i = 0; i < 80 && placeholder.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 3)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      final initial = tester.getRect(placeholder);
      await _drain(tester);
      await tester.pumpAndSettle();
      expect(tester.getRect(image), initial);
      await tester.tap(find.text('복귀'));
      await _drain(tester);
      await tester.pumpAndSettle();
      expect(image, findsNothing);
      expect(placeholder, findsNothing);
      await tester.tap(find.text('출발'));
      await _drain(tester, pending: () => image.evaluate().isEmpty);
      expect(tester.getRect(image), initial);
      await tester.tap(find.text('복귀'));
      await _drain(tester);
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => fixture.evidence.files
            .objectFile(record.evidence!.photoToken!)
            .delete(),
      );
      await tester.tap(find.text('전체'));
      final message = find.text('기록 사진을 불러올 수 없어요.');
      await _drain(tester, pending: () => message.evaluate().isEmpty);
      expect(message, findsOneWidget);
      expect(image, findsNothing);
      expect(placeholder, findsNothing);
      expect(tester.getSize(message).height, lessThan(initial.height));
    },
  );

  testWidgets('attachment shortcut opens frozen evidence past a long list', (
    tester,
  ) async {
    final fixture = await _fixture(tester, itemCount: 105);
    final record = await _archive(tester, fixture);
    await _showRecord(tester, fixture, record);

    expect(find.text('기록 당시 사진 및 AI 판정').hitTestable(), findsOneWidget);
    expect(find.text('사진 판정: 확인됨'), findsNothing);
    expect(find.text('준비물 01'), findsOneWidget);

    await tester.tap(find.text('기록 당시 사진 및 AI 판정'));
    await tester.pumpAndSettle();
    expect(find.textContaining('기록 전체 · 유효 판정').hitTestable(), findsOneWidget);
    expect(find.text('준비물 01 · 1개'), findsOneWidget);
    expect(find.byType(Checkbox), findsNothing);
    await tester.tap(find.text('기록으로 돌아가기'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('준비물 105'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('준비물 105').hitTestable(), findsOneWidget);
    expect(
      (await tester.runAsync(
        () => fixture.db.listItems('alice', fixture.trip.id),
      ))!.every((item) => !item.departureChecked && !item.returnChecked),
      isTrue,
    );
    expect(
      (await tester.runAsync(() => fixture.db.listInspectionRecords('alice')))!
          .records,
      hasLength(1),
    );
  });

  for (final entry in {
    RecordPhotoStatus.omittedByUser: '기록 사진 제외 · 사용자 선택',
    RecordPhotoStatus.omittedUnavailable: '기록 사진 제외 · 보관 불가',
  }.entries) {
    testWidgets('${entry.key.name} remains distinct above a long frozen list', (
      tester,
    ) async {
      final fixture = await _fixture(tester);
      final record = await _archive(tester, fixture, status: entry.key);
      await _showRecord(tester, fixture, record);

      expect(find.text(entry.value).hitTestable(), findsOneWidget);
      expect(find.text('사진 판정: 확인됨'), findsNothing);
      expect(find.text('기록 당시 사진 및 AI 판정').hitTestable(), findsOneWidget);
    });
  }

  testWidgets('unsaved response warning stays above a long frozen list', (
    tester,
  ) async {
    final fixture = await _fixture(tester);
    await tester.runAsync(
      () => fixture.db.beginAnalysis(
        'alice',
        fixture.trip.id,
        ChecklistStage.departure,
        'pending',
      ),
    );
    final record = await _archive(tester, fixture);
    await _showRecord(tester, fixture, record);

    expect(
      find.text('저장 당시 새 결과가 아직 확정되지 않았어요.').hitTestable(),
      findsOneWidget,
    );
    expect(find.text('사진 판정: 확인됨'), findsNothing);
    expect(
      record.evidence!.results.values.first.original,
      AnalysisVerdict.seen,
    );
  });

  testWidgets('long record shortcut stays usable at 320dp and text two', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    final fixture = await _fixture(tester);
    final record = await _archive(tester, fixture);
    await _showRecord(tester, fixture, record);
    await tester.scrollUntilVisible(
      find.byKey(const Key('record-evidence-shortcut')),
      150,
    );
    await tester.ensureVisible(
      find.byKey(const Key('record-evidence-shortcut')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('record-evidence-shortcut')));
    await tester.pump();
    await _drain(tester);
    await tester.pumpAndSettle();

    expect(find.text('점검의 순간').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(
      (await tester.runAsync(() => fixture.db.listInspectionRecords('alice')))!
          .records,
      hasLength(1),
    );
  });

  for (final entry in {
    AnalysisRunState.cancelled: '취소',
    AnalysisRunState.interrupted: '중단',
    AnalysisRunState.discarded: '입력 변경으로 폐기',
    AnalysisRunState.failed: '실패',
  }.entries) {
    testWidgets('${entry.key.name} stays visible before long record items', (
      tester,
    ) async {
      final fixture = await _fixture(tester);
      await tester.runAsync(() async {
        await fixture.db.beginAnalysis(
          'alice',
          fixture.trip.id,
          ChecklistStage.departure,
          'later',
        );
        await fixture.db.finishAnalysis(
          'alice',
          'later',
          entry.key,
          failureCode: 'CANCELLED',
        );
      });
      final record = await _archive(tester, fixture);
      await _showRecord(tester, fixture, record);

      expect(
        find.text('저장 당시 대조 상태: ${entry.value}').hitTestable(),
        findsOneWidget,
      );
      expect(
        record.evidence!.results.values.first.original,
        AnalysisVerdict.seen,
      );
      expect(find.text('사진 판정: 확인됨'), findsNothing);
    });
  }

  testWidgets(
    'photo failure actions stay near save after a long incomplete list and survive keyboard',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final fixture = await _fixture(tester);
      await _showSave(tester, fixture);
      await tester.tap(find.byKey(const Key('record-confirm-save')));
      await _drain(tester, pending: () => fixture.session.mutating);
      await tester.pumpAndSettle();

      expect(find.text('사진 제외하고 저장').hitTestable(), findsOneWidget);
      expect(
        (await tester.runAsync(
          () => fixture.db.listInspectionRecords('alice'),
        ))!.records,
        isEmpty,
      );

      tester.platformDispatcher.textScaleFactorTestValue = 2;
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(() {
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        tester.view.resetViewInsets();
      });
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('사진 제외하고 저장'));
      await tester.tap(find.text('사진 제외하고 저장'));
      await _drain(tester, pending: () => fixture.session.mutating);
      await tester.pumpAndSettle();

      final records = (await tester.runAsync(
        () => fixture.db.listInspectionRecords('alice'),
      ))!.records;
      expect(records, hasLength(1));
      final saved = (await tester.runAsync(
        () => fixture.db.getInspectionRecord('alice', records.single.id),
      ))!;
      expect(saved.evidence!.photoStatus, RecordPhotoStatus.omittedByUser);
      expect(saved.items, hasLength(37));
      expect(saved.items.every((item) => !item.departureChecked), isTrue);
    },
  );

  testWidgets(
    'read failure remains visible when recorded photo details are collapsed',
    (tester) async {
      final fixture = await _fixture(tester, itemCount: 1, validPhoto: true);
      final attempt = RecordSaveAttempt(
        session: fixture.session,
        tripId: fixture.trip.id,
        stage: ChecklistStage.departure,
        evidence: fixture.evidence,
      );
      final record = (await tester.runAsync(attempt.save))!;
      attempt.dispose();
      await tester.runAsync(
        () => fixture.evidence.files
            .objectFile(record.evidence!.photoToken!)
            .delete(),
      );
      await _showRecord(tester, fixture, record);
      await tester.tap(find.text('기록 당시 사진 및 AI 판정'));
      await tester.pump();
      await _drain(tester);
      await tester.pumpAndSettle();
      expect(find.text('기록 사진을 불러올 수 없어요.'), findsOneWidget);
      expect(find.text('저장된 사진 정보와 AI 판정은 유지돼요.'), findsOneWidget);
      expect(find.text('기록 당시 사진 · 1장 보관'), findsNothing);
      expect(find.text('확인됨'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('기록 사진 1 · 읽기 오류').hitTestable(), findsOneWidget);
      expect(find.text('기록 사진을 불러올 수 없어요.'), findsNothing);
      expect(find.textContaining('기록 사진 1장 · 읽기 불가'), findsOneWidget);
      expect(
        record.evidence!.results.values.first.original,
        AnalysisVerdict.seen,
      );

      await tester.runAsync(
        () => fixture.evidence.files.copy(
          record.evidence!.photo!,
          record.evidence!.photoToken!,
        ),
      );
      await tester.tap(find.text('기록 당시 사진 및 AI 판정'));
      await tester.pump();
      await _drain(tester);
      await tester.pumpAndSettle();
      await _scrollToPhotoDetails(tester);
      expect(find.text('기록 당시 사진 · 1장 보관'), findsOneWidget);
      expect(find.text('기록 사진 1 · 읽기 오류'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'zoom read failure survives cached thumbnail rebuild and collapsed detail',
    (tester) async {
      final fixture = await _fixture(
        tester,
        itemCount: 1,
        validPhoto: true,
        largePhoto: true,
      );
      final attempt = RecordSaveAttempt(
        session: fixture.session,
        tripId: fixture.trip.id,
        stage: ChecklistStage.departure,
        evidence: fixture.evidence,
      );
      final record = (await tester.runAsync(attempt.save))!;
      attempt.dispose();
      await _showRecord(tester, fixture, record);
      await tester.tap(find.text('기록 당시 사진 및 AI 판정'));
      await tester.pump();
      await _drain(tester);
      final thumbnail = find.byKey(const Key('record-photo-enlarge'));
      await _drain(
        tester,
        pending: () => !find
            .descendant(of: thumbnail, matching: find.byType(RawImage))
            .evaluate()
            .any((element) => (element.widget as RawImage).image != null),
      );
      await tester.runAsync(
        () => fixture.evidence.files
            .objectFile(record.evidence!.photoToken!)
            .delete(),
      );
      await Scrollable.ensureVisible(tester.element(thumbnail), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(thumbnail);
      await _drain(
        tester,
        pending: () => find.text('사진 1 · 파일 누락').evaluate().isEmpty,
      );
      await tester.pumpAndSettle();
      expect(find.text('사진 1 · 파일 누락'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      // The cached 512px image must not clear a failure of the independent 2048px read.
      expect(find.textContaining('읽기 오류'), findsNothing);
      await _scrollToPhotoDetails(tester);
      await tester.tap(find.text('당시 사진 정보'));
      await tester.pumpAndSettle();
      expect(find.text('사진 1 · 확대 불가'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('기록 사진 1 · 읽기 오류').hitTestable(), findsOneWidget);
      await tester.tap(find.text('기록 당시 사진 및 AI 판정'));
      await tester.pump();
      await _drain(tester);
      await tester.pumpAndSettle();
      expect(find.text('기록 사진 1 · 읽기 오류'), findsNothing);
      expect(find.text('기록 사진 1장 · 읽기 불가'), findsOneWidget);
      await tester.runAsync(
        () => fixture.evidence.files.copy(
          record.evidence!.photo!,
          record.evidence!.photoToken!,
        ),
      );
      final retry = find.text('사진 1 다시 읽기');
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await _drain(tester, pending: () => thumbnail.evaluate().isEmpty);
      await Scrollable.ensureVisible(tester.element(thumbnail), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(thumbnail);
      final zoomImage = find.byWidgetPredicate(
        (widget) => widget is Image && widget.semanticLabel == '저장 당시 점검 사진 확대',
      );
      await _drain(
        tester,
        pending: () => !find
            .descendant(of: zoomImage, matching: find.byType(RawImage))
            .evaluate()
            .any((element) => (element.widget as RawImage).image != null),
      );
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await _scrollToPhotoDetails(tester);
      expect(find.text('기록 당시 사진 · 1장 보관'), findsOneWidget);
      expect(find.text('기록 사진 1장 · 읽기 불가'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'record photo zoom keeps its independent copy and numbered context',
    (tester) async {
      final fixture = await _fixture(tester, itemCount: 1, validPhoto: true);
      final attempt = RecordSaveAttempt(
        session: fixture.session,
        tripId: fixture.trip.id,
        stage: ChecklistStage.departure,
        evidence: fixture.evidence,
      );
      final record = (await tester.runAsync(attempt.save))!;
      attempt.dispose();
      await _showRecord(tester, fixture, record);
      await tester.tap(find.text('기록 당시 사진 및 AI 판정'));
      await tester.pump();
      await _drain(tester);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('record-photo-enlarge')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('record-photo-enlarge')));
      await tester.pumpAndSettle();

      expect(find.text('기록 당시 사진 1'), findsOneWidget);
      expect(
        find.byKey(const Key('photo-zoom-in')).hitTestable(),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('photo-zoom-in')));
      await tester.tap(find.byKey(const Key('photo-zoom-fit')));
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('확인됨'), findsOneWidget);
      expect(find.text('사진 확대 보기'), findsOneWidget);
      expect(find.byKey(const Key('record-evidence-photo-0')), findsNothing);
      expect(find.byType(Checkbox), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}

class _Fixture {
  _Fixture(
    this.root,
    this.db,
    this.trip,
    this.session,
    this.detail,
    this.evidence,
  );
  final Directory root;
  final SqliteTripRepository db;
  final Trip trip;
  final TripController session;
  final TripDetailController detail;
  final RecordEvidenceCoordinator evidence;
}

Future<_Fixture> _fixture(
  WidgetTester tester, {
  int itemCount = 37,
  bool validPhoto = false,
  bool largePhoto = false,
}) async {
  final fixture = (await tester.runAsync(() async {
    final root = await Directory.systemTemp.createTemp('record-access-ui-');
    final db = await SqliteTripRepository.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    final trip = await db.createTrip('alice', '저장 당시 여행');
    PackingItem? first;
    for (var index = 1; index <= itemCount; index++) {
      final item = await db.addItem(
        'alice',
        trip.id,
        '준비물 ${index.toString().padLeft(2, '0')}',
        1,
        '',
      );
      first ??= item;
    }
    final source = PhotoFileStore(root);
    final token = 'a' * 48;
    var info = const PhotoImageInfo(
      mimeType: 'image/png',
      byteLength: 20,
      width: 1,
      height: 1,
    );
    if (validPhoto) {
      final recorder = largePhoto ? ui.PictureRecorder() : null;
      final ui.Canvas? canvas = recorder == null ? null : ui.Canvas(recorder);
      canvas?.drawColor(const Color(0xff345fc6), BlendMode.src);
      final picture = recorder?.endRecording();
      final image = await picture?.toImage(640, 800);
      final bytes = await image?.toByteData(format: ui.ImageByteFormat.png);
      info = await source.importPhoto(
        XFile.fromData(
          bytes?.buffer.asUint8List() ??
              base64Decode(
                'UklGRiIAAABXRUJQVlA4IBYAAAAwAQCdASoBAAEADsD+JaQAA3AAAAAA',
              ),
        ),
        token,
      );
      image?.dispose();
      picture?.dispose();
      await source.publish(token);
    }
    final pending = PendingPhotoRequest(
      token: token,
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
        id: token,
        ownerId: 'alice',
        tripId: trip.id,
        stage: pending.stage,
        source: pending.source,
        addedAtUtcMs: 10,
        utcOffsetMinutes: 540,
        info: info,
      ),
    );
    await db.setAnalysisKind('alice', trip.id, first!.id, AnalysisKind.towel);
    final run = await db.beginAnalysis(
      'alice',
      trip.id,
      ChecklistStage.departure,
      'original',
    );
    await db.publishAnalysis(
      run,
      AnalysisResponse({
        AnalysisKind.towel: const AnalysisFinding(
          AnalysisVerdict.seen,
          '기록 당시 합성 근거',
        ),
      }),
      isCurrent: () => true,
    );
    final session = TripController(ownerId: 'alice', repository: db);
    final detail = TripDetailController(session: session, trip: trip);
    await detail.load();
    return _Fixture(
      root,
      db,
      trip,
      session,
      detail,
      RecordEvidenceCoordinator(
        repository: db,
        files: RecordEvidenceFiles(source),
      ),
    );
  }))!;
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    var cleaned = false;
    fixture.evidence.cleanup().whenComplete(() => cleaned = true);
    for (var frame = 0; frame < 200 && !cleaned; frame++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1)),
      );
      await tester.pump();
    }
    expect(cleaned, isTrue);
    await tester.runAsync(() async {
      fixture.evidence.dispose();
      fixture.detail.dispose();
      fixture.session.dispose();
      await fixture.db.close();
      final resolved = fixture.root.absolute.path;
      if (!resolved.startsWith(Directory.systemTemp.absolute.path) ||
          !fixture.root.uri.pathSegments.any(
            (part) => part.startsWith('record-access-ui-'),
          )) {
        throw StateError('Unexpected synthetic record fixture directory');
      }
      await fixture.root.delete(recursive: true);
    });
  });
  return fixture;
}

Future<InspectionRecordDetail> _archive(
  WidgetTester tester,
  _Fixture fixture, {
  RecordPhotoStatus status = RecordPhotoStatus.omittedUnavailable,
}) async => (await tester.runAsync(() async {
  final draft = await fixture.db.prepareRecordEvidence(
    'alice',
    fixture.trip.id,
    ChecklistStage.departure,
  );
  return fixture.db.saveInspectionRecordEvidence(
    draft,
    'frozen-record',
    photoStatus: status,
    isCurrent: () => true,
  );
}))!;

Future<void> _showRecord(
  WidgetTester tester,
  _Fixture fixture,
  InspectionRecordDetail record,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: RecordDetailPage(
        session: fixture.session,
        recordId: record.summary.id,
        evidence: fixture.evidence,
      ),
    ),
  );
  await _drain(tester);
  await tester.pumpAndSettle();
}

Future<void> _scrollToPhotoDetails(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.text('당시 사진 정보'),
    150,
    scrollable: find
        .descendant(
          of: find.byKey(const Key('record-evidence-scroll')),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pumpAndSettle();
}

Future<void> _showSave(WidgetTester tester, _Fixture fixture) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => SaveRecordPage(
                  detail: fixture.detail,
                  evidence: fixture.evidence,
                ),
              ),
            ),
            child: const Text('기록 저장 열기'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('기록 저장 열기'));
  await _drain(tester);
  await tester.pumpAndSettle();
}

Future<void> _drain(WidgetTester tester, {bool Function()? pending}) async {
  for (var frame = 0; frame < 300; frame++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 10));
    if (!(pending?.call() ?? false) &&
        find.byType(CircularProgressIndicator).evaluate().isEmpty &&
        find.byType(RecordPhotoPlaceholder).evaluate().isEmpty &&
        find.text('저장 요약을 확인하는 중…').evaluate().isEmpty &&
        find.text('기록 저장 중…').evaluate().isEmpty) {
      return;
    }
  }
  fail('Record access fixture did not finish its read/save operation.');
}
