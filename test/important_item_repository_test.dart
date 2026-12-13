import 'dart:io';

import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/trips/trip_import_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/analysis_fixture.dart';

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory directory;
  late String file;
  late SqliteTripRepository repository;
  late Database db;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('important-item-');
    file = '${directory.path}/test.db';
    await createAnalysisV5(file, factory: databaseFactoryFfiNoIsolate);
    repository = await SqliteTripRepository.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: file,
    );
    db = await databaseFactoryFfiNoIsolate.openDatabase(file);
  });
  tearDown(() async {
    await repository.close();
    await directory.delete(recursive: true);
  });
  Future<PackingItem> star(int id, bool desired, {bool Function()? guard}) =>
      (repository as dynamic).setImportant(
        'alice',
        41,
        id,
        desired,
        isCurrent: guard ?? () => true,
      ) as Future<PackingItem>;

  test(
    'star is independent and persists through edits checks targets and reopen',
    () async {
      final before = await db.query('packing_items', where: 'id=81');
      expect((await star(81, true) as dynamic).isImportant, isTrue);
      await star(81, true);
      final after = Map<String, Object?>.from(
        (await db.query('packing_items', where: 'id=81')).single,
      )..remove('is_important');
      expect(after, Map.of(before.single)..remove('is_important'));
      await repository.updateItem('alice', 41, 81, '이름 변경', 4, '새 메모');
      await repository.setDepartureChecked('alice', 41, 81, true);
      await repository.setReturnChecked('alice', 41, 81, true);
      await repository.setReturnTarget('alice', 41, 81, false);
      await repository.setReturnTarget('alice', 41, 81, true);
      await repository.close();
      repository = await SqliteTripRepository.open(
        factory: databaseFactoryFfiNoIsolate,
        databasePath: file,
      );
      final saved = (await repository.listItems('alice', 41)).first;
      expect((saved as dynamic).isImportant, isTrue);
      expect(
        saved.departureChecked && saved.returnChecked && saved.returnTarget,
        isTrue,
      );
      expect(saved.name, '이름 변경');
    },
  );

  test(
    'ownership missing row and entry or final guard reject writes atomically',
    () async {
      await expectLater(
        (repository as dynamic).setImportant(
          'bob',
          41,
          81,
          true,
          isCurrent: () => true,
        ),
        throwsA(isA<TripAccessException>()),
      );
      await expectLater(star(999, true), throwsA(isA<TripAccessException>()));
      await expectLater(
        star(81, true, guard: () => false),
        throwsA(isA<TripAccessException>()),
      );
      var checks = 0;
      await expectLater(
        star(81, true, guard: () => ++checks == 1),
        throwsA(isA<TripAccessException>()),
      );
      expect(checks, 2);
      expect(
        (await repository.listItems('alice', 41)).first.isImportant,
        isFalse,
      );
    },
  );

  test(
    'star leaves return review and photo evidence fingerprints valid',
    () async {
      final review = await repository.prepareReturnReview('alice', 41);
      final evidence = await repository.prepareRecordEvidence(
        'alice',
        41,
        ChecklistStage.departure,
      );
      await star(81, true);
      expect(
        (await repository.prepareReturnReview('alice', 41)).fingerprint,
        review.fingerprint,
      );
      expect(
        (await repository.prepareRecordEvidence(
          'alice',
          41,
          ChecklistStage.departure,
        )).fingerprint,
        evidence.fingerprint,
      );
      final choices = {
        for (final item in review.items) item.id: item.returnChecked,
      };
      choices[81] = !choices[81]!;
      await repository.applyReturnReview(
        review,
        choices,
        isCurrent: () => true,
      );
      expect(
        (await repository.listItems('alice', 41)).first.isImportant,
        isTrue,
      );
      final changed = await repository.prepareRecordEvidence(
        'alice',
        41,
        ChecklistStage.departure,
      );
      expect(changed.fingerprint, isNot(evidence.fingerprint));
    },
  );

  test(
    'records keep canonical order without stars and imports reset stars',
    () async {
      await star(82, true);
      final saved = await repository.saveInspectionRecord(
        'alice',
        41,
        ChecklistStage.departure,
        'star-record',
      );
      expect(saved.items.map((item) => item.id), [81, 82, 84]);
      expect(saved.items.every((item) => !item.isImportant), isTrue);
      await star(81, true);
      expect(
        (await repository.getInspectionRecord(
          'alice',
          saved.summary.id,
        )).items.every((item) => !item.isImportant),
        isTrue,
      );
      final source = await repository.prepareTripImport('alice', 41);
      final request = TripImportRequest(
        ownerId: 'alice',
        requestId: 'star-import',
        name: '새 여행',
        sourceTripId: 41,
        selectedItems: source.items,
      );
      await star(82, false);
      final imported = await repository.createTripFromImport(
        request,
        isCurrent: () => true,
      );
      final items = await repository.listItems('alice', imported.trip!.id);
      expect(
        items.every(
          (item) =>
              !item.isImportant &&
              !item.departureChecked &&
              !item.returnChecked &&
              item.returnTarget &&
              !item.isReturnOnly,
        ),
        isTrue,
      );
      final old = await repository.getInspectionRecord('alice', 7);
      expect(old.items.every((item) => !item.isImportant), isTrue);
    },
  );

  test(
    'invalid current importance is rejected rather than read as false',
    () async {
      await expectLater(
        db.update('packing_items', {'is_important': 2}, where: 'id=81'),
        throwsA(isA<DatabaseException>()),
      );
      await db.execute('PRAGMA ignore_check_constraints=ON');
      await db.update('packing_items', {'is_important': 2}, where: 'id=81');
      await expectLater(
        repository.listItems('alice', 41),
        throwsA(isA<StorageFailure>()),
      );
    },
  );
}
