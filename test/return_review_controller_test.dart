import 'dart:async';

import 'package:chaenggyeotshot/features/trips/return_review_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_detail_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/delegating_repository.dart';

class ReviewRepository extends DelegatingRepository
    implements ReturnCheckReviewRepository {
  ReviewRepository(this.db) : super(db);
  final SqliteTripRepository db;
  Completer<void>? gate;
  bool fail = false;
  int applications = 0;
  @override
  Future<ReturnCheckReview> prepareReturnReview(String ownerId, int tripId) =>
      db.prepareReturnReview(ownerId, tripId);
  @override
  Future<List<PackingItem>> applyReturnReview(
    ReturnCheckReview review,
    Map<int, bool> choices, {
    required bool Function() isCurrent,
  }) async {
    applications++;
    await gate?.future;
    if (fail) throw StateError('test save failure');
    return db.applyReturnReview(review, choices, isCurrent: isCurrent);
  }
}

void main() {
  setUpAll(sqfliteFfiInit);
  late SqliteTripRepository db;
  late ReviewRepository repo;
  late TripController session;
  late TripDetailController detail;
  late PackingItem item;
  setUp(() async {
    db = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final trip = await db.createTrip('alice', '여행');
    item = await db.addItem('alice', trip.id, '여권', 1, '직접 확인');
    await db.setDepartureChecked('alice', trip.id, item.id, true);
    repo = ReviewRepository(db);
    session = TripController(ownerId: 'alice', repository: repo);
    detail = TripDetailController(session: session, trip: trip);
    await detail.load();
    detail.changeStage(ChecklistStage.returning);
  });
  tearDown(() async {
    detail.dispose();
    if (session.active) session.dispose();
    await db.close();
  });

  test('batch busy locks stage and only successful commit changes memory and summary', () async {
    final snapshot = await detail.prepareReturnReview();
    repo.gate = Completer<void>();
    final save = detail.applyReturnReview(snapshot, {item.id: true});
    expect(session.mutating, isTrue);
    detail.changeStage(ChecklistStage.departure);
    expect(detail.returning, isTrue);
    expect(detail.completedCount, 0);
    await expectLater(
      detail.applyReturnReview(snapshot, {item.id: true}),
      throwsA(isA<RegistrationException>()),
    );
    expect(repo.applications, 1);
    repo.gate!.complete();
    await save;
    expect(session.mutating, isFalse);
    expect(detail.completedCount, 1);
    expect(detail.items.single.departureChecked, isTrue);
    expect(session.trips.single.returnCompletedCount, 1);
  });

  test(
    'failed save leaves memory unchanged and same draft can retry',
    () async {
      final snapshot = await detail.prepareReturnReview();
      repo.fail = true;
      await expectLater(
        detail.applyReturnReview(snapshot, {item.id: true}),
        throwsA(isA<StateError>()),
      );
      expect(detail.completedCount, 0);
      expect(session.mutating, isFalse);
      repo.fail = false;
      await detail.applyReturnReview(snapshot, {item.id: true});
      expect(detail.completedCount, 1);
    },
  );

  test(
    'stage roundtrip and explicit cancellation invalidate an issued draft',
    () async {
      final old = await detail.prepareReturnReview();
      detail.changeStage(ChecklistStage.departure);
      detail.changeStage(ChecklistStage.returning);
      await expectLater(
        detail.applyReturnReview(old, {item.id: true}),
        throwsA(isA<ReturnReviewStaleException>()),
      );
      final next = await detail.prepareReturnReview();
      detail.invalidateReturnReviews();
      await expectLater(
        detail.applyReturnReview(next, {item.id: true}),
        throwsA(isA<ReturnReviewStaleException>()),
      );
      expect(
        (await db.listItems('alice', item.tripId)).single.returnChecked,
        isFalse,
      );
    },
  );

  test(
    'late session disposal prevents database writes and memory replacement',
    () async {
      final snapshot = await detail.prepareReturnReview();
      repo.gate = Completer<void>();
      final saving = detail.applyReturnReview(snapshot, {item.id: true});
      final assertion = expectLater(
        saving,
        throwsA(isA<ReturnReviewStaleException>()),
      );
      session.dispose();
      repo.gate!.complete();
      await assertion;
      expect(
        (await db.listItems('alice', item.tripId)).single.returnChecked,
        isFalse,
      );
      expect(detail.completedCount, 0);
    },
  );

  test('a snapshot from another controller or uid cannot be applied', () async {
    final snapshot = await db.prepareReturnReview('alice', item.tripId);
    await expectLater(
      detail.applyReturnReview(snapshot, {item.id: true}),
      throwsA(isA<ReturnReviewStaleException>()),
    );
    final bob = TripController(ownerId: 'bob', repository: repo);
    final other = TripDetailController(session: bob, trip: detail.trip);
    other.changeStage(ChecklistStage.returning);
    await expectLater(
      other.prepareReturnReview(),
      throwsA(isA<RegistrationException>()),
    );
    other.dispose();
    bob.dispose();
  });
}
