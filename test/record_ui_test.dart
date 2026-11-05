import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';

import 'auth_ui_test.dart' show FakeAuth;
import 'record_controller_test.dart' show ControlledRecordRepository;

void main() {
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
    await t.tap(find.text('제주 여행'));
    await t.pumpAndSettle();
  }

  Future<void> openHistory(WidgetTester t) async {
    await t.tap(find.byKey(const Key('open-records')));
    await t.pumpAndSettle();
  }

  testWidgets(
    'saving from incomplete filter captures all targets and record is read-only',
    (t) async {
      await detail(t);
      await t.tap(find.byKey(const Key('filter-incomplete')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('save-record')));
      await t.pumpAndSettle();
      expect(find.textContaining('미완료 1항목'), findsOneWidget);
      await t.tap(find.widgetWithText(FilledButton, '이 상태로 저장'));
      await t.pumpAndSettle();
      expect(find.text('출발 기록을 저장했어요'), findsOneWidget);
      expect(
        (await db.listInspectionRecords('alice')).records.single.targetCount,
        2,
      );
      await t.tap(find.text('기록 보기'));
      await t.pumpAndSettle();
      expect(find.text('저장 당시 상태예요. 현재 점검과 다를 수 있어요'), findsOneWidget);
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
      expect(find.text('아직 저장한 점검 기록이 없어요'), findsOneWidget);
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
      await db.saveInspectionRecord(
        'alice',
        trip.id,
        ChecklistStage.departure,
        'trip-only',
      );
      await t.tap(find.byKey(const Key('trip-records')));
      await t.pumpAndSettle();
      expect(find.text('제주 여행 · 출발'), findsOneWidget);
      expect(find.text('다른 여행 · 출발'), findsNothing);
    },
  );

  testWidgets(
    'zero stage targets disables save while incomplete return remains savable',
    (t) async {
      for (final item in await db.listItems('alice', trip.id)) {
        await db.setReturnTarget('alice', trip.id, item.id, false);
      }
      await detail(t);
      await t.tap(find.byKey(const Key('stage-return')));
      await t.pumpAndSettle();
      expect(
        t
            .widget<OutlinedButton>(find.byKey(const Key('save-record')))
            .onPressed,
        isNull,
      );
      expect(find.text('저장할 대상이 없어요'), findsOneWidget);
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
      expect(find.byType(AlertDialog), findsOneWidget);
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
      expect(find.text('아직 저장한 점검 기록이 없어요'), findsOneWidget);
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
      await t.tap(find.text('취소'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );
}
