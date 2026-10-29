import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

void main() {
  late SqliteTripRepository repository;
  setUpAll(sqfliteFfiInit);
  setUp(() async {
    repository = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
  });
  tearDown(() => repository.close());

  test('trips and item counts are isolated by authenticated owner', () async {
    final trip = await repository.createTrip('alice', '  부산 여행  ');
    await repository.createTrip('bob', '제주 여행');
    await repository.addItem('alice', trip.id, ' 충전기 ', 2, '  USB-C\n케이블  ');
    final trips = await repository.listTrips('alice');
    expect(trips.single.name, '부산 여행');
    expect(trips.single.itemCount, 1);
    expect((await repository.listTrips('bob')).single.name, '제주 여행');
    final item = (await repository.listItems('alice', trip.id)).single;
    expect(item.name, '충전기');
    expect(item.quantity, 2);
    expect(item.memo, 'USB-C\n케이블');
  });
  test(
    'other accounts cannot read or add items by guessing a trip id',
    () async {
      final trip = await repository.createTrip('alice', '개인 여행');
      await expectLater(
        repository.listItems('bob', trip.id),
        throwsA(isA<TripAccessException>()),
      );
      await expectLater(
        repository.addItem('bob', trip.id, '칫솔', 1, ''),
        throwsA(isA<TripAccessException>()),
      );
      expect(await repository.listItems('alice', trip.id), isEmpty);
    },
  );
  test('missing trips cannot receive orphan items', () async {
    await expectLater(
      repository.addItem('alice', 999, '수건', 1, ''),
      throwsA(isA<TripAccessException>()),
    );
  });
  test('blank names and nonpositive quantities never get persisted', () async {
    await expectLater(
      repository.createTrip('alice', '  '),
      throwsA(isA<RegistrationException>()),
    );
    final trip = await repository.createTrip('alice', '여행');
    await expectLater(
      repository.addItem('alice', trip.id, ' ', 1, ''),
      throwsA(isA<RegistrationException>()),
    );
    for (final quantity in [0, -1]) {
      await expectLater(
        repository.addItem('alice', trip.id, '칫솔', quantity, ''),
        throwsA(isA<RegistrationException>()),
      );
    }
    expect(await repository.listItems('alice', trip.id), isEmpty);
  });
  test(
    'same names remain independent records rather than replacing or merging',
    () async {
      final first = await repository.createTrip('alice', '여행');
      final second = await repository.createTrip('alice', '여행');
      expect(first.id, isNot(second.id));
      await repository.addItem('alice', first.id, '충전기', 1, '');
      await repository.addItem('alice', first.id, '충전기', 2, '예비');
      expect(
        (await repository.listItems(
          'alice',
          first.id,
        )).map((item) => item.quantity),
        [1, 2],
      );
      expect(await repository.listItems('alice', second.id), isEmpty);
    },
  );
  test(
    'registered data survives closing and reopening the actual SQLite file',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'trip-persistence-',
      );
      final path = '${directory.path}/trips.db';
      final first = await SqliteTripRepository.open(
        factory: databaseFactoryFfi,
        databasePath: path,
      );
      final trip = await first.createTrip('alice', '재실행 여행');
      await first.addItem('alice', trip.id, '여권', 1, '직접 확인');
      await first.close();
      final reopened = await SqliteTripRepository.open(
        factory: databaseFactoryFfi,
        databasePath: path,
      );
      try {
        expect((await reopened.listTrips('alice')).single.name, '재실행 여행');
        expect(
          (await reopened.listItems('alice', trip.id)).single.memo,
          '직접 확인',
        );
        expect(await reopened.listTrips('bob'), isEmpty);
      } finally {
        await reopened.close();
        await directory.delete(recursive: true);
      }
    },
  );
}
