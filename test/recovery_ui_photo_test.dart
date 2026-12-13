import 'dart:async';
import 'dart:io';

import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/photos/photo_coordinator.dart';
import 'package:chaenggyeotshot/features/photos/photo_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_repository.dart';
import 'package:chaenggyeotshot/features/photos/photo_widgets.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_coordinator.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_files.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_models.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_repository.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_widgets.dart';
import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Repository implements TripRepository, RecordEvidenceRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Evidence extends RecordEvidenceCoordinator {
  _Evidence(_Repository repository)
    : super(
        repository: repository,
        files: RecordEvidenceFiles(PhotoFileStore(Directory.systemTemp)),
      );
  int reads = 0;
  final retry = Completer<void>();
  @override
  Future<String> photoPath(RecordEvidence evidence) async {
    reads++;
    if (reads > 1) await retry.future;
    throw const PhotoFailure(
      'safe',
      storageFailure: StorageFailure(StorageFailureCause.missingPhoto),
    );
  }
}

class _CurrentRepository implements TripRepository, PhotoRepository {
  _CurrentRepository(this.photo);
  final StagePhoto photo;
  @override
  Future<StagePhoto?> getPhoto(
    String ownerId,
    int tripId,
    ChecklistStage stage,
  ) async => photo;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Files extends PhotoFileStore {
  _Files() : super(Directory.systemTemp);
  int reads = 0;
  @override
  Future<void> validateStored(StagePhoto photo) async {
    reads++;
    throw const PhotoFailure(
      'safe',
      storageFailure: StorageFailure(StorageFailureCause.missingPhoto),
    );
  }
}

class _Gateway implements PhotoGateway {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'current missing photo retains stage/time and explicitly rereads',
    (t) async {
      final photo = StagePhoto(
        id: 'c' * 48,
        ownerId: 'owner',
        tripId: 1,
        stage: ChecklistStage.departure,
        source: PhotoSource.gallery,
        addedAtUtcMs: 0,
        utcOffsetMinutes: 0,
        info: const PhotoImageInfo(
          mimeType: 'image/png',
          byteLength: 1,
          width: 1,
          height: 1,
        ),
      );
      final repository = _CurrentRepository(photo);
      final session = TripController(ownerId: 'owner', repository: repository);
      final files = _Files();
      final photos = PhotoCoordinator(
        repository: repository,
        files: files,
        gateway: _Gateway(),
      );
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: PhotoSection(
                photos: photos,
                session: session,
                trip: const Trip(id: 1, name: '여행'),
                stage: ChecklistStage.departure,
                enabled: true,
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('출발 사진'), findsOneWidget);
      expect(find.textContaining('사진 1 · 파일 누락'), findsOneWidget);
      expect(find.textContaining('앱에 추가한 시각'), findsOneWidget);
      expect(find.text('사진 교체'), findsOneWidget);
      expect(files.reads, 1);
      await t.tap(find.text('사진 1 다시 읽기'));
      await t.pumpAndSettle();
      expect(files.reads, 2);
      await t.pumpWidget(const SizedBox.shrink());
      photos.dispose();
      session.dispose();
    },
  );
  testWidgets(
    'switching photos never starts another read for the departing slot',
    (tester) async {
      final repository = _Repository();
      final service = _Evidence(repository);
      final session = TripController(ownerId: 'owner', repository: repository);
      addTearDown(session.dispose);
      addTearDown(service.dispose);
      final photos = RecordEvidence(
        format: 3,
        photoStatus: RecordPhotoStatus.saved,
        bundle: RecordBundleAttachment(
          setId: 'c' * 48,
          confirmedAtUtcMs: 0,
          utcOffsetMinutes: 0,
          photos: [
            for (final id in ['a', 'b'])
              RecordBundlePhoto(
                token: id * 48,
                status: RecordPhotoStatus.saved,
                photo: _photo(id),
              ),
          ],
        ),
      );
      Future<void> select(int index) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RecordEvidencePanel(
              evidence: photos,
              evidenceError: false,
              selectedPhotoIndex: index,
              session: session,
              coordinator: service,
            ),
          ),
        ),
      );
      await select(0);
      await tester.pumpAndSettle();
      expect(find.text('사진 1 다시 읽기'), findsOneWidget);
      await select(1);
      await tester.pumpAndSettle();
      expect(service.reads, 2);
      service.retry.complete();
      await tester.pumpAndSettle();
      expect(find.text('사진 2 다시 읽기'), findsOneWidget);
      expect(service.reads, 2);
    },
  );
  testWidgets(
    'archive missing slot rereads explicitly and keeps original status',
    (t) async {
      final repository = _Repository();
      final service = _Evidence(repository);
      final session = TripController(ownerId: 'owner', repository: repository);
      final evidence = RecordEvidence(
        format: 1,
        photoStatus: RecordPhotoStatus.saved,
        photoToken: 'a' * 48,
        photo: _photo('b'),
      );
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RecordEvidencePanel(
                evidence: evidence,
                evidenceError: false,
                session: session,
                coordinator: service,
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('기록 사진을 불러올 수 없어요.'), findsOneWidget);
      expect(find.textContaining('AI 판정은 유지돼요'), findsNothing);
      expect(service.reads, 1);
      final retry = find.text('사진 1 다시 읽기');
      expect(
        t.getSize(find.widgetWithText(TextButton, '사진 1 다시 읽기')).height,
        greaterThanOrEqualTo(48),
      );
      await t.tap(retry);
      await t.tap(retry);
      await t.pump();
      expect(find.text('기록 사진을 불러오는 중'), findsOneWidget);
      expect(retry, findsNothing);
      expect(service.reads, 2);
      service.retry.complete();
      await t.pumpAndSettle();
      expect(retry, findsOneWidget);
      expect(evidence.photoStatus, RecordPhotoStatus.saved);
      expect(find.text('사진 편집'), findsNothing);
      session.dispose();
      service.dispose();
    },
  );
}

StagePhoto _photo(String id) => StagePhoto(
  id: id * 48,
  ownerId: 'owner',
  tripId: 1,
  stage: ChecklistStage.departure,
  source: PhotoSource.gallery,
  addedAtUtcMs: 0,
  utcOffsetMinutes: 0,
  info: const PhotoImageInfo(
    mimeType: 'image/png',
    byteLength: 1,
    width: 1,
    height: 1,
  ),
);
