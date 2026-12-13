import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/records/inspection_record.dart';
import 'package:chaenggyeotshot/features/records/record_pages.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_models.dart';
import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/journey_route_painter.dart';

import 'auth_ui_test.dart' show FakeAuth;
import 'record_controller_test.dart' show ControlledRecordRepository;

void main() {
  test(
    'trip chooser distinguishes duplicate date ranges without reordering',
    () {
      Trip london(int id, [int? year]) => Trip(
        id: id,
        name: '런던',
        itemCount: 0,
        plan: year == null
            ? const TripPlan()
            : TripPlan(
                startDate: DateTime(year, 12, 28),
                endDate: DateTime(year + 1, 1, 2),
              ),
      );
      final trips = [
        london(3, 2025),
        london(5, 2026),
        london(2),
        london(1, 2026),
      ];
      expect(tripChoiceDetails([trips.first]), isEmpty);
      expect(tripChoiceDetails(trips), {
        3: '2025-12-28 – 2026-01-02',
        5: '2026-12-28 – 2027-01-02 · 여행 #5',
        2: '여행 #2',
        1: '2026-12-28 – 2027-01-02 · 여행 #1',
      });
      expect(trips.map((t) => t.id), [3, 5, 2, 1]);
    },
  );

  test('same-minute deletion names the exact snapshot and archived photos', () {
    String message(int id, RecordEvidenceSummary? evidence) =>
        recordDeleteMessage(
          InspectionRecordSummary(
            id: id,
            sourceTripId: 5,
            tripName: '런던',
            stage: ChecklistStage.returning,
            savedAtUtcMs: 10000,
            savedOffsetMinutes: 540,
            totalItemCount: 7,
            completedCount: 3,
            targetCount: 5,
            sourceTripExists: true,
            evidenceSummary: evidence,
          ),
        );
    expect(message(12, null), contains('기록 #12 · 직접 체크 3/5 · 기록 사진 0장'));
    expect(
      message(
        13,
        const RecordEvidenceSummary(
          format: 1,
          photoStatus: RecordPhotoStatus.saved,
        ),
      ),
      contains('기록 #13 · 직접 체크 3/5 · 기록 사진 1장'),
    );
    expect(
      message(
        14,
        const RecordEvidenceSummary(
          format: 3,
          photoCount: 3,
          savedPhotoCount: 2,
          photoStatus: RecordPhotoStatus.saved,
        ),
      ),
      contains('기록 #14 · 직접 체크 3/5 · 기록 사진 2장'),
    );
  });

  setUpAll(sqfliteFfiInit);
  late SqliteTripRepository db;
  late ControlledRecordRepository repo;
  late FakeAuth auth;
  late Trip trip;
  late PackingItem towel;
  setUp(() async {
    db = await SqliteTripRepository.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    trip = await db.createTrip('alice', '제주 여행');
    towel = await db.addItem('alice', trip.id, '수건', 3, '숙소용');
    await db.addItem('alice', trip.id, '충전기', 1, '');
    await db.setDepartureChecked('alice', trip.id, towel.id, true);
    repo = ControlledRecordRepository(db);
    auth = FakeAuth()
      ..current = const AuthUser(id: 'alice', email: 'alice@example.com');
  });
  tearDown(() async {
    await auth.events.close();
    await db.close();
  });
  Future<void> start(WidgetTester t) async {
    await t.pumpWidget(ChaenggyeotshotApp(auth: auth, repository: repo));
    await t.pumpAndSettle();
  }

  Future<void> detail(WidgetTester t) async {
    await start(t);
    await t.tap(find.byKey(const Key('travel-library')));
    await t.pumpAndSettle();
    final card = find.byKey(Key('trip-card-${trip.id}'));
    if (card.hitTestable().evaluate().isEmpty) {
      await t.drag(find.byType(PageView), const Offset(600, 0));
      await t.pumpAndSettle();
    }
    await t.ensureVisible(card);
    await t.tap(card);
    await t.pumpAndSettle();
  }

  Future<void> openHistory(WidgetTester t) async {
    await t.tap(find.byKey(const Key('open-records')));
    await t.pumpAndSettle();
  }

  testWidgets(
    'trip scope menu has a clear barrier and closes before filtering',
    (t) async {
      final second = await db.createTrip('alice', '도쿄 여행');
      await db.addItem('alice', second.id, '우산', 1, '');
      final firstRecord = await db.saveInspectionRecord(
        'alice',
        trip.id,
        ChecklistStage.departure,
        'first-departure',
      );
      final secondRecord = await db.saveInspectionRecord(
        'alice',
        second.id,
        ChecklistStage.returning,
        'second-return',
      );
      await start(t);
      await openHistory(t);
      await t.tap(find.text('전체 여행'));
      await t.pumpAndSettle();
      final menu = find.byKey(const Key('record-trip-picker'));
      expect(ModalRoute.of(t.element(menu))?.barrierColor, isNull);
      await t.tap(find.byKey(ValueKey(('record-trip-scope', second.id))));
      await t.pumpAndSettle();
      expect(menu, findsNothing);
      expect(
        find.byKey(Key('record-${secondRecord.summary.id}')),
        findsOneWidget,
      );
      expect(find.byKey(Key('record-${firstRecord.summary.id}')), findsNothing);
      await t.tap(find.byKey(const Key('history-filter-departure')));
      await t.pumpAndSettle();
      expect(find.text('선택한 범위에 점검 기록이 없어요.'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'archive summary uses the saved return stage and handles no targets',
    (t) async {
      final session = TripController(ownerId: 'alice', repository: repo);
      addTearDown(session.dispose);
      for (final item in await db.listItems('alice', trip.id)) {
        await db.setReturnChecked('alice', trip.id, item.id, true);
      }
      final saved = await db.saveInspectionRecord(
        'alice',
        trip.id,
        ChecklistStage.returning,
        'all-return',
      );
      Widget page(int id) => MaterialApp(
        home: RecordDetailPage(
          key: ValueKey(id),
          session: session,
          recordId: id,
        ),
      );
      await t.pumpWidget(page(saved.summary.id));
      await t.pumpAndSettle();
      expect(find.text('복귀 직접 점검 2/2개'), findsOneWidget);
      expect(find.text('모든 점검 대상 확인 완료'), findsOneWidget);
      expect(find.text('당시 출발 · 미확인'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) => widget is Icon && widget.semanticLabel == '복귀 확인 완료',
        ),
        findsNWidgets(2),
      );
      final routePaint = find.byWidgetPredicate(
        (widget) =>
            widget is CustomPaint && widget.painter is JourneyRoutePainter,
      );
      expect(
        (t.widget<CustomPaint>(routePaint).painter! as JourneyRoutePainter)
            .progress,
        1,
      );

      const legacyEmptyId = 888;
      repo.pendingDetail = Completer<InspectionRecordDetail>.sync()
        ..complete(
          InspectionRecordDetail(
            summary: InspectionRecordSummary(
              id: legacyEmptyId,
              sourceTripId: trip.id,
              tripName: trip.name,
              stage: ChecklistStage.departure,
              savedAtUtcMs: 0,
              savedOffsetMinutes: 0,
              totalItemCount: 0,
              targetCount: 0,
              completedCount: 0,
              sourceTripExists: true,
            ),
            items: [],
          ),
        );
      await t.pumpWidget(page(legacyEmptyId));
      await t.pumpAndSettle();
      expect(find.text('점검 대상 없음'), findsOneWidget);
      expect(find.text('100%'), findsNothing);
      expect(routePaint, findsNothing);
    },
  );

  testWidgets(
    'saving from incomplete filter captures all targets and record is read-only',
    (t) async {
      await detail(t);
      await t.tap(find.byKey(const Key('filter-incomplete')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('save-record')));
      await t.pumpAndSettle();
      expect(find.textContaining('미완료 1개'), findsOneWidget);
      await t.tap(find.widgetWithText(FilledButton, '이 상태로 저장'));
      await t.pumpAndSettle();
      expect(find.text('출발 기록을 저장했어요'), findsOneWidget);
      expect(
        (await db.listInspectionRecords('alice')).records.single.targetCount,
        2,
      );
      await t.tap(find.text('기록 보기'));
      await t.pumpAndSettle();
      expect(find.text('저장 당시의 점검 상태예요. 현재 준비물 상태와 다를 수 있어요.'), findsOneWidget);
      expect(find.text('수건'), findsOneWidget);
      expect(find.text('충전기'), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing);
      await t.tap(find.byKey(const Key('record-filter-incomplete')));
      await t.pumpAndSettle();
      expect(find.text('수건'), findsNothing);
      expect(find.text('충전기'), findsOneWidget);
      expect(
        (await db.listItems('alice', trip.id)).first.departureChecked,
        isTrue,
      );
    },
  );
  testWidgets(
    'return preview distinguishes duplicate names against the full frozen list',
    (t) async {
      await db.setReturnTarget('alice', trip.id, towel.id, false);
      final charger = (await db.listItems('alice', trip.id)).last;
      await db.updateItem('alice', trip.id, charger.id, '충전기', 1, '책상');
      final checked = await db.addItem('alice', trip.id, '충전기', 1, '침대');
      await db.setReturnChecked('alice', trip.id, checked.id, true);
      await db.addItem('alice', trip.id, '물병', 1, '');
      await db.addItem('alice', trip.id, '물병', 1, '같은 칸');
      final sameMemo = await db.addItem('alice', trip.id, '물병', 1, '같은 칸');
      await db.setReturnChecked('alice', trip.id, sameMemo.id, true);
      await detail(t);
      await t.tap(find.byKey(const Key('stage-return')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('filter-incomplete')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('save-record')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('record-save-incomplete')));
      await t.pumpAndSettle();
      expect(find.text('충전기 · 책상'), findsOneWidget);
      expect(find.text('물병 · 항목 4'), findsOneWidget);
      expect(find.text('물병 · 항목 5'), findsOneWidget);
      expect(find.text('충전기 · 침대'), findsNothing);
      expect(find.text('물병 · 항목 6'), findsNothing);
    },
  );
  testWidgets(
    'trip deletion retains old names history and deleted-trip marker; record deletion keeps current data',
    (t) async {
      final saved = await db.saveInspectionRecord(
        'alice',
        trip.id,
        ChecklistStage.returning,
        'ret',
      );
      await db.updateTrip('alice', trip.id, '바뀐 여행');
      await db.updateItem('alice', trip.id, towel.id, '큰 수건', 7, '새메모');
      await db.deleteTrip('alice', trip.id);
      final sameName = await db.createTrip('alice', '제주 여행');
      await db.addItem('alice', sameName.id, '새 준비물', 1, '');
      await start(t);
      await openHistory(t);
      expect(find.textContaining('삭제된 여행의 기록'), findsOneWidget);
      expect(
        find.byTooltip(
          '제주 여행 · 복귀 · ${recordTime(saved.summary).split(' (UTC').first} 기록 메뉴',
        ),
        findsOneWidget,
      );
      await t.tap(find.byKey(Key('record-${saved.summary.id}')));
      await t.pumpAndSettle();
      expect(find.text('수건'), findsOneWidget);
      expect(find.text('큰 수건'), findsNothing);
      await t.tap(find.byKey(const Key('record-detail-menu')));
      await t.pumpAndSettle();
      await t.tap(find.text('기록 삭제'));
      await t.pumpAndSettle();
      await t.tap(find.text('취소'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('record-detail-menu')));
      await t.pumpAndSettle();
      await t.tap(find.text('기록 삭제'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, '삭제'));
      await t.pumpAndSettle();
      expect(find.text('아직 남겨둔 점검 기록이 없어요.'), findsOneWidget);
      expect((await db.listItems('alice', sameName.id)).single.name, '새 준비물');
    },
  );
  testWidgets(
    'record opened from save notice deletes cleanly and trip-specific history stays scoped',
    (t) async {
      final other = await db.createTrip('alice', '다른 여행');
      await db.addItem('alice', other.id, '물병', 1, '');
      await db.saveInspectionRecord(
        'alice',
        other.id,
        ChecklistStage.departure,
        'other',
      );
      await detail(t);
      await t.tap(find.byKey(const Key('save-record')));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, '이 상태로 저장'));
      await t.pumpAndSettle();
      await t.tap(find.text('기록 보기'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('record-detail-menu')));
      await t.pumpAndSettle();
      await t.tap(find.text('기록 삭제'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, '삭제'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('save-record')), findsOneWidget);
      expect(
        (await db.listItems('alice', trip.id)).first.departureChecked,
        isTrue,
      );
      final saved = await db.saveInspectionRecord(
        'alice',
        trip.id,
        ChecklistStage.departure,
        'trip-only',
      );
      await t.tap(find.byKey(const Key('trip-records')));
      await t.pumpAndSettle();
      final row = find.byKey(Key('record-${saved.summary.id}'));
      expect(
        find.descendant(of: row, matching: find.text('제주 여행')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text('출발 점검')),
        findsOneWidget,
      );
      expect(find.text('다른 여행'), findsNothing);
    },
  );

  testWidgets(
    'zero stage targets omits save while target management stays available',
    (t) async {
      for (final item in await db.listItems('alice', trip.id)) {
        await db.setReturnTarget('alice', trip.id, item.id, false);
      }
      await detail(t);
      await t.tap(find.byKey(const Key('stage-return')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('save-record')), findsNothing);
      expect(find.text('저장할 대상이 없어요'), findsNothing);
      expect(find.byKey(const Key('return-targets-open')), findsOneWidget);
    },
  );
  testWidgets(
    'failed save retains dialog and pending save blocks back and duplicates then retries once',
    (t) async {
      await detail(t);
      await t.tap(find.byKey(const Key('save-record')));
      await t.pumpAndSettle();
      repo.failSave = true;
      await t.tap(find.widgetWithText(FilledButton, '이 상태로 저장'));
      await t.pumpAndSettle();
      expect(
        find.text(
          const StorageFailure(StorageFailureCause.resultUnknown).message,
        ),
        findsOneWidget,
      );
      repo.failSave = false;
      repo.pendingSave = Completer<void>();
      await t.tap(find.widgetWithText(FilledButton, '이 상태로 저장'));
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('출발 기록 저장'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      repo.pendingSave!.complete();
      await t.pumpAndSettle();
      expect((await db.listInspectionRecords('alice')).records.length, 1);
    },
  );
  testWidgets(
    'account replacement removes pending save and cannot expose old history',
    (t) async {
      await detail(t);
      await t.tap(find.byKey(const Key('save-record')));
      await t.pumpAndSettle();
      repo.pendingSave = Completer<void>();
      await t.tap(find.widgetWithText(FilledButton, '이 상태로 저장'));
      await t.pump();
      auth.switchTo('bob');
      await t.pumpAndSettle();
      repo.pendingSave!.complete();
      await t.pumpAndSettle();
      expect(find.text('제주 여행'), findsNothing);
      await openHistory(t);
      expect(find.text('아직 남겨둔 점검 기록이 없어요.'), findsOneWidget);
      expect((await db.listInspectionRecords('bob')).records, isEmpty);
    },
  );
  testWidgets(
    'list filters stages and failed record delete retries without altering checks',
    (t) async {
      final dep = await db.saveInspectionRecord(
        'alice',
        trip.id,
        ChecklistStage.departure,
        'dep',
      );
      await db.saveInspectionRecord(
        'alice',
        trip.id,
        ChecklistStage.returning,
        'ret',
      );
      await start(t);
      await openHistory(t);
      await t.tap(find.byKey(const Key('history-filter-departure')));
      await t.pumpAndSettle();
      expect(find.byKey(Key('record-${dep.summary.id}')), findsOneWidget);
      repo.failDelete = true;
      await t.tap(find.byKey(Key('record-menu-${dep.summary.id}')));
      await t.pumpAndSettle();
      await t.tap(find.text('기록 삭제'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, '삭제'));
      await t.pumpAndSettle();
      expect(find.text('삭제하지 못했어요. 다시 시도해주세요.'), findsOneWidget);
      repo.failDelete = false;
      await t.tap(find.widgetWithText(FilledButton, '삭제'));
      await t.pumpAndSettle();
      expect(find.byKey(Key('record-${dep.summary.id}')), findsNothing);
      expect(
        (await db.listItems('alice', trip.id)).first.departureChecked,
        isTrue,
      );
    },
  );
  testWidgets(
    'save dialog and history remain scrollable at narrow width and enlarged text',
    (t) async {
      await t.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => t.binding.setSurfaceSize(null));
      t.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: ChaenggyeotshotApp(auth: auth, repository: repo),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('제주 여행'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const Key('save-record')));
      await t.tap(find.byKey(const Key('save-record')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('취소'));
      await t.pumpAndSettle();
      await t.tap(find.text('취소'));
      await t.pumpAndSettle();
      expect(find.text('출발 기록 저장'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
}
