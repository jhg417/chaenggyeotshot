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
import 'package:integration_test/integration_test.dart';
import 'package:sqflite/sqflite.dart' show getDatabasesPath;

import 'dart:ui' as ui;

import 'package:path/path.dart' as p;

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
  final List<XFile> file;
  @override
  Future<XFile?> pick(PhotoSource source) async => file.first;
  @override
  Future<XFile?> recover() async => null;
  @override
  Future<List<XFile>> pickMany(int limit) async => file;
  @override
  Future<List<XFile>> recoverMany() async => [];
}

class _Gateway implements AnalysisGateway, BundleAnalysisGateway {
  int calls = 0;
  final imageCounts = <int>[];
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
    imageCounts.add(images.length);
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
  for (var i = 0; i < 600; i++) {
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
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'native three-photo editor discovery quantity and return check preserve auth boundaries',
    (tester) async {
      late Directory dir;
      late SqliteTripRepository repo;
      late PhotoCoordinator photos;
      await tester.runAsync(() async {
        dir = await Directory.systemTemp.createTemp('bundle-workspace-');
        repo = await SqliteTripRepository.open(databasePath: '${dir.path}/db');
        await repo.createTrip('u', '묶음 여행');
        final inputs = <XFile>[];
        const sizes = [Size(400, 200), Size(200, 400), Size(300, 300)];
        for (var index = 0; index < 3; index++) {
          final recorder = ui.PictureRecorder();
          ui.Canvas(recorder).drawColor(
            ui.Color(0xff001100 + index * 0x220000),
            ui.BlendMode.src,
          );
          final picture = recorder.endRecording();
          final image = await picture.toImage(
            sizes[index].width.toInt(),
            sizes[index].height.toInt(),
          );
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          final bytes = data!.buffer.asUint8List(
            data.offsetInBytes,
            data.lengthInBytes,
          );
          image.dispose();
          picture.dispose();
          final source = await File('${dir.path}/source-$index.png')
              .writeAsBytes(bytes);
          inputs.add(XFile(source.path));
        }
        photos = PhotoCoordinator(
          repository: repo,
          files: PhotoFileStore(dir),
          gateway: _Picker(inputs),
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
      final photoShortcut = find.byKey(const Key('departure-photo-shortcut'));
      await until(
        tester,
        () => photos.ready && photoShortcut.evaluate().isNotEmpty,
      );
      await tester.ensureVisible(photoShortcut);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('bundle-edit')), findsNothing);
      await tester.tap(photoShortcut);
      await until(
        tester,
        () => find
            .byKey(const Key('bundle-guide-continue'))
            .evaluate()
            .isNotEmpty,
      );
      await tester.pumpAndSettle();
      expect(find.byType(BundleEditorDialog), findsNothing);
      await binding.convertFlutterSurfaceToImage();
      await tester.pumpAndSettle();
      await File(p.join(await getDatabasesPath(), 'bundle-photo-guide.png'))
          .writeAsBytes(await binding.takeScreenshot('bundle-photo-guide'));
      await tester.tap(find.byKey(const Key('bundle-guide-continue')));
      await until(
        tester,
        () => find
            .byKey(const Key('bundle-gallery'))
            .hitTestable()
            .evaluate()
            .isNotEmpty,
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
      await tester.pumpAndSettle();
      final previews = find.descendant(
        of: find.byType(BundleEditorDialog),
        matching: find.byType(Image),
      );
      expect(previews, findsNWidgets(3));
      const ratios = [2.0, .5, 1.0];
      for (var i = 0; i < ratios.length; i++) {
        expect(tester.widget<Image>(previews.at(i)).fit, BoxFit.contain);
        final size = tester.getSize(previews.at(i));
        expect(size.width / size.height, closeTo(ratios[i], .001));
      }
      await File(p.join(await getDatabasesPath(), 'bundle-photo-editor.png'))
          .writeAsBytes(await binding.takeScreenshot('bundle-photo-editor'));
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
      await tester.tap(find.text('사진 3장 보내고 분석'));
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
        () =>
            tester
                .widget<IconButton>(find.byKey(const Key('add-item')))
                .onPressed !=
            null,
      );
      final items = await tester.runAsync(() => repo.listItems('u', 1));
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
        () => find
            .byKey(const Key('bundle-gallery'))
            .hitTestable()
            .evaluate()
            .isNotEmpty,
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
        () =>
            tester
                .widget<IconButton>(find.byKey(const Key('add-item')))
                .onPressed !=
            null,
      );
      final returned = await tester.runAsync(() => repo.listItems('u', 1));
      expect(returned!.single.returnChecked, isTrue);
      expect(returned.single.departureChecked, isFalse);
      expect(gateway.calls, 2);
      expect(gateway.imageCounts, [3, 3]);
      expect(
        (await repo.getPhotoSet(
          'u',
          1,
          ChecklistStage.departure,
        )).photos.length,
        3,
      );
      expect(
        (await repo.getPhotoSet(
          'u',
          1,
          ChecklistStage.returning,
        )).photos.length,
        3,
      );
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
          for (final slot in ['P1', 'P2', 'P3'])
            slot: {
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
      await tester.runAsync(() async {
        await auth.changes.close();
        photos.dispose();
        await repo.close();
        if (!p.isWithin(Directory.systemTemp.path, dir.path) ||
            !p.basename(dir.path).startsWith('bundle-workspace-')) {
          throw StateError('Unexpected test path');
        }
        await dir.delete(recursive: true);
      });
    },
  );
}
