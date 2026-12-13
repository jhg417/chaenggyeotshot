import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_coordinator.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/photos/photo_widgets.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

import 'support/delegating_repository.dart';

class _Auth implements AuthGateway {
  @override
  Future<void> sendPasswordResetEmail(String email) async {}

  @override
  Stream<AuthUser?> authStateChanges() =>
      Stream.value(const AuthUser(id: 'u', email: 'test@example.com'));
  @override
  Future<void> register(String email, String password) async {}
  @override
  Future<void> signIn(String email, String password) async {}
  @override
  Future<void> signOut() async {}
}

class _Gateway implements PhotoGateway {
  _Gateway(this.file);
  final XFile file;
  @override
  Future<XFile?> pick(PhotoSource source) async => file;
  @override
  Future<XFile?> recover() async => null;
}

// Wait for observable UI state while letting real file/decoder work complete.
Future<void> _until(WidgetTester tester, bool Function() condition) async {
  for (var frame = 0; frame < 300; frame++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 20));
    if (condition()) {
      await tester.pumpAndSettle();
      return;
    }
  }
  fail(
    'Photo UI did not reach expected state: ${tester.widgetList<Text>(find.byType(Text)).map((text) => text.data).join(" / ")}',
  );
}

// A confirmed-photo refresh can still own the storage queue when the preview
// route closes. Progress both schedulers while inspecting the saved state.
Future<T?> _pumpOperation<T>(
  WidgetTester tester,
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
  await _until(tester, () => done);
  if (failure != null) Error.throwWithStackTrace(failure!, stack!);
  return value;
}

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late SqliteTripRepository repo;
  late Trip trip;
  late PhotoCoordinator photos;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('photo-ui-');
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: '${dir.path}/test.db',
    );
    trip = await repo.createTrip('u', '여행');
    final item = await repo.addItem('u', trip.id, '수건', 1, '메모');
    await repo.setDepartureChecked('u', trip.id, item.id, true);
    final file = File('${dir.path}/input.png');
    await file.writeAsBytes(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      ),
    );
    photos = PhotoCoordinator(
      repository: repo,
      files: PhotoFileStore(dir),
      gateway: _Gateway(XFile(file.path)),
    );
    await photos.setOwner('u');
  });
  tearDown(() async {
    await photos.cancel();
    photos.dispose();
    await repo.close();
    await dir.delete(recursive: true);
  });
  testWidgets(
    'photo preview cancel and confirm preserve checks at small and large text sizes',
    (tester) async {
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      });
      await tester.pumpWidget(
        // Exercise the retained legacy route without the bundle capability.
        ChaenggyeotshotApp(
          auth: _Auth(),
          repository: DelegatingRepository(repo),
          photos: photos,
        ),
      );
      Future<void> openTrip() async {
        // At large text sizes the center of the cover can fall on the
        // nested trip picker. The title belongs to the cover's own action.
        final title = find.descendant(
          of: find.byKey(Key('trip-card-${trip.id}')),
          matching: find.text(trip.name),
        );
        await _until(tester, () => title.hitTestable().evaluate().isNotEmpty);
        await tester.tap(title);
        await _until(
          tester,
          () =>
              find.byKey(const Key('departure-progress')).evaluate().isNotEmpty,
        );
      }

      Future<void> expectChecksPreserved() async {
        final item = (await _pumpOperation(
          tester,
          () => repo.listItems('u', trip.id),
        ))!.single;
        expect([item.departureChecked, item.returnChecked], [true, false]);
      }

      await openTrip();
      await _until(
        tester,
        () => find.byType(CustomScrollView).evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('photo-add')),
        150,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await _until(
        tester,
        () => find.byKey(const Key('photo-add')).evaluate().isNotEmpty,
      );
      Future<void> openSources() async {
        final add = find.byKey(const Key('photo-add'));
        await Scrollable.ensureVisible(tester.element(add), alignment: .5);
        await tester.pumpAndSettle();
        expect(add.hitTestable(), findsOneWidget);
        await tester.tap(add);
        await tester.pumpAndSettle();
      }

      Future<void> pick() async {
        await openSources();
        await tester.tap(find.byKey(const Key('photo-gallery')));
        await _until(
          tester,
          () => find.byType(PhotoPreviewPage).evaluate().isNotEmpty,
        );
        await tester.scrollUntilVisible(
          find.byKey(const Key('photo-confirm')),
          120,
          scrollable: find.byType(Scrollable).first,
        );
      }

      await pick();
      expect(
        await _pumpOperation(
          tester,
          () => repo.getPhoto('u', trip.id, ChecklistStage.departure),
        ),
        isNull,
      );
      await tester.tap(find.byKey(const Key('photo-cancel')));
      await _until(
        tester,
        () => find.byType(PhotoPreviewPage).evaluate().isEmpty,
      );
      expect(
        await _pumpOperation(
          tester,
          () => repo.getPhoto('u', trip.id, ChecklistStage.departure),
        ),
        isNull,
      );
      await expectChecksPreserved();
      await pick();
      await tester.tap(find.byKey(const Key('photo-confirm')));
      await _until(
        tester,
        () => find.byType(PhotoPreviewPage).evaluate().isEmpty,
      );
      final savedPhoto = await _pumpOperation(
        tester,
        () => repo.getPhoto('u', trip.id, ChecklistStage.departure),
      );
      expect(savedPhoto, isNotNull);
      await expectChecksPreserved();
      await tester.pumpWidget(const SizedBox.shrink());
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        ChaenggyeotshotApp(
          auth: _Auth(),
          repository: DelegatingRepository(repo),
          photos: photos,
        ),
      );
      await openTrip();
      await tester.scrollUntilVisible(
        find.byKey(const Key('photo-add')),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await _until(
        tester,
        () => find
            .descendant(
              of: find.byType(PhotoSection),
              matching: find.byType(Image),
            )
            .evaluate()
            .isNotEmpty,
      );
      await pick();
      await tester.scrollUntilVisible(
        find.byKey(const Key('photo-cancel')),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('photo-cancel')));
      await _until(
        tester,
        () => find.byType(PhotoPreviewPage).evaluate().isEmpty,
      );
      final afterCancel = await _pumpOperation(
        tester,
        () => repo.getPhoto('u', trip.id, ChecklistStage.departure),
      );
      expect(afterCancel?.id, savedPhoto!.id);
      await expectChecksPreserved();
      expect(tester.takeException(), isNull);
      tester.view.physicalSize = const Size(640, 320);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('photo-add')),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await openSources();
      await tester.ensureVisible(find.byKey(const Key('photo-gallery')));
      expect(
        tester.getRect(find.byKey(const Key('photo-gallery'))).bottom,
        lessThanOrEqualTo(320),
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
