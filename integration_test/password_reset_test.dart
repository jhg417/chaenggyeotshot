import 'dart:convert';
import 'dart:io';
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/auth/auth_page.dart';
import 'package:chaenggyeotshot/features/auth/firebase_auth_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/theme/app_theme.dart';

class _ResetAuth implements AuthGateway {
  final pending = Completer<void>();
  int requests = 0;
  @override
  Stream<AuthUser?> authStateChanges() => const Stream.empty();
  @override
  Future<void> register(String email, String password) async {}
  @override
  Future<void> signIn(String email, String password) async {}
  @override
  Future<void> signOut() async {}
  @override
  Future<void> sendPasswordResetEmail(String email) {
    requests++;
    return pending.future;
  }
}

Future<String> _snapshot(Database db) async {
  final names = await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
  );
  return jsonEncode([
    await db.rawQuery('PRAGMA user_version'),
    await db.rawQuery(
      'SELECT type,name,tbl_name,sql FROM sqlite_master ORDER BY type,name',
    ),
    {
      for (final row in names)
        row['name'] as String: await db.rawQuery(
          'SELECT * FROM "${row['name']}" ORDER BY rowid',
        ),
    },
    await db.rawQuery('SELECT * FROM sqlite_sequence ORDER BY name'),
  ]);
}

Future<String> _resetCode(String host, String email) async {
  // Local Auth Emulator only. Do not print its one-time code or response.
  final client = HttpClient();
  try {
    final request = await client.getUrl(
      Uri.http(
        '$host:9099',
        '/emulator/v1/projects/demo-chaenggyeotshot/oobCodes',
      ),
    );
    final response = await request.close();
    if (response.statusCode != 200) {
      throw StateError('Local emulator unavailable');
    }
    final data = jsonDecode(
      await utf8.decoder.bind(response).join(),
    ) as Map<String, dynamic>;
    final rows = (data['oobCodes'] as List)
        .cast<Map<String, dynamic>>()
        .where(
          (r) => r['email'] == email && r['requestType'] == 'PASSWORD_RESET',
        )
        .toList();
    if (rows.isEmpty) throw StateError('Local reset code unavailable');
    return rows.last['oobCode'] as String;
  } finally {
    client.close(force: true);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Android reset form supports large text, pending back and manual resend wait',
    (tester) async {
      final auth = _ResetAuth();
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(2)),
            child: child!,
          ),
          home: AuthPage(auth: auth),
        ),
      );
      Future<void> tap(String key) async {
        final button = find.byKey(Key(key));
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button.hitTestable());
        await tester.pumpAndSettle();
      }

      await tap('forgot-password');
      await tester.enterText(
        find.byKey(const Key('reset-email')),
        'fixture@example.test',
      );
      await tap('reset-submit');
      expect(auth.requests, 1);
      await tap('reset-back');
      await tap('forgot-password');
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('reset-submit')))
            .onPressed,
        isNull,
      );
      auth.pending.complete();
      await tester.pumpAndSettle();
      // Reopening does not adopt the closed view's success, but keeps its wait.
      expect(find.text('이메일을 확인해주세요'), findsNothing);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('reset-submit')))
            .onPressed,
        isNull,
      );
      expect(auth.requests, 1);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('reset-email')), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
  testWidgets(
    'local SDK reset keeps UID and all SQLite values, checks, records and photo bytes',
    (tester) async {
      final temporary = await Directory.systemTemp.createTemp(
        'password-reset-test-',
      );
      final root = Directory(await temporary.resolveSymbolicLinks());
      final app = await Firebase.initializeApp(
        name: 'password-reset-fixture',
        demoProjectId: 'demo-chaenggyeotshot',
      );
      final auth = FirebaseAuth.instanceFor(app: app);
      const host = String.fromEnvironment(
        'AUTH_EMULATOR_HOST',
        defaultValue: '10.0.2.2',
      );
      // Keep the SDK and the direct OOB request on the same forwarded host.
      await auth.useAuthEmulator(host, 9099, automaticHostMapping: false);
      final gateway = FirebaseAuthGateway(auth);
      final stamp = DateTime.now().microsecondsSinceEpoch;
      final email = 'reset-$stamp@example.test';
      const oldPassword = 'LocalEmulatorOld123!';
      const newPassword = 'LocalEmulatorNew456!';
      final databasePath = p.join(root.path, 'password-reset-fixture.db');
      final repository = await SqliteTripRepository.open(
        databasePath: databasePath,
      );
      try {
        await gateway.register(email, oldPassword);
        final owner = auth.currentUser!.uid;
        final trip = await repository.createTrip(owner, '재설정 자료 보존 시험');
        final item = await repository.addItem(
          owner,
          trip.id,
          '충전기',
          2,
          '원래 메모\n두 줄',
        );
        await repository.setDepartureChecked(owner, trip.id, item.id, true);
        final returnItem = await repository.addReturnItem(
          owner,
          trip.id,
          '구입품',
          1,
          '복귀 전용',
        );
        await repository.setReturnChecked(owner, trip.id, returnItem.id, true);
        await repository.setReturnTarget(owner, trip.id, item.id, false);
        final files = PhotoFileStore(Directory(p.join(root.path, 'app')));
        final bytes = base64Decode(
          'UklGRiIAAABXRUJQVlA4IBYAAAAwAQCdASoBAAEADsD+JaQAA3AAAAAA',
        );
        final tokens = ['a' * 48, 'b' * 48];
        for (var i = 0; i < 2; i++) {
          final stage = ChecklistStage.values[i];
          final info = await files.importPhoto(
            XFile.fromData(bytes),
            tokens[i],
          );
          await files.publish(tokens[i]);
          final request = PendingPhotoRequest(
            token: tokens[i],
            ownerId: owner,
            tripId: trip.id,
            stage: stage,
            source: PhotoSource.gallery,
            startedAtUtcMs: stamp ~/ 1000,
          );
          await repository.beginPhotoRequest(request);
          await repository.commitPhoto(
            request,
            StagePhoto(
              id: tokens[i],
              ownerId: owner,
              tripId: trip.id,
              stage: stage,
              source: PhotoSource.gallery,
              addedAtUtcMs: stamp ~/ 1000,
              utcOffsetMinutes: 0,
              info: info,
            ),
          );
          await repository.saveInspectionRecord(
            owner,
            trip.id,
            stage,
            'fixture-$i',
          );
        }
        final db = await databaseFactory.openDatabase(databasePath);
        final before = await _snapshot(db);
        await gateway.signOut();
        await gateway.sendPasswordResetEmail(' $email ');
        expect(auth.currentUser, isNull);
        final code = await _resetCode(host, email);
        await auth.confirmPasswordReset(code: code, newPassword: newPassword);
        await expectLater(
          gateway.signIn(email, oldPassword),
          throwsA(isA<AuthFailure>()),
        );
        await gateway.signIn(email, newPassword);
        expect(auth.currentUser!.uid == owner, isTrue);
        expect((await repository.listTrips(owner)).length, 1);
        expect((await _snapshot(db)) == before, isTrue);
        for (final token in tokens) {
          expect(await files.objectFile(token).readAsBytes(), bytes);
        }
        await gateway.signOut();
        await gateway.register('different-$stamp@example.test', oldPassword);
        final otherOwner = auth.currentUser!.uid;
        expect(await repository.listTrips(otherOwner), isEmpty);
        await expectLater(
          repository.listItems(otherOwner, trip.id),
          throwsA(isA<TripAccessException>()),
        );
        expect((await _snapshot(db)) == before, isTrue);
      } finally {
        await gateway.signOut();
        await repository.close();
        await app.delete();
        if (!p.isWithin(Directory.systemTemp.path, temporary.path) ||
            !p.basename(temporary.path).startsWith('password-reset-test-')) {
          throw StateError('Unexpected test directory');
        }
        await temporary.delete(recursive: true);
      }
    },
  );
}
