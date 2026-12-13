import 'dart:convert';
import 'dart:io';

import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_coordinator.dart';
import 'package:chaenggyeotshot/features/photos/photo_coordinator.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/shared_checklists/shared_gateway.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'auth_ui_test.dart' show FakeAuth;

class _PhotoPicker implements PhotoGateway {
  _PhotoPicker(this.file);
  final XFile file;

  @override
  Future<XFile?> pick(PhotoSource source) async => file;
  @override
  Future<XFile?> recover() async => null;
}

class _CaptureShare implements SharedChecklistGateway {
  Map<String, Object?>? sent;

  @override
  Stream<List<SharedListSummary>> watchLists() => Stream.value(const []);

  @override
  Stream<SharedChecklist?> watchList(String listId) => Stream.value(
    SharedChecklist(
      id: listId,
      name: '함께 갈 여행',
      ownerUid: 'owner',
      role: 'owner',
      generation: 'session',
      items: const [],
      members: const [],
    ),
  );

  @override
  Future<Map<String, Object?>> call(
    String action,
    Map<String, Object?> data,
  ) async {
    expect(action, 'publish');
    sent = data;
    return {'listId': 'shared-list'};
  }

  static const address = SharedInviteAddress('invite.example.invalid');
  @override
  String inviteLink(String token) => address.build(token);
  @override
  String? parseInviteLink(String input) => address.parse(input);
}

void main() {
  test('invite address accepts only the configured HTTPS host and path', () {
    const address = SharedInviteAddress('invite.example.invalid');
    final token = base64UrlEncode(List<int>.filled(32, 7)).replaceAll('=', '');
    final url = address.build(token);
    expect(address.parse(url), token);
    expect(address.parse(url.replaceFirst('https:', 'http:')), isNull);
    expect(
      address.parse(url.replaceFirst('example.invalid', 'example.test')),
      isNull,
    );
    expect(address.parse(url.replaceFirst('/invite/', '/elsewhere/')), isNull);
    expect(address.parse(url.replaceFirst('/#', '/?metadata=value#')), isNull);
    expect(
      address.parse(url.replaceFirst('invite.example', 'id@invite.example')),
      isNull,
    );
    expect(address.parse(url.replaceFirst(token, 'short-token')), isNull);
  });

  testWidgets(
    'publishing through the personal trip preserves v13 items, photo and saved record',
    (tester) async {
      const uid = 'owner';
      sqfliteFfiInit();
      late Directory directory;
      late SqliteTripRepository repository;
      late Trip trip;
      late File storedPhoto;
      late List<int> photoBytes;
      late String photoId;
      late int recordId;
      await tester.runAsync(() async {
        directory = await Directory.systemTemp.createTemp(
          'share-private-fixture-',
        );
        repository = await SqliteTripRepository.open(
          factory: databaseFactoryFfiNoIsolate,
          databasePath: '${directory.path}/trial.db',
        );
        trip = await repository.createPlannedTrip(
          uid,
          '개인 여행',
          const TripPlan(destination: '비공개 장소'),
        );
        final towel = await repository.addItem(uid, trip.id, '수건', 2, '개인 메모');
        await repository.setDepartureChecked(uid, trip.id, towel.id, true);
        await repository.setReturnChecked(uid, trip.id, towel.id, false);
        final gift = await repository.addReturnItem(
          uid,
          trip.id,
          '기념품',
          1,
          '개인 메모',
        );
        await repository.setReturnChecked(uid, trip.id, gift.id, true);
        final record = await repository.saveInspectionRecord(
          uid,
          trip.id,
          ChecklistStage.departure,
          'private-record',
        );
        recordId = record.summary.id;
        final selected = await File('${directory.path}/photo.png').writeAsBytes(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
          ),
        );
        final files = PhotoFileStore(directory);
        final photos = PhotoCoordinator(
          repository: repository,
          files: files,
          gateway: _PhotoPicker(XFile(selected.path)),
        );
        await photos.setOwner(uid);
        final bundles = BundleCoordinator(
          ownerId: uid,
          repository: repository,
          photos: photos,
        );
        await bundles.edit(trip.id, ChecklistStage.departure);
        await bundles.pick(PhotoSource.gallery);
        await bundles.confirm();
        photoId = (await repository.getPhotoSet(
          uid,
          trip.id,
          ChecklistStage.departure,
        )).photos.single.id;
        storedPhoto = files.objectFile(photoId);
        photoBytes = await storedPhoto.readAsBytes();
        bundles.dispose();
        photos.dispose();
      });
      final auth = FakeAuth()
        ..current = const AuthUser(id: uid, email: 'owner@example.test');
      addTearDown(() async {
        await auth.events.close();
        await repository.close();
        await directory.delete(recursive: true);
      });
      final gateway = _CaptureShare();
      await tester.pumpWidget(
        ChaenggyeotshotApp(
          auth: auth,
          repository: repository,
          createSharedGateway: (_, _) => gateway,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('trip-menu-${trip.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('체크리스트 공유'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('함께 체크하기'));
      await tester.pumpAndSettle();
      expect(gateway.sent, isNull);
      await tester.tap(find.byKey(const Key('publish-shared-list')));
      await tester.pumpAndSettle();
      final preview = gateway.sent!;
      final published = (preview['items'] as List).cast<Map>();
      expect(published.map((item) => item['name']), ['수건', '기념품']);
      expect(published.first['departureChecked'], isTrue);
      expect(published.last['returnOnly'], isTrue);
      expect(jsonEncode(preview), isNot(contains('개인 메모')));
      expect(jsonEncode(preview), isNot(contains('비공개 장소')));
      expect(jsonEncode(preview), isNot(contains(photoId)));
      await tester.runAsync(() async {
        expect(
          (await repository.listTrips(uid)).single.plan.destination,
          '비공개 장소',
        );
        final items = await repository.listItems(uid, trip.id);
        expect(
          items.map((i) => (i.memo, i.departureChecked, i.returnChecked)),
          [('개인 메모', true, false), ('개인 메모', false, true)],
        );
        expect(
          (await repository.getInspectionRecord(uid, recordId)).summary.id,
          recordId,
        );
        expect(
          (await repository.getPhotoSet(
            uid,
            trip.id,
            ChecklistStage.departure,
          )).photos.single.id,
          photoId,
        );
        expect(await storedPhoto.readAsBytes(), photoBytes);
      });
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
