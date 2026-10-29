import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/records/inspection_record.dart';
import 'package:chaenggyeotshot/features/records/record_controller.dart';

import 'support/delegating_repository.dart';

class ControlledRecordRepository extends DelegatingRepository {
  ControlledRecordRepository(super.inner);
  Completer<RecordPage>? pendingRead;
  Completer<InspectionRecordDetail>? pendingDetail;
  Completer<void>? pendingSave, pendingDelete;
  bool failSave = false,
      failRead = false,
      failDelete = false,
      loseSaveResponse = false;
  @override
  Future<InspectionRecordDetail> getInspectionRecord(String ownerId, int id) =>
      pendingDetail?.future ?? super.getInspectionRecord(ownerId, id);
  @override
  Future<RecordPage> listInspectionRecords(
    String ownerId, {
    int? tripId,
    ChecklistStage? stage,
    RecordCursor? cursor,
    int limit = 30,
  }) {
    if (failRead) return Future.error(StateError('test read failure'));
    return pendingRead?.future ??
        super.listInspectionRecords(
          ownerId,
          tripId: tripId,
          stage: stage,
          cursor: cursor,
          limit: limit,
        );
  }

  @override
  Future<InspectionRecordDetail> saveInspectionRecord(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    String key,
  ) async {
    await pendingSave?.future;
    if (failSave) throw StateError('test disk failure');
    final saved = await super.saveInspectionRecord(ownerId, tripId, stage, key);
    if (loseSaveResponse) {
      loseSaveResponse = false;
      throw StateError('test lost success response');
    }
    return saved;
  }

  @override
  Future<void> deleteInspectionRecord(String ownerId, int id) async {
    await pendingDelete?.future;
    if (failDelete) throw StateError('test deletion failure');
    return super.deleteInspectionRecord(ownerId, id);
  }
}

void main() {
  setUpAll(sqfliteFfiInit);
  late SqliteTripRepository db;
  late ControlledRecordRepository repo;
  late TripController session;
  late Trip trip;
  late InspectionRecordDetail first;
  setUp(() async {
    db = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    trip = await db.createTrip('alice', '여행');
    await db.addItem('alice', trip.id, '수건', 2, '');
    first = await db.saveInspectionRecord(
      'alice',
      trip.id,
      ChecklistStage.departure,
      'first',
    );
    repo = ControlledRecordRepository(db);
    session = TripController(ownerId: 'alice', repository: repo);
  });
  tearDown(() async {
    if (session.active) session.dispose();
    await db.close();
  });
  test(
    'filter replaces pending read; old response never changes selected records',
    () async {
      final controller = RecordController(session: session);
      addTearDown(controller.dispose);
      repo.pendingRead = Completer<RecordPage>();
      final oldRead = controller.load();
      final pending = repo.pendingRead!;
      repo.pendingRead = null;
      await controller.changeStage(ChecklistStage.returning);
      pending.complete(RecordPage(records: [first.summary]));
      await oldRead;
      expect(controller.stage, ChecklistStage.returning);
      expect(controller.records, isEmpty);
    },
  );
  test('read failures retain loaded rows and deleting succeeds even if refresh fails', () async {
    final controller = RecordController(session: session);
    addTearDown(controller.dispose);
    await controller.load();
    repo.failRead = true;
    await controller.load();
    expect(controller.records.single.id, first.summary.id);
    expect(controller.error, isNotNull);
    await controller.delete(first.summary.id);
    expect(controller.records, isEmpty);
    expect((await db.listInspectionRecords('alice')).records, isEmpty);
  });
  test(
    'save attempt retries committed response once while new attempts append',
    () async {
      final attempt = RecordSaveAttempt(
        session: session,
        tripId: trip.id,
        stage: ChecklistStage.returning,
      );
      repo.loseSaveResponse = true;
      await expectLater(attempt.save(), throwsStateError);
      final recovered = await attempt.save();
      expect((await db.listInspectionRecords('alice')).records.length, 2);
      expect((await attempt.save()).summary.id, recovered.summary.id);
      await RecordSaveAttempt(
        session: session,
        tripId: trip.id,
        stage: ChecklistStage.returning,
      ).save();
      expect((await db.listInspectionRecords('alice')).records.length, 3);
    },
  );
  test('pending saves block duplicate and other mutation; disposed session rejects late result', () async {
    final attempt = RecordSaveAttempt(
      session: session,
      tripId: trip.id,
      stage: ChecklistStage.departure,
    );
    repo.pendingSave = Completer<void>();
    final saving = attempt.save();
    expect(session.mutating, isTrue);
    await expectLater(attempt.save(), throwsA(isA<RegistrationException>()));
    await expectLater(
      session.createTrip('중복'),
      throwsA(isA<RegistrationException>()),
    );
    session.dispose();
    repo.pendingSave!.complete();
    await expectLater(saving, throwsA(isA<TripAccessException>()));
  });
  test('detail delete failure retains data then success invalidates record and current checks', () async {
    final detail = RecordDetailController(
      session: session,
      recordId: first.summary.id,
    );
    addTearDown(detail.dispose);
    await detail.load();
    repo.failDelete = true;
    await expectLater(detail.delete(), throwsStateError);
    expect(detail.record!.summary.id, first.summary.id);
    expect(detail.deleted, isFalse);
    repo.failDelete = false;
    await detail.delete();
    await detail.load();
    expect(detail.deleted, isTrue);
    expect(detail.record, isNull);
    expect(
      (await db.listItems('alice', trip.id)).single.departureChecked,
      isFalse,
    );
  });
  test(
    'late detail read cannot resurrect a record deleted after that read began',
    () async {
      final controller = RecordDetailController(
        session: session,
        recordId: first.summary.id,
      );
      addTearDown(controller.dispose);
      await controller.load();
      repo.pendingDetail = Completer<InspectionRecordDetail>();
      final reading = controller.load();
      await controller.delete();
      repo.pendingDetail!.complete(first);
      await reading;
      expect(controller.deleted, isTrue);
      expect(controller.record, isNull);
    },
  );

  test('load more cannot duplicate requests and disposed list ignores pending page', () async {
    for (var i = 0; i < 31; i++) {
      await db.saveInspectionRecord(
        'alice',
        trip.id,
        ChecklistStage.departure,
        'many-$i',
      );
    }
    final controller = RecordController(session: session);
    await controller.load();
    expect(controller.records.length, 30);
    expect(controller.nextCursor, isNotNull);
    repo.pendingRead = Completer<RecordPage>();
    final more = controller.loadMore();
    await controller.loadMore();
    controller.dispose();
    repo.pendingRead!.complete(RecordPage(records: [first.summary]));
    await more;
    expect(controller.records.length, 30);
  });
}
