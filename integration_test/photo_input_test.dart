import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_coordinator.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

class _Auth implements AuthGateway {
  @override
  Future<void> sendPasswordResetEmail(String email) async {}

  @override
  Stream<AuthUser?> authStateChanges() => Stream.value(
    const AuthUser(id: 'photo-fixture', email: 'photo@example.test'),
  );
  @override
  Future<void> register(String email, String password) async {}
  @override
  Future<void> signIn(String email, String password) async {}
  @override
  Future<void> signOut() async {}
}

class _Gateway implements PhotoGateway {
  _Gateway(this.file);
  XFile? file;
  @override
  Future<XFile?> pick(PhotoSource source) async => file;
  @override
  Future<XFile?> recover() async => null;
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'native photo storage preserves all four tables through replacement cancel and reconnect',
    (tester) async {
      final dbFile = path.join(
        await getDatabasesPath(),
        'photo-native-${DateTime.now().microsecondsSinceEpoch}.db',
      );
      final root = Directory(
        path.join(
          (await getApplicationDocumentsDirectory()).path,
          'photo-test-${DateTime.now().microsecondsSinceEpoch}',
        ),
      );
      await root.create();
      var repo = await SqliteTripRepository.open(databasePath: dbFile);
      final trip = await repo.createTrip('photo-fixture', '사진 입력 시험 여행');
      final item = await repo.addItem(
        'photo-fixture',
        trip.id,
        '수건',
        2,
        '기존 메모',
      );
      await repo.addReturnItem('photo-fixture', trip.id, '기념품', 1, '복귀 전용');
      await repo.setDepartureChecked('photo-fixture', trip.id, item.id, true);
      await repo.setReturnChecked('photo-fixture', trip.id, item.id, true);
      await repo.saveInspectionRecord(
        'photo-fixture',
        trip.id,
        ChecklistStage.departure,
        'departure-fixture',
      );
      await repo.saveInspectionRecord(
        'photo-fixture',
        trip.id,
        ChecklistStage.returning,
        'return-fixture',
      );
      final opened = await databaseFactory.openDatabase(dbFile);
      final tables = [
        'trips',
        'packing_items',
        'inspection_records',
        'inspection_record_items',
      ];
      Future<List<List<Map<String, Object?>>>> rows() async => [
        for (final table in tables) await opened.query(table),
      ];
      final before = await rows();
      final original = File(path.join(root.path, 'source.png'));
      await original.writeAsBytes(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
        ),
      );
      final gateway = _Gateway(XFile(original.path));
      var photos = PhotoCoordinator(
        repository: repo,
        files: PhotoFileStore(root),
        gateway: gateway,
      );
      var session = TripController(ownerId: 'photo-fixture', repository: repo);
      try {
        await photos.setOwner('photo-fixture');
        await photos.pick(
          session,
          trip,
          ChecklistStage.departure,
          PhotoSource.camera,
        );
        final first = await photos.confirm(session);
        await photos.pick(
          session,
          trip,
          ChecklistStage.returning,
          PhotoSource.gallery,
        );
        final returning = await photos.confirm(session);
        await photos.pick(
          session,
          trip,
          ChecklistStage.departure,
          PhotoSource.gallery,
        );
        await photos.cancel();
        expect(
          (await repo.getPhoto(
            'photo-fixture',
            trip.id,
            ChecklistStage.departure,
          ))?.id,
          first.id,
        );
        await photos.pick(
          session,
          trip,
          ChecklistStage.departure,
          PhotoSource.gallery,
        );
        final replaced = await photos.confirm(session);
        expect(replaced.id, isNot(first.id));
        expect(
          (await repo.getPhoto(
            'photo-fixture',
            trip.id,
            ChecklistStage.returning,
          ))?.id,
          returning.id,
        );
        expect(await rows(), before);
        await original.delete();
        photos.dispose();
        session.dispose();
        await repo.close();
        repo = await SqliteTripRepository.open(databasePath: dbFile);
        photos = PhotoCoordinator(
          repository: repo,
          files: PhotoFileStore(root),
          gateway: _Gateway(null),
        );
        session = TripController(ownerId: 'photo-fixture', repository: repo);
        await photos.setOwner('photo-fixture');
        final restored = (await repo.getPhoto(
          'photo-fixture',
          trip.id,
          ChecklistStage.departure,
        ))!;
        expect(restored.id, replaced.id);
        await photos.files.validateStored(restored);
        await tester.pumpWidget(
          ChaenggyeotshotApp(auth: _Auth(), repository: repo, photos: photos),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('사진 입력 시험 여행'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const Key('photo-add')),
          120,
          scrollable: find.byType(Scrollable).first,
        );
        for (
          var frame = 0;
          frame < 100 && find.text('사진 교체').evaluate().isEmpty;
          frame++
        ) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(find.text('사진 교체'), findsOneWidget);
        await binding.convertFlutterSurfaceToImage();
        await tester.pumpAndSettle();
        await File(
          path.join(await getDatabasesPath(), 'photo-input-preview.png'),
        ).writeAsBytes(await binding.takeScreenshot('photo-input'));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        photos.dispose();
        session.dispose();
        await repo.close();
        await deleteDatabase(dbFile);
        await root.delete(recursive: true);
      }
    },
  );
}
