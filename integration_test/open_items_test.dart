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
import 'package:chaenggyeotshot/features/records/record_pages.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/theme/app_theme.dart';

import '../test/support/analysis_fixture.dart';
import '../test/support/open_v9_fixture.dart';
import '../test/support/pre_importance_snapshot.dart';

Future<Map<String, Object?>> _snapshot(Database db) async {
  final names = (await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
  )).map((r) => r['name'] as String);
  return {
    'schema': (await db.rawQuery(
      "SELECT type,name,tbl_name,sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY type,name",
    )).map(beforeImportanceDdl).toList(),
    'rows': {
      for (final name in names)
        name: beforeImportanceRows(
          await db.rawQuery('SELECT * FROM "$name" ORDER BY rowid'),
        ),
    },
    'sequences': await db.rawQuery(
      'SELECT * FROM sqlite_sequence ORDER BY name',
    ),
  };
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'native v9 upgrade preserves all old tables and adds empty tables',
    (t) async {
      final dir = await Directory.systemTemp.createTemp(
        'open-native-migration-',
      );
      final file = p.join(dir.path, 'separate-test.db');
      SqliteTripRepository? repo;
      try {
        await createAnalysisV5(file, factory: databaseFactory);
        var db = await databaseFactory.openDatabase(
          file,
          options: OpenDatabaseOptions(
            version: 9,
            onUpgrade: upgradeTripDatabase,
            onConfigure: (db) => db.execute('PRAGMA foreign_keys=ON'),
          ),
        );
        await seedAllV9Tables(db);
        final before = await _snapshot(db);
        expect((before['rows'] as Map).length, 23);
        await db.close();
        repo = await SqliteTripRepository.open(databasePath: file);
        db = await databaseFactory.openDatabase(file);
        final after = await _snapshot(db);
        expect(await db.getVersion(), tripDatabaseVersion);
        final oldRows = before['rows'] as Map, newRows = after['rows'] as Map;
        for (final name in oldRows.keys) {
          expect(
            jsonEncode(newRows[name]),
            jsonEncode(oldRows[name]),
            reason: 'preserve $name',
          );
        }
        expect(
          (after['schema'] as List)
              .map(jsonEncode)
              .toSet()
              .containsAll((before['schema'] as List).map(jsonEncode)),
          isTrue,
        );
        expect(jsonEncode(after['sequences']), jsonEncode(before['sequences']));
        final added = newRows.keys.toSet().difference(oldRows.keys.toSet());
        expect(added.length, 11);
        for (final name in added) {
          expect(newRows[name], isEmpty);
        }
        expect(await db.rawQuery('PRAGMA integrity_check'), [
          {'integrity_check': 'ok'},
        ]);
        expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
        expect((await repo.getInspectionRecord('alice', 7)).items.length, 3);
      } finally {
        await repo?.close();
        await dir.delete(recursive: true);
      }
    },
  );
  testWidgets(
    'native free discovery return ID comparison and independent format3 archive',
    (t) async {
      final dir = await Directory.systemTemp.createTemp('open-native-flow-');
      final repo = await SqliteTripRepository.open(
        databasePath: p.join(dir.path, 'separate-test.db'),
      );
      final files = PhotoFileStore(
        Directory(p.join(dir.path, 'synthetic-photos')),
      );
      final copies = RecordEvidenceFiles(files);
      final service = RecordEvidenceCoordinator(
        repository: repo,
        files: copies,
      );
      final session = TripController(ownerId: 'native', repository: repo);
      RecordSaveAttempt? attempt;
      final bytes = base64Decode(
        'UklGRiIAAABXRUJQVlA4IBYAAAAwAQCdASoBAAEADsD+JaQAA3AAAAAA',
      );
      try {
        final trip = await repo.createTrip('native', '자유 품목 시험');
        for (final stage in ChecklistStage.values) {
          final photos = <StagePhoto>[];
          for (final (index, id) in ['a', 'b', 'c'].indexed) {
            final token =
                (stage == ChecklistStage.departure
                    ? id
                    : ['d', 'e', 'f'][index]) *
                48;
            final info = await files.importPhoto(XFile.fromData(bytes), token);
            await files.publish(token);
            photos.add(
              StagePhoto(
                id: token,
                ownerId: 'native',
                tripId: trip.id,
                stage: stage,
                source: PhotoSource.gallery,
                addedAtUtcMs: 1000 + index,
                utcOffsetMinutes: 540,
                info: info,
              ),
            );
          }
          final empty = await repo.getPhotoSet('native', trip.id, stage);
          await repo.publishPhotoSet(
            empty,
            stage == ChecklistStage.departure ? '1' * 48 : '2' * 48,
            photos,
            isCurrent: () => true,
          );
        }
        final request = await repo.beginOpenAnalysis(
          'native',
          trip.id,
          ChecklistStage.departure,
          'native-discovery',
          BundlePurpose.discovery,
        );
        await repo.publishOpenAnalysis(
          request,
          OpenAnalysisResponse(
            purpose: BundlePurpose.discovery,
            candidates: [
              for (final (i, name) in ['노트북', '무선 마우스'].indexed)
                OpenCandidate(
                  key: 'C${i + 1}',
                  name: name,
                  observations: {
                    'P1': const AnalysisFinding(
                      AnalysisVerdict.seen,
                      '합성 응답이며 실제 인식 시험이 아니에요.',
                    ),
                  },
                ),
            ],
          ),
          isCurrent: () => true,
        );
        final review = (await repo.getOpenDiscoveryReview('native', trip.id))!;
        final receipt = await repo.applyOpenDiscovery(review, [
          const OpenChoice(
            candidateKey: 'C1',
            name: '업무용 노트북',
            quantityConfirmed: true,
          ),
          const OpenChoice(
            candidateKey: 'C2',
            name: '무선 마우스',
            quantityConfirmed: true,
          ),
        ], isCurrent: () => true);
        final laptop = receipt.itemIds['C1']!;
        await repo.setDepartureChecked('native', trip.id, laptop, true);
        final manual = await repo.addItem('native', trip.id, '여행책', 1, '수동 등록');
        await repo.saveOpenProfile('native', trip.id, manual.id, '책');
        final returning = await repo.beginOpenAnalysis(
          'native',
          trip.id,
          ChecklistStage.returning,
          'native-return',
          BundlePurpose.comparison,
        );
        await repo.publishOpenAnalysis(
          returning,
          OpenAnalysisResponse(
            purpose: BundlePurpose.comparison,
            photoFindings: {
              for (final slot in returning.set.slots)
                slot: {
                  for (final subject in returning.subjects)
                    subject.key: const AnalysisFinding(
                      AnalysisVerdict.seen,
                      '합성 사진 대조 결과',
                    ),
                },
            },
          ),
          isCurrent: () => true,
        );
        final overview = await repo.getOpenAnalysis(
          'native',
          trip.id,
          ChecklistStage.returning,
        );
        expect(overview.results.length, 3);
        expect(
          (await repo.listItems(
            'native',
            trip.id,
          )).every((i) => !i.returnChecked),
          isTrue,
        );
        final checks = await repo.prepareReturnReview('native', trip.id);
        expect(checks.openAnalysis!.results.length, 3);
        await repo.applyReturnReview(checks, {
          for (final item in checks.items) item.id: item.id == laptop,
        }, isCurrent: () => true);
        final result = overview.results[laptop]!;
        await repo.setOpenVerdict(
          'native',
          trip.id,
          ChecklistStage.returning,
          result,
          AnalysisVerdict.uncertain,
          isCurrent: () => true,
        );
        attempt = RecordSaveAttempt(
          session: session,
          tripId: trip.id,
          stage: ChecklistStage.returning,
          evidence: service,
        );
        await attempt.prepare();
        final saved = await attempt.save();
        expect(saved.evidence!.format, 3);
        expect(saved.evidence!.bundle!.photos.length, 3);
        await repo.deleteTrip('native', trip.id);
        await service.cleanup();
        for (final photo in saved.evidence!.bundle!.photos) {
          expect(await copies.objectFile(photo.token!).readAsBytes(), bytes);
        }
        final stored = await repo.getInspectionRecord(
          'native',
          saved.summary.id,
        );
        expect(
          stored.evidence!.results[laptop]!.override,
          AnalysisVerdict.uncertain,
        );
        await t.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: RecordDetailPage(
              session: session,
              recordId: saved.summary.id,
              evidence: service,
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        await service.delete('native', saved.summary.id);
        for (final photo in saved.evidence!.bundle!.photos) {
          expect(await copies.objectFile(photo.token!).exists(), isFalse);
        }
      } finally {
        await t.pumpWidget(const SizedBox());
        attempt?.dispose();
        session.dispose();
        service.dispose();
        await repo.close();
        await dir.delete(recursive: true);
      }
    },
  );
}
