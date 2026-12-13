import 'dart:io';
import 'dart:ui' as ui;

import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_coordinator.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_widgets.dart';
import 'package:chaenggyeotshot/features/photos/photo_coordinator.dart';
import 'package:chaenggyeotshot/features/photos/photo_evidence_box.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/photos/photo_zoom_viewer.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/features/trips/packing_tab_widgets.dart';
import 'package:chaenggyeotshot/features/trips/trip_workspace.dart';
import 'package:chaenggyeotshot/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/storage_test_operation.dart';
import 'auth_ui_test.dart' show FakeAuth;

class _Picker implements PhotoGateway, MultiPhotoGateway {
  final selected = <XFile>[];

  @override
  Future<XFile?> pick(PhotoSource source) async => selected.firstOrNull;
  @override
  Future<List<XFile>> pickMany(int limit) async =>
      selected.take(limit).toList();
  @override
  Future<XFile?> recover() async => null;
  @override
  Future<List<XFile>> recoverMany() async => [];
}

Future<void> _until(WidgetTester tester, bool Function() done) async {
  for (var frame = 0; frame < 300; frame++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 20));
    if (done()) return;
  }
  fail('Photo controls did not reach the expected state.');
}

void main() {
  testWidgets(
    'full photo viewer keeps the outline with double tap, pan and reset',
    (t) async {
      await t.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PhotoZoomViewer(
              fullScreenControls: true,
              child: PhotoEvidenceOverlay(
                imageSize: const Size(400, 200),
                box: PhotoEvidenceBox.fromJson([300, 350, 600, 700])!,
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      );
      final viewer = find.byType(InteractiveViewer);
      final outline = find.byKey(const Key('photo-evidence-outline'));
      final center = t.getCenter(viewer);
      final fit = t.getRect(outline);
      Future<void> doubleTap() async {
        await t.tapAt(center);
        await t.pump(const Duration(milliseconds: 60));
        await t.tapAt(center);
        await t.pumpAndSettle();
      }

      await doubleTap();
      final zoomed = t.getRect(outline);
      expect(zoomed.width, closeTo(fit.width * 2, .001));
      await t.drag(viewer, const Offset(42, -30));
      await t.pumpAndSettle();
      final panned = t.getRect(outline);
      expect(panned.width, closeTo(zoomed.width, .001));
      expect(panned.left, greaterThan(zoomed.left));
      expect(panned.top, lessThan(zoomed.top));
      await doubleTap();
      expect(t.getRect(outline), fit);
      await t.tap(find.byKey(const Key('photo-zoom-out')));
      await t.pumpAndSettle();
      expect(t.getRect(outline).width, lessThan(fit.width));
      await t.tap(find.byKey(const Key('photo-zoom-fit')));
      await t.pumpAndSettle();
      expect(t.getRect(outline), fit);
      final left = await t.startGesture(center - const Offset(24, 0));
      final right = await t.startGesture(center + const Offset(24, 0));
      await left.moveBy(const Offset(-28, 0));
      await right.moveBy(const Offset(28, 0));
      await t.pump();
      await left.up();
      await right.up();
      await t.pumpAndSettle();
      expect(t.getRect(outline).width, greaterThan(fit.width));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'object outline follows contained image through zoom and layout rotation',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final box = PhotoEvidenceBox.fromJson([100, 250, 600, 750])!;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PhotoZoomViewer(
              child: PhotoEvidenceOverlay(
                imageSize: const Size(400, 200),
                box: box,
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      );
      final viewer = find.byType(InteractiveViewer);
      final outline = find.byKey(const Key('photo-evidence-outline'));
      final portrait = tester.getRect(viewer);
      final initial = tester.getRect(outline);
      expect(initial.left, closeTo(portrait.left + 80, .001));
      expect(initial.top, closeTo(portrait.center.dy - 64, .001));
      expect(initial.size, const Size(160, 80));
      await tester.tap(find.byKey(const Key('photo-zoom-in')));
      await tester.pumpAndSettle();
      expect(tester.getRect(outline).width, closeTo(240, .001));
      await tester.tap(find.byKey(const Key('photo-zoom-fit')));
      await tester.binding.setSurfaceSize(const Size(640, 320));
      await tester.pumpAndSettle();
      final landscape = tester.getRect(viewer);
      final image = Alignment.center.inscribe(
        applyBoxFit(
          BoxFit.contain,
          const Size(400, 200),
          landscape.size,
        ).destination,
        landscape,
      );
      final rotated = tester.getRect(outline);
      expect(rotated.left, closeTo(image.left + image.width * .25, .001));
      expect(rotated.top, closeTo(image.top + image.height * .1, .001));
      expect(tester.takeException(), isNull);
    },
  );
  sqfliteFfiInit();
  late Directory directory;
  late SqliteTripRepository repository;
  late PhotoCoordinator photos;
  late BundleCoordinator coordinator;
  late _Picker picker;

  Future<void> prepare(WidgetTester tester, {int count = 1}) async {
    await tester.runAsync(() async {
      directory = await Directory.systemTemp.createTemp('ui-photo-controls-');
      repository = await SqliteTripRepository.open(
        factory: databaseFactoryFfi,
        databasePath: '${directory.path}/test.db',
      );
      await repository.createTrip('u', '사진 시험 여행');
      picker = _Picker();
      for (var i = 0; i < count; i++) {
        final recorder = ui.PictureRecorder();
        Canvas(
          recorder,
        ).drawColor([Colors.blue, Colors.red, Colors.green][i], BlendMode.src);
        final picture = recorder.endRecording();
        final image = await picture.toImage(2, 2);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        final file = await File('${directory.path}/source-$i.png')
            .writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
        picture.dispose();
        picker.selected.add(XFile(file.path));
      }
      photos = PhotoCoordinator(
        repository: repository,
        files: PhotoFileStore(directory),
        gateway: picker,
      );
      await photos.setOwner('u');
      coordinator = BundleCoordinator(
        ownerId: 'u',
        repository: repository,
        photos: photos,
      );
      await coordinator.edit(1, ChecklistStage.departure);
      await coordinator.pick(PhotoSource.gallery);
    });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      for (var i = 0; i < 100; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump();
        if (PaintingBinding.instance.imageCache.pendingImageCount == 0) break;
      }
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
      await pumpStorageOperation(tester, () async {
        if (coordinator.draft != null) await coordinator.cancelEdit();
        coordinator.dispose();
        photos.dispose();
        await repository.close();
        final expectedPrefix =
            '${Directory.systemTemp.absolute.path}${Platform.pathSeparator}ui-photo-controls-';
        if (!directory.absolute.path.startsWith(expectedPrefix)) {
          throw StateError('Unexpected test directory');
        }
        for (var attempt = 0; ; attempt++) {
          try {
            await directory.delete(recursive: true);
            break;
          } on FileSystemException catch (error) {
            if (error.osError?.errorCode != 32 || attempt == 19) rethrow;
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
        }
      });
    });
  }

  Future<void> mountEditor(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => BundleEditorDialog(
                  coordinator: coordinator,
                  allowAnalysis: true,
                ),
              ),
              child: const Text('편집 열기'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('편집 열기'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'zoom actions change only the local transform and fit resets it',
    (tester) async {
      await prepare(tester);
      final photo = coordinator.draft!.photos.single;
      final before = await tester.runAsync(
        () => photos.files.objectFile(photo.id).readAsBytes(),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    showStagePhotoZoom(context, photos.files, photo, 1),
                child: const Text('사진 확대 열기'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('사진 확대 열기'));
      await _until(
        tester,
        () => find.byType(InteractiveViewer).evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();
      final zoomIn = find.byKey(const Key('photo-zoom-in'));
      expect(find.text('출발 사진 1'), findsOneWidget);
      expect(find.textContaining('분석 당시'), findsNothing);
      final zoomOut = find.byKey(const Key('photo-zoom-out'));
      final fit = find.byKey(const Key('photo-zoom-fit'));
      for (final action in [zoomOut, fit, zoomIn]) {
        expect(action.hitTestable(), findsOneWidget);
        expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(action).width, greaterThanOrEqualTo(48));
      }
      final viewer = tester.widget<InteractiveViewer>(
        find.byType(InteractiveViewer),
      );
      final transformation = viewer.transformationController!;
      expect(transformation.value.getMaxScaleOnAxis(), 1);
      await tester.tap(zoomIn);
      await tester.pump();
      final enlarged = transformation.value.getMaxScaleOnAxis();
      expect(enlarged, greaterThan(1));
      await tester.tap(zoomOut);
      await tester.pump();
      expect(transformation.value.getMaxScaleOnAxis(), lessThan(enlarged));
      await tester.tap(zoomIn);
      await tester.pump();
      await tester.tap(fit);
      await tester.pump();
      expect(transformation.value, Matrix4.identity());
      expect(coordinator.draft!.photos.single.id, photo.id);
      expect(
        await tester.runAsync(
          () => photos.files.objectFile(photo.id).readAsBytes(),
        ),
        before,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('zoom actions stay reachable at 320dp and 200 percent text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: const Scaffold(
          body: PhotoZoomViewer(
            child: SizedBox(
              width: 200,
              height: 100,
              child: ColoredBox(color: Colors.blue),
            ),
          ),
        ),
      ),
    );
    final transformation = tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer))
        .transformationController!;
    final zoomIn = find.byKey(const Key('photo-zoom-in'));
    final zoomOut = find.byKey(const Key('photo-zoom-out'));
    final fit = find.byKey(const Key('photo-zoom-fit'));
    for (final action in [zoomIn, zoomOut, fit]) {
      expect(action.hitTestable(), findsOneWidget);
      expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
      final rect = tester.getRect(action);
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(320));
    }
    for (var i = 0; i < 6; i++) {
      await tester.tap(zoomIn);
      await tester.pump();
    }
    expect(transformation.value.getMaxScaleOnAxis(), 4);
    expect(tester.widget<TextButton>(zoomIn).onPressed, isNull);
    for (var i = 0; i < 8; i++) {
      await tester.tap(zoomOut);
      await tester.pump();
    }
    expect(transformation.value.getMaxScaleOnAxis(), .5);
    expect(tester.widget<TextButton>(zoomOut).onPressed, isNull);
    await tester.tap(fit);
    await tester.pump();
    expect(transformation.value, Matrix4.identity());
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'inline controls keep management attached to the selected photo',
    (tester) async {
      await prepare(tester, count: 3);
      await mountEditor(tester);
      final originalIds = coordinator.draft!.photos.map((p) => p.id).toList();
      final manage = find.byKey(const Key('photo-actions-1'));
      final panel = find.byKey(const Key('bundle-photo-controls'));
      Finder action(String name) =>
          find.byKey(Key('bundle-photo-action-$name'));
      bool enabled(String name) =>
          tester.widget<IconButton>(action(name)).onPressed != null;
      expect(manage, findsOneWidget);
      expect(panel.hitTestable(), findsNothing);
      expect(find.textContaining('최대 3장까지 등록'), findsOneWidget);
      final barrierCount = find
          .byType(ModalBarrier, skipOffstage: false)
          .evaluate()
          .length;
      await tester.ensureVisible(manage);
      await tester.tap(manage);
      await tester.pumpAndSettle();
      expect(panel, findsOneWidget);
      expect(
        find.byType(ModalBarrier, skipOffstage: false),
        findsNWidgets(barrierCount),
      );
      expect(
        find.byKey(const Key('bundle-camera')).hitTestable(),
        findsNothing,
      );
      expect(enabled('earlier'), isFalse);
      expect(enabled('later'), isTrue);

      final second = find.byKey(const Key('editor-photo-choice-2'));
      final selectedManagement = find.byKey(const Key('photo-actions-2'));
      await tester.ensureVisible(selectedManagement);
      await tester.tap(selectedManagement);
      await tester.pumpAndSettle();
      expect(enabled('earlier'), isTrue);
      expect(enabled('later'), isTrue);
      await tester.ensureVisible(second);
      await tester.tap(second);
      await tester.pumpAndSettle();
      expect(coordinator.draft!.photos.map((p) => p.id), originalIds);
      expect(find.text('출발 사진 2'), findsOneWidget);
      await tester.tap(find.byKey(const Key('stage-photo-back')));
      await tester.pumpAndSettle();
      expect(panel, findsOneWidget);
      final move = action('earlier');
      await tester.ensureVisible(move);
      await tester.tapAt(tester.getRect(move).centerLeft + const Offset(4, 0));
      await _until(
        tester,
        () =>
            !coordinator.busy &&
            coordinator.draft!.photos.first.id == originalIds[1],
      );
      await tester.pumpAndSettle();
      expect(coordinator.draft!.photos.map((p) => p.id), [
        originalIds[1],
        originalIds[0],
        originalIds[2],
      ]);
      expect(enabled('earlier'), isFalse);
      expect(
        find.descendant(of: panel, matching: find.text('사진 1')),
        findsOneWidget,
      );
      final first = find.byKey(const Key('editor-photo-choice-1'));
      await tester.ensureVisible(first);
      await tester.tap(first);
      await tester.pumpAndSettle();
      expect(find.text('출발 사진 1'), findsOneWidget);
      await tester.tap(find.byKey(const Key('stage-photo-back')));
      await tester.pumpAndSettle();
      final last = find.byKey(const Key('photo-actions-3'));
      await tester.ensureVisible(last);
      await tester.tap(last);
      await tester.pumpAndSettle();
      expect(enabled('later'), isFalse);
      picker.selected.clear();
      final replace = action('replace');
      await tester.ensureVisible(replace);
      await tester.tap(replace);
      await _until(tester, () => !coordinator.busy);
      await tester.pumpAndSettle();
      expect(coordinator.draft!.photos.last.id, originalIds.last);
      expect(
        find.descendant(of: panel, matching: find.text('사진 3')),
        findsOneWidget,
      );
      await tester.ensureVisible(last);
      await tester.tap(last);
      await tester.pump();
      expect(
        find.descendant(of: panel, matching: find.text('사진 3')),
        findsOneWidget,
      );
      await tester.pumpAndSettle();
      expect(panel.hitTestable(), findsNothing);
      expect(
        find.byKey(const Key('bundle-camera')).hitTestable(),
        findsOneWidget,
      );
      for (final number in [1, 2, 3]) {
        final more = find.byKey(Key('photo-actions-$number'));
        await tester.ensureVisible(more);
        await tester.tap(more);
        await tester.pump(const Duration(milliseconds: 25));
      }
      await tester.pumpAndSettle();
      expect(panel, findsOneWidget);
      expect(
        find.descendant(of: panel, matching: find.text('사진 3')),
        findsOneWidget,
      );
      expect(
        find.byType(ModalBarrier, skipOffstage: false),
        findsNWidgets(barrierCount),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'photo management replaces the packing content at a fixed boundary',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(420, 900);
      addTearDown(tester.view.reset);
      await prepare(tester, count: 3);
      final photoIds = coordinator.draft!.photos.map((p) => p.id).toList();
      await pumpStorageOperation(tester, () async {
        await coordinator.confirm();
        await coordinator.edit(1, ChecklistStage.returning);
        await coordinator.pick(PhotoSource.gallery);
        await coordinator.confirm();
        for (var i = 1; i <= 22; i++) {
          await repository.addItem('u', 1, '준비물 $i', 1, '');
        }
      });
      const user = AuthUser(id: 'u', email: 'photo@test.example');
      final auth = FakeAuth()..current = user;
      addTearDown(auth.events.close);
      await tester.pumpWidget(
        AppShell(
          home: TripWorkspace(
            user: user,
            auth: auth,
            repository: repository,
            photos: photos,
            bundles: coordinator,
          ),
        ),
      );
      Finder keyed(String value) => find.byKey(Key(value));
      Future<void> press(Finder finder) async {
        if (finder.hitTestable().evaluate().isEmpty) {
          await tester.ensureVisible(finder);
        }
        await tester.tap(finder);
        await _until(tester, () => !tester.binding.hasScheduledFrame);
      }

      final content = keyed('packing-photo-content');
      await _until(tester, () => keyed('travel-packing').evaluate().isNotEmpty);
      await press(keyed('travel-packing'));
      final list = keyed('checklist-1-packing');
      await _until(tester, () => list.evaluate().isNotEmpty);
      final cover = find.byType(PackingTabHeader);
      final coverBefore = tester.getRect(cover);
      final originalRoute = ModalRoute.of(tester.element(cover));
      final controller = tester.widget<CustomScrollView>(list).controller!;
      final departure = keyed('departure-photo-shortcut');
      await press(departure);
      await _until(tester, () => content.evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(tester.getRect(cover), coverBefore);
      expect(tester.getTopLeft(content).dy, coverBefore.bottom);
      expect(
        tester.getRect(content).bottom -
            tester.getRect(keyed('bundle-editor-save')).bottom,
        lessThanOrEqualTo(20),
      );
      expect(ModalRoute.of(tester.element(content)), same(originalRoute));
      expect(find.byType(PackingProgress), findsNothing);
      expect(keyed('packing-stage-returning'), findsNothing);
      expect(list, findsNothing);
      final fixed = [
        cover,
        content,
        find.text('출발 사진'),
        keyed('bundle-editor-count'),
        keyed('editor-photo-choice-1'),
        keyed('bundle-editor-guidance'),
        keyed('bundle-editor-save'),
      ];
      final initial = fixed.map(tester.getRect).toList();
      for (final number in [1, 2, 3]) {
        await press(keyed('photo-actions-$number'));
        expect(fixed.map(tester.getRect).toList(), initial);
        final replace = tester.getRect(keyed('bundle-photo-action-replace'));
        final reorder = keyed('bundle-photo-reorder');
        final reorderRect = tester.getRect(reorder);
        final remove = tester.getRect(keyed('bundle-photo-action-remove'));
        expect(replace.width, greaterThan(48));
        expect(replace.height, 48);
        expect(remove.size, const Size.square(48));
        expect(reorderRect.size, const Size(97, 48));
        expect(replace.center.dy, reorderRect.center.dy);
        expect(remove.center.dy, reorderRect.center.dy);
        expect(reorderRect.left - replace.right, 8);
        expect(remove.left - reorderRect.right, 8);
        for (final (action, tooltip) in [
          ('earlier', '사진을 이전 위치로 이동'),
          ('later', '사진을 다음 위치로 이동'),
        ]) {
          final arrow = keyed('bundle-photo-action-$action');
          expect(find.descendant(of: reorder, matching: arrow), findsOneWidget);
          expect(tester.getSize(arrow), const Size.square(48));
          expect(tester.widget<IconButton>(arrow).tooltip, tooltip);
        }
        expect(
          tester
              .widget<IconButton>(keyed('bundle-photo-action-remove'))
              .tooltip,
          '목록에서 사진 제거',
        );
        expect(
          tester.getSize(keyed('bundle-photo-manage-close')),
          const Size.square(48),
        );
      }
      await press(keyed('editor-photo-choice-3'));
      expect(find.byKey(const Key('stage-photo-back')), findsOneWidget);
      await press(keyed('stage-photo-back'));
      expect(fixed.map(tester.getRect).toList(), initial);
      expect(
        keyed('bundle-photo-action-replace').hitTestable(),
        findsOneWidget,
      );
      await press(keyed('bundle-photo-manage-close'));
      expect(fixed.map(tester.getRect).toList(), initial);
      await tester.binding.handlePopRoute();
      await _until(tester, () => coordinator.draft == null);
      await tester.pumpAndSettle();
      expect(content, findsNothing);
      expect(list, findsOneWidget);
      expect(tester.getRect(cover), coverBefore);

      await press(keyed('packing-stage-returning'));
      await press(keyed('packing-filter-unchecked'));
      controller.jumpTo(180);
      await tester.pumpAndSettle();
      final previousOffset = controller.offset;
      await press(keyed('return-photo-shortcut'));
      await _until(tester, () => content.evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(find.text('복귀 사진'), findsOneWidget);
      expect(find.byType(PackingProgress), findsNothing);
      await press(keyed('bundle-editor-save'));
      await _until(tester, () => content.evaluate().isEmpty);
      await tester.pumpAndSettle();
      expect(controller.offset, previousOffset);
      expect(keyed('return-photo-shortcut'), findsOneWidget);
      final after = await pumpStorageOperation(
        tester,
        () => repository.getPhotoSet('u', 1, ChecklistStage.departure),
      );
      expect(after!.photos.map((p) => p.id), photoIds);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'small large-text editor exposes management save and header close',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await prepare(tester);
      await mountEditor(tester);
      final close = find.byKey(const Key('bundle-editor-cancel'));
      expect(close.hitTestable(), findsOneWidget);
      expect(tester.getSize(close), const Size(48, 48));
      for (final key in [
        'bundle-camera',
        'bundle-gallery',
        'photo-actions-1',
      ]) {
        final action = find.byKey(Key(key));
        await tester.ensureVisible(action);
        await tester.pumpAndSettle();
        expect(action.hitTestable(), findsOneWidget);
      }
      await tester.tap(find.byKey(const Key('photo-actions-1')));
      await tester.pumpAndSettle();
      for (final name in ['replace', 'earlier', 'later', 'remove']) {
        final action = find.byKey(Key('bundle-photo-action-$name'));
        await tester.ensureVisible(action);
        await tester.pumpAndSettle();
        expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
        if (name == 'earlier' || name == 'later') {
          expect(tester.widget<IconButton>(action).onPressed, isNull);
        } else {
          expect(action.hitTestable(), findsOneWidget);
        }
      }
      for (final key in ['bundle-editor-save', 'bundle-editor-analyze']) {
        final action = find.byKey(Key(key));
        await tester.ensureVisible(action);
        await tester.pumpAndSettle();
        expect(action.hitTestable(), findsOneWidget);
        expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
      }
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(close);
      await tester.pumpAndSettle();
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(find.byType(BundleEditorDialog), findsNothing);
      expect(coordinator.draft!.photos, hasLength(1));
    },
  );

  testWidgets('existing saved photos open the editor directly', (tester) async {
    await prepare(tester);
    await pumpStorageOperation(tester, coordinator.confirm);
    var editorClosed = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                await showBundleEditor(
                  context,
                  coordinator,
                  1,
                  ChecklistStage.departure,
                );
                editorClosed = true;
              },
              child: const Text('저장 사진 편집'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('저장 사진 편집'));
    await _until(
      tester,
      () =>
          find.byType(BundleEditorDialog).evaluate().isNotEmpty ||
          find.byKey(const Key('bundle-guide-continue')).evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
    expect(find.byType(BundleEditorDialog), findsOneWidget);
    expect(find.byKey(const Key('bundle-guide-continue')), findsNothing);
    await tester.tap(find.byKey(const Key('bundle-editor-cancel')));
    await _until(tester, () => editorClosed);
    await tester.pumpAndSettle();
  });

  testWidgets(
    'single photo has one populated slot and keeps explicit next consent',
    (t) async {
      await prepare(t);
      final before = coordinator.draft!.photos.single.id;
      await mountEditor(t);
      expect(find.byKey(const Key('editor-photo-choice-1')), findsOneWidget);
      expect(find.byKey(const Key('editor-photo-choice-2')), findsNothing);
      expect(find.text('저장 후 전송 확인'), findsOneWidget);
      expect(find.text('점검 사진 저장'), findsOneWidget);
      await t.tap(find.byKey(const Key('bundle-editor-cancel')));
      await t.pumpAndSettle();
      expect(coordinator.draft!.photos.single.id, before);
    },
  );
}
