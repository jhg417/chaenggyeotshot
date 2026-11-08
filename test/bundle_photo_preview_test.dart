import 'dart:io';
import 'dart:ui' as ui;

import 'package:chaenggyeotshot/features/bundles/bundle_coordinator.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_widgets.dart';
import 'package:chaenggyeotshot/features/photos/photo_coordinator.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/storage_test_operation.dart';

class _Picker implements PhotoGateway, MultiPhotoGateway {
  final selected = <XFile>[];
  int calls = 0;
  @override
  Future<XFile?> pick(PhotoSource source) async => selected.firstOrNull;
  @override
  Future<XFile?> recover() async => null;
  @override
  Future<List<XFile>> pickMany(int limit) async {
    calls++;
    return selected;
  }

  @override
  Future<List<XFile>> recoverMany() async => [];
}

Future<void> _until(WidgetTester tester, bool Function() done) async {
  final elapsed = Stopwatch()..start();
  while (elapsed.elapsed < const Duration(seconds: 4)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 20));
    if (done()) return;
  }
  fail('Photo UI did not reach the expected state');
}

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late SqliteTripRepository repo;
  late PhotoCoordinator photos;
  late BundleCoordinator bundle;
  late _Picker picker;
  late bool editorClosed;

  Future<void> mount(WidgetTester tester) async {
    editorClosed = false;
    await tester.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('photo-preview-');
      repo = await SqliteTripRepository.open(
        factory: databaseFactoryFfi,
        databasePath: '${dir.path}/test.db',
      );
      await repo.createTrip('u', '사진 여행');
      picker = _Picker();
      photos = PhotoCoordinator(
        repository: repo,
        files: PhotoFileStore(dir),
        gateway: picker,
      );
      await photos.setOwner('u');
      bundle = BundleCoordinator(
        ownerId: 'u',
        repository: repo,
        photos: photos,
      );
    });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpStorageOperation(tester, () async {
        if (bundle.draft != null) await bundle.cancelEdit();
        bundle.dispose();
        photos.dispose();
        await repo.close();
        await dir.delete(recursive: true);
      });
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                await showBundleEditor(
                  context,
                  bundle,
                  1,
                  ChecklistStage.departure,
                );
                editorClosed = true;
              },
              child: const Text('사진 편집 열기'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('사진 편집 열기'));
    await _until(
      tester,
      () =>
          find.byKey(const Key('bundle-guide-continue')).evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'guidance precedes editing and cancel leaves the current set untouched',
    (tester) async {
      await mount(tester);
      expect(find.byType(BundleEditorDialog), findsNothing);
      expect(find.textContaining('물품을 겹치지 않게'), findsOneWidget);
      expect(picker.calls, 0);
      final before = await pumpStorageOperation(
        tester,
        () => repo.getPhotoSet('u', 1, ChecklistStage.departure),
      );
      await tester.tap(find.byKey(const Key('bundle-guide-cancel')));
      await _until(tester, () => editorClosed && bundle.draft == null);
      await tester.pumpAndSettle();
      final after = await pumpStorageOperation(
        tester,
        () => repo.getPhotoSet('u', 1, ChecklistStage.departure),
      );
      expect(after!.contextKey, before!.contextKey);
      expect(
        await pumpStorageOperation(tester, repo.getPendingPhotoSetRequest),
        isNull,
      );
      expect(find.byType(BundleEditorDialog), findsNothing);
      expect(picker.calls, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'gallery selection changes preview without reordering stored photos',
    (tester) async {
      await mount(tester);
      await tester.tap(find.byKey(const Key('bundle-guide-cancel')));
      await _until(tester, () => editorClosed && bundle.draft == null);
      await tester.runAsync(() async {
        for (var i = 0; i < 3; i++) {
          final recorder = ui.PictureRecorder();
          Canvas(recorder).drawColor(
            [Colors.blue, Colors.red, Colors.black][i],
            BlendMode.src,
          );
          final picture = recorder.endRecording();
          final image = await picture.toImage(80, 120);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          final f = await File('${dir.path}/gallery$i.png')
              .writeAsBytes(data!.buffer.asUint8List());
          picker.selected.add(XFile(f.path));
          image.dispose();
          picture.dispose();
        }
      });
      await pumpStorageOperation(tester, () async {
        await bundle.edit(1, ChecklistStage.departure);
        await bundle.pick(PhotoSource.gallery);
        await bundle.confirm();
      });
      final before = (await pumpStorageOperation(
        tester,
        () => repo.getPhotoSet('u', 1, ChecklistStage.departure),
      ))!;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: BundlePhotoSection(
                coordinator: bundle,
                tripId: 1,
                stage: ChecklistStage.departure,
                enabled: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('미리보기 1/3'),
        findsOneWidget,
        reason:
            'stored=${before.photos.length}; visible=${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).join("/")}',
      );
      await _until(
        tester,
        () => tester
            .widgetList<Semantics>(find.byType(Semantics))
            .any(
              (s) =>
                  s.properties.label == '사진 1 크게 보기' &&
                  s.properties.value == '불러옴',
            ),
      );
      await tester.tap(find.byKey(const Key('photo-choice-3')));
      await tester.pump();
      expect(find.text('미리보기 3/3'), findsOneWidget);
      await _until(
        tester,
        () => tester
            .widgetList<Semantics>(find.byType(Semantics))
            .any(
              (s) =>
                  s.properties.label == '사진 3 크게 보기' &&
                  s.properties.value == '불러옴',
            ),
      );
      final after = (await pumpStorageOperation(
        tester,
        () => repo.getPhotoSet('u', 1, ChecklistStage.departure),
      ))!;
      expect(after.contextKey, before.contextKey);
      expect(after.photos.map((p) => p.id), before.photos.map((p) => p.id));
      await _until(
        tester,
        () => PaintingBinding.instance.imageCache.pendingImageCount == 0,
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final scaled in [false, true]) {
    testWidgets(
      'all three photo orientations remain whole with reachable actions scaled=$scaled',
      (tester) async {
        tester.view.physicalSize = scaled
            ? const Size(320, 640)
            : const Size(400, 850);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        if (scaled) {
          tester.platformDispatcher.textScaleFactorTestValue = 2;
          tester.view.viewInsets = const FakeViewPadding(bottom: 260);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        }
        await mount(tester);
        await tester.tap(find.byKey(const Key('bundle-guide-continue')));
        await tester.pumpAndSettle();
        expect(find.byType(BundleEditorDialog), findsOneWidget);
        expect(find.textContaining('물품을 겹치지 않게'), findsNothing);
        const sizes = [Size(400, 200), Size(200, 400), Size(300, 300)];
        await tester.runAsync(() async {
          for (var i = 0; i < sizes.length; i++) {
            final recorder = ui.PictureRecorder();
            Canvas(recorder).drawColor(Colors.blue, BlendMode.src);
            final picture = recorder.endRecording();
            final image = await picture.toImage(
              sizes[i].width.toInt(),
              sizes[i].height.toInt(),
            );
            final data = await image.toByteData(format: ui.ImageByteFormat.png);
            final file = await File('${dir.path}/source$i.png')
                .writeAsBytes(data!.buffer.asUint8List());
            picker.selected.add(XFile(file.path));
            image.dispose();
            picture.dispose();
          }
        });
        await pumpStorageOperation(
          tester,
          () => bundle.pick(PhotoSource.gallery),
        );
        await tester.pumpAndSettle();
        final images = find.descendant(
          of: find.byType(BundleEditorDialog),
          matching: find.byType(Image),
        );
        expect(images, findsNWidgets(3));
        for (var i = 0; i < sizes.length; i++) {
          expect(tester.widget<Image>(images.at(i)).fit, BoxFit.contain);
          final rendered = tester.getSize(images.at(i));
          expect(
            rendered.width / rendered.height,
            closeTo(sizes[i].aspectRatio, .001),
          );
          expect(rendered.height, lessThanOrEqualTo(320));
          expect(
            rendered.height,
            lessThanOrEqualTo(tester.view.physicalSize.height * .45),
          );
        }
        expect(
          find.byKey(const Key('bundle-editor-cancel')).hitTestable(),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('bundle-editor-save')).hitTestable(),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('bundle-editor-cancel')));
        await _until(tester, () => editorClosed && bundle.draft == null);
        expect(
          (await pumpStorageOperation(
            tester,
            () => repo.getPhotoSet('u', 1, ChecklistStage.departure),
          ))!.photos,
          isEmpty,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
