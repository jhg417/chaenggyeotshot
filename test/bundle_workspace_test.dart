import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_coordinator.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_gateway.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_image.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_gateway.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_models.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_widgets.dart';
import 'package:chaenggyeotshot/features/photos/photo_coordinator.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/storage_test_operation.dart';

class _Auth implements AuthGateway {
  @override
  Future<void> sendPasswordResetEmail(String email) async {}

  @override
  Stream<AuthUser?> authStateChanges() =>
      Stream.value(const AuthUser(id: 'u', email: 'test@example.com'));
  @override
  Future<void> register(String e, String p) async {}
  @override
  Future<void> signIn(String e, String p) async {}
  @override
  Future<void> signOut() async {}
}

class _SwitchingAuth extends _Auth {
  final changes = StreamController<AuthUser?>(sync: true);
  @override
  Stream<AuthUser?> authStateChanges() => changes.stream;
}

class _Picker implements PhotoGateway, MultiPhotoGateway {
  _Picker(this.file);
  final XFile file;
  @override
  Future<XFile?> pick(PhotoSource source) async => file;
  @override
  Future<XFile?> recover() async => null;
  @override
  Future<List<XFile>> pickMany(int limit) async => [file];
  @override
  Future<List<XFile>> recoverMany() async => [];
}

class _Gateway implements AnalysisGateway, BundleAnalysisGateway {
  int calls = 0;
  Completer<BundleAnalysisResponse>? pending;
  @override
  bool get configured => true;
  @override
  Future<AnalysisResponse> analyze(AnalysisInput input) async =>
      throw StateError('legacy path must not run');
  @override
  Future<BundleAnalysisResponse> analyzeBundle({
    required String ownerId,
    required List<AnalysisKind> kinds,
    required List<Uint8List> images,
  }) async {
    calls++;
    if (pending != null) return pending!.future;
    return BundleAnalysisResponse({
      for (var i = 0; i < images.length; i++)
        'P${i + 1}': {
          for (final k in kinds)
            k: AnalysisFinding(
              k == AnalysisKind.towel
                  ? AnalysisVerdict.seen
                  : AnalysisVerdict.notSeen,
              '종류 모양',
            ),
        },
    });
  }
}

Future<void> until(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 240; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 20));
    if (done()) return;
  }
  fail(
    'Expected bundle UI state not reached: ${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).join(" / ")}',
  );
}

void main() {
  sqfliteFfiInit();
  testWidgets(
    'workspace exposes editor then joint discovery and confirmed quantity without completing checks',
    (tester) async {
      late Directory dir;
      late SqliteTripRepository repo;
      late PhotoCoordinator photos;
      await tester.runAsync(() async {
        dir = await Directory.systemTemp.createTemp('bundle-workspace-');
        repo = await SqliteTripRepository.open(
          factory: databaseFactoryFfi,
          databasePath: '${dir.path}/db',
        );
        await repo.createTrip('u', '묶음 여행');
        final source = await File('${dir.path}/source.png').writeAsBytes(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
          ),
        );
        photos = PhotoCoordinator(
          repository: repo,
          files: PhotoFileStore(dir),
          gateway: _Picker(XFile(source.path)),
        );
      });
      final gateway = _Gateway();
      final auth = _SwitchingAuth();
      await tester.pumpWidget(
        ChaenggyeotshotApp(
          auth: auth,
          repository: repo,
          photos: photos,
          createAnalysis: (owner) => AnalysisCoordinator(
            ownerId: owner,
            repository: repo,
            gateway: gateway,
            images: StoredAnalysisImageSource(photos.files),
          ),
        ),
      );
      auth.changes.add(const AuthUser(id: 'u', email: 'test@example.com'));
      await until(tester, () => find.text('묶음 여행').evaluate().isNotEmpty);
      await tester.tap(find.text('묶음 여행').first);
      await until(
        tester,
        () => find.byType(CustomScrollView).evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('bundle-edit')),
        150,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await until(
        tester,
        () =>
            find.byKey(const Key('bundle-edit')).evaluate().isNotEmpty &&
            tester
                    .widget<OutlinedButton>(
                      find.byKey(const Key('bundle-edit')),
                    )
                    .onPressed !=
                null,
      );
      await Scrollable.ensureVisible(
        tester.element(find.byKey(const Key('bundle-edit'))),
        alignment: .5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('bundle-edit')));
      await until(
        tester,
        () => find
            .byKey(const Key('bundle-guide-continue'))
            .evaluate()
            .isNotEmpty,
      );
      await tester.pumpAndSettle();
      expect(find.byType(BundleEditorDialog), findsNothing);
      await tester.tap(find.byKey(const Key('bundle-guide-continue')));
      await until(
        tester,
        () => find.byKey(const Key('bundle-gallery')).evaluate().isNotEmpty,
      );
      await tester.tap(find.byKey(const Key('bundle-gallery')));
      await until(
        tester,
        () =>
            find.byKey(const Key('photo-actions-1')).evaluate().isNotEmpty &&
            tester
                    .widget<FilledButton>(
                      find.byKey(const Key('bundle-editor-save')),
                    )
                    .onPressed !=
                null,
      );
      await tester.tap(find.byKey(const Key('bundle-editor-save')));
      await until(
        tester,
        () => find.byType(BundleEditorDialog).evaluate().isEmpty,
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('bundle-discovery')),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.byKey(const Key('bundle-discovery')));
      await tester.tap(find.byKey(const Key('bundle-discovery')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('분석 시작'));
      await until(
        tester,
        () => find.byKey(const Key('bundle-apply')).evaluate().isNotEmpty,
      );
      await tester.tap(find.byKey(const Key('bundle-expand-towel')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('bundle-confirm-quantity-towel')),
      );
      await tester.tap(find.byKey(const Key('bundle-confirm-quantity-towel')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('bundle-apply')));
      await until(
        tester,
        () => find.byKey(const Key('bundle-apply')).evaluate().isEmpty,
      );
      await tester.pumpAndSettle();
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 1200));
      await tester.pumpAndSettle();
      await until(
        tester,
        () => find.byKey(const Key('item-toggle-1')).evaluate().isNotEmpty,
      );
      await until(
        tester,
        () => tester
            .widgetList<Text>(find.byType(Text))
            .any((t) => t.data == '체크 자동 저장'),
      );
      final items = await pumpStorageOperation(
        tester,
        () => repo.listItems('u', 1),
      );
      expect(items!.single.name, '수건');
      expect(items.single.departureChecked, isFalse);
      expect(items.single.returnChecked, isFalse);
      expect(gateway.calls, 1);
      await tester.tap(find.byKey(const Key('stage-return')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('bundle-edit')),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(
        tester.element(find.byKey(const Key('bundle-edit'))),
        alignment: .5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('bundle-edit')));
      await until(
        tester,
        () => find
            .byKey(const Key('bundle-guide-continue'))
            .evaluate()
            .isNotEmpty,
      );
      await tester.pumpAndSettle();
      expect(find.byType(BundleEditorDialog), findsNothing);
      await tester.tap(find.byKey(const Key('bundle-guide-continue')));
      await until(
        tester,
        () => find.byKey(const Key('bundle-gallery')).evaluate().isNotEmpty,
      );
      await tester.tap(find.byKey(const Key('bundle-gallery')));
      await until(
        tester,
        () =>
            find.byKey(const Key('photo-actions-1')).evaluate().isNotEmpty &&
            tester
                    .widget<FilledButton>(
                      find.byKey(const Key('bundle-editor-save')),
                    )
                    .onPressed !=
                null,
      );
      await tester.tap(find.byKey(const Key('bundle-editor-save')));
      await until(
        tester,
        () => find.byType(BundleEditorDialog).evaluate().isEmpty,
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('bundle-comparison')),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.byKey(const Key('bundle-comparison')));
      await tester.tap(find.byKey(const Key('bundle-comparison')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('분석 시작'));
      await until(
        tester,
        () => find
            .byKey(const Key('return-review-select-1'))
            .evaluate()
            .isNotEmpty,
      );
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const Key('return-review-select-1')),
            )
            .value,
        isFalse,
      );
      await tester.tap(find.byKey(const Key('return-review-select-1')));
      await tester.tap(find.byKey(const Key('return-review-save')));
      await until(
        tester,
        () => find.byKey(const Key('return-review-save')).evaluate().isEmpty,
      );
      await tester.pumpAndSettle();
      await until(
        tester,
        () => tester
            .widgetList<Text>(find.byType(Text))
            .any((t) => t.data == '체크 자동 저장'),
      );
      final returned = await pumpStorageOperation(
        tester,
        () => repo.listItems('u', 1),
      );
      expect(returned!.single.returnChecked, isTrue);
      expect(returned.single.departureChecked, isFalse);
      expect(gateway.calls, 2);
      final coordinator = tester
          .widget<BundleAnalysisSection>(find.byType(BundleAnalysisSection))
          .coordinator;
      gateway.pending = Completer<BundleAnalysisResponse>();
      bool? completed;
      unawaited(
        coordinator
            .start(1, ChecklistStage.returning, BundlePurpose.comparison)
            .then((value) => completed = value),
      );
      await until(tester, () => gateway.calls == 3);
      auth.changes.add(const AuthUser(id: 'other', email: 'other@example.com'));
      auth.changes.add(const AuthUser(id: 'u', email: 'test@example.com'));
      gateway.pending!.complete(
        BundleAnalysisResponse({
          'P1': {
            AnalysisKind.towel: const AnalysisFinding(
              AnalysisVerdict.seen,
              '수건 모양',
            ),
          },
        }),
      );
      await until(tester, () => completed != null);
      expect(completed, isFalse);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      // Let cancelled route/UID operations finish before closing the test DB.
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      await pumpStorageOperation(tester, () async {
        await auth.changes.close();
        photos.dispose();
        await repo.close();
        await dir.delete(recursive: true);
      });
    },
  );
}
