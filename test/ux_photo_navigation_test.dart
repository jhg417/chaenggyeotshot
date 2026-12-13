import 'dart:io';
import 'dart:async';

import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_coordinator.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_widgets.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_models.dart';
import 'package:chaenggyeotshot/features/photos/photo_coordinator.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/features/trips/trip_workspace.dart';
import 'package:chaenggyeotshot/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'auth_ui_test.dart' show FakeAuth;
import 'support/bundle_delegate.dart';

class _DelayedReview extends BundleDelegate {
  _DelayedReview(super.inner);
  final result = Completer<BundleDiscoveryReview?>();
  @override
  Future<BundleDiscoveryReview?> getBundleDiscoveryReview(
    String uid,
    int trip,
  ) => result.future;
}

class _NoPicker implements PhotoGateway {
  int calls = 0;
  @override
  Future<XFile?> pick(PhotoSource source) async {
    calls++;
    return null;
  }

  @override
  Future<XFile?> recover() async => null;
}

void main() {
  setUpAll(sqfliteFfiInit);
  late SqliteTripRepository repo;
  late Directory dir;
  late PhotoCoordinator photos;
  late BundleCoordinator bundle;
  late FakeAuth auth;
  late _NoPicker picker;
  setUp(() async {
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    dir = await Directory.systemTemp.createTemp('ux-photo-nav-');
    await repo.createTrip('u', '긴 목록 여행');
    picker = _NoPicker();
    photos = PhotoCoordinator(
      repository: repo,
      files: PhotoFileStore(dir),
      gateway: picker,
    );
    await photos.setOwner('u');
    bundle = BundleCoordinator(ownerId: 'u', repository: repo, photos: photos);
    auth = FakeAuth();
    await bundle.load(1, ChecklistStage.departure);
  });
  tearDown(() async {
    bundle.dispose();
    photos.dispose();
    await auth.events.close();
    await repo.close();
    await dir.delete(recursive: true);
  });
  void uxTest(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (t) async {
      try {
        await body(t);
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        for (var i = 0; i < 12; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await t.pump();
        }
        await t.runAsync(repo.close);
      }
    });
  }

  for (final count in [0, 1, 100]) {
    uxTest(
      'photo shortcut directly opens guidance with $count items and cancel preserves data',
      (t) async {
        if (count == 1) {
          t.view.physicalSize = const Size(320, 640);
          t.view.devicePixelRatio = 1;
          t.platformDispatcher.textScaleFactorTestValue = 2;
          addTearDown(t.view.reset);
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        }
        for (var i = 0; i < count; i++) {
          await repo.addItem('u', 1, '가상 준비물 $i', 1, '');
        }
        await t.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: TripWorkspace(
              user: const AuthUser(id: 'u', email: 'test@example.com'),
              auth: auth,
              repository: repo,
              photos: photos,
              bundles: bundle,
            ),
          ),
        );
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('trip-card-1')));
        await t.pumpAndSettle();
        await t.ensureVisible(
          find.byKey(const Key('departure-photo-shortcut')),
        );
        await t.pumpAndSettle();
        if (count == 0) {
          expect(
            find.descendant(
              of: find.byKey(const Key('departure-photo-shortcut')),
              matching: find.text('사진으로 목록 만들기'),
            ),
            findsOneWidget,
          );
          expect(find.text('직접 추가'), findsOneWidget);
        }
        expect(
          find.byKey(const Key('departure-photo-shortcut')).hitTestable(),
          findsOneWidget,
        );
        await t.tap(find.byKey(const Key('departure-photo-shortcut')));
        await t.pumpAndSettle();
        expect(
          find.byKey(const Key('bundle-guide-continue')).hitTestable(),
          findsOneWidget,
        );
        expect(picker.calls, 0);
        await t.ensureVisible(find.byKey(const Key('bundle-guide-cancel')));
        await t.tap(find.byKey(const Key('bundle-guide-cancel')));
        await t.pumpAndSettle();
        expect(find.byType(BundleEditorDialog), findsNothing);
        expect(bundle.draft, isNull);
        final items = await repo.listItems('u', 1);
        expect(items.length, count);
        expect(
          items.every((i) => !i.departureChecked && !i.returnChecked),
          isTrue,
        );
        await t.pumpWidget(const SizedBox.shrink());
        await t.pumpAndSettle();
      },
    );
  }
  uxTest(
    'empty discovery review explains that there are no waiting candidates',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: ListView(
              children: [
                BundleAnalysisSection(
                  coordinator: bundle,
                  tripId: 1,
                  stage: ChecklistStage.departure,
                ),
              ],
            ),
          ),
        ),
      );
      await t.tap(find.byKey(const Key('bundle-review')));
      await t.pumpAndSettle();
      expect(
        find.text('검토할 후보가 없어요. 사진에서 준비물을 찾은 뒤 다시 확인해주세요.'),
        findsOneWidget,
      );
      expect(picker.calls, 0);
      expect(await repo.listItems('u', 1), isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  uxTest(
    'cancelled candidate lookup does not report an empty successful lookup',
    (t) async {
      bundle.dispose();
      final delayed = _DelayedReview(repo);
      bundle = BundleCoordinator(
        ownerId: 'u',
        repository: delayed,
        photos: photos,
      );
      await bundle.load(1, ChecklistStage.departure);
      await t.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: BundleAnalysisSection(
              coordinator: bundle,
              tripId: 1,
              stage: ChecklistStage.departure,
            ),
          ),
        ),
      );
      await t.tap(find.byKey(const Key('bundle-review')));
      await t.pump();
      await bundle.cancelForTrip(1);
      delayed.result.complete(null);
      await t.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    },
  );

  uxTest('photo first home and return shortcut preserve saved checks', (
    t,
  ) async {
    final item = await repo.addItem('u', 1, '충전기', 2, '파우치');
    await repo.setDepartureChecked('u', 1, item.id, true);
    await t.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: TripWorkspace(
          user: const AuthUser(id: 'u', email: 'test@example.com'),
          auth: auth,
          repository: repo,
          photos: photos,
          bundles: bundle,
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byKey(const Key('travel-dashboard')), findsOneWidget);
    await t.tap(find.byKey(const Key('travel-library')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('library-title')), findsOneWidget);
    await t.tap(find.byKey(const Key('trip-card-1')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('stage-return')));
    await t.pumpAndSettle();
    final shortcut = find.byKey(const Key('return-photo-shortcut'));
    await t.ensureVisible(shortcut);
    await t.tap(shortcut);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('bundle-guide-continue')), findsOneWidget);
    expect(picker.calls, 0);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    final kept = (await repo.listItems('u', 1)).single;
    expect(kept.departureChecked, isTrue);
    expect(kept.returnChecked, isFalse);
    expect(kept.quantity, 2);
    expect(kept.memo, '파우치');
  });
}
