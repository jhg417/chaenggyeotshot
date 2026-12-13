import 'dart:async';
import 'dart:io';
import 'dart:ui' show SemanticsAction;

import 'package:chaenggyeotshot/features/analysis/analysis_gateway.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_coordinator.dart';
import 'package:chaenggyeotshot/features/open_items/open_models.dart';
import 'package:chaenggyeotshot/features/open_items/open_repository.dart';
import 'package:chaenggyeotshot/features/open_items/open_profile_editor.dart';
import 'package:chaenggyeotshot/features/photos/photo_coordinator.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/trips/checklist_widgets.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/bundle_delegate.dart';
import 'support/storage_test_operation.dart';

class _NoPicker implements PhotoGateway {
  @override
  Future<XFile?> pick(PhotoSource source) async => null;
  @override
  Future<XFile?> recover() async => null;
}

class _ProfileRepository extends BundleDelegate implements OpenRepository {
  _ProfileRepository(this.db) : super(db);
  final SqliteTripRepository db;
  Completer<void>? pending;
  @override
  Future<void> interruptOpenAnalyses(String uid) =>
      db.interruptOpenAnalyses(uid);
  @override
  Future<OpenOverview> getOpenAnalysis(
    String uid,
    int trip,
    ChecklistStage stage,
  ) => db.getOpenAnalysis(uid, trip, stage);
  @override
  Future<List<OpenProfile>> getOpenProfiles(
    String uid,
    int trip,
    ChecklistStage stage,
  ) => db.getOpenProfiles(uid, trip, stage);
  @override
  Future<OpenProfile> saveOpenProfile(
    String uid,
    int trip,
    int item,
    String name, {
    String hint = '',
    bool Function()? isCurrent,
  }) async {
    await pending?.future;
    return db.saveOpenProfile(
      uid,
      trip,
      item,
      name,
      hint: hint,
      isCurrent: isCurrent,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(sqfliteFfiInit);
  late SqliteTripRepository db;
  late _ProfileRepository repository;
  late PhotoCoordinator photos;
  late BundleCoordinator coordinator;
  late Directory area;
  late List<PackingItem> items;
  setUp(() async {
    db = await SqliteTripRepository.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    await db.createTrip('test-owner', '시험');
    await db.addItem('test-owner', 1, '노트북', 1, '');
    items = await db.listItems('test-owner', 1);
    area = await Directory.systemTemp.createTemp('photo-first-transition-');
    photos = PhotoCoordinator(
      repository: db,
      files: PhotoFileStore(area),
      gateway: _NoPicker(),
    );
    await photos.setOwner('test-owner');
    repository = _ProfileRepository(db);
    coordinator = BundleCoordinator(
      ownerId: 'test-owner',
      repository: repository,
      photos: photos,
      gateway: const UnavailableAnalysisGateway(),
    );
    await coordinator.load(1, ChecklistStage.returning);
  });
  tearDown(() async {
    coordinator.dispose();
    photos.dispose();
    await db.close();
    final prefix =
        '${Directory.systemTemp.absolute.path}${Platform.pathSeparator}photo-first-transition-';
    if (!area.absolute.path.startsWith(prefix)) {
      throw StateError('Unexpected test directory');
    }
    await area.delete(recursive: true);
  });

  var saving = false;
  Future<void> mount(WidgetTester t) async {
    t.view.physicalSize = const Size(412, 820);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: OpenProfileEditor(
            coordinator: coordinator,
            tripId: 1,
            stage: ChecklistStage.returning,
            item: items.single,
            tripName: '테스트 여행',
            profile: null,
            isCurrent: () => true,
            onCancel: () {},
            onSaved: () {},
            onSavingChanged: (value) => saving = value,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('open-inline-name-1')), '은색 노트북');
  }

  testWidgets(
    'IME opening and closing preserves the live target editor and focus',
    (t) async {
      await mount(t);
      final field = find.byKey(const Key('open-inline-name-1'));
      final controller = t.widget<TextFormField>(field).controller;
      for (final inset in [320.0, 0.0]) {
        t.view.viewInsets = FakeViewPadding(bottom: inset);
        await t.pumpAndSettle();
        expect(field, findsOneWidget);
        expect(t.widget<TextFormField>(field).controller, same(controller));
        expect(controller!.text, '은색 노트북');
        expect(
          t
              .widget<EditableText>(
                find.descendant(of: field, matching: find.byType(EditableText)),
              )
              .focusNode
              .hasFocus,
          isTrue,
        );
      }
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'IME transition during failed save releases the parent lock and restores input focus',
    (t) async {
      await mount(t);
      final pending = repository.pending = Completer<void>();
      final field = find.byKey(const Key('open-inline-name-1'));
      await t.ensureVisible(find.byKey(const Key('open-confirm-name-1')));
      await t.tap(find.byKey(const Key('open-confirm-name-1')));
      await t.pump();
      t.view.viewInsets = const FakeViewPadding(bottom: 320);
      await t.pumpAndSettle();
      pending.completeError(StateError('Synthetic write failure'));
      await t.pumpAndSettle();
      expect(field, findsOneWidget);
      expect(t.widget<TextFormField>(field).controller!.text, '은색 노트북');
      expect(
        t
            .widget<EditableText>(
              find.descendant(of: field, matching: find.byType(EditableText)),
            )
            .focusNode
            .hasFocus,
        isTrue,
      );
      expect(saving, isFalse);
      expect(
        (await pumpStorageOperation(
          t,
          () => db.getOpenProfiles('test-owner', 1, ChecklistStage.returning),
        ))!,
        isEmpty,
      );
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final status in ['사진: 미분석', '사진: 대조 이름 미확인']) {
    testWidgets('check and $status announce the same qualifier separately', (
      t,
    ) async {
      final semantics = t.ensureSemantics();
      await t.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: ChecklistItemTile(
              item: const PackingItem(
                id: 2,
                tripId: 1,
                name: '충전기',
                quantity: 1,
                memo: '',
              ),
              stage: ChecklistStage.departure,
              importanceQualifier: '항목 2',
              photoStatus: status,
              onChanged: (_) {},
              onEdit: () {},
              onDelete: () {},
            ),
          ),
        ),
      );
      final node = t.getSemantics(find.byKey(const Key('item-toggle-2')));
      expect(node.label + node.value, contains('항목 2'));
      expect(node.label + node.value, isNot(contains(status)));
      final photo = t.getSemantics(
        find.byKey(const Key('item-photo-status-2')),
      );
      expect(photo.id, isNot(node.id));
      expect(photo.label, contains('항목 2'));
      expect(photo.value, status);
      expect(photo.getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
      semantics.dispose();
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
