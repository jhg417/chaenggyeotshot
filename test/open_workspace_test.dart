import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_coordinator.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_gateway.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_image.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_coordinator.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_gateway.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_models.dart';
import 'package:chaenggyeotshot/features/open_items/open_gateway.dart';
import 'package:chaenggyeotshot/features/open_items/open_models.dart';
import 'package:chaenggyeotshot/features/open_items/open_widgets.dart';
import 'package:chaenggyeotshot/features/photos/photo_coordinator.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/features/trips/return_review_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Auth implements AuthGateway {
  @override
  Stream<AuthUser?> authStateChanges() =>
      Stream.value(const AuthUser(id: 'u', email: 'test@example.com'));
  @override
  Future<void> register(String e, String p) async {}
  @override
  Future<void> signIn(String e, String p) async {}
  @override
  Future<void> signOut() async {}
  @override
  Future<void> sendPasswordResetEmail(String e) async {}
}

class _Picker implements PhotoGateway {
  _Picker(this.file);
  final XFile file;
  @override
  Future<XFile?> pick(PhotoSource source) async => file;
  @override
  Future<XFile?> recover() async => null;
}

class _AI
    implements AnalysisGateway, BundleAnalysisGateway, OpenAnalysisGateway {
  int calls = 0;
  @override
  bool get configured => true;
  @override
  Future<AnalysisResponse> analyze(AnalysisInput input) =>
      throw StateError('legacy single');
  @override
  Future<BundleAnalysisResponse> analyzeBundle({
    required String ownerId,
    required List<AnalysisKind> kinds,
    required List<Uint8List> images,
  }) => throw StateError('legacy bundle');
  @override
  Future<OpenAnalysisResponse> analyzeOpen({
    required String ownerId,
    required BundlePurpose purpose,
    required List<OpenSubject> subjects,
    required List<Uint8List> images,
  }) async {
    calls++;
    return purpose == BundlePurpose.discovery
        ? OpenAnalysisResponse(
            purpose: purpose,
            candidates: [
              OpenCandidate(
                key: 'C1',
                name: '노트북',
                observations: {
                  'P1': const AnalysisFinding(
                    AnalysisVerdict.seen,
                    '노트북이 보여요.',
                  ),
                },
              ),
            ],
          )
        : OpenAnalysisResponse(
            purpose: purpose,
            photoFindings: {
              'P1': {
                for (final s in subjects)
                  s.key: const AnalysisFinding(
                    AnalysisVerdict.seen,
                    '요청한 준비물이 보여요.',
                  ),
              },
            },
          );
  }
}

Future<void> _until(WidgetTester t, bool Function() done) async {
  for (var i = 0; i < 300; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await t.pump(const Duration(milliseconds: 20));
    if (done()) return;
  }
  fail(
    'UI state missing: ${t.widgetList<Text>(find.byType(Text)).map((w) => w.data).join('/')}',
  );
}

// Keep the widget scheduler and real SQLite isolate running while a UI-owned
// storage operation ahead of this one finishes.
Future<T?> _pumpOperation<T>(
  WidgetTester t,
  Future<T> Function() action,
) async {
  T? value;
  Object? failure;
  StackTrace? stack;
  var done = false;
  unawaited(
    action().then(
      (result) {
        value = result;
        done = true;
      },
      onError: (Object error, StackTrace trace) {
        failure = error;
        stack = trace;
        done = true;
      },
    ),
  );
  await _until(t, () => done);
  if (failure != null) Error.throwWithStackTrace(failure!, stack!);
  return value;
}

void main() {
  sqfliteFfiInit();
  testWidgets(
    'production workspace uses free candidates and opens explicit return checks after ID comparison',
    (t) async {
      late Directory dir;
      late SqliteTripRepository repo;
      late PhotoCoordinator photos;
      late Trip trip;
      await t.runAsync(() async {
        dir = await Directory.systemTemp.createTemp('open-workspace-');
        repo = await SqliteTripRepository.open(
          factory: databaseFactoryFfi,
          databasePath: '${dir.path}/test.db',
        );
        trip = await repo.createTrip('u', '자유 여행');
        final file = await File('${dir.path}/source.png').writeAsBytes(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
          ),
        );
        photos = PhotoCoordinator(
          repository: repo,
          files: PhotoFileStore(dir),
          gateway: _Picker(XFile(file.path)),
        );
        await photos.setOwner('u');
        final seed = BundleCoordinator(
          ownerId: 'u',
          repository: repo,
          photos: photos,
        );
        for (final stage in ChecklistStage.values) {
          await seed.edit(trip.id, stage);
          await seed.pick(PhotoSource.gallery);
          await seed.confirm();
        }
        seed.dispose();
      });
      final ai = _AI();
      await t.pumpWidget(
        ChaenggyeotshotApp(
          auth: _Auth(),
          repository: repo,
          photos: photos,
          createAnalysis: (uid) => AnalysisCoordinator(
            ownerId: uid,
            repository: repo,
            gateway: ai,
            images: StoredAnalysisImageSource(photos.files),
          ),
        ),
      );
      await _until(t, () => find.text('자유 여행').evaluate().isNotEmpty);
      await t.tap(find.text('자유 여행').first);
      await _until(
        t,
        () => find.byType(CustomScrollView).evaluate().isNotEmpty,
      );
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.byKey(const Key('bundle-discovery')),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      // Native photo reads can finish after the lazy sliver estimates its size.
      await _until(
        t,
        () => t
            .widgetList<Semantics>(find.byType(Semantics))
            .any(
              (s) =>
                  s.properties.label == '사진 1 크게 보기' &&
                  s.properties.value == '불러옴',
            ),
      );
      await t.scrollUntilVisible(
        find.byKey(const Key('bundle-discovery')),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await _until(
        t,
        () =>
            find.byKey(const Key('bundle-discovery')).evaluate().isNotEmpty &&
            t
                    .widget<FilledButton>(
                      find.byKey(const Key('bundle-discovery')),
                    )
                    .onPressed !=
                null,
      );
      await t.ensureVisible(find.byKey(const Key('bundle-discovery')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('bundle-discovery')));
      await t.pumpAndSettle();
      await t.tap(find.text('분석 시작'));
      await _until(
        t,
        () => find.byType(OpenDiscoveryDialog).evaluate().isNotEmpty,
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('open-confirm-quantity-C1')));
      await t.pump();
      await t.tap(find.text('선택한 준비물 추가'));
      await _until(
        t,
        () => find.byType(OpenDiscoveryDialog).evaluate().isEmpty,
      );
      await t.pumpAndSettle();
      expect(ai.calls, 1);
      await _until(
        t,
        () => find.byType(CustomScrollView).evaluate().isNotEmpty,
      );
      await t.scrollUntilVisible(
        find.text('복귀'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(t.element(find.text('복귀')), alignment: .5);
      await t.pumpAndSettle();
      await t.tap(find.text('복귀'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('복귀 사진 분석'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(find.text('복귀 사진 분석'));
      await t.pumpAndSettle();
      expect(find.byType(OpenTargetDialog), findsOneWidget);
      await t.tap(find.text('전송 내용 확인'));
      await t.pumpAndSettle();
      expect(find.textContaining('노트북'), findsWidgets);
      await t.tap(find.text('분석 시작'));
      await _until(
        t,
        () => find.byType(ReturnReviewDialog).evaluate().isNotEmpty,
      );
      await t.pumpAndSettle();
      final checks = t.widgetList<CheckboxListTile>(
        find.byType(CheckboxListTile),
      );
      expect(checks.every((w) => w.value == false), isTrue);
      await t.tap(find.byKey(const Key('return-review-select-all')));
      await t.pump();
      await t.tap(find.byKey(const Key('return-review-save')));
      await _until(t, () => find.byType(ReturnReviewDialog).evaluate().isEmpty);
      final savedItems = (await _pumpOperation(
        t,
        () => repo.listItems('u', trip.id),
      ))!;
      final item = savedItems.single;
      expect(item.name, '노트북');
      expect(item.departureChecked, isFalse);
      expect(item.returnChecked, isTrue);
      expect(ai.calls, 2);
      await t.pumpWidget(const SizedBox());
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      photos.dispose();
      await _pumpOperation(t, () async {
        await repo.close();
        await dir.delete(recursive: true);
      });
    },
  );
}
