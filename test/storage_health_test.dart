import 'dart:async';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/storage/storage_health.dart';
import 'package:chaenggyeotshot/features/storage/storage_marker.dart';

class FailingMarker extends MemoryStorageMarkerStore {
  int writes = 0;
  int? failAt;
  @override
  Future<void> write(StorageMarker marker) async {
    writes++;
    if (writes == failAt) {
      throw const StorageFailure(StorageFailureCause.noSpace);
    }
    await super.write(marker);
  }
}

void main() {
  test('prearm failure prevents entry', () async {
    final marker = FailingMarker()..failAt = 1;
    final health = StorageHealth(markerStore: marker);
    var calls = 0;
    await expectLater(
      health.run(() async => ++calls, write: true),
      throwsA(isA<StorageFailure>()),
    );
    expect(calls, 0);
    expect(health.isPaused, true);
  });
  test('successful concurrent read cannot erase failed generation', () async {
    final marker = MemoryStorageMarkerStore();
    final health = StorageHealth(markerStore: marker);
    final gate = Completer<void>();
    final read = health.run(() => gate.future);
    await Future<void>.delayed(Duration.zero);
    await expectLater(
      health.run(
        () async =>
            throw const StorageFailure(StorageFailureCause.databaseCorrupt),
      ),
      throwsA(isA<StorageFailure>()),
    );
    gate.complete();
    await read;
    expect(health.isPaused, true);
    expect((await marker.read())!.checkRequired, true);
  });
  test('confirmed work survives completion marker failure', () async {
    final marker = FailingMarker()..failAt = 2;
    final health = StorageHealth(markerStore: marker);
    expect(await health.run(() async => 42, write: true), 42);
    expect(health.confirmedSavePaused, true);
    expect(health.isPaused, true);
  });
  test(
    'explicit check and resume permits canceled request without writing',
    () async {
      final health = StorageHealth();
      await health.reportFailure(
        const StorageFailure(StorageFailureCause.access),
      );
      var checks = 0;
      await health.recheck(() async {
        checks++;
      });
      expect(health.isPaused, true);
      expect(health.readyToResume, true);
      await health.resume();
      expect(checks, 1);
      expect(health.canWrite, true);
    },
  );
  test('benign rollback clears prearm without latching failure', () async {
    final health = StorageHealth();
    await expectLater(
      health.run(
        () async => throw ArgumentError(),
        isBenign: (e) => e is ArgumentError,
      ),
      throwsArgumentError,
    );
    expect(health.canWrite, true);
  });
  test(
    'healthy operations do not emit protection changes or transient pause',
    () async {
      final health = StorageHealth();
      var notifications = 0;
      health.addListener(() {
        notifications++;
      });
      await health.run(() async => 1);
      await health.run(() async => 2, write: true);
      expect(notifications, 0);
      expect(health.isPaused, false);
      expect(health.canCleanup, true);
    },
  );
  test(
    'recheck waits active storage work and never clears fault implicitly',
    () async {
      final health = StorageHealth();
      final finish = Completer<void>();
      final started = Completer<void>();
      final running = health.run(() async {
        started.complete();
        await finish.future;
      });
      await started.future;
      await health.reportFailure(
        const StorageFailure(StorageFailureCause.access),
      );
      var checked = false;
      final checking = health.recheck(() async {
        checked = true;
      });
      await Future<void>.delayed(Duration.zero);
      expect(checked, false);
      finish.complete();
      await running;
      await checking;
      expect(checked, true);
      expect(health.isPaused, true);
      await health.resume();
      expect(health.canWrite, true);
    },
  );

  test('marker failure is delivered inside caller error zone', () async {
    final marker = FailingMarker()..failAt = 1;
    final health = StorageHealth(markerStore: marker);
    final done = Completer<void>();
    final unexpected = <Object>[];
    runZonedGuarded(
      () async {
        try {
          await health.run(() async => 1);
          done.completeError(StateError('Expected typed error'));
        } catch (error) {
          expect(error, isA<StorageFailure>());
          done.complete();
        }
      },
      (error, _) {
        unexpected.add(error);
        if (!done.isCompleted) {
          done.complete();
        }
      },
    );
    await done.future;
    expect(unexpected, isEmpty);
  });
  testWidgets(
    'direct awaited repository writes and reads stay in caller scheduler',
    (tester) async {
      sqfliteFfiInit();
      final repo = (await tester.runAsync(
        () => SqliteTripRepository.open(
          factory: databaseFactoryFfiNoIsolate,
          databasePath: inMemoryDatabasePath,
        ),
      ))!;
      addTearDown(() => tester.runAsync(repo.close));
      final trip = await repo.createTrip('a', '직접 대기');
      await repo.addItem('a', trip.id, '여권', 1, '');
      expect((await repo.listItems('a', trip.id)).single.name, '여권');
      expect(repo.storageHealth.isPaused, false);
    },
  );
}
