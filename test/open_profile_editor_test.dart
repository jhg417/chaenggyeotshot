import 'dart:io';

import 'package:chaenggyeotshot/features/bundles/bundle_coordinator.dart';
import 'package:chaenggyeotshot/features/open_items/open_profile_editor.dart';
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

class _NoPicker implements PhotoGateway {
  @override
  Future<XFile?> pick(PhotoSource source) async => null;
  @override
  Future<XFile?> recover() async => null;
}

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late SqliteTripRepository repo;
  late PhotoCoordinator photos;
  late BundleCoordinator c;
  late PackingItem item;
  late int trip;
  var active = true, saved = false, saving = false;
  setUp(() async {
    active = true;
    saved = false;
    saving = false;
    dir = await Directory.systemTemp.createTemp('inline-profile-');
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: '${dir.path}/test.db',
    );
    trip = (await repo.createTrip('u', '시험')).id;
    item = await repo.addItem('u', trip, '충전기', 2, '가방');
    await repo.setDepartureChecked('u', trip, item.id, true);
    photos = PhotoCoordinator(
      repository: repo,
      files: PhotoFileStore(dir),
      gateway: _NoPicker(),
    );
    await photos.setOwner('u');
    c = BundleCoordinator(
      ownerId: 'u',
      repository: repo,
      photos: photos,
      isSessionCurrent: () => active,
    );
    await c.load(trip, ChecklistStage.departure);
  });
  tearDown(() async {
    c.dispose();
    photos.dispose();
    await repo.close();
    await dir.delete(recursive: true);
  });
  Future<void> mount(WidgetTester t) => t.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: OpenProfileEditor(
            coordinator: c,
            tripId: trip,
            stage: ChecklistStage.departure,
            item: item,
            enabled: true,
            onSavingChanged: (v) => saving = v,
            onSaved: () => saved = true,
          ),
        ),
      ),
    ),
  );
  testWidgets(
    'existing item name is confirmed only on explicit save and direct checks stay unchanged',
    (t) async {
      await mount(t);
      expect(
        await pumpStorageOperation(
          t,
          () => repo.getOpenProfiles('u', trip, ChecklistStage.departure),
        ),
        isEmpty,
      );
      expect(find.byType(TextFormField), findsNothing);
      await t.tap(find.text('이 이름으로 확인'));
      for (var i = 0; i < 100 && (!saved || saving); i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await t.pump(const Duration(milliseconds: 20));
      }
      expect(saved, isTrue);
      final profiles = (await pumpStorageOperation(
        t,
        () => repo.getOpenProfiles('u', trip, ChecklistStage.departure),
      ))!;
      expect(profiles.single.comparisonName, '충전기');
      final after = (await pumpStorageOperation(
        t,
        () => repo.listItems('u', trip),
      ))!.single;
      expect(after.departureChecked, isTrue);
      expect(after.returnChecked, isFalse);
      expect(after.quantity, 2);
      expect(after.memo, '가방');
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('inline validation and session failure preserve edited input', (
    t,
  ) async {
    await mount(t);
    await t.tap(find.text('이름·힌트 수정'));
    await t.pump();
    final name = find.byKey(Key('open-inline-name-${item.id}'));
    await t.enterText(name, '');
    await t.tap(find.text('확인하고 저장'));
    await t.pump();
    expect(find.textContaining('이름은 1~80자'), findsOneWidget);
    await t.enterText(name, '여행용 충전기');
    active = false;
    await t.tap(find.text('확인하고 저장'));
    await t.pumpAndSettle();
    expect(saved, isFalse);
    expect(t.widget<TextFormField>(name).controller!.text, '여행용 충전기');
    expect(
      await pumpStorageOperation(
        t,
        () => repo.getOpenProfiles('u', trip, ChecklistStage.departure),
      ),
      isEmpty,
    );
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'collapsed edited name remains visible before explicit confirmation',
    (t) async {
      await mount(t);
      await t.tap(find.text('이름·힌트 수정'));
      await t.pump();
      await t.enterText(
        find.byKey(Key('open-inline-name-${item.id}')),
        '여행용 충전기',
      );
      await t.tap(find.text('입력 접기'));
      await t.pump();
      expect(find.text('확인할 이름: 여행용 충전기'), findsOneWidget);
      expect(saved, isFalse);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
