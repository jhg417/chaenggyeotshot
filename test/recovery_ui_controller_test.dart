import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_detail_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter_test/flutter_test.dart';

class _Repository implements TripRepository {
  bool failed = false;
  final trip = const Trip(id: 1, name: '여행', itemCount: 1);
  final item = const PackingItem(
    id: 1,
    tripId: 1,
    name: '충전기',
    quantity: 2,
    memo: '',
    departureChecked: true,
  );
  @override
  Future<List<Trip>> listTrips(String ownerId) async {
    if (failed) throw const StorageFailure(StorageFailureCause.access);
    return [trip];
  }

  @override
  Future<List<PackingItem>> listItems(String ownerId, int tripId) async {
    if (failed) throw const StorageFailure(StorageFailureCause.access);
    return [item];
  }

  @override
  Future<PackingItem> setDepartureChecked(
    String ownerId,
    int tripId,
    int itemId,
    bool checked,
  ) async => throw const StorageFailure(StorageFailureCause.noSpace);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'failed reads keep confirmed lists and never become confirmed empty',
    () async {
      final repository = _Repository();
      final session = TripController(ownerId: 'owner', repository: repository);
      final detail = TripDetailController(
        session: session,
        trip: repository.trip,
      );
      await session.load();
      await detail.load();
      repository.failed = true;
      await session.load();
      await detail.load();
      expect(session.trips, hasLength(1));
      expect(detail.items, hasLength(1));
      expect(session.showingLastConfirmed, isTrue);
      expect(detail.showingLastConfirmed, isTrue);
      expect(session.error, contains('마지막 확인 상태'));
      expect(detail.loadError, contains('마지막 확인 상태'));
      detail.dispose();
      session.dispose();
    },
  );
  test('no space leaves the last committed direct check and totals', () async {
    final repository = _Repository();
    final session = TripController(ownerId: 'owner', repository: repository);
    final detail = TripDetailController(
      session: session,
      trip: repository.trip,
    );
    await detail.load();
    expect(await detail.setChecked(1, false), isFalse);
    expect(detail.items.single.departureChecked, isTrue);
    expect(detail.completedCount, 1);
    expect(detail.saveError, contains('저장 공간이 부족'));
    detail.dispose();
    session.dispose();
  });
}
