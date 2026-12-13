import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_models.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/records/record_controller.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_coordinator.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_files.dart';
import 'package:chaenggyeotshot/features/records/record_pages.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/theme/app_theme.dart';

import '../test/support/analysis_fixture.dart';
import '../test/support/pre_importance_snapshot.dart';

Future<List<Object?>> _snapshot(Database db) async {
  final schema = await db.rawQuery(
    "SELECT type,name,tbl_name,sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY type,name",
  );
  final names = await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
  );
  return [
    schema.map(beforeImportanceDdl).toList(),
    {
      for (final r in names)
        r['name'] as String: beforeImportanceRows(
          await db.rawQuery('SELECT * FROM "${r['name']}" ORDER BY rowid'),
        ),
    },
    await db.rawQuery('SELECT * FROM sqlite_sequence ORDER BY name'),
  ];
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('native v8 upgrade preserves all old tables and photo bytes', (
    tester,
  ) async {
    final root = await Directory.systemTemp.createTemp(
      'bundle-native-migration-',
    );
    final path = p.join(root.path, 'bundle-test.db');
    SqliteTripRepository? repo;
    try {
      await createAnalysisV5(path, factory: databaseFactory);
      final db8 = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 8,
          onUpgrade: upgradeTripDatabase,
          onConfigure: (db) => db.execute('PRAGMA foreign_keys=ON'),
        ),
      );
      final files = PhotoFileStore(Directory(p.join(root.path, 'app')));
      final bytes = base64Decode(
        'UklGRiIAAABXRUJQVlA4IBYAAAAwAQCdASoBAAEADsD+JaQAA3AAAAAA',
      );
      for (final id in ['a', 'b']) {
        final info = await files.importPhoto(XFile.fromData(bytes), id * 48);
        await files.publish(id * 48);
        await db8.update(
          'stage_photos',
          {
            'mime_type': info.mimeType,
            'byte_length': info.byteLength,
            'width': info.width,
            'height': info.height,
          },
          where: 'photo_id=?',
          whereArgs: [id * 48],
        );
      }
      final before = await _snapshot(db8);
      final oldTables = (before[1] as Map).keys.cast<String>().toList();
      expect(oldTables.length, 14);
      await db8.close();
      repo = await SqliteTripRepository.open(databasePath: path);
      final db9 = await databaseFactory.openDatabase(path);
      expect(
        (await db9.rawQuery('PRAGMA user_version')).single.values.single,
        tripDatabaseVersion,
      );
      final after = await _snapshot(db9);
      final oldSchema = (before[0] as List).map(jsonEncode).toSet();
      expect(
        (after[0] as List).map(jsonEncode).toSet().containsAll(oldSchema),
        isTrue,
      );
      for (final name in oldTables) {
        expect(
          jsonEncode((after[1] as Map)[name]),
          jsonEncode((before[1] as Map)[name]),
        );
      }
      expect(jsonEncode(after[2]), jsonEncode(before[2]));
      final added = (after[1] as Map).keys.toSet().difference(
        oldTables.toSet(),
      );
      expect(added.length, 20);
      for (final name in added) {
        expect((after[1] as Map)[name], isEmpty);
      }
      for (final id in ['a', 'b']) {
        expect(await files.objectFile(id * 48).readAsBytes(), bytes);
      }
      expect((await repo.getInspectionRecord('alice', 7)).items.length, 3);
      expect(await db9.rawQuery('PRAGMA integrity_check'), [
        {'integrity_check': 'ok'},
      ]);
      expect(await db9.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    } finally {
      await repo?.close();
      if (!p.isWithin(Directory.systemTemp.path, root.path) ||
          !p.basename(root.path).startsWith('bundle-native-migration-')) {
        throw StateError('Unexpected test directory');
      }
      await root.delete(recursive: true);
    }
  });

  testWidgets(
    'native bundle record keeps three copies and opens numbered photo zoom',
    (tester) async {
      final root = await Directory.systemTemp.createTemp(
        'bundle-native-record-',
      );
      final repo = await SqliteTripRepository.open(
        databasePath: p.join(root.path, 'bundle-test.db'),
      );
      final source = PhotoFileStore(Directory(p.join(root.path, 'app')));
      final service = RecordEvidenceCoordinator(
        repository: repo,
        files: RecordEvidenceFiles(source),
      );
      final session = TripController(ownerId: 'fixture', repository: repo);
      RecordSaveAttempt? attempt;
      try {
        final trip = (await repo.createTrip('fixture', '세 장 점검')).id;
        final item = await repo.addItem('fixture', trip, '수건', 2, '기존 메모');
        await repo.setDepartureChecked('fixture', trip, item.id, true);
        await repo.setAnalysisKind(
          'fixture',
          trip,
          item.id,
          AnalysisKind.towel,
        );
        final photos = <StagePhoto>[];
        for (final (index, id) in ['a', 'b', 'c'].indexed) {
          final recorder = ui.PictureRecorder();
          ui.Canvas(recorder).drawColor(
            ui.Color(0xff001100 + index * 0x220000),
            ui.BlendMode.src,
          );
          final picture = recorder.endRecording();
          final image = await picture.toImage(2, 2);
          final bytes = (await image.toByteData(
            format: ui.ImageByteFormat.png,
          ))!.buffer.asUint8List();
          image.dispose();
          picture.dispose();
          final info = await source.importPhoto(XFile.fromData(bytes), id * 48);
          await source.publish(id * 48);
          photos.add(
            StagePhoto(
              id: id * 48,
              ownerId: 'fixture',
              tripId: trip,
              stage: ChecklistStage.departure,
              source: PhotoSource.gallery,
              addedAtUtcMs: 1000,
              utcOffsetMinutes: 540,
              info: info,
            ),
          );
        }
        final initial = await repo.getPhotoSet(
          'fixture',
          trip,
          ChecklistStage.departure,
        );
        await repo.publishPhotoSet(
          initial,
          '1' * 48,
          photos,
          isCurrent: () => true,
        );
        final request = await repo.beginBundleAnalysis(
          'fixture',
          trip,
          ChecklistStage.departure,
          'native-analysis',
          BundlePurpose.comparison,
        );
        await repo.publishBundleAnalysis(
          request,
          BundleAnalysisResponse({
            for (final slot in ['P1', 'P2', 'P3'])
              slot: {
                AnalysisKind.towel: AnalysisFinding(
                  AnalysisVerdict.seen,
                  '$slot 수건 형태',
                ),
              },
          }),
          isCurrent: () => true,
        );
        attempt = RecordSaveAttempt(
          session: session,
          tripId: trip,
          stage: ChecklistStage.departure,
          evidence: service,
        );
        final record = await attempt.save();
        expect(record.evidence!.bundle!.savedCount, 3);
        final current = await repo.getPhotoSet(
          'fixture',
          trip,
          ChecklistStage.departure,
        );
        await repo.publishPhotoSet(
          current,
          '2' * 48,
          [],
          isCurrent: () => true,
        );
        await source.cleanup(await repo.protectedPhotoIds());
        await repo.deleteTrip('fixture', trip);
        await service.cleanup();
        for (final photo in record.evidence!.bundle!.photos) {
          expect(await service.files.objectFile(photo.token!).exists(), isTrue);
        }
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: RecordDetailPage(
              session: session,
              recordId: record.summary.id,
              evidence: service,
            ),
          ),
        );
        for (
          var i = 0;
          i < 30 && find.text('기록 사진 3장 중 3장 보관').evaluate().isEmpty;
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.text('기록 사진 3장 중 3장 보관'), findsOneWidget);
        final enlarge = find.byKey(const Key('record-photo-enlarge-1'));
        for (var i = 0; i < 20 && enlarge.evaluate().isEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          enlarge,
          140,
          scrollable: find.byType(Scrollable).first,
        );
        await Scrollable.ensureVisible(tester.element(enlarge), alignment: .5);
        await tester.pumpAndSettle();
        expect(enlarge.hitTestable(), findsOneWidget);
        await tester.tap(enlarge.hitTestable());
        await tester.pumpAndSettle();
        expect(find.byType(InteractiveViewer), findsOneWidget);
        expect(tester.takeException(), isNull);
        expect(
          (await repo.getInspectionRecord(
            'fixture',
            record.summary.id,
          )).items.single.departureChecked,
          isTrue,
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        attempt?.dispose();
        service.dispose();
        session.dispose();
        await repo.close();
        if (!p.isWithin(Directory.systemTemp.path, root.path) ||
            !p.basename(root.path).startsWith('bundle-native-record-')) {
          throw StateError('Unexpected test directory');
        }
        await root.delete(recursive: true);
      }
    },
  );
}
