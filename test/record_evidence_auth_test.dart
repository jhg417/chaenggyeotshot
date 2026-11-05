import 'dart:async';
import 'dart:io';

import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_coordinator.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/records/inspection_record.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_models.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_repository.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/delegating_repository.dart';

class _Auth implements AuthGateway {
  @override
  Future<void> sendPasswordResetEmail(String email) async {}

  final changes = StreamController<AuthUser?>(sync: true);
  @override
  Stream<AuthUser?> authStateChanges() => changes.stream;
  @override
  Future<void> register(String email, String password) async {}
  @override
  Future<void> signIn(String email, String password) async {}
  @override
  Future<void> signOut() async {}
}

class _Gateway implements PhotoGateway {
  @override
  Future<XFile?> pick(PhotoSource source) async => null;
  @override
  Future<XFile?> recover() async => null;
}

class _GatedRepository extends DelegatingRepository
    implements RecordEvidenceRepository {
  _GatedRepository(this.db) : super(db);
  final SqliteTripRepository db;
  final entered = Completer<void>(),
      release = Completer<void>(),
      finished = Completer<void>();
  Object? saveFailure;
  @override
  Future<InspectionRecordDetail?> findInspectionRecordByRequest(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    String requestKey,
  ) => db.findInspectionRecordByRequest(ownerId, tripId, stage, requestKey);
  @override
  Future<RecordEvidenceDraft> prepareRecordEvidence(
    String ownerId,
    int tripId,
    ChecklistStage stage,
  ) => db.prepareRecordEvidence(ownerId, tripId, stage);
  @override
  Future<InspectionRecordDetail> saveInspectionRecordEvidence(
    RecordEvidenceDraft draft,
    String requestKey, {
    String? photoToken,
    RecordPhotoStatus? photoStatus,
    required bool Function() isCurrent,
  }) async {
    entered.complete();
    await release.future;
    try {
      return await db.saveInspectionRecordEvidence(
        draft,
        requestKey,
        photoToken: photoToken,
        photoStatus: photoStatus,
        isCurrent: isCurrent,
      );
    } catch (error) {
      saveFailure = error;
      rethrow;
    } finally {
      finished.complete();
    }
  }

  @override
  Future<Set<String>> allRecordPhotoTokens() => db.allRecordPhotoTokens();
  @override
  Future<String?> deleteInspectionRecordWithEvidence(
    String ownerId,
    int recordId, {
    bool Function()? isCurrent,
  }) => db.deleteInspectionRecordWithEvidence(
    ownerId,
    recordId,
    isCurrent: isCurrent,
  );
}

Future<void> _until(WidgetTester t, bool Function() condition) async {
  for (var i = 0; i < 200; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
    await t.pump(const Duration(milliseconds: 20));
    if (condition()) return;
  }
  fail('Expected UI state was not reached');
}

void main() {
  setUpAll(sqfliteFfiInit);
  for (final roundTrip in [false, true]) {
    testWidgets(
      'auth ${roundTrip ? 'A B A' : 'A B'} before frame rejects old gated record commit',
      (t) async {
        final auth = _Auth();
        final root = await t.runAsync(
          () => Directory.systemTemp.createTemp('record-auth-'),
        );
        final db = (await t.runAsync(
          () => SqliteTripRepository.open(
            factory: databaseFactoryFfiNoIsolate,
            databasePath: inMemoryDatabasePath,
          ),
        ))!;
        final repo = _GatedRepository(db);
        final photos = PhotoCoordinator(
          repository: db,
          files: PhotoFileStore(root!),
          gateway: _Gateway(),
        );
        addTearDown(() async {
          if (!repo.release.isCompleted) repo.release.complete();
          await t.pumpWidget(const SizedBox.shrink());
          await t.runAsync(() async {
            photos.dispose();
            await auth.changes.close();
            await db.close();
            await root.delete(recursive: true);
          });
        });
        await t.runAsync(() async {
          final trip = await db.createTrip('alice', '인증 경계 여행');
          await db.addItem('alice', trip.id, '수건', 1, '');
        });
        await t.pumpWidget(
          ChaenggyeotshotApp(auth: auth, repository: repo, photos: photos),
        );
        auth.changes.add(const AuthUser(id: 'alice', email: 'a@example.test'));
        await _until(
          t,
          () => find.text('인증 경계 여행').evaluate().isNotEmpty && photos.ready,
        );
        await t.tap(find.text('인증 경계 여행'));
        await _until(
          t,
          () => find.byKey(const Key('save-record')).evaluate().isNotEmpty,
        );
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('save-record')));
        await _until(
          t,
          () =>
              find
                  .byKey(const Key('record-confirm-save'))
                  .evaluate()
                  .isNotEmpty &&
              t
                      .widget<FilledButton>(
                        find.byKey(const Key('record-confirm-save')),
                      )
                      .onPressed !=
                  null,
        );
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('record-confirm-save')));
        await t.runAsync(() => repo.entered.future);
        // No pump from the auth events until after SQLite has accepted/rejected
        // the old request: workspace/attempt disposal cannot hide this race.
        auth.changes.add(const AuthUser(id: 'bob', email: 'b@example.test'));
        if (roundTrip) {
          auth.changes.add(
            const AuthUser(id: 'alice', email: 'a@example.test'),
          );
        }
        repo.release.complete();
        await t.runAsync(() => repo.finished.future);
        final records = (await t.runAsync(
          () => db.listInspectionRecords('alice'),
        ))!.records;
        await _until(t, () => !photos.recovering);
        await t.pumpAndSettle();
        expect(repo.saveFailure, isA<RecordEvidenceSessionChanged>());
        expect(records, isEmpty);
        expect(t.takeException(), isNull);
      },
    );
  }
}
