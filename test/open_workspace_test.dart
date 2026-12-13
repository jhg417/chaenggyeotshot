import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_coordinator.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_gateway.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_image.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_coordinator.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_gateway.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_models.dart';
import 'package:chaenggyeotshot/features/open_items/open_gateway.dart';
import 'package:chaenggyeotshot/features/open_items/open_models.dart';
import 'package:chaenggyeotshot/features/open_items/open_widgets.dart';
import 'package:chaenggyeotshot/features/photos/photo_coordinator.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/features/trips/return_review_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Auth implements AuthGateway {
  @override
  Stream<AuthUser?> authStateChanges() =>
      Stream.value(const AuthUser(id: 'u', email: 'test@example.com'));
  @override
  Future<void> register(String e, String p) async {}
  @override
  Future<void> signIn(String e, String p) async {}
  @override
  Future<void> signOut() async {}
  @override
  Future<void> sendPasswordResetEmail(String e) async {}
}

class _Picker implements PhotoGateway {
  _Picker(this.file);
  final XFile file;
  @override
  Future<XFile?> pick(PhotoSource source) async => file;
  @override
  Future<XFile?> recover() async => null;
}

class _AI
    implements AnalysisGateway, BundleAnalysisGateway, OpenAnalysisGateway {
  int calls = 0;
  @override
  bool get configured => true;
  @override
  Future<AnalysisResponse> analyze(AnalysisInput input) =>
      throw StateError('legacy single');
  @override
  Future<BundleAnalysisResponse> analyzeBundle({
    required String ownerId,
    required List<AnalysisKind> kinds,
    required List<Uint8List> images,
  }) => throw StateError('legacy bundle');
  @override
  Future<OpenAnalysisResponse> analyzeOpen({
    required String ownerId,
    required BundlePurpose purpose,
    required List<OpenSubject> subjects,
    required List<Uint8List> images,
  }) async {
    calls++;
    return purpose == BundlePurpose.discovery
        ? OpenAnalysisResponse(
            purpose: purpose,
            candidates: [
              OpenCandidate(
                key: 'C1',
                name: '노트북',
                observations: {
                  'P1': const AnalysisFinding(
                    AnalysisVerdict.seen,
                    '노트북이 보여요.',
                  ),
                },
              ),
            ],
          )
        : OpenAnalysisResponse(
            purpose: purpose,
            photoFindings: {
              'P1': {
                for (final s in subjects)
                  s.key: const AnalysisFinding(
                    AnalysisVerdict.seen,
                    '요청한 준비물이 보여요.',
                  ),
              },
            },
          );
  }
}

Future<void> _until(WidgetTester t, bool Function() done) async {
  for (var i = 0; i < 300; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await t.pump(const Duration(milliseconds: 20));
    if (done()) return;
  }
  fail(
    'UI state missing: ${t.widgetList<Text>(find.byType(Text)).map((w) => w.data).join('/')}',
  );
}

// Keep the widget scheduler and real SQLite isolate running while a UI-owned
// storage operation ahead of this one finishes.
Future<T?> _pumpOperation<T>(
  WidgetTester t,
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
  await _until(t, () => done);
  if (failure != null) Error.throwWithStackTrace(failure!, stack!);
  return value;
}

Future<void> _deleteTestDirectory(Directory directory) async {
  for (var attempt = 0; ; attempt++) {
    try {
      await directory.delete(recursive: true);
      return;
    } on PathAccessException catch (error) {
      if (error.osError?.errorCode != 32 || attempt == 19) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }
}

void main() {
  sqfliteFfiInit();
  testWidgets(
    'packing tab camera keeps consent and AI candidates separate from checkmarks',
    (t) async {
      final ai = _AI();
      late Directory dir;
      late SqliteTripRepository repo;
      late PhotoCoordinator photos;
      late Trip trip;
      await t.runAsync(() async {
        dir = await Directory.systemTemp.createTemp('packing-camera-');
        repo = await SqliteTripRepository.open(
          factory: databaseFactoryFfiNoIsolate,
          databasePath: '${dir.path}/test.db',
        );
        trip = await repo.createTrip('u', '카메라 시험');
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
      await t.pumpWidget(
        ChaenggyeotshotApp(
          auth: _Auth(),
          repository: repo,
          photos: photos,
          createAnalysis: (uid) => AnalysisCoordinator(
            ownerId: uid,
            repository: repo,
            gateway: ai,
            images: StoredAnalysisImageSource(photos.files),
          ),
        ),
      );
      Future<void> press(Finder finder) async {
        await _until(t, () => finder.evaluate().isNotEmpty);
        await t.ensureVisible(finder);
        await _until(t, () => finder.hitTestable().evaluate().isNotEmpty);
        await t.tap(finder);
        await t.pump(const Duration(milliseconds: 280));
      }

      Finder key(String value) => find.byKey(Key(value));

      await press(key('travel-packing'));
      await _until(t, () => photos.ready);
      await press(key('departure-photo-shortcut'));
      await press(key('bundle-guide-continue'));
      await press(key('bundle-camera'));
      await _until(t, () => key('photo-actions-1').evaluate().isNotEmpty);
      await press(key('bundle-editor-analyze'));
      await _until(t, () => find.text('사진 전송 확인').evaluate().isNotEmpty);
      expect(find.text('사진 전송 확인'), findsOneWidget);
      expect(ai.calls, 0);
      await press(find.text('사진 1장 보내고 분석'));
      await _until(
        t,
        () => find.byType(OpenDiscoveryDialog).evaluate().isNotEmpty,
      );
      await press(key('open-confirm-quantity-C1'));
      await press(find.text('선택한 1개 추가'));
      await _until(
        t,
        () => find.byType(OpenDiscoveryDialog).evaluate().isEmpty,
      );
      final items = await _pumpOperation(t, () => repo.listItems('u', trip.id));
      final notebook = items!.single;
      expect(notebook.name, '노트북');
      expect(notebook.departureChecked, false);
      expect(notebook.returnChecked, false);
      expect(ai.calls, 1);
      await press(key('checklist-search-open'));
      final field = key('checklist-search');
      await t.enterText(field, '노트북');
      final visibleMenu = key('item-menu-${notebook.id}').hitTestable();
      await press(visibleMenu);
      await press(find.text('사진 근거 보기'));
      await _until(
        t,
        () => find.text('사진 판정 근거').hitTestable().evaluate().isNotEmpty,
      );
      expect(find.text('사진 판정 근거').hitTestable(), findsOneWidget);
      expect(find.text('노트북이 보여요.'), findsOneWidget);
      await press(find.widgetWithText(FilledButton, '목록으로 돌아가기'));
      await _until(t, () => visibleMenu.evaluate().isNotEmpty);
      expect(t.widget<TextField>(field).controller?.text, '노트북');
      expect(visibleMenu, findsOneWidget);
      expect(ai.calls, 1);
      await press(key('packing-search-back'));
      await press(key('departure-photo-shortcut'));
      await _until(
        t,
        () => key('packing-photo-compare').hitTestable().evaluate().isNotEmpty,
      );
      expect(key('packing-photo-discover'), findsOneWidget);
      expect(key('packing-photo-manage'), findsOneWidget);
      final sheet = ModalRoute.of(
        t.element(key('packing-photo-compare')),
      ) as ModalBottomSheetRoute<dynamic>;
      expect(sheet.backgroundColor, Colors.white);
      expect(key('bundle-discovery'), findsNothing);
      await press(key('packing-photo-compare'));
      await _until(
        t,
        () => find.byType(OpenTransmissionPage).evaluate().isNotEmpty,
      );
      expect(ai.calls, 1);
      await press(find.text('취소'));
      await press(key('packing-stage-returning'));
      await press(key('return-photo-shortcut'));
      await _until(t, () => key('bundle-guide-cancel').evaluate().isNotEmpty);
      expect(key('packing-photo-discover'), findsNothing);
      await press(key('bundle-guide-cancel'));
      await t.pumpWidget(const SizedBox());
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      photos.dispose();
      await _pumpOperation(t, () async {
        await repo.close();
        await _deleteTestDirectory(dir);
      });
    },
  );

  testWidgets(
    'production workspace uses free candidates and opens explicit return checks after ID comparison',
    (t) async {
      late Directory dir;
      late SqliteTripRepository repo;
      late PhotoCoordinator photos;
      late Trip trip;
      await t.runAsync(() async {
        dir = await Directory.systemTemp.createTemp('open-workspace-');
        repo = await SqliteTripRepository.open(
          factory: databaseFactoryFfi,
          databasePath: '${dir.path}/test.db',
        );
        trip = await repo.createTrip('u', '자유 여행');
        final file = await File('${dir.path}/source.png').writeAsBytes(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
          ),
        );
        photos = PhotoCoordinator(
          repository: repo,
          files: PhotoFileStore(dir),
          gateway: _Picker(XFile(file.path)),
        );
        await photos.setOwner('u');
        final seed = BundleCoordinator(
          ownerId: 'u',
          repository: repo,
          photos: photos,
        );
        for (final stage in ChecklistStage.values) {
          await seed.edit(trip.id, stage);
          await seed.pick(PhotoSource.gallery);
          await seed.confirm();
        }
        seed.dispose();
      });
      final ai = _AI();
      await t.pumpWidget(
        ChaenggyeotshotApp(
          auth: _Auth(),
          repository: repo,
          photos: photos,
          createAnalysis: (uid) => AnalysisCoordinator(
            ownerId: uid,
            repository: repo,
            gateway: ai,
            images: StoredAnalysisImageSource(photos.files),
          ),
        ),
      );
      await _until(t, () => find.text('자유 여행').evaluate().isNotEmpty);
      await t.tap(find.text('자유 여행').first);
      await _until(
        t,
        () => find.byType(CustomScrollView).evaluate().isNotEmpty,
      );
      await t.pumpAndSettle();
      final beforePhotos = (await _pumpOperation(
        t,
        () => repo.getPhotoSet('u', trip.id, ChecklistStage.departure),
      ))!;
      await _until(
        t,
        () => photos.ready && find.text('출발 사진 · 1').evaluate().isNotEmpty,
      );
      await t.tap(find.byKey(const Key('detail-menu')));
      await t.pumpAndSettle();
      final savedAnalysis = find.byKey(const Key('saved-photo-analysis'));
      await _until(
        t,
        () =>
            savedAnalysis.evaluate().isNotEmpty &&
            t.widget<Semantics>(savedAnalysis).properties.enabled == true,
      );
      await t.ensureVisible(savedAnalysis);
      await t.pumpAndSettle();
      final scroll = t.state<ScrollableState>(find.byType(Scrollable).first);
      final beforeConsent = scroll.position.pixels;
      await t.tap(savedAnalysis);
      await _until(t, () => find.text('사진 전송 확인').evaluate().isNotEmpty);
      await t.pumpAndSettle();
      expect(find.text('사진 전송 확인'), findsOneWidget);
      expect(find.byKey(const Key('bundle-editor-save')), findsNothing);
      await t.tap(find.text('취소'));
      await t.pumpAndSettle();
      expect(scroll.position.pixels, beforeConsent);
      expect(ai.calls, 0);
      await t.ensureVisible(find.byKey(const Key('stage-return')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('stage-return')));
      await t.pumpAndSettle();
      expect(savedAnalysis, findsNothing);
      expect(find.text('복귀 대상 준비물이 없어요'), findsOneWidget);
      final returnEdit = find.byKey(const Key('return-photo-shortcut'));
      await t.ensureVisible(returnEdit);
      await t.pumpAndSettle();
      await t.tap(returnEdit);
      await _until(
        t,
        () => find.byKey(const Key('bundle-editor-save')).evaluate().isNotEmpty,
      );
      expect(find.byKey(const Key('bundle-editor-analyze')), findsNothing);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('bundle-editor-save')));
      await _until(
        t,
        () => find.byKey(const Key('bundle-editor-save')).evaluate().isEmpty,
      );
      await t.pumpAndSettle();
      expect(find.byType(OpenTransmissionPage), findsNothing);
      expect(ai.calls, 0);
      final departureStage = find.byKey(const Key('stage-departure'));
      await Scrollable.ensureVisible(t.element(departureStage), alignment: .5);
      await t.pumpAndSettle();
      await _until(t, () => departureStage.hitTestable().evaluate().isNotEmpty);
      await t.tap(departureStage);
      await t.pumpAndSettle();
      Future<void> editor() async {
        await t.scrollUntilVisible(
          find.byKey(const Key('departure-photo-shortcut')),
          -240,
          scrollable: find.byType(Scrollable).first,
        );
        await t.pumpAndSettle();
        await _until(
          t,
          () => find
              .byKey(const Key('departure-photo-shortcut'))
              .hitTestable()
              .evaluate()
              .isNotEmpty,
        );
        await t.tap(find.byKey(const Key('departure-photo-shortcut')));
        expect(find.byKey(const Key('bundle-guide-continue')), findsNothing);
        await _until(
          t,
          () =>
              find.byKey(const Key('bundle-editor-save')).evaluate().isNotEmpty,
        );
        await t.pumpAndSettle();
      }

      await editor();
      await t.tap(find.byKey(const Key('bundle-editor-save')));
      await _until(
        t,
        () => find.byKey(const Key('bundle-editor-save')).evaluate().isEmpty,
      );
      await t.pumpAndSettle();
      expect(ai.calls, 0);
      expect(find.text('사진 전송 확인'), findsNothing);
      await editor();
      await t.tap(find.byKey(const Key('bundle-editor-analyze')));
      await _until(t, () => find.text('사진 전송 확인').evaluate().isNotEmpty);
      await t.pumpAndSettle();
      expect(ai.calls, 0);
      await t.tap(find.text('취소'));
      await t.pumpAndSettle();
      expect(ai.calls, 0);
      final savedOnly = (await _pumpOperation(
        t,
        () => repo.getPhotoSet('u', trip.id, ChecklistStage.departure),
      ))!;
      expect(
        savedOnly.photos.map((p) => p.id),
        beforePhotos.photos.map((p) => p.id),
      );
      await editor();
      await t.tap(find.byKey(const Key('bundle-editor-analyze')));
      await _until(t, () => find.text('사진 전송 확인').evaluate().isNotEmpty);
      await t.pumpAndSettle();
      await t.tap(find.text('사진 1장 보내고 분석'));
      await _until(
        t,
        () => find.byType(OpenDiscoveryDialog).evaluate().isNotEmpty,
      );
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('검토 취소'));
      await t.pumpAndSettle();
      final candidateReview = find.byKey(const Key('pending-photo-review'));
      await _until(t, () => candidateReview.evaluate().isNotEmpty);
      await t.ensureVisible(candidateReview);
      await t.pumpAndSettle();
      await t.tap(candidateReview);
      await _until(
        t,
        () => find.byType(OpenDiscoveryDialog).evaluate().isNotEmpty,
      );
      await t.pumpAndSettle();
      expect(ai.calls, 1);
      await t.tap(find.byKey(const Key('open-confirm-quantity-C1')));
      await t.pump();
      await t.tap(find.text('선택한 1개 추가'));
      await _until(
        t,
        () => find.byType(OpenDiscoveryDialog).evaluate().isEmpty,
      );
      await t.pumpAndSettle();
      expect(ai.calls, 1);
      await _until(
        t,
        () => find.byType(CustomScrollView).evaluate().isNotEmpty,
      );
      await t.scrollUntilVisible(
        find.byKey(const Key('stage-return')),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(
        t.element(find.byKey(const Key('stage-return'))),
        alignment: .5,
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('stage-return')));
      await t.pumpAndSettle();
      final returnPhoto = find.byKey(const Key('return-photo-shortcut'));
      await t.scrollUntilVisible(
        returnPhoto,
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await t.ensureVisible(returnPhoto);
      await t.tap(returnPhoto);
      await _until(
        t,
        () => find
            .byKey(const Key('bundle-editor-analyze'))
            .evaluate()
            .isNotEmpty,
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('bundle-editor-analyze')));
      await _until(
        t,
        () => find.byType(OpenTransmissionPage).evaluate().isNotEmpty,
      );
      await t.pumpAndSettle();
      expect(find.byType(OpenTransmissionPage), findsOneWidget);
      expect(find.text('전송 내용 확인'), findsNothing);
      expect(find.textContaining('Google AI'), findsWidgets);
      expect(ai.calls, 1);
      expect(find.textContaining('노트북'), findsWidgets);
      await t.tap(find.text('동의하고 대조 시작'));
      await _until(
        t,
        () => find.byType(ReturnReviewDialog).evaluate().isNotEmpty,
      );
      await t.pumpAndSettle();
      final checks = t.widgetList<CheckboxListTile>(
        find.byType(CheckboxListTile),
      );
      expect(checks.every((w) => w.value == false), isTrue);
      final bulk = find.byKey(const Key('return-review-bulk-toggle'));
      await t.ensureVisible(bulk);
      await t.pumpAndSettle();
      await t.tap(bulk);
      await t.pumpAndSettle();
      final selectAll = find.byKey(const Key('return-review-select-all'));
      await t.ensureVisible(selectAll);
      await t.pumpAndSettle();
      await t.tap(selectAll);
      await t.pump();
      await t.tap(find.byKey(const Key('return-review-save')));
      await _until(t, () => find.byType(ReturnReviewDialog).evaluate().isEmpty);
      final savedItems = (await _pumpOperation(
        t,
        () => repo.listItems('u', trip.id),
      ))!;
      final item = savedItems.single;
      expect(item.name, '노트북');
      expect(item.departureChecked, isFalse);
      expect(item.returnChecked, isTrue);
      expect(ai.calls, 2);
      final itemMenu = find.byKey(Key('item-menu-${item.id}'));
      await t.scrollUntilVisible(
        itemMenu,
        -160,
        scrollable: find.byType(Scrollable).first,
      );
      await t.ensureVisible(itemMenu);
      await t.pumpAndSettle();
      await t.tap(itemMenu);
      await t.pumpAndSettle();
      await t.tap(find.text('사진 근거 보기'));
      await t.pumpAndSettle();
      await _until(t, () => find.text('사진 판정 근거').evaluate().isNotEmpty);
      final editVerdict = find.text('사진 판정 수정/복원');
      Future<void> openVerdictEditor() async {
        await t.scrollUntilVisible(editVerdict, 140);
        await t.pumpAndSettle();
        await t.tap(editVerdict);
        await t.pumpAndSettle();
      }

      Future<void> revealVerdict(Finder verdict) async {
        await _until(t, () => find.text('사진 판정 근거').evaluate().isNotEmpty);
        t
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .jumpTo(0);
        await t.pumpAndSettle();
        await _until(t, () => verdict.hitTestable().evaluate().isNotEmpty);
      }

      await openVerdictEditor();
      await t.tap(
        find.widgetWithText(RadioListTile<AnalysisVerdict>, '판단 불확실'),
      );
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, '판정 저장'));
      final overridden = find.text('사용자가 수정한 판정');
      await revealVerdict(overridden);
      expect(overridden, findsOneWidget);
      await openVerdictEditor();
      await t.tap(find.text('원래 AI 판정 복원'));
      final restored = find.text('AI 사진 판정 · 확인됨');
      await revealVerdict(restored);
      expect(restored, findsOneWidget);

      // A changed persisted result must reject this stale editor's write.
      await openVerdictEditor();
      await t.tap(
        find.widgetWithText(RadioListTile<AnalysisVerdict>, '판단 불확실'),
      );
      await t.pumpAndSettle();
      const stage = ChecklistStage.returning;
      await _pumpOperation(t, () async {
        final result = (await repo.getOpenAnalysis(
          'u',
          trip.id,
          stage,
        )).results[item.id]!;
        await repo.setOpenVerdict(
          'u',
          trip.id,
          stage,
          result,
          AnalysisVerdict.notSeen,
          isCurrent: () => true,
        );
      });
      await t.tap(find.widgetWithText(FilledButton, '판정 저장'));
      final saveError = find.text(
        const AnalysisFailure('STALE_CONTEXT').message,
      );
      await _until(t, () => saveError.evaluate().isNotEmpty);
      expect(
        t
            .widget<RadioGroup<AnalysisVerdict>>(
              find.byType(RadioGroup<AnalysisVerdict>),
            )
            .groupValue,
        AnalysisVerdict.uncertain,
      );
      await t.binding.handlePopRoute();
      await revealVerdict(restored);
      expect(restored, findsOneWidget);
      final preservedOverride = await _pumpOperation(t, () async {
        final result = (await repo.getOpenAnalysis(
          'u',
          trip.id,
          stage,
        )).results[item.id]!;
        await repo.setOpenVerdict(
          'u',
          trip.id,
          stage,
          result,
          null,
          isCurrent: () => true,
        );
        return result.override;
      });
      expect(preservedOverride, AnalysisVerdict.notSeen);
      await t.tap(find.widgetWithText(FilledButton, '목록으로 돌아가기'));
      await t.pumpAndSettle();
      final itemCheck = t.widget<Semantics>(
        find.byKey(Key('item-toggle-${item.id}')),
      );
      expect(itemCheck.properties.value, isNot(contains('사진:')));
      final photoStatus = t.widget<Semantics>(
        find.byKey(Key('item-photo-status-${item.id}')),
      );
      expect(photoStatus.properties.value, contains('사진: 확인됨'));
      expect(photoStatus.properties.onTap, isNotNull);
      final unchanged = (await _pumpOperation(
        t,
        () => repo.listItems('u', trip.id),
      ))!.single;
      expect(
        [unchanged.departureChecked, unchanged.returnChecked],
        [false, true],
      );
      expect(ai.calls, 2);
      await t.pumpWidget(const SizedBox());
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      photos.dispose();
      await _pumpOperation(t, () async {
        await repo.close();
        await _deleteTestDirectory(dir);
      });
    },
  );
  testWidgets(
    'important move preserves the same photo evidence after long-list eviction',
    (t) async {
      const longItem = '여행을 위한 노트북과 전원 어댑터 및 여분 부속품 세트';
      const longReason =
          '사진 왼쪽에서 얇고 넓은 직사각형의 노트북을 확인했어요. 전원 어댑터와 '
          '여분 부속품은 케이블 아래 가려져 있어 이 사진만으로는 함께 있는지 판단하기 어려워요.';
      late Directory dir;
      late SqliteTripRepository repo;
      late PhotoCoordinator photos;
      late Trip trip;
      late PackingItem target;
      await t.runAsync(() async {
        dir = await Directory.systemTemp.createTemp('important-long-list-');
        repo = await SqliteTripRepository.open(
          factory: databaseFactoryFfiNoIsolate,
          databasePath: '${dir.path}/test.db',
        );
        trip = await repo.createTrip('u', '긴 여행');
        for (var i = 0; i < 50; i++) {
          final item = await repo.addItem(
            'u',
            trip.id,
            i == 30 ? longItem : '준비물 $i',
            1,
            '',
          );
          if (i == 30) target = item;
        }
        await repo.saveOpenProfile('u', trip.id, target.id, '노트북');
        final file = await File('${dir.path}/source.png').writeAsBytes(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
          ),
        );
        photos = PhotoCoordinator(
          repository: repo,
          files: PhotoFileStore(dir),
          gateway: _Picker(XFile(file.path)),
        );
        await photos.setOwner('u');
        final seed = BundleCoordinator(
          ownerId: 'u',
          repository: repo,
          photos: photos,
        );
        await seed.edit(trip.id, ChecklistStage.departure);
        await seed.pick(PhotoSource.gallery);
        await seed.confirm();
        seed.dispose();
        final request = await repo.beginOpenAnalysis(
          'u',
          trip.id,
          ChecklistStage.departure,
          'synthetic-long-list',
          BundlePurpose.comparison,
          itemIds: [target.id],
        );
        await repo.publishOpenAnalysis(
          request,
          OpenAnalysisResponse(
            purpose: BundlePurpose.comparison,
            photoFindings: {
              'P1': {
                'T1': const AnalysisFinding(AnalysisVerdict.seen, longReason),
              },
            },
          ),
          isCurrent: () => true,
        );
      });
      final ai = _AI();
      await t.pumpWidget(
        ChaenggyeotshotApp(
          auth: _Auth(),
          repository: repo,
          photos: photos,
          createAnalysis: (uid) => AnalysisCoordinator(
            ownerId: uid,
            repository: repo,
            gateway: ai,
            images: StoredAnalysisImageSource(photos.files),
          ),
        ),
      );
      await _until(t, () => find.text('긴 여행').evaluate().isNotEmpty);
      await t.tap(find.text('긴 여행'));
      await t.pumpAndSettle();
      final menu = find.byKey(Key('item-menu-${target.id}'));
      await t.scrollUntilVisible(
        menu,
        350,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 60,
      );
      await t.pumpAndSettle();
      Future<void> openEvidence() async {
        await t.ensureVisible(menu);
        await t.pumpAndSettle();
        await t.tap(menu);
        await t.pumpAndSettle();
        await t.tap(find.text('사진 근거 보기'));
        await t.pumpAndSettle();
        await _until(t, () => find.text('사진 판정 근거').evaluate().isNotEmpty);
      }

      await openEvidence();
      expect(find.text(longReason), findsOneWidget);
      await t.scrollUntilVisible(find.text('원래 AI 판정'), 140);
      expect(find.text('원래 AI 판정').hitTestable(), findsOneWidget);
      t
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(0);
      await t.pumpAndSettle();
      await t.binding.setSurfaceSize(const Size(320, 640));
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      await t.pumpAndSettle();
      expect(find.text(longItem).hitTestable(), findsOneWidget);
      await t.scrollUntilVisible(find.text(longReason).hitTestable(), 140);
      await t.pumpAndSettle();
      expect(find.text(longReason).hitTestable(), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, '목록으로 돌아가기').hitTestable(),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
      await t.binding.setSurfaceSize(null);
      t.platformDispatcher.clearTextScaleFactorTestValue();
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, '목록으로 돌아가기'));
      await t.pumpAndSettle();
      await t.ensureVisible(menu);
      await t.pumpAndSettle();
      await t.tap(menu);
      await t.pumpAndSettle();
      await t.tap(find.text('중요 물품 지정'));
      await t.pumpAndSettle();
      final stored = await _pumpOperation(
        t,
        () => repo.listItems('u', trip.id),
      );
      expect(stored!.firstWhere((i) => i.id == target.id).isImportant, isTrue);
      await t.pumpAndSettle();
      expect(find.byKey(ValueKey('item-row-${target.id}')), findsNothing);
      await t.scrollUntilVisible(
        menu,
        -400,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 60,
      );
      await t.pumpAndSettle();
      await openEvidence();
      expect(find.text(longReason), findsOneWidget);
      await t.scrollUntilVisible(find.text('원래 AI 판정'), 140);
      expect(find.text('원래 AI 판정').hitTestable(), findsOneWidget);
      expect(ai.calls, 0);
      await t.tap(find.widgetWithText(FilledButton, '목록으로 돌아가기'));
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
      await _pumpOperation(t, () => photos.cleanUnused());
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      photos.dispose();
      await _pumpOperation(t, () async {
        await repo.close();
        await _deleteTestDirectory(dir);
      });
    },
  );
}
