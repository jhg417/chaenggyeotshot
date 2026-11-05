import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/trips/return_review_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_detail_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter_test/flutter_test.dart';

class _Repository implements TripRepository {
  Trip? trip = const Trip(id: 1, name: '처음');
  PackingItem? item = const PackingItem(
    id: 1,
    tripId: 1,
    name: '충전기',
    quantity: 1,
    memo: '',
    departureChecked: true,
  );
  bool loseReply = true;
  int renames = 0, edits = 0, deletes = 0;
  @override
  Future<List<Trip>> listTrips(String ownerId) async => [?trip];
  @override
  Future<List<PackingItem>> listItems(String ownerId, int tripId) async => [
    ?item,
  ];
  void reply() {
    if (loseReply) {
      loseReply = false;
      throw const StorageFailure(
        StorageFailureCause.resultUnknown,
        resultUncertain: true,
      );
    }
  }

  @override
  Future<Trip> updateTrip(String ownerId, int tripId, String name) async {
    renames++;
    trip = Trip(id: tripId, name: name);
    reply();
    return trip!;
  }

  @override
  Future<PackingItem> updateItem(
    String ownerId,
    int tripId,
    int itemId,
    String name,
    int quantity,
    String memo,
  ) async {
    edits++;
    item = PackingItem(
      id: itemId,
      tripId: tripId,
      name: name,
      quantity: quantity,
      memo: memo,
      departureChecked: true,
    );
    reply();
    return item!;
  }

  @override
  Future<void> deleteTrip(String ownerId, int tripId) async {
    deletes++;
    trip = null;
    item = null;
    reply();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _BatchRepository extends _Repository
    implements ReturnCheckReviewRepository {
  String metadata = 'original';
  int applications = 0;
  @override
  Future<ReturnCheckReview> prepareReturnReview(
    String ownerId,
    int tripId,
  ) async => ReturnCheckReview(
    ownerId: ownerId,
    tripId: tripId,
    items: [?item],
    photo: null,
    analysis: AnalysisOverview(photoId: null, mappings: [], results: {}),
    fingerprint: metadata,
  );
  @override
  Future<List<PackingItem>> applyReturnReview(
    ReturnCheckReview review,
    Map<int, bool> choices, {
    required bool Function() isCurrent,
  }) async {
    if (!isCurrent() || review.fingerprint != metadata) {
      throw const ReturnReviewStaleException();
    }
    applications++;
    final before = item!;
    item = PackingItem(
      id: before.id,
      tripId: before.tripId,
      name: before.name,
      quantity: before.quantity,
      memo: before.memo,
      departureChecked: before.departureChecked,
      returnChecked: choices[before.id]!,
    );
    reply();
    return [item!];
  }
}

void main() {
  test(
    'changed return draft after unknown commit cannot be silently adopted',
    () async {
      final r = _BatchRepository();
      final s = TripController(ownerId: 'owner', repository: r);
      final d = TripDetailController(session: s, trip: r.trip!);
      await d.load();
      d.changeStage(ChecklistStage.returning);
      final review = await d.prepareReturnReview();
      await expectLater(
        d.applyReturnReview(review, {1: true}),
        throwsA(isA<StorageFailure>()),
      );
      await expectLater(
        d.applyReturnReview(review, {1: false}),
        throwsA(isA<ReturnReviewStaleException>()),
      );
      expect(r.applications, 1);
      expect(d.items.single.returnChecked, isFalse);
      d.dispose();
      s.dispose();
    },
  );
  test(
    'unknown return batch adopts committed checks without another write',
    () async {
      final r = _BatchRepository();
      final s = TripController(ownerId: 'owner', repository: r);
      final d = TripDetailController(session: s, trip: r.trip!);
      await d.load();
      d.changeStage(ChecklistStage.returning);
      final review = await d.prepareReturnReview();
      await expectLater(
        d.applyReturnReview(review, {1: true}),
        throwsA(isA<StorageFailure>()),
      );
      expect(d.items.single.returnChecked, isFalse);
      await d.applyReturnReview(review, {1: true});
      expect(r.applications, 1);
      expect(d.items.single.returnChecked, isTrue);
      expect(d.items.single.departureChecked, isTrue);
      d.dispose();
      s.dispose();
    },
  );
  test('return batch cannot adopt a changed photo or item fingerprint after unknown result', () async {
    final r = _BatchRepository();
    final s = TripController(ownerId: 'owner', repository: r);
    final d = TripDetailController(session: s, trip: r.trip!);
    await d.load();
    d.changeStage(ChecklistStage.returning);
    final review = await d.prepareReturnReview();
    await expectLater(
      d.applyReturnReview(review, {1: true}),
      throwsA(isA<StorageFailure>()),
    );
    r.metadata = 'changed photo or profile';
    await expectLater(
      d.applyReturnReview(review, {1: true}),
      throwsA(isA<ReturnReviewStaleException>()),
    );
    expect(r.applications, 1);
    expect(d.items.single.returnChecked, isFalse);
    d.dispose();
    s.dispose();
  });
  test(
    'unknown rename adopts already committed same ID without a second write',
    () async {
      final r = _Repository();
      final s = TripController(ownerId: 'owner', repository: r);
      await s.load();
      await expectLater(
        s.renameTrip(1, '바뀐 이름'),
        throwsA(isA<StorageFailure>()),
      );
      expect(s.trips.single.name, '처음');
      expect((await s.renameTrip(1, '바뀐 이름')).name, '바뀐 이름');
      expect(r.renames, 1);
      s.dispose();
    },
  );
  test('unknown rename shows third state and retains requested input instead of overwriting', () async {
    final r = _Repository();
    final s = TripController(ownerId: 'owner', repository: r);
    await s.load();
    await expectLater(s.renameTrip(1, '내 입력'), throwsA(isA<StorageFailure>()));
    r.trip = const Trip(id: 1, name: '새로운 저장값');
    await expectLater(
      s.renameTrip(1, '내 입력'),
      throwsA(
        isA<RegistrationException>().having(
          (e) => e.message,
          'latest',
          contains('새로운 저장값'),
        ),
      ),
    );
    expect(r.renames, 1);
    expect(s.trips.single.name, '새로운 저장값');
    s.dispose();
  });
  test(
    'unknown item edit adopts committed values and preserves direct checks',
    () async {
      final r = _Repository();
      final s = TripController(ownerId: 'owner', repository: r);
      final d = TripDetailController(session: s, trip: r.trip!);
      await d.load();
      await expectLater(
        d.updateItem(1, '새 충전기', 2, '메모'),
        throwsA(isA<StorageFailure>()),
      );
      expect(d.items.single.name, '충전기');
      await d.updateItem(1, '새 충전기', 2, '메모');
      expect(r.edits, 1);
      expect(d.items.single.departureChecked, isTrue);
      expect(d.items.single.quantity, 2);
      d.dispose();
      s.dispose();
    },
  );
  test(
    'unknown item edit refuses a third state on first explicit retry',
    () async {
      final r = _Repository();
      final s = TripController(ownerId: 'owner', repository: r);
      final d = TripDetailController(session: s, trip: r.trip!);
      await d.load();
      await expectLater(
        d.updateItem(1, '내 입력', 2, '메모'),
        throwsA(isA<StorageFailure>()),
      );
      r.item = const PackingItem(
        id: 1,
        tripId: 1,
        name: '현재 저장값',
        quantity: 5,
        memo: '최신',
        departureChecked: true,
      );
      await expectLater(
        d.updateItem(1, '내 입력', 2, '메모'),
        throwsA(
          isA<RegistrationException>().having(
            (e) => e.message,
            'latest',
            contains('현재 저장값'),
          ),
        ),
      );
      expect(r.edits, 1);
      expect(d.items.single.quantity, 5);
      d.dispose();
      s.dispose();
    },
  );
  test(
    'unknown trip deletion adopts confirmed absence with no second delete',
    () async {
      final r = _Repository();
      final s = TripController(ownerId: 'owner', repository: r);
      await s.load();
      await expectLater(s.deleteTrip(1), throwsA(isA<StorageFailure>()));
      await s.deleteTrip(1);
      expect(r.deletes, 1);
      expect(s.trips, isEmpty);
      s.dispose();
    },
  );
}
