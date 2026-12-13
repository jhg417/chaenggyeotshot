import 'dart:async';
import 'dart:convert';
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
  PhotoFailure? cameraFailure;
  int calls = 0;
  @override
  Future<XFile?> pick(PhotoSource source) async {
    if (source == PhotoSource.camera && cameraFailure != null) {
      throw cameraFailure!;
    }
    return selected.firstOrNull;
  }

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

class _DelayedEditorCompletion extends BundleCoordinator {
  _DelayedEditorCompletion({
    required this.finished,
    required super.ownerId,
    required super.repository,
    required super.photos,
  });
  final Completer<void> finished;

  @override
  Future<void> confirm() async {
    await super.confirm();
    await finished.future;
  }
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
  fail(
    'Photo UI did not reach the expected state: ${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).join(" / ")}',
  );
}

Future<Size> _decodedSize(WidgetTester tester, Finder image) async {
  final raw = find.descendant(of: image, matching: find.byType(RawImage));
  await _until(
    tester,
    () =>
        raw.evaluate().isNotEmpty && tester.widget<RawImage>(raw).image != null,
  );
  final decoded = tester.widget<RawImage>(raw).image!;
  return Size(decoded.width.toDouble(), decoded.height.toDouble());
}

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late SqliteTripRepository repo;
  late PhotoCoordinator photos;
  late BundleCoordinator bundle;
  late _Picker picker;
  late bool editorClosed;

  Future<void> mount(
    WidgetTester tester, {
    bool allowAnalysis = false,
    ChecklistStage stage = ChecklistStage.departure,
    Completer<void>? afterConfirm,
  }) async {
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
      bundle = afterConfirm == null
          ? BundleCoordinator(ownerId: 'u', repository: repo, photos: photos)
          : _DelayedEditorCompletion(
              ownerId: 'u',
              repository: repo,
              photos: photos,
              finished: afterConfirm,
            );
    });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await _until(
        tester,
        () => PaintingBinding.instance.imageCache.pendingImageCount == 0,
      );
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
      await pumpStorageOperation(tester, () async {
        if (bundle.draft != null) await bundle.cancelEdit();
        bundle.dispose();
        photos.dispose();
        await repo.close();
        final prefix =
            '${Directory.systemTemp.absolute.path}${Platform.pathSeparator}photo-preview-';
        if (!dir.absolute.path.startsWith(prefix)) {
          throw StateError('Unexpected test directory');
        }
        for (var attempt = 0; ; attempt++) {
          try {
            await dir.delete(recursive: true);
            break;
          } on FileSystemException catch (error) {
            if (error.osError?.errorCode != 32 || attempt == 19) rethrow;
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
        }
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
                  stage,
                  allowAnalysis: allowAnalysis,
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

  Future<String?> addTestPhoto(WidgetTester tester) =>
      pumpStorageOperation(tester, () async {
        final source = await File('${dir.path}/small.png').writeAsBytes(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
          ),
        );
        picker.selected.add(XFile(source.path));
        await bundle.pick(PhotoSource.gallery);
        return bundle.draft!.photos.single.id;
      });

  testWidgets(
    'return gallery preserves the draft on denied access and a failed save',
    (t) async {
      await mount(t, stage: ChecklistStage.returning);
      await t.tap(find.byKey(const Key('bundle-guide-continue')));
      await t.pumpAndSettle();
      expect(find.text('복귀 사진'), findsOneWidget);
      picker.cameraFailure = const PhotoFailure('사진 접근 권한이 필요해요.');
      final capture = find.byKey(const Key('bundle-camera'));
      await t.ensureVisible(capture);
      await t.tap(capture);
      await _until(t, () => find.text('사진 접근 권한이 필요해요.').evaluate().isNotEmpty);
      expect(bundle.draft!.photos, isEmpty);
      final id = (await addTestPhoto(t))!;
      await t.pumpAndSettle();
      final photo = bundle.draft!.photos.single;
      await t.runAsync(() => photos.files.objectFile(id).writeAsBytes([0]));
      final save = find.byKey(const Key('bundle-editor-save'));
      await t.ensureVisible(save);
      await t.tap(save);
      await _until(t, () => !bundle.busy && bundle.error != null);
      expect(bundle.draft!.photos.single, photo);
      expect(find.byType(BundleEditorDialog), findsOneWidget);
      for (final stage in ChecklistStage.values) {
        final saved = await pumpStorageOperation(
          t,
          () => repo.getPhotoSet('u', 1, stage),
        );
        expect(saved!.photos, isEmpty);
      }
    },
  );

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
    'saving zero photos only asks for removal when the saved set had a photo',
    (tester) async {
      await mount(tester, allowAnalysis: true);
      final save = find.byKey(const Key('bundle-editor-save'));
      Future<void> enterEditor() async {
        await tester.tap(find.byKey(const Key('bundle-guide-continue')));
        await tester.pumpAndSettle();
      }

      await enterEditor();
      expect(tester.widget<ButtonStyleButton>(save).onPressed, isNull);
      final original = await addTestPhoto(tester);
      await tester.pumpAndSettle();
      await tester.ensureVisible(save);
      expect(tester.widget<ButtonStyleButton>(save).onPressed, isNotNull);
      await tester.tap(save);
      await _until(tester, () => bundle.draft == null);
      await tester.pumpAndSettle();
      await _until(tester, () => editorClosed);
      await tester.pumpAndSettle();
      await tester.tap(find.text('사진 편집 열기'));
      await _until(
        tester,
        () => find.byType(BundleEditorDialog).evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();
      final manage = find.byKey(const Key('photo-actions-1'));
      expect(manage, findsOneWidget);
      await tester.ensureVisible(manage);
      await tester.tap(manage);
      await tester.pumpAndSettle();
      final remove = find.byKey(const Key('bundle-photo-action-remove'));
      await tester.ensureVisible(remove);
      await tester.tap(remove);
      await _until(tester, () => bundle.draft!.photos.isEmpty && !bundle.busy);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text('모든 사진 제거'), findsOneWidget);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      final kept = await pumpStorageOperation(
        tester,
        () => repo.getPhotoSet('u', 1, ChecklistStage.departure),
      );
      expect(kept!.photos.single.id, original);
      await tester.tap(save);
      await tester.pumpAndSettle();
      await tester.tap(find.text('모두 제거'));
      await _until(tester, () => bundle.draft == null);
      final cleared = await pumpStorageOperation(
        tester,
        () => repo.getPhotoSet('u', 1, ChecklistStage.departure),
      );
      expect(cleared!.photos, isEmpty);
    },
  );

  testWidgets(
    'back after photo commit cannot pop the trip when editor completion arrives later',
    (tester) async {
      final finished = Completer<void>();
      await mount(tester, afterConfirm: finished);
      await tester.tap(find.byKey(const Key('bundle-guide-continue')));
      await tester.pumpAndSettle();
      final original = await addTestPhoto(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('bundle-editor-save')));
      await _until(tester, () => bundle.draft == null && !bundle.busy);
      await tester.binding.handlePopRoute();
      await tester.pump();
      finished.complete();
      await tester.pumpAndSettle();
      expect(find.text('사진 편집 열기'), findsOneWidget);
      final saved = await pumpStorageOperation(
        tester,
        () => repo.getPhotoSet('u', 1, ChecklistStage.departure),
      );
      expect(saved!.photos.single.id, original);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'gallery and zoom bound decoded pixels without upscaling or reordering stored photos',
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
          const sizes = [Size(3000, 4000), Size(4000, 3000), Size(640, 480)];
          final image = await picture.toImage(
            sizes[i].width.toInt(),
            sizes[i].height.toInt(),
          );
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          final f = await File('${dir.path}/gallery$i.png')
              .writeAsBytes(data!.buffer.asUint8List());
          picker.selected.add(XFile(f.path));
          image.dispose();
          picture.dispose();
        }
      });
      await pumpStorageOperation(
        tester,
        () => bundle.edit(1, ChecklistStage.departure),
      );
      await pumpStorageOperation(
        tester,
        () => bundle.pick(PhotoSource.gallery),
        maxFrames: 1200,
      );
      await pumpStorageOperation(tester, bundle.confirm);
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
        find.text('출발 사진 3/3'),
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
      expect(
        await _decodedSize(
          tester,
          find.descendant(
            of: find.bySemanticsLabel('사진 1 크게 보기'),
            matching: find.byType(Image),
          ),
        ),
        const Size(1536, 2048),
      );
      await tester.tap(find.bySemanticsLabel('사진 1 크게 보기'));
      await tester.pumpAndSettle();
      expect(
        await _decodedSize(
          tester,
          find.byWidgetPredicate(
            (widget) => widget is Image && widget.semanticLabel == '사진 1 확대',
          ),
        ),
        const Size(1536, 2048),
      );
      await tester.tap(find.byKey(const Key('stage-photo-back')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('photo-choice-2')));
      await tester.pump();
      expect(
        await _decodedSize(
          tester,
          find.descendant(
            of: find.bySemanticsLabel('사진 2 크게 보기'),
            matching: find.byType(Image),
          ),
        ),
        const Size(2048, 1536),
      );
      await tester.tap(find.byKey(const Key('photo-choice-3')));
      await tester.pump();
      expect(find.textContaining('미리보기 3/'), findsNothing);
      expect(
        tester
            .widget<Semantics>(
              find
                  .ancestor(
                    of: find.byKey(const Key('photo-choice-3')),
                    matching: find.byType(Semantics),
                  )
                  .first,
            )
            .properties
            .selected,
        isTrue,
      );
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
      expect(
        await _decodedSize(
          tester,
          find.descendant(
            of: find.bySemanticsLabel('사진 3 크게 보기'),
            matching: find.byType(Image),
          ),
        ),
        const Size(640, 480),
      );
      await tester.runAsync(() async {
        for (var i = 0; i < before.photos.length; i++) {
          expect(
            await photos.files.objectFile(before.photos[i].id).readAsBytes(),
            await File(picker.selected[i].path).readAsBytes(),
          );
        }
      });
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

  testWidgets('short handle drags settle and a long drag cancels the draft', (
    t,
  ) async {
    await mount(t);
    await t.tap(find.byKey(const Key('bundle-guide-continue')));
    await t.pumpAndSettle();
    await addTestPhoto(t);
    await t.pumpAndSettle();
    final handle = find.byKey(const Key('photo-management-handle'));
    await t.drag(handle, const Offset(0, 36));
    await t.pumpAndSettle();
    expect(handle.hitTestable(), findsOneWidget);
    expect(bundle.draft!.photos, hasLength(1));
    await t.drag(handle, const Offset(0, 165));
    await _until(t, () => editorClosed && bundle.draft == null);
    final stored = await pumpStorageOperation(
      t,
      () => repo.getPhotoSet('u', 1, ChecklistStage.departure),
    );
    expect(stored!.photos, isEmpty);
  });

  testWidgets(
    'three editor photos decode with a 2048 long edge while original files stay intact',
    (tester) async {
      await mount(tester);
      await tester.tap(find.byKey(const Key('bundle-guide-continue')));
      await tester.pumpAndSettle();
      const sizes = [Size(3000, 4000), Size(4000, 3000), Size(640, 480)];
      const decodedSizes = [Size(1536, 2048), Size(2048, 1536), Size(640, 480)];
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
          final file = await File('${dir.path}/large$i.png')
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
      for (var i = 0; i < sizes.length; i++) {
        final choice = find.byKey(Key('editor-photo-choice-${i + 1}'));
        await tester.ensureVisible(choice);
        await tester.tap(choice);
        await tester.pumpAndSettle();
        final image = find.byWidgetPredicate(
          (w) => w is Image && w.semanticLabel == '사진 ${i + 1} 확대',
        );
        expect(await _decodedSize(tester, image), decodedSizes[i]);
        expect(tester.widget<Image>(image).fit, BoxFit.contain);
        await tester.tap(find.byKey(const Key('stage-photo-back')));
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          expect(
            await photos.files
                .objectFile(bundle.draft!.photos[i].id)
                .readAsBytes(),
            await File(picker.selected[i].path).readAsBytes(),
          );
        });
      }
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
        await mount(tester, allowAnalysis: scaled);
        await tester.tap(find.byKey(const Key('bundle-guide-continue')));
        await tester.pumpAndSettle();
        expect(find.byType(BundleEditorDialog), findsOneWidget);
        expect(find.textContaining('여권·카드·얼굴'), findsOneWidget);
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
        for (var i = 0; i < sizes.length; i++) {
          final choice = find.byKey(Key('editor-photo-choice-${i + 1}'));
          await tester.ensureVisible(choice);
          await tester.tap(choice);
          await tester.pumpAndSettle();
          final image = find.byWidgetPredicate(
            (w) => w is Image && w.semanticLabel == '사진 ${i + 1} 확대',
          );
          expect(await _decodedSize(tester, image), sizes[i]);
          expect(tester.widget<Image>(image).fit, BoxFit.contain);
          await tester.tap(find.byKey(const Key('stage-photo-back')));
          await tester.pumpAndSettle();
        }
        await tester.ensureVisible(
          find.byKey(const Key('bundle-editor-cancel')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('bundle-editor-cancel')).hitTestable(),
          findsOneWidget,
        );
        await tester.ensureVisible(find.byKey(const Key('bundle-editor-save')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('bundle-editor-save')).hitTestable(),
          findsOneWidget,
        );
        if (scaled) {
          await tester.ensureVisible(
            find.byKey(const Key('bundle-editor-analyze')),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('bundle-editor-analyze')).hitTestable(),
            findsOneWidget,
          );
        }
        await tester.ensureVisible(
          find.byKey(const Key('bundle-editor-cancel')),
        );
        await tester.pumpAndSettle();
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
