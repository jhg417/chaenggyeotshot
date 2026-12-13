import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_models.dart';
import 'package:chaenggyeotshot/features/open_items/open_models.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/records/record_controller.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_coordinator.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_files.dart';
import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/storage/storage_health.dart';
import 'package:chaenggyeotshot/features/storage/storage_marker.dart';
import 'package:chaenggyeotshot/features/storage/storage_widgets.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/theme/app_theme.dart';

Future<String> _snapshot(Database db) async {
  final names = await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
  );
  return jsonEncode([
    await db.rawQuery(
      "SELECT type,name,tbl_name,sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY type,name",
    ),
    {
      for (final row in names)
        row['name']: await db.rawQuery(
          'SELECT * FROM "${row['name']}" ORDER BY rowid',
        ),
    },
    await db.rawQuery('SELECT * FROM sqlite_sequence ORDER BY name'),
  ]);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'native persistent recovery checks preserve all v10 data and independent photos',
    (tester) async {
      final temporary = await Directory.systemTemp.createTemp(
        'recovery-native-',
      );
      final dir = Directory(await temporary.resolveSymbolicLinks());
      final file = p.join(dir.path, 'separate-test.db'),
          marker = p.join(dir.path, 'support', 'state.json');
      var health = StorageHealth(markerStore: FileStorageMarkerStore(marker));
      var repo = await SqliteTripRepository.open(
        databasePath: file,
        storageHealth: health,
      );
      final photoBytes = base64Decode(
        'UklGRiIAAABXRUJQVlA4IBYAAAAwAQCdASoBAAEADsD+JaQAA3AAAAAA',
      );
      final files = PhotoFileStore(
        Directory(p.join(dir.path, 'synthetic-photos')),
        storageHealth: health,
      );
      final service = RecordEvidenceCoordinator(
        repository: repo,
        files: RecordEvidenceFiles(files),
      );
      final session = TripController(ownerId: 'test-owner', repository: repo);
      RecordSaveAttempt? attempt;
      var sessionDisposed = false;
      var repositoryClosed = false;
      try {
        final trip = await repo.createTrip('test-owner', '보존 확인 여행');
        final item = await repo.addItem(
          'test-owner',
          trip.id,
          '노트북',
          2,
          '그대로 보존',
        );
        await repo.saveOpenProfile(
          'test-owner',
          trip.id,
          item.id,
          '노트북',
          hint: '은색',
        );
        await repo.setDepartureChecked('test-owner', trip.id, item.id, true);
        final info = await files.importPhoto(
          XFile.fromData(photoBytes),
          'a' * 48,
        );
        await files.publish('a' * 48);
        final photo = StagePhoto(
          id: 'a' * 48,
          ownerId: 'test-owner',
          tripId: trip.id,
          stage: ChecklistStage.departure,
          source: PhotoSource.gallery,
          addedAtUtcMs: 1000,
          utcOffsetMinutes: 540,
          info: info,
        );
        await repo.publishPhotoSet(
          await repo.getPhotoSet(
            'test-owner',
            trip.id,
            ChecklistStage.departure,
          ),
          '1' * 48,
          [photo],
          isCurrent: () => true,
        );
        final req = await repo.beginOpenAnalysis(
          'test-owner',
          trip.id,
          ChecklistStage.departure,
          'synthetic-result',
          BundlePurpose.comparison,
        );
        await repo.publishOpenAnalysis(
          req,
          OpenAnalysisResponse(
            purpose: BundlePurpose.comparison,
            photoFindings: {
              'P1': {
                req.subjects.single.key: const AnalysisFinding(
                  AnalysisVerdict.seen,
                  '실제 인식이 아닌 합성 응답',
                ),
              },
            },
          ),
          isCurrent: () => true,
        );
        final result = (await repo.getOpenAnalysis(
          'test-owner',
          trip.id,
          ChecklistStage.departure,
        )).results[item.id]!;
        await repo.setOpenVerdict(
          'test-owner',
          trip.id,
          ChecklistStage.departure,
          result,
          AnalysisVerdict.uncertain,
          isCurrent: () => true,
        );
        attempt = RecordSaveAttempt(
          session: session,
          tripId: trip.id,
          stage: ChecklistStage.departure,
          evidence: service,
        );
        await attempt.prepare();
        final saved = await attempt.save();
        final archive = saved.evidence!.bundle!.photos.single;
        final db = await databaseFactory.openDatabase(file);
        expect(await db.getVersion(), tripDatabaseVersion);
        final before = await _snapshot(db);
        await expectLater(
          health.run<void>(
            () async => throw const StorageFailure(StorageFailureCause.noSpace),
            write: true,
          ),
          throwsA(isA<StorageFailure>()),
        );
        expect(health.isPaused, isTrue);
        attempt.dispose();
        attempt = null;
        service.dispose();
        session.dispose();
        sessionDisposed = true;
        await repo.close();
        repositoryClosed = true;
        health.dispose();
        health = StorageHealth(markerStore: FileStorageMarkerStore(marker));
        await expectLater(
          SqliteTripRepository.open(databasePath: file, storageHealth: health),
          throwsA(isA<StorageFailure>()),
        );
        repo = await SqliteTripRepository.open(
          databasePath: file,
          storageHealth: health,
          recoveryCheck: true,
        );
        repositoryClosed = false;
        expect(health.isPaused, isTrue);
        expect(health.readyToResume, isTrue);
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: StorageRecoveryPanel(
                  health: health,
                  startup: true,
                  onCheck: repo.recheckStorage,
                  onResume: repo.resumeStorage,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('storage-resume')));
        await tester.tap(find.byKey(const Key('storage-resume')));
        await tester.pumpAndSettle();
        expect(health.isPaused, isFalse);
        expect(tester.takeException(), isNull);
        final reopened = await databaseFactory.openDatabase(file);
        expect(await _snapshot(reopened), before);
        expect(await reopened.rawQuery('PRAGMA foreign_key_check'), isEmpty);
        expect(await files.objectFile(photo.id).readAsBytes(), photoBytes);
        expect(
          await service.files.objectFile(archive.token!).readAsBytes(),
          photoBytes,
        );
        final current = (await repo.listItems('test-owner', trip.id)).single;
        expect(current.departureChecked, isTrue);
        expect(current.returnChecked, isFalse);
        expect(current.quantity, 2);
        expect(
          (await repo.getInspectionRecord(
            'test-owner',
            saved.summary.id,
          )).evidence!.results[item.id]!.override,
          AnalysisVerdict.uncertain,
        );
      } finally {
        await tester.pumpWidget(const SizedBox());
        attempt?.dispose();
        if (!sessionDisposed) {
          service.dispose();
          session.dispose();
        }
        if (!repositoryClosed) await repo.close();
        health.dispose();
        await dir.delete(recursive: true);
      }
    },
  );

  testWidgets(
    'native missing and zero-byte test DB never initialize replacement',
    (tester) async {
      final temporary = await Directory.systemTemp.createTemp(
        'recovery-native-missing-',
      );
      final dir = Directory(await temporary.resolveSymbolicLinks());
      try {
        for (final zero in [false, true]) {
          final file = p.join(dir.path, zero ? 'zero.db' : 'missing.db');
          final marker = p.join(
            dir.path,
            zero ? 'zero.state' : 'missing.state',
          );
          var health = StorageHealth(
            markerStore: FileStorageMarkerStore(marker),
          );
          final repo = await SqliteTripRepository.open(
            databasePath: file,
            storageHealth: health,
          );
          await repo.createTrip('u', '시험 자료');
          await repo.close();
          health.dispose();
          if (zero) {
            await File(file).writeAsBytes([]);
          } else {
            await File(file).delete();
          }
          health = StorageHealth(markerStore: FileStorageMarkerStore(marker));
          await expectLater(
            SqliteTripRepository.open(
              databasePath: file,
              storageHealth: health,
            ),
            throwsA(isA<StorageFailure>()),
          );
          expect(health.isPaused, isTrue);
          expect(await File(file).exists(), zero);
          if (zero) expect(await File(file).length(), 0);
          health.dispose();
        }
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );
}
