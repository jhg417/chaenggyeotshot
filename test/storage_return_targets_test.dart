import 'dart:async';

import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/trips/return_targets_dialog.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_detail_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  testWidgets(
    'paused return-target retry checks storage inside modal and blocks duplicate taps',
    (t) async {
      final repo = await SqliteTripRepository.open(
        factory: databaseFactoryFfiNoIsolate,
        databasePath: inMemoryDatabasePath,
      );
      final trip = await repo.createTrip('u', '복귀 여행');
      final item = await repo.addItem('u', trip.id, '책', 1, '');
      final session = TripController(ownerId: 'u', repository: repo);
      final detail = TripDetailController(session: session, trip: trip);
      await detail.load();
      await repo.storageHealth.reportFailure(
        const StorageFailure(StorageFailureCause.noSpace),
      );
      final proceed = Completer<void>();
      var calls = 0;
      await t.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: ReturnTargetsDialog(
              controller: detail,
              onEdit: (_) async {},
              onDelete: (_) async {},
              onResumeStorage: () async {
                calls++;
                await proceed.future;
                await repo.recheckStorage();
                await repo.resumeStorage();
              },
            ),
          ),
        ),
      );
      await t.tap(find.byKey(Key('return-target-${item.id}')));
      await t.pump();
      expect(
        t.widget<Switch>(find.byKey(Key('return-target-${item.id}'))).onChanged,
        isNull,
      );
      expect(calls, 1);
      proceed.complete();
      for (
        var i = 0;
        i < 100 &&
            t.widget<Switch>(find.byKey(Key('return-target-${item.id}'))).value;
        i++
      ) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 2)),
        );
        await t.pump(const Duration(milliseconds: 10));
      }
      expect(
        t.widget<Switch>(find.byKey(Key('return-target-${item.id}'))).value,
        isFalse,
      );
      expect(repo.storageHealth.isPaused, isFalse);
      expect(calls, 1);
      expect(
        (await repo.listItems('u', trip.id)).single.departureChecked,
        isFalse,
      );
      await t.pumpWidget(const SizedBox());
      detail.dispose();
      session.dispose();
      await repo.close();
    },
  );
}
