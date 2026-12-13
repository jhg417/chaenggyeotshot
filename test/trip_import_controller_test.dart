import 'dart:async';

import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_import_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_import_repository.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/delegating_repository.dart';

class _ControlledImports extends DelegatingRepository
    implements TripImportRepository {
  _ControlledImports(super.inner);

  Completer<void>? readGate;
  Completer<void>? saveGate;
  void Function()? afterSave;
  int saves = 0;

  TripImportRepository get imports => inner as TripImportRepository;

  @override
  Future<TripImportSource> prepareTripImport(String ownerId, int tripId) async {
    final source = await imports.prepareTripImport(ownerId, tripId);
    await readGate?.future;
    return source;
  }

  @override
  Future<TripImportReceipt> createTripFromImport(
    TripImportRequest request, {
    required bool Function() isCurrent,
  }) async {
    saves++;
    await saveGate?.future;
    final result = await imports.createTripFromImport(
      request,
      isCurrent: isCurrent,
    );
    afterSave?.call();
    return result;
  }

  @override
  Future<TripImportReceipt?> findTripImport(
    TripImportRequest request, {
    required bool Function() isCurrent,
  }) => imports.findTripImport(request, isCurrent: isCurrent);
}

void main() {
  setUpAll(sqfliteFfiInit);
  late SqliteTripRepository storage;
  late _ControlledImports repository;
  late TripController controller;
  late TripImportRequest request;

  setUp(() async {
    storage = await SqliteTripRepository.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    repository = _ControlledImports(storage);
    controller = TripController(ownerId: 'alice', repository: repository);
    final source = await storage.createTrip('alice', '지난 여행');
    final item = await storage.addItem('alice', source.id, '수건', 2, '욕실\n선반');
    await storage.setDepartureChecked('alice', source.id, item.id, true);
    await storage.setReturnChecked('alice', source.id, item.id, true);
    final snapshot = await (storage as TripImportRepository).prepareTripImport(
      'alice',
      source.id,
    );
    request = TripImportRequest(
      ownerId: 'alice',
      requestId: 'a' * 48,
      name: '다음 여행',
      sourceTripId: source.id,
      selectedItems: snapshot.items,
    );
  });

  tearDown(() async {
    if (controller.active) controller.dispose();
    await storage.close();
  });

  test(
    'import reflects committed counts and leaves both new checks incomplete',
    () async {
      final result = await controller.createTripFromImport(
        request,
        isCurrent: () => true,
      );
      expect(result.isDeleted, isFalse);
      expect(controller.trips.single.id, result.trip!.id);
      expect(controller.trips.single.itemCount, 1);
      expect(controller.trips.single.completedCount, 0);
      expect(controller.trips.single.returnCompletedCount, 0);
      final items = await storage.listItems('alice', result.trip!.id);
      expect(items.single.memo, '욕실\n선반');
      expect(items.single.departureChecked, isFalse);
      expect(items.single.returnChecked, isFalse);
    },
  );

  test(
    'one pending save locks a second submission until the first completes',
    () async {
      repository.saveGate = Completer<void>();
      final saving = controller.createTripFromImport(
        request,
        isCurrent: () => true,
      );
      expect(controller.mutating, isTrue);
      expect(controller.trips, isEmpty);
      await expectLater(
        controller.createTripFromImport(request, isCurrent: () => true),
        throwsA(isA<RegistrationException>()),
      );
      expect(repository.saves, 1);
      repository.saveGate!.complete();
      await saving;
      expect(controller.mutating, isFalse);
      expect(controller.trips, hasLength(1));
    },
  );

  test(
    'disposed controller rejects a source response without publishing it',
    () async {
      repository.readGate = Completer<void>();
      final source = controller.prepareTripImport(request.sourceTripId);
      final rejected = expectLater(source, throwsA(isA<TripAccessException>()));
      controller.dispose();
      repository.readGate!.complete();
      await rejected;
      expect(controller.trips, isEmpty);
    },
  );

  test(
    'a request for another owner never reaches the save repository',
    () async {
      final other = TripImportRequest(
        ownerId: 'bob',
        requestId: request.requestId,
        name: request.name,
        sourceTripId: request.sourceTripId,
        selectedItems: request.selectedItems,
      );
      await expectLater(
        controller.createTripFromImport(other, isCurrent: () => true),
        throwsA(isA<TripAccessException>()),
      );
      expect(repository.saves, 0);
    },
  );

  test('a session invalidated after commit keeps stored data and ignores UI publication', () async {
    var current = true;
    repository.afterSave = () => current = false;
    await expectLater(
      controller.createTripFromImport(request, isCurrent: () => current),
      throwsA(isA<TripAccessException>()),
    );
    expect(controller.trips, isEmpty);
    expect(await storage.listTrips('alice'), hasLength(2));
    expect(await storage.listTrips('bob'), isEmpty);
  });

  test(
    'saved result lookup uses current trip counts after independent editing',
    () async {
      final result = await (storage as TripImportRepository)
          .createTripFromImport(request, isCurrent: () => true);
      final items = await storage.listItems('alice', result.trip!.id);
      await storage.setDepartureChecked(
        'alice',
        result.trip!.id,
        items.single.id,
        true,
      );
      final found = await controller.findTripImport(
        request,
        isCurrent: () => true,
      );
      expect(found!.trip!.completedCount, 1);
      expect(controller.trips.single.completedCount, 1);
      expect(repository.saves, 0);
    },
  );
}
