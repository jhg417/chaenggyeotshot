import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';
import 'package:chaenggyeotshot/features/auth/firebase_auth_gateway.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Firebase SDK auth and device SQLite persist and isolate accounts',
    (tester) async {
      // This test only talks to the local Auth Emulator, never a cloud project.
      final app = await Firebase.initializeApp(
        demoProjectId: 'demo-chaenggyeotshot',
      );
      final auth = FirebaseAuth.instanceFor(app: app);
      await auth.useAuthEmulator(
        const String.fromEnvironment(
          'AUTH_EMULATOR_HOST',
          defaultValue: '10.0.2.2',
        ),
        9099,
      );
      final gateway = FirebaseAuthGateway(auth);
      final stamp = DateTime.now().microsecondsSinceEpoch;
      final aliceEmail = 'alice-$stamp@example.test';
      const password = 'EmulatorOnly123!';
      final databasePath = path.join(
        await getDatabasesPath(),
        'integration-$stamp.db',
      );
      var repository = await SqliteTripRepository.open(
        databasePath: databasePath,
      );
      try {
        await gateway.register(aliceEmail, password);
        final aliceId = auth.currentUser!.uid;
        final trip = await repository.createTrip(aliceId, '제주 여행');
        await repository.addItem(aliceId, trip.id, '충전기', 2, 'C타입');
        await repository.close();
        await gateway.signOut();
        expect(auth.currentUser, isNull);
        await gateway.signIn(aliceEmail, password);
        expect(auth.currentUser!.uid, aliceId);
        repository = await SqliteTripRepository.open(
          databasePath: databasePath,
        );
        expect((await repository.listTrips(aliceId)).single.itemCount, 1);
        expect(
          (await repository.listItems(aliceId, trip.id)).single.quantity,
          2,
        );
        await gateway.signOut();
        await gateway.register('bob-$stamp@example.test', password);
        final bobId = auth.currentUser!.uid;
        expect(await repository.listTrips(bobId), isEmpty);
        await expectLater(
          repository.listItems(bobId, trip.id),
          throwsA(isA<TripAccessException>()),
        );
      } finally {
        await gateway.signOut();
        await repository.close();
        await deleteDatabase(databasePath);
      }
    },
  );
}
