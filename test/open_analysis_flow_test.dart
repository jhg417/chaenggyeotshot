import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chaenggyeotshot/features/analysis/analysis_gateway.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_image.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_coordinator.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_gateway.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_models.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_widgets.dart';
import 'package:chaenggyeotshot/features/open_items/open_gateway.dart';
import 'package:chaenggyeotshot/features/open_items/item_photo_review.dart';
import 'package:chaenggyeotshot/features/open_items/open_models.dart';
import 'package:chaenggyeotshot/features/open_items/open_preparation_layout.dart';
import 'package:chaenggyeotshot/features/open_items/open_widgets.dart';
import 'package:chaenggyeotshot/features/photos/photo_coordinator.dart';
import 'package:chaenggyeotshot/features/photos/photo_evidence_box.dart';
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

import 'support/storage_test_operation.dart';
import 'auth_ui_test.dart' show FakeAuth;

class _Picker implements PhotoGateway {
  _Picker(this.file);
  final XFile file;
  @override
  Future<XFile?> pick(PhotoSource source) async => file;
  @override
  Future<XFile?> recover() async => null;
}

class _Images implements AnalysisImageSource {
  @override
  Future<Uint8List> prepare(StagePhoto photo) async => Uint8List.fromList([1]);
}

class _AI
    implements AnalysisGateway, BundleAnalysisGateway, OpenAnalysisGateway {
  int calls = 0;
  Completer<void>? pending;
  List<OpenSubject> sent = [];
  @override
  bool get configured => true;
  @override
  Future<AnalysisResponse> analyze(AnalysisInput input) =>
      throw StateError('legacy');
  @override
  Future<BundleAnalysisResponse> analyzeBundle({
    required String ownerId,
    required List<AnalysisKind> kinds,
    required List<Uint8List> images,
  }) => throw StateError('legacy');
  @override
  Future<OpenAnalysisResponse> analyzeOpen({
    required String ownerId,
    required BundlePurpose purpose,
    required List<OpenSubject> subjects,
    required List<Uint8List> images,
  }) async {
    calls++;
    sent = subjects;
    await pending?.future;
    return OpenAnalysisResponse(
      purpose: purpose,
      photoFindings: {
        for (var i = 0; i < images.length; i++)
          'P${i + 1}': {
            for (final subject in subjects)
              subject.key: const AnalysisFinding(
                AnalysisVerdict.seen,
                '합성 시험 판정',
              ),
          },
      },
    );
  }
}

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late SqliteTripRepository repo;
  late PhotoCoordinator photos;
  late BundleCoordinator c;
  late _AI ai;
  late List<PackingItem> items;
  bool active = true, finished = false, saved = false;
  setUp(() async {
    active = true;
    finished = false;
    saved = false;
    dir = await Directory.systemTemp.createTemp('open-flow-');
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: '${dir.path}/test.db',
    );
    await repo.createTrip('u', '모의 여행');
    final item = await repo.addItem('u', 1, '노트북', 2, '개인 메모');
    await repo.setDepartureChecked('u', 1, item.id, true);
    final file = await File('${dir.path}/synthetic.png').writeAsBytes(
      base64Decode(
        // Black rectangle on a white 48-by-32 grayscale image.
        'iVBORw0KGgoAAAANSUhEUgAAADAAAAAgCAAAAABxv6TAAAAAIElEQVR4nGP4TyJgGNkaGHCCUQ2jGkY1DEUNRIIRqQEACBj0NuMkJYwAAAAASUVORK5CYII=',
      ),
    );
    photos = PhotoCoordinator(
      repository: repo,
      files: PhotoFileStore(dir),
      gateway: _Picker(XFile(file.path)),
    );
    await photos.setOwner('u');
    ai = _AI();
    c = BundleCoordinator(
      ownerId: 'u',
      repository: repo,
      photos: photos,
      gateway: ai,
      images: _Images(),
      isSessionCurrent: () => active,
    );
    await c.edit(1, ChecklistStage.returning);
    await c.pick(PhotoSource.gallery);
    await c.confirm();
    items = await repo.listItems('u', 1);
  });
  tearDown(() async {
    c.dispose();
    photos.dispose();
    await repo.close();
    for (var attempt = 0; dir.existsSync(); attempt++) {
      try {
        await dir.delete(recursive: true);
      } on FileSystemException catch (error) {
        if (error.osError?.errorCode != 32 || attempt == 19) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });
  Future<void> until(WidgetTester t, bool Function() done) async {
    for (var i = 0; i < 240; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await t.pump(const Duration(milliseconds: 20));
      if (done()) return;
    }
    fail('Expected mock flow state was not reached');
  }

  Future<void> mount(WidgetTester t) async {
    await t.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                await runOpenAnalysis(
                  context,
                  c,
                  1,
                  ChecklistStage.returning,
                  BundlePurpose.comparison,
                  items: items,
                  isCurrent: () => active,
                  onAnalysisSaved: (_) async => saved = true,
                );
                finished = true;
              },
              child: const Text('대조 열기'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('대조 열기'));
    await t.pumpAndSettle();
  }

  testWidgets('discovery consent cannot send when no photo is registered', (
    t,
  ) async {
    const stage = ChecklistStage.departure;
    await pumpStorageOperation(t, () => c.load(1, stage));
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OpenTransmissionPage(
            coordinator: c,
            tripId: 1,
            tripName: '모의 여행',
            stage: stage,
            purpose: BundlePurpose.discovery,
            initial: c.openOverview(1, stage)!,
            items: items,
            allItems: items,
            isCurrent: () => true,
          ),
        ),
      ),
    );
    expect(find.text('전송할 사진이 없어요. 사진을 먼저 등록해주세요.'), findsOneWidget);
    final send = find.byKey(const Key('open-transmission-confirm'));
    expect(t.widget<FilledButton>(send).onPressed, isNull);
    expect(ai.calls, 0);
  });

  for (final count in [1, 4, 20]) {
    testWidgets(
      'consent preview matches all $count wire subjects before a single mock call',
      (t) async {
        const stage = ChecklistStage.returning;
        final editSelection = count == 4;
        await pumpStorageOperation(t, () async {
          for (var i = 1; i < count; i++) {
            await repo.addItem(
              'u',
              1,
              i <= 2 ? '충전기' : '준비물 $i',
              i + 1,
              switch (i) {
                1 => '책상',
                2 => '침대',
                _ => '',
              },
            );
          }
          if (editSelection) await repo.addItem('u', 1, '제외할 물건', 1, '');
          items = await repo.listItems('u', 1);
          for (final (index, item) in items.indexed) {
            await repo.saveOpenProfile(
              'u',
              1,
              item.id,
              item.name,
              hint: switch (index) {
                1 => '흰색',
                2 => '검은색',
                19 => '긴 외형 힌트가 있는 여행용 준비물',
                _ => '',
              },
              isCurrent: () => true,
            );
          }
          await c.load(1, stage);
        });
        if (count == 20) {
          t.view.physicalSize = const Size(320, 660);
          t.view.devicePixelRatio = 1;
          t.platformDispatcher.textScaleFactorTestValue = 1.6;
          addTearDown(t.view.reset);
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        }
        Future<void> tap(Finder control) async {
          await Scrollable.ensureVisible(t.element(control), alignment: .5);
          await t.pumpAndSettle();
          expect(control.hitTestable(), findsOneWidget);
          await t.tap(control);
          await t.pumpAndSettle();
        }

        await mount(t);
        if (editSelection) {
          await tap(find.byKey(const Key('open-target-details')));
          await tap(find.byKey(Key('open-target-${items.last.id}')));
          final id = items.first.id;
          await tap(find.byKey(Key('open-edit-profile-$id')));
          await t.enterText(find.byKey(Key('open-inline-name-$id')), 'Laptop');
          await t.enterText(
            find.byKey(Key('open-inline-hint-$id')),
            'Silver lid',
          );
          await tap(find.byKey(Key('open-confirm-name-$id')));
          final apply = find.byKey(const Key('open-apply-targets'));
          await until(t, () => apply.evaluate().isNotEmpty);
          await tap(apply);
        }
        final toggle = find.text('보낼 이름과 외형 힌트 $count개');
        await tap(toggle);
        final expected = <Map<String, String>>[];
        for (final (index, item) in items.take(count).indexed) {
          final row = find.byKey(Key('open-preview-${item.id}'));
          final name = editSelection && index == 0 ? 'Laptop' : item.name;
          final hint = switch (index) {
            0 when editSelection => 'Silver lid',
            1 => '흰색',
            2 => '검은색',
            19 => '긴 외형 힌트가 있는 여행용 준비물',
            _ => '',
          };
          expected.add({'key': 'T${index + 1}', 'name': name, 'hint': hint});
          expect(
            find.descendant(of: row, matching: find.text(name)),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: row,
              matching: find.text(hint.isEmpty ? '외형 힌트 없음' : '외형 힌트 · $hint'),
            ),
            findsOneWidget,
          );
          if (item.name == '충전기') {
            expect(
              find.descendant(
                of: row,
                matching: find.text('내 목록 · 충전기 · ${item.memo} (전송 안 함)'),
              ),
              findsOneWidget,
            );
          }
        }
        if (editSelection) {
          expect(find.text('내 목록 · 노트북 (전송 안 함)'), findsOneWidget);
          expect(find.textContaining('제외할 물건'), findsNothing);
        }
        expect(find.textContaining('개인 메모'), findsNothing);
        final last = find.descendant(
          of: find.byKey(Key('open-preview-${items[count - 1].id}')),
          matching: find.text(expected.last['name']!),
        );
        await Scrollable.ensureVisible(t.element(last), alignment: .5);
        await t.pumpAndSettle();
        expect(last.hitTestable(), findsOneWidget);
        await tap(toggle);
        expect(last, findsNothing);
        expect(ai.calls, 0);
        await tap(find.byKey(const Key('open-transmission-confirm')));
        await until(t, () => finished);
        expect(ai.calls, 1);
        expect(saved, isTrue);
        expect(ai.sent.map((s) => s.toWireJson()).toList(), expected);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  for (final outcome in ['cancel', 'failure', 'success']) {
    testWidgets(
      'photo outlines end on $outcome while direct checks are preserved',
      (t) async {
        const stage = ChecklistStage.returning;
        await pumpStorageOperation(t, () async {
          if (outcome == 'success') {
            // The second photo is flat and has no edges to decorate.
            await File('${dir.path}/synthetic.png').writeAsBytes(
              base64Decode(
                'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
              ),
            );
            await c.edit(1, stage);
            await c.pick(PhotoSource.gallery);
            await c.confirm();
          }
          await c.saveOpenProfile(1, items.single.id, '노트북');
          await c.load(1, stage);
        });
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: BundlePhotoSection(
                coordinator: c,
                tripId: 1,
                stage: stage,
                enabled: true,
              ),
            ),
          ),
        );
        final moving = find.byKey(const Key('photo-scan-moving'));
        expect(moving, findsNothing);
        final pending = ai.pending = Completer<void>();
        c.transmissionAcknowledged = true;
        final request = c.startOpen(
          1,
          stage,
          BundlePurpose.comparison,
          itemIds: [items.single.id],
        );
        try {
          await until(t, () => ai.calls == 1 && moving.evaluate().isNotEmpty);
          if (outcome == 'success') {
            await t.tap(find.byKey(const Key('photo-choice-2')));
            await until(t, () => moving.evaluate().isEmpty);
            await t.tap(find.byKey(const Key('photo-choice-1')));
            await until(t, () => moving.evaluate().isNotEmpty);
          }
          if (outcome == 'cancel') {
            await t.tap(find.text('결과 기다리기 중단'));
            await until(t, () => moving.evaluate().isEmpty);
            expect(pending.isCompleted, isFalse);
            // The cancel button stops the animation before the real SQLite
            // transaction and reload finish. Keep both test schedulers alive.
            await until(
              t,
              () =>
                  c.openOverview(1, stage)?.latestState ==
                  AnalysisRunState.cancelled,
            );
          }
          if (outcome == 'failure') {
            pending.completeError(const AnalysisFailure('NETWORK_ERROR'));
          } else {
            pending.complete();
          }
          expect(
            await pumpStorageOperation(t, () => request),
            outcome == 'success',
          );
          expect(moving, findsNothing);
          final after = (await pumpStorageOperation(
            t,
            () => repo.listItems('u', 1),
          ))!.single;
          expect([after.departureChecked, after.returnChecked], [true, false]);
          expect(ai.calls, 1);
        } finally {
          if (!pending.isCompleted) pending.complete();
          await pumpStorageOperation(t, () => request);
          await t.pumpWidget(const SizedBox.shrink());
        }
      },
    );
  }

  for (final stage in ChecklistStage.values) {
    testWidgets(
      'final review target consent identifies ${stage.name} before transmission on a narrow screen',
      (t) async {
        if (stage == ChecklistStage.departure) {
          await pumpStorageOperation(t, () async {
            await c.edit(1, stage);
            await c.pick(PhotoSource.gallery);
            await c.confirm();
          });
        }
        await pumpStorageOperation(t, () async {
          await c.saveOpenProfile(1, items.single.id, '노트북');
          await c.load(1, stage);
        });
        t.view.physicalSize = const Size(320, 568);
        t.view.devicePixelRatio = 1;
        t.view.viewInsets = const FakeViewPadding(bottom: 250);
        t.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await t.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: Scaffold(
              body: OpenTransmissionPage(
                coordinator: c,
                tripId: 1,
                stage: stage,
                items: items,
                allItems: items,
                purpose: BundlePurpose.comparison,
                tripName: '모의 여행',
                initial: c.openOverview(1, stage)!,
                isCurrent: () => true,
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        final label = stage == ChecklistStage.departure ? '출발 점검' : '복귀 점검';
        final scope = find.text('모의 여행 · $label');
        expect(scope, findsOneWidget);
        await t.ensureVisible(scope);
        await t.pumpAndSettle();
        expect(scope.hitTestable(), findsOneWidget);
        expect(ai.calls, 0);
        expect(
          (await pumpStorageOperation(
            t,
            () => repo.listItems('u', 1),
          ))!.single.departureChecked,
          isTrue,
        );
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'target rows distinguish identical profiles using canonical items',
    (t) async {
      await pumpStorageOperation(t, () async {
        await repo.updateItem('u', 1, items.single.id, '충전기', 1, '');
        await repo.setReturnTarget('u', 1, items.single.id, false);
        await repo.addItem('u', 1, '충전기', 2, '같은 메모');
        await repo.addItem('u', 1, '충전기', 3, '같은 메모');
      });
      final canonical = (await pumpStorageOperation(
        t,
        () => repo.listItems('u', 1),
      ))!;
      items = canonical.where((item) => item.returnTarget).toList();
      for (final item in items) {
        await pumpStorageOperation(
          t,
          () => c.saveOpenProfile(1, item.id, '충전기', hint: '은색'),
        );
      }
      final semantics = t.ensureSemantics();
      final auth = FakeAuth();
      addTearDown(auth.events.close);
      await t.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: TripWorkspace(
            user: const AuthUser(id: 'u', email: 'mock@example.com'),
            auth: auth,
            repository: repo,
            photos: photos,
            bundles: c,
          ),
        ),
      );
      await until(t, () => find.text('모의 여행').evaluate().isNotEmpty);
      await t.tap(find.text('모의 여행'));
      await until(
        t,
        () => find.byKey(const Key('departure-progress')).evaluate().isNotEmpty,
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('stage-return')));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.byKey(const Key('bundle-comparison')),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(find.byKey(const Key('bundle-comparison')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('open-target-details')));
      await t.pumpAndSettle();
      final second = find.byKey(Key('open-target-${canonical[1].id}'));
      final third = find.byKey(Key('open-target-${canonical[2].id}'));
      expect(
        find.descendant(of: second, matching: find.text('충전기 · 항목 2')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: third, matching: find.text('충전기 · 항목 3')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: second, matching: find.text('2개')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: third, matching: find.text('3개')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: third, matching: find.textContaining('힌트 · 은색')),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp('충전기 · 항목 3.*3개', dotAll: true)),
        findsOneWidget,
      );
      await t.ensureVisible(second);
      await t.tap(second);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('open-apply-targets')));
      await t.pumpAndSettle();
      final preview = find.text('보낼 이름과 외형 힌트 1개');
      await t.ensureVisible(preview);
      await t.tap(preview);
      await t.pumpAndSettle();
      expect(find.text('내 목록 · 충전기 · 항목 3 (전송 안 함)'), findsOneWidget);
      expect(find.textContaining('항목 2'), findsNothing);
      expect(find.text('외형 힌트 · 은색'), findsOneWidget);
      expect(ai.calls, 0);
      final pending = ai.pending = Completer<void>();
      await t.tap(find.text('동의하고 대조 시작'));
      await until(t, () => ai.calls == 1);
      expect(ai.calls, 1);
      expect(ai.sent.single.itemId, canonical[2].id);
      expect(ai.sent.single.comparisonName, '충전기');
      await pumpStorageOperation(t, () => c.cancelForTrip(1));
      pending.complete();
      for (var frame = 0; frame < 20; frame++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await t.pump(const Duration(milliseconds: 20));
      }
      await t.pumpWidget(const SizedBox.shrink());
      semantics.dispose();
    },
  );

  testWidgets(
    'consent limits stay accessible beside the action at 320 and 200 percent with keyboard',
    (t) async {
      await pumpStorageOperation(
        t,
        () => c.saveOpenProfile(1, items.single.id, '노트북'),
      );
      t.view.physicalSize = const Size(320, 700);
      t.view.devicePixelRatio = 1;
      t.view.viewInsets = const FakeViewPadding(bottom: 260);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await mount(t);
      final shortNotice = find.byKey(const Key('open-target-consent-notice'));
      expect(shortNotice, findsOneWidget);
      expect(
        find.descendant(
          of: shortNotice,
          matching: find.textContaining('Google AI'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: shortNotice,
          matching: find.textContaining('수량·소유 여부·실제 수납'),
        ),
        findsOneWidget,
      );
      final limits = find.text('직접 점검');
      await t.ensureVisible(limits);
      await t.pumpAndSettle();
      expect(limits.hitTestable(), findsOneWidget);
      final consent = find.text('동의하고 대조 시작');
      await t.ensureVisible(consent);
      await t.pumpAndSettle();
      expect(consent.hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
      expect(ai.calls, 0);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'long target selection keeps transmission scope and consent visible',
    (t) async {
      for (var i = 0; i < 29; i++) {
        await pumpStorageOperation(
          t,
          () => repo.addItem(
            'u',
            1,
            i == 28 ? '여행용 노트북 및 교체 가능한 전원 어댑터와 여분 충전 케이블' : '대조 물품 $i',
            1,
            '',
          ),
        );
      }
      items = (await pumpStorageOperation(t, () => repo.listItems('u', 1)))!;
      for (final item in items) {
        await pumpStorageOperation(
          t,
          () => c.saveOpenProfile(1, item.id, item.name),
        );
      }
      t.view.physicalSize = const Size(320, 700);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await mount(t);
      final primary = find.byKey(const Key('open-transmission-confirm'));
      expect(t.widget<FilledButton>(primary).onPressed, isNull);
      final change = find.byKey(const Key('open-target-details'));
      await t.ensureVisible(change);
      await t.tap(change);
      await t.pumpAndSettle();
      await t.tap(find.text('앞 20개 선택'));
      await t.pumpAndSettle();
      final last = find.byKey(Key('open-target-${items.last.id}'));
      await t.ensureVisible(last);
      await t.pumpAndSettle();
      expect(t.widget<CheckboxListTile>(last).onChanged, isNull);
      final edit = find.byKey(Key('open-edit-profile-${items.last.id}'));
      await t.ensureVisible(edit);
      await t.pumpAndSettle();
      final offset = Scrollable.of(t.element(edit)).position.pixels;
      await t.tap(edit);
      await t.pumpAndSettle();
      expect(find.text('대조 정보 수정'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(
        Scrollable.of(t.element(edit)).position.pixels,
        closeTo(offset, 1),
      );
      expect(edit.hitTestable(), findsOneWidget);
      expect(find.text('선택한 20개 적용'), findsOneWidget);
      final apply = find.byKey(const Key('open-apply-targets'));
      await t.ensureVisible(apply);
      await t.tap(apply);
      await t.pumpAndSettle();
      expect(find.text('20개'), findsOneWidget);
      expect(t.widget<FilledButton>(primary).onPressed, isNotNull);
      expect(ai.calls, 0);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'short target dialog scrolls consent limits fields and action above a large keyboard',
    (t) async {
      await pumpStorageOperation(
        t,
        () => c.saveOpenProfile(1, items.single.id, '노트북'),
      );
      t.view.physicalSize = const Size(320, 568);
      t.view.devicePixelRatio = 1;
      t.view.viewInsets = const FakeViewPadding(bottom: 300);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await mount(t);
      expect(t.takeException(), isNull);

      Future<void> reach(Finder control) async {
        await Scrollable.ensureVisible(t.element(control), alignment: .5);
        await t.pumpAndSettle();
        expect(control.hitTestable(), findsOneWidget);
        expect(t.takeException(), isNull);
      }

      final notice = find.byKey(const Key('open-target-consent-notice'));
      expect(
        find.descendant(of: notice, matching: find.textContaining('Google AI')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: notice,
          matching: find.textContaining('수량·소유 여부·실제 수납'),
        ),
        findsOneWidget,
      );
      for (final heading in [
        'Google AI에 전송하는 정보',
        '전송 전 확인',
        '직접 점검',
        '중단 및 사용량',
      ]) {
        await reach(find.descendant(of: notice, matching: find.text(heading)));
      }
      await reach(find.byKey(const Key('open-target-details')));
      await t.tap(find.byKey(const Key('open-target-details')));
      await t.pumpAndSettle();
      final edit = find.byKey(Key('open-edit-profile-${items.single.id}'));
      await reach(edit);
      await t.tap(edit);
      await t.pumpAndSettle();
      final name = find.byKey(Key('open-inline-name-${items.single.id}'));
      await reach(name);
      await t.enterText(name, '여행용 노트북');
      await t.pumpAndSettle();
      final hint = find.byKey(Key('open-inline-hint-${items.single.id}'));
      await reach(hint);
      await t.enterText(hint, '은색 본체');
      await t.pumpAndSettle();
      await reach(find.text('대조 정보 적용'));
      expect(notice, findsNothing);
      expect(ai.calls, 0);
      expect(t.widget<TextFormField>(name).controller!.text, '여행용 노트북');
      expect(t.widget<TextFormField>(hint).controller!.text, '은색 본체');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('대조 대상 선택'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('사진 전송 확인'), findsOneWidget);
      await reach(find.text('취소'));
      await t.tap(find.text('취소'));
      await until(t, () => finished);
      expect(ai.calls, 0);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'candidate evidence preserves review edits and confirmations without AI',
    (t) async {
      await pumpStorageOperation(t, () async {
        await c.edit(1, ChecklistStage.departure);
        await c.pick(PhotoSource.gallery);
        await File('${dir.path}/synthetic.png').writeAsBytes(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
          ),
        );
        await c.pick(PhotoSource.gallery);
        await c.confirm();
      });
      final set = c.openOverview(1, ChecklistStage.departure)!.set;
      final review = OpenReview(
        request: OpenRequest(
          id: 1,
          set: set,
          requestId: 'synthetic-review',
          inputKey: 'synthetic-key',
          purpose: BundlePurpose.discovery,
        ),
        response: OpenAnalysisResponse(
          purpose: BundlePurpose.discovery,
          candidates: [
            OpenCandidate(
              key: 'C1',
              name: '노트북',
              observations: {
                'P1': const AnalysisFinding(AnalysisVerdict.seen, '합성 사진 근거'),
                'P2': AnalysisFinding(
                  AnalysisVerdict.seen,
                  '같은 물품의 다른 위치',
                  box: PhotoEvidenceBox.fromJson([50, 100, 500, 850]),
                ),
              },
            ),
          ],
        ),
        existingItems: [OpenExistingItem(itemId: items.single.id, name: '노트북')],
      );
      await t.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => pushOpenPreparation<void>(
                  context,
                  OpenDiscoveryDialog(
                    review: review,
                    coordinator: c,
                    onApply: (_, _) async =>
                        throw StateError('No apply expected'),
                  ),
                ),
                child: const Text('후보 보기'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('후보 보기'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('open-expand-C1')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('open-name-C1')), ' 노트북 ');
      final memo = find.byKey(const Key('open-memo-C1'));
      await t.enterText(memo, '출장용');
      await t.ensureVisible(find.byKey(const Key('open-select-C1')));
      await t.tap(find.byKey(const Key('open-select-C1')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('open-quantity-C1')), '3');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const Key('open-confirm-quantity-C1')));
      await t.tap(find.byKey(const Key('open-confirm-quantity-C1')));
      await t.ensureVisible(find.byKey(const Key('open-duplicate-C1')));
      await t.tap(find.byKey(const Key('open-duplicate-C1')));
      expect(find.byKey(const Key('open-photo-C1-P1')), findsOneWidget);
      final secondPhoto = find.byKey(const Key('open-photo-C1-P2'));
      await t.ensureVisible(secondPhoto);
      await t.tap(secondPhoto);
      await until(
        t,
        () => find
            .byKey(const Key('photo-evidence-outline'))
            .evaluate()
            .isNotEmpty,
      );
      expect(find.text('출발 사진 2'), findsOneWidget);
      expect(find.text('분석 당시 사진'), findsOneWidget);
      await t.tap(find.byKey(const Key('stage-photo-back')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const Key('open-photo-C1-P1')));
      await t.pumpAndSettle();
      final reviewScroll = Scrollable.of(
        t.element(find.byKey(const Key('open-photo-C1-P1'))),
      ).position;
      final beforeZoom = reviewScroll.pixels;
      await t.tap(find.byKey(const Key('open-photo-C1-P1')));
      await until(
        t,
        () => find.byType(InteractiveViewer).evaluate().isNotEmpty,
      );
      expect(find.text('출발 사진 1'), findsOneWidget);
      expect(find.text('분석 당시 사진'), findsOneWidget);
      await until(
        t,
        () => t
            .widgetList<RawImage>(
              find.descendant(
                of: find.byType(InteractiveViewer),
                matching: find.byType(RawImage),
              ),
            )
            .any((image) => image.image != null),
      );
      await t.tap(find.byKey(const Key('stage-photo-back')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('open-name-C1')), findsOneWidget);
      expect(reviewScroll.pixels, beforeZoom);
      expect(
        t
            .widget<TextFormField>(find.byKey(const Key('open-name-C1')))
            .controller!
            .text,
        ' 노트북 ',
      );
      expect(t.widget<TextFormField>(memo).controller!.text, '출장용');
      expect(
        t
            .widget<TextFormField>(find.byKey(const Key('open-quantity-C1')))
            .controller!
            .text,
        '3',
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('open-confirm-quantity-C1')),
          matching: find.text('수량 확인됨'),
        ),
        findsOneWidget,
      );
      expect(
        t
            .widget<CheckboxListTile>(
              find.byKey(const Key('open-duplicate-C1')),
            )
            .value,
        isTrue,
      );
      final wholePhoto = find.byKey(const Key('open-analysis-photo-2'));
      await t.ensureVisible(wholePhoto);
      await t.pumpAndSettle();
      final wholePhotoOffset = reviewScroll.pixels;
      expect(
        t.getSize(wholePhoto),
        t.getSize(find.byKey(const Key('open-analysis-photo-1'))),
      );
      await t.tap(wholePhoto);
      await t.pumpAndSettle();
      expect(find.text('출발 사진 2'), findsOneWidget);
      expect(find.text('분석 당시 사진'), findsOneWidget);
      expect(find.byKey(const Key('photo-evidence-outline')), findsNothing);
      await t.tap(find.byKey(const Key('stage-photo-back')));
      await t.pumpAndSettle();
      expect(reviewScroll.pixels, wholePhotoOffset);
      expect(t.widget<TextFormField>(memo).controller!.text, '출장용');
      expect(
        find.descendant(
          of: find.byKey(const Key('open-confirm-quantity-C1')),
          matching: find.text('수량 확인됨'),
        ),
        findsOneWidget,
      );
      await t.ensureVisible(find.byKey(const Key('open-expand-C1')));
      await t.tap(find.byKey(const Key('open-expand-C1')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('open-name-C1')), findsNothing);
      final consent = find.byKey(const Key('open-duplicate-C1'));
      expect(consent, findsOneWidget);
      expect(t.widget<CheckboxListTile>(consent).value, isTrue);
      await t.ensureVisible(consent);
      await t.tap(consent);
      await t.pumpAndSettle();
      expect(t.widget<CheckboxListTile>(consent).value, isFalse);
      expect(ai.calls, 0);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
      await until(
        t,
        () => PaintingBinding.instance.imageCache.pendingImageCount == 0,
      );
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
      await pumpStorageOperation(t, () => repo.listItems('u', 1));
    },
  );

  for (final reason in ['cancel', 'session', 'generation']) {
    testWidgets('merged transmission never calls AI after $reason', (t) async {
      await pumpStorageOperation(
        t,
        () => c.saveOpenProfile(1, items.single.id, '여행용 노트북', hint: '은색'),
      );
      await mount(t);
      expect(find.byKey(const Key('open-target-names')), findsOneWidget);
      expect(ai.calls, 0);
      if (reason == 'session') active = false;
      if (reason == 'generation') {
        await pumpStorageOperation(t, () => c.cancelForTrip(1));
      }
      await t.tap(find.text(reason == 'cancel' ? '취소' : '동의하고 대조 시작'));
      if (reason != 'cancel') await t.tap(find.text('취소'));
      await until(t, () => finished);
      expect(ai.calls, 0);
      expect(saved, isFalse);
      final after = (await pumpStorageOperation(
        t,
        () => repo.listItems('u', 1),
      ))!.single;
      expect([after.departureChecked, after.returnChecked], [true, false]);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets(
    'comparison saves the local profile before consent and dispatches only once',
    (t) async {
      await mount(t);
      expect(find.text('대조 대상 변경에서 연필을 눌러 대조 이름을 확인해 주세요.'), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, '동의하고 대조 시작'),
            )
            .onPressed,
        isNull,
      );
      await t.tap(find.byKey(const Key('open-target-details')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(Key('open-edit-profile-${items.single.id}')));
      await t.pumpAndSettle();
      await t.tap(find.text('대조 정보 적용'));
      final apply = find.byKey(const Key('open-apply-targets'));
      await until(t, () => apply.hitTestable().evaluate().isNotEmpty);
      await t.tap(apply);
      await t.pumpAndSettle();
      expect(ai.calls, 0);
      final send = t
          .widget<FilledButton>(
            find.byKey(const Key('open-transmission-confirm')),
          )
          .onPressed!;
      send();
      send();
      await until(t, () => finished);
      expect(ai.calls, 1);
      expect(saved, isTrue);
      expect(ai.sent.single.comparisonName, '노트북');
      final after = (await pumpStorageOperation(
        t,
        () => repo.listItems('u', 1),
      ))!.single;
      expect(
        [
          after.departureChecked,
          after.returnChecked,
          after.quantity,
          after.memo,
        ],
        [true, false, 2, '개인 메모'],
      );
      expect(find.text('외부 사진 전송'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'cancel releases inline actions before the old SDK response arrives',
    (t) async {
      await pumpStorageOperation(
        t,
        () => c.saveOpenProfile(1, items.single.id, '노트북'),
      );
      final pending = ai.pending = Completer<void>();
      try {
        await t.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: Scaffold(
              body: AnimatedBuilder(
                animation: c,
                builder: (_, _) => OpenAnalysisSection(
                  coordinator: c,
                  tripId: 1,
                  stage: ChecklistStage.returning,
                  items: items,
                ),
              ),
            ),
          ),
        );
        await t.tap(find.text('복귀 사진 분석'));
        await t.pumpAndSettle();
        await t.tap(find.text('동의하고 대조 시작'));
        await until(t, () => ai.calls == 1);
        await pumpStorageOperation(t, () => c.cancelForTrip(1));
        await t.pump();
        expect(
          t
              .widget<FilledButton>(find.byKey(const Key('bundle-comparison')))
              .onPressed,
          isNotNull,
        );
        await t.tap(find.text('복귀 사진 분석'));
        await t.pumpAndSettle();
        expect(find.byType(OpenTransmissionPage), findsOneWidget);
        expect(ai.calls, 1);
        await t.tap(find.text('취소'));
      } finally {
        pending.complete();
        for (var frame = 0; frame < 20; frame++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
          await t.pump(const Duration(milliseconds: 20));
        }
        await t.pumpAndSettle();
        await t.pumpWidget(const SizedBox.shrink());
      }
    },
  );

  testWidgets(
    'cancel releases the photo shortcut before the old SDK response arrives',
    (t) async {
      await pumpStorageOperation(t, () async {
        await c.edit(1, ChecklistStage.departure);
        await c.pick(PhotoSource.gallery);
        await c.confirm();
      });
      final pending = ai.pending = Completer<void>();
      final auth = FakeAuth();
      try {
        await t.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: TripWorkspace(
              user: const AuthUser(id: 'u', email: 'mock@example.com'),
              auth: auth,
              repository: repo,
              photos: photos,
              bundles: c,
            ),
          ),
        );
        await until(t, () => find.text('모의 여행').evaluate().isNotEmpty);
        await t.tap(find.text('모의 여행'));
        await until(
          t,
          () => find
              .byKey(const Key('departure-photo-shortcut'))
              .evaluate()
              .isNotEmpty,
        );
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('departure-photo-shortcut')));
        await until(
          t,
          () => find.byType(BundleEditorDialog).evaluate().isNotEmpty,
        );
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('bundle-editor-analyze')));
        await until(t, () => find.text('사진 1장 보내고 분석').evaluate().isNotEmpty);
        await t.pumpAndSettle();
        expect(find.textContaining('서버 처리는 계속될 수 있어요'), findsOneWidget);
        await t.tap(find.text('사진 1장 보내고 분석'));
        final shortcutOutline = find.descendant(
          of: find.byKey(const Key('departure-photo-shortcut')),
          matching: find.byKey(const Key('photo-scan-moving')),
        );
        await until(
          t,
          () => ai.calls == 1 && shortcutOutline.evaluate().isNotEmpty,
        );
        await pumpStorageOperation(t, () => c.cancelForTrip(1));
        expect(shortcutOutline, findsNothing);
        await t.scrollUntilVisible(
          find.byKey(const Key('departure-photo-shortcut')),
          -240,
          scrollable: find.byType(Scrollable).first,
        );
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('departure-photo-shortcut')));
        await until(
          t,
          () => find.byType(BundleEditorDialog).evaluate().isNotEmpty,
        );
        expect(ai.calls, 1);
        await until(
          t,
          () =>
              find
                  .byKey(const Key('bundle-editor-cancel'))
                  .hitTestable()
                  .evaluate()
                  .isNotEmpty &&
              !c.busy,
        );
        await t.tap(find.byKey(const Key('bundle-editor-cancel')));
      } finally {
        pending.complete();
        for (var frame = 0; frame < 20; frame++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
          await t.pump(const Duration(milliseconds: 20));
        }
        await t.pumpAndSettle();
        await t.pumpWidget(const SizedBox.shrink());
        await auth.events.close();
      }
    },
  );

  testWidgets(
    'photo first confirmed target details fold without hiding mandatory consent',
    (t) async {
      await pumpStorageOperation(
        t,
        () => c.saveOpenProfile(1, items.single.id, '노트북'),
      );
      t.view.physicalSize = const Size(412, 820);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await mount(t);
      expect(find.byKey(const Key('open-target-names')), findsOneWidget);
      expect(find.byKey(Key('open-target-${items.single.id}')), findsNothing);
      final notice = find.byKey(const Key('open-target-consent-notice'));
      expect(
        find
            .descendant(of: notice, matching: find.text('전송 전 확인'))
            .hitTestable(),
        findsOneWidget,
      );
      expect(find.text('중단 및 사용량'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(OpenTransmissionPage),
          matching: find.byType(SingleChildScrollView),
        ),
        findsOneWidget,
      );
      await t.tap(find.byKey(const Key('open-target-details')));
      await t.pumpAndSettle();
      expect(find.byKey(Key('open-target-${items.single.id}')), findsOneWidget);
      await t.ensureVisible(find.text('전체 해제'));
      await t.tap(find.text('전체 해제'));
      await t.pumpAndSettle();
      final apply = find.byKey(const Key('open-apply-targets'));
      expect(t.widget<FilledButton>(apply).onPressed, isNull);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('대조 대상 선택'), findsNothing);
      expect(find.byKey(const Key('open-target-names')), findsOneWidget);
      expect(ai.calls, 0);
      expect(
        (await pumpStorageOperation(
          t,
          () => repo.listItems('u', 1),
        ))!.single.departureChecked,
        isTrue,
      );
    },
  );

  testWidgets(
    'item thumbnails select the matching photo mark independently of direct checks',
    (t) async {
      final first = items.single;
      final second = (await pumpStorageOperation(t, () async {
        await File('${dir.path}/synthetic.png').writeAsBytes(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
          ),
        );
        await c.edit(1, ChecklistStage.returning);
        await c.pick(PhotoSource.gallery);
        await c.confirm();
        final other = await repo.addItem('u', 1, '노트북', 1, '회사');
        for (final item in [first, other]) {
          await repo.saveOpenProfile(
            'u',
            1,
            item.id,
            item.name,
            hint: item.memo,
          );
        }
        final request = await repo.beginOpenAnalysis(
          'u',
          1,
          ChecklistStage.returning,
          'fixture-boxes',
          BundlePurpose.comparison,
          itemIds: [first.id, other.id],
        );
        await repo.publishOpenAnalysis(
          request,
          OpenAnalysisResponse(
            purpose: BundlePurpose.comparison,
            photoFindings: {
              'P1': {
                for (final subject in request.subjects)
                  subject.key: AnalysisFinding(
                    AnalysisVerdict.seen,
                    '시험 근거',
                    box: PhotoEvidenceBox.fromJson(
                      subject.itemId == first.id
                          ? [80, 50, 450, 400]
                          : [500, 520, 930, 950],
                    ),
                  ),
              },
              'P2': {
                for (final subject in request.subjects)
                  subject.key: AnalysisFinding(
                    AnalysisVerdict.seen,
                    '두 번째 사진 근거',
                    box: PhotoEvidenceBox.fromJson([50, 100, 500, 850]),
                  ),
              },
            },
          ),
          isCurrent: () => true,
        );
        await c.load(1, ChecklistStage.returning);
        return other;
      }))!;

      final auth = FakeAuth();
      addTearDown(auth.events.close);
      await t.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: TripWorkspace(
            user: const AuthUser(id: 'u', email: 'u@example.com'),
            auth: auth,
            repository: repo,
            photos: photos,
            bundles: c,
          ),
        ),
      );
      Finder key(String name) => find.byKey(ValueKey(name));
      await until(t, () => find.text('모의 여행').evaluate().isNotEmpty);
      await t.tap(find.text('모의 여행'));
      await until(t, () => key('departure-progress').evaluate().isNotEmpty);
      await t.pumpAndSettle();
      await t.tap(key('stage-return'));
      await t.pumpAndSettle();
      await t.drag(find.byType(CustomScrollView).last, const Offset(0, -220));
      await t.pumpAndSettle();
      final pair = c.openOverview(1, ChecklistStage.returning)!.set.photos;
      final thumbnail = key('item-photo-${second.id}-${pair.first.id}');
      final nextThumbnail = key('item-photo-${second.id}-${pair.last.id}');
      await until(t, () => thumbnail.evaluate().isNotEmpty);
      await t.pumpAndSettle();
      await Scrollable.ensureVisible(t.element(thumbnail), alignment: .4);
      await t.pumpAndSettle();
      expect(thumbnail.hitTestable(), findsOneWidget);
      await t.tap(nextThumbnail);
      await t.pump();
      final viewer = find.byType(ItemPhotoReview);
      final openingState = t.state(viewer);
      await until(t, () => key('photo-box-${second.id}').evaluate().isNotEmpty);
      expect(find.text('복귀 사진 2'), findsOneWidget);
      expect(find.text('두 번째 사진 근거'), findsOneWidget);
      await t.pumpAndSettle();
      expect(t.state(viewer), same(openingState));
      await t.tap(find.byType(BackButton).hitTestable().last);
      await t.pump();
      await t.pump(const Duration(milliseconds: 80));
      expect(t.state(viewer), same(openingState));
      await t.pumpAndSettle();
      expect(find.text('복귀 사진 2'), findsNothing);

      await t.tap(thumbnail);
      Finder choice(int id) => key('item-photo-choice-$id');
      bool selected(Finder choice) =>
          t.widget<Semantics>(choice).properties.selected == true;
      final chip = choice(second.id),
          box = key('photo-box-${first.id}'),
          secondBox = key('photo-box-${second.id}'),
          toggle = find.widgetWithText(SwitchListTile, '다른 물품 표시');
      await until(t, () => secondBox.evaluate().isNotEmpty);
      await t.pumpAndSettle();
      expect(box, findsNothing);
      expect(t.widget<SwitchListTile>(toggle).value, isFalse);
      expect(selected(chip), isTrue);

      await t.tap(toggle);
      await t.pumpAndSettle();
      expect(box, findsOneWidget);
      expect(secondBox, findsOneWidget);
      await t.tap(box);
      await t.pumpAndSettle();
      expect(selected(choice(first.id)), isTrue);

      await t.tap(toggle);
      await t.pumpAndSettle();
      expect(box, findsOneWidget);
      expect(secondBox, findsNothing);
      await t.ensureVisible(chip);
      await t.pumpAndSettle();
      expect(chip.hitTestable(), findsOneWidget);
      await t.tap(chip);
      await t.pumpAndSettle();
      expect(selected(chip), isTrue);
      expect(box, findsNothing);
      expect(secondBox, findsOneWidget);

      var rows = (await pumpStorageOperation(t, () => repo.listItems('u', 1)))!;
      expect(rows.every((r) => !r.returnChecked), isTrue);
      expect(rows.firstWhere((r) => r.id == first.id).departureChecked, isTrue);
      await t.ensureVisible(key('photo-direct-check'));

      await t.tap(key('photo-direct-check'));
      await until(t, () => find.text('복귀 직접 체크 해제').evaluate().isNotEmpty);
      rows = (await pumpStorageOperation(t, () => repo.listItems('u', 1)))!;
      expect(rows.firstWhere((r) => r.id == second.id).returnChecked, isTrue);
      expect(
        rows.firstWhere((r) => r.id == second.id).departureChecked,
        isFalse,
      );
      expect(rows.firstWhere((r) => r.id == first.id).returnChecked, isFalse);
      expect(ai.calls, 0);

      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await Scrollable.ensureVisible(
        t.element(key('check-${second.id}')),
        alignment: .4,
      );
      await t.pumpAndSettle();
      expect(t.widget<Checkbox>(key('check-${second.id}')).value, isTrue);
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
      await pumpStorageOperation(t, () => repo.listItems('u', 1));
    },
  );
  testWidgets(
    'photo first item evidence does not toggle checks or call the model',
    (t) async {
      final marker = PhotoEvidenceBox.fromJson([80, 100, 640, 810])!;
      await pumpStorageOperation(t, () async {
        await File('${dir.path}/synthetic.png').writeAsBytes(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
          ),
        );
        await c.edit(1, ChecklistStage.returning);
        await c.pick(PhotoSource.gallery);
        await c.confirm();
        await c.saveOpenProfile(1, items.single.id, '노트북');
        final request = await repo.beginOpenAnalysis(
          'u',
          1,
          ChecklistStage.returning,
          'evidence-photo-selector',
          BundlePurpose.comparison,
          itemIds: [items.single.id],
        );
        final subject = request.subjects.single.key;
        await repo.publishOpenAnalysis(
          request,
          OpenAnalysisResponse(
            purpose: BundlePurpose.comparison,
            photoFindings: {
              'P1': {
                subject: AnalysisFinding(
                  AnalysisVerdict.seen,
                  '첫 사진 근거',
                  box: marker,
                ),
              },
              'P2': {
                subject: const AnalysisFinding(
                  AnalysisVerdict.notSeen,
                  '둘째 사진 근거',
                ),
              },
            },
          ),
          isCurrent: () => true,
        );
        await c.load(1, ChecklistStage.returning);
      });

      final calls = ai.calls;
      final auth = FakeAuth();
      addTearDown(auth.events.close);
      await t.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: TripWorkspace(
            user: const AuthUser(id: 'u', email: 'mock@example.test'),
            auth: auth,
            repository: repo,
            photos: photos,
            bundles: c,
          ),
        ),
      );
      await until(t, () => find.text('모의 여행').evaluate().isNotEmpty);
      await t.tap(find.text('모의 여행'));
      await until(
        t,
        () => find.byKey(const Key('departure-progress')).evaluate().isNotEmpty,
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('stage-return')));

      final directCheck = find.byKey(Key('item-toggle-${items.single.id}'));
      final status = find.byKey(Key('item-photo-status-${items.single.id}'));
      await until(
        t,
        () =>
            directCheck.evaluate().isNotEmpty &&
            status.evaluate().isNotEmpty &&
            (t
                    .widget<Semantics>(status)
                    .properties
                    .value
                    ?.contains('사진: 확인됨') ??
                false),
      );
      expect(t.widget<Semantics>(status).properties.onTap, isNotNull);
      expect(
        t.widget<Semantics>(directCheck).properties.value,
        isNot(contains('사진:')),
      );
      final evidenceButton = find.byKey(
        Key('item-photo-open-${items.single.id}'),
      );
      await t.ensureVisible(evidenceButton);
      await t.pumpAndSettle();
      await t.tap(evidenceButton);
      await t.pumpAndSettle();
      expect(find.text('첫 사진 근거'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(
        t.widget<Checkbox>(find.byKey(Key('check-${items.single.id}'))).value,
        isFalse,
      );
      await t.tap(find.byKey(Key('item-menu-${items.single.id}')));
      await t.pumpAndSettle();
      final evidence = find.text('사진 근거 보기');
      await until(t, () => evidence.evaluate().isNotEmpty);
      await t.pumpAndSettle();
      await Scrollable.ensureVisible(t.element(evidence), alignment: .45);
      await t.pumpAndSettle();
      expect(evidence.hitTestable(), findsOneWidget);
      await t.tap(evidence);
      await t.pumpAndSettle();
      expect(find.text('첫 사진 근거'), findsOneWidget);
      expect(find.text('사진 2장 종합 판정 · 확인됨'), findsOneWidget);
      expect(find.text('분석 당시 복귀 사진 1'), findsOneWidget);
      final photoOne = find.byKey(const Key('evidence-photo-option-1'));
      final photoTwo = find.byKey(const Key('evidence-photo-option-2'));
      bool selected(Finder button) => t
          .widget<Semantics>(
            find
                .ancestor(
                  of: button,
                  matching: find.byWidgetPredicate(
                    (widget) =>
                        widget is Semantics &&
                        widget.properties.selected != null,
                  ),
                )
                .first,
          )
          .properties
          .selected!;
      expect(t.getSize(photoOne), t.getSize(photoTwo));
      expect(selected(photoOne), isTrue);
      expect(selected(photoTwo), isFalse);
      expect(
        find.descendant(of: photoOne, matching: find.byIcon(Icons.check)),
        findsNothing,
      );
      await t.tap(photoTwo);
      await t.pump();
      expect(selected(photoTwo), isTrue);
      expect(find.text('첫 사진 근거').hitTestable(), findsNothing);
      await t.pumpAndSettle();
      expect(find.text('사진 2장 종합 판정 · 확인됨'), findsOneWidget);
      expect(find.text('분석 당시 복귀 사진 2'), findsOneWidget);
      expect(find.text('확인되지 않음'), findsOneWidget);
      expect(find.text('둘째 사진 근거'), findsOneWidget);
      expect(find.text('첫 사진 근거'), findsNothing);

      final photo = find.widgetWithText(TextButton, '분석 사진 보기');
      await until(t, () => photo.evaluate().isNotEmpty);
      await t.ensureVisible(photo);
      final scrollable = find.byType(Scrollable).first;
      final detailOffset = t.state<ScrollableState>(scrollable).position.pixels;
      await t.tap(photo);
      await until(
        t,
        () => find.byType(InteractiveViewer).evaluate().isNotEmpty,
      );
      expect(find.textContaining('분석 당시'), findsWidgets);
      expect(find.byKey(const Key('photo-evidence-outline')), findsNothing);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(
        t.state<ScrollableState>(scrollable).position.pixels,
        detailOffset,
      );
      expect(photo, findsOneWidget);
      await t.scrollUntilVisible(photoTwo, -140, scrollable: scrollable);
      expect(selected(photoTwo), isTrue);
      expect(find.text('둘째 사진 근거'), findsOneWidget);

      final kept = (await pumpStorageOperation(
        t,
        () => repo.listItems('u', 1),
      ))!.single;
      expect(kept.departureChecked, isTrue);
      expect(kept.returnChecked, isFalse);
      expect(ai.calls, calls);
      await t.pumpWidget(const SizedBox.shrink());
      for (var frame = 0; frame < 20; frame++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await t.pump(const Duration(milliseconds: 20));
      }

      await pumpStorageOperation(t, repo.close);
    },
  );
}
