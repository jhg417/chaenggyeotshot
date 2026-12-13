import 'package:chaenggyeotshot/features/open_items/open_preparation_layout.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_coordinator.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_gateway.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_image.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_models.dart';
import 'package:chaenggyeotshot/features/open_items/open_models.dart';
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

import 'auth_ui_test.dart' show FakeAuth;
import 'support/analysis_fixture.dart';
import 'support/storage_test_operation.dart';

class _Auth implements AuthGateway {
  @override
  Future<void> sendPasswordResetEmail(String email) async {}

  @override
  Stream<AuthUser?> authStateChanges() =>
      Stream.value(const AuthUser(id: 'alice', email: 'test@example.test'));
  @override
  Future<void> register(String email, String password) async {}
  @override
  Future<void> signIn(String email, String password) async {}
  @override
  Future<void> signOut() async {}
}

class _Images implements AnalysisImageSource {
  @override
  Future<Uint8List> prepare(StagePhoto photo) async => Uint8List.fromList([1]);
}

class _NoPicker implements PhotoGateway {
  @override
  Future<XFile?> pick(PhotoSource source) =>
      throw StateError('Unexpected picker');
  @override
  Future<XFile?> recover() async => null;
}

enum _ReviewFormat { single, bundle, open }

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

Future<BundlePhotoSet> _saveFindings(
  SqliteTripRepository repo,
  _ReviewFormat format,
) async {
  const stage = ChecklistStage.returning;
  const seen = AnalysisFinding(AnalysisVerdict.seen, '복귀 사진의 칫솔');
  final legacy = await repo.getPhotoSet('alice', 41, stage);
  if (format == _ReviewFormat.single) {
    final req = await repo.beginAnalysis('alice', 41, stage, 'single-review');
    await repo.publishAnalysis(
      req,
      AnalysisResponse({AnalysisKind.toothbrush: seen}),
      isCurrent: () => true,
    );
    return legacy;
  }
  final set = await repo.publishPhotoSet(legacy, 'e' * 48, [
    legacy.photos.single,
    StagePhoto(
      id: 'd' * 48,
      ownerId: 'alice',
      tripId: 41,
      stage: stage,
      source: PhotoSource.gallery,
      addedAtUtcMs: 2000,
      utcOffsetMinutes: 540,
      info: PhotoImageInfo(
        mimeType: 'image/png',
        byteLength: _png.length,
        width: 1,
        height: 1,
      ),
    ),
  ], isCurrent: () => true);
  if (format == _ReviewFormat.bundle) {
    final req = await repo.beginBundleAnalysis(
      'alice',
      41,
      stage,
      'bundle-review',
      BundlePurpose.comparison,
    );
    await repo.publishBundleAnalysis(
      req,
      BundleAnalysisResponse({
        for (final slot in set.slots) slot: {AnalysisKind.toothbrush: seen},
      }),
      isCurrent: () => true,
    );
  } else {
    await repo.saveOpenProfile('alice', 41, 81, '칫솔');
    final req = await repo.beginOpenAnalysis(
      'alice',
      41,
      stage,
      'open-review',
      BundlePurpose.comparison,
      itemIds: [81],
    );
    await repo.publishOpenAnalysis(
      req,
      OpenAnalysisResponse(
        purpose: BundlePurpose.comparison,
        photoFindings: {
          for (final slot in set.slots) slot: {'T1': seen},
        },
      ),
      isCurrent: () => true,
    );
  }
  return set;
}

class _Gateway implements AnalysisGateway {
  final response = Completer<AnalysisResponse>();
  int calls = 0;
  @override
  bool get configured => true;
  @override
  Future<AnalysisResponse> analyze(AnalysisInput input) {
    calls++;
    return response.future;
  }
}

Future<void> _until(WidgetTester tester, bool Function() condition) async {
  for (var i = 0; i < 200; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 20));
    if (condition()) return;
  }
  fail('Expected return review UI state was not reached');
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
}

Future<void> _showBulk(WidgetTester tester) async {
  final toggle = find.byKey(const Key('return-review-bulk-toggle'));
  if (find.byKey(const Key('return-review-select-all')).evaluate().isNotEmpty) {
    return;
  }
  await tester.ensureVisible(toggle);
  await tester.pumpAndSettle();
  await tester.tap(toggle);
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byKey(const Key('return-review-select-all')));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory dir;
  late SqliteTripRepository repo;
  late AnalysisCoordinator analysis;
  late _Gateway gateway;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('return-review-ui-');
    await createAnalysisV5('${dir.path}/test.db', photoByteLength: _png.length);
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: '${dir.path}/test.db',
    );
    await repo.setAnalysisKind('alice', 41, 81, AnalysisKind.toothbrush);
    await repo.setReturnChecked('alice', 41, 81, false);
    gateway = _Gateway();
    analysis = AnalysisCoordinator(
      ownerId: 'alice',
      repository: repo,
      gateway: gateway,
      images: _Images(),
    )..transmissionAcknowledged = true;
  });
  tearDown(() async {
    analysis.dispose();
    if (!gateway.response.isCompleted) {
      gateway.response.complete(
        AnalysisResponse({
          AnalysisKind.toothbrush: const AnalysisFinding(
            AnalysisVerdict.seen,
            '칫솔 형태',
          ),
        }),
      );
    }
    await Future<void>.delayed(Duration.zero);
    await repo.close();
    await dir.delete(recursive: true);
  });

  void reviewTest(
    String description,
    Future<void> Function(WidgetTester) body,
  ) {
    testWidgets(description, (tester) async {
      try {
        await body(tester);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        for (var i = 0; i < 12; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        await pumpStorageOperation(tester, repo.close);
        await tester.pump();
      }
    });
  }

  Future<void> show(
    WidgetTester tester, {
    bool returning = true,
    PhotoCoordinator? photos,
    AuthGateway? auth,
    bool openVerdictEditor = false,
  }) async {
    await tester.pumpWidget(
      ChaenggyeotshotApp(
        auth: auth ?? _Auth(),
        repository: repo,
        photos: photos,
        createAnalysis: photos == null
            ? (_) => analysis
            : openVerdictEditor
            ? (ownerId) => AnalysisCoordinator(
                ownerId: ownerId,
                repository: repo,
                gateway: const UnavailableAnalysisGateway(),
                images: _Images(),
              )
            : null,
      ),
    );
    await _until(tester, () => find.text('기존 제주 여행').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    final cover = find.byKey(const Key('trip-card-41'));
    await tester.ensureVisible(cover);
    await tester.pumpAndSettle();
    await tester.tap(cover);
    await _until(
      tester,
      () => find.byType(CustomScrollView).evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
    if (returning) {
      await tester.tap(find.byKey(const Key('stage-return')));
      await tester.pumpAndSettle();
    }
  }

  Future<void> open(WidgetTester tester) async {
    final menu = find.byKey(const Key('detail-menu'));
    await tester.ensureVisible(menu);
    await tester.pumpAndSettle();
    await tester.tap(menu);
    await tester.pumpAndSettle();
    final option = find.byKey(const Key('return-review-open'));
    await tester.ensureVisible(option);
    await tester.tap(option);
    await _until(
      tester,
      () => find.byKey(const Key('return-review-save')).evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
  }

  for (final format in _ReviewFormat.values) {
    reviewTest(
      'return summary distinguishes $format valid photo verdicts from all direct check targets',
      (tester) async {
        final photos = PhotoCoordinator(
          repository: repo,
          files: PhotoFileStore(dir),
          gateway: _NoPicker(),
        );
        addTearDown(photos.dispose);
        await pumpStorageOperation(tester, () async {
          await photos.setOwner('alice');
          await _saveFindings(repo, format);
        });
        final review = (await pumpStorageOperation(
          tester,
          () => repo.prepareReturnReview('alice', 41),
        ))!;
        await show(tester, photos: photos);
        await open(tester);
        expect(
          find.text('유효 사진 판정 1개 · 직접 체크 대상 전체 ${review.items.length}개'),
          findsOneWidget,
        );
      },
    );
  }

  reviewTest('departure comparison is initially folded and remains available', (
    tester,
  ) async {
    await show(tester, returning: false);
    await tester.scrollUntilVisible(
      find.byKey(const Key('departure-comparison-expand')),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const Key('analysis-start-departure')), findsNothing);
    await Scrollable.ensureVisible(
      tester.element(find.byKey(const Key('departure-comparison-expand'))),
      alignment: .5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('기존 목록과 사진 대조(선택)'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('analysis-start-departure')), findsOneWidget);
    expect(find.text('기존 준비물의 사진 판정'), findsOneWidget);
    expect(
      find.text('이미 등록한 목록을 사진과 대조해요. 새 준비물은 위의 사진에서 준비물 찾기로 추가할 수 있어요.'),
      findsOneWidget,
    );
  });

  reviewTest(
    'manual review includes all targets and cancel preserves stored checks',
    (tester) async {
      await show(tester);
      await tester.tap(find.byKey(const Key('filter-incomplete')));
      await open(tester);
      expect(find.text('일괄 선택'), findsOneWidget);
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const Key('return-review-select-81')),
            )
            .value,
        isFalse,
      );
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const Key('return-review-select-84')),
            )
            .value,
        isTrue,
      );
      expect(find.byKey(const Key('return-review-select-82')), findsNothing);
      final progress = find.byKey(const Key('return-review-percent'));
      expect(tester.widget<Text>(progress).data, '50%');
      await _showBulk(tester);
      await _tapVisible(
        tester,
        find.byKey(const Key('return-review-select-all')),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(progress).data, '100%');
      await _tapVisible(
        tester,
        find.byKey(const Key('return-review-clear-all')),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(progress).data, '0%');
      await _tapVisible(tester, find.byKey(const Key('return-review-cancel')));
      await tester.pumpAndSettle();
      final items = (await pumpStorageOperation(
        tester,
        () => repo.listItems('alice', 41),
      ))!;
      expect(items.firstWhere((i) => i.id == 81).returnChecked, isFalse);
      expect(items.firstWhere((i) => i.id == 84).returnChecked, isTrue);
      expect(gateway.calls, 0);
    },
  );

  reviewTest(
    'duplicate return targets use their memo or full snapshot position',
    (tester) async {
      await pumpStorageOperation(tester, () async {
        await repo.updateItem('alice', 41, 81, '충전기', 1, '같은 칸');
        await repo.updateItem('alice', 41, 84, '충전기', 1, '같은 칸');
        await repo.addItem('alice', 41, '충전기', 1, '책상');
      });
      await show(tester);
      await open(tester);
      expect(find.text('충전기 · 항목 1'), findsOneWidget);
      expect(find.text('충전기 · 항목 3'), findsOneWidget);
      expect(find.text('충전기 · 책상'), findsOneWidget);
      expect(find.text('복귀 대상 3개'), findsOneWidget);
      expect(find.byKey(const Key('return-review-select-82')), findsNothing);
    },
  );

  for (final format in _ReviewFormat.values) {
    reviewTest(
      '${format.name} evidence opens its exact photo and preserves the draft on return',
      (tester) async {
        final photos = PhotoCoordinator(
          repository: repo,
          files: PhotoFileStore(dir),
          gateway: _NoPicker(),
        );
        addTearDown(photos.dispose);
        final auth = FakeAuth()
          ..current = const AuthUser(id: 'alice', email: 'a@example.test');
        addTearDown(auth.events.close);
        final set = (await pumpStorageOperation(tester, () async {
          await photos.setOwner('alice');
          return _saveFindings(repo, format);
        }))!;
        final number = set.photos.length;
        final file = photos.files.objectFile(set.photos.last.id);
        Future<void> writePhoto(List<int> bytes) async {
          await tester.runAsync(() async {
            await file.parent.create(recursive: true);
            await file.writeAsBytes(bytes);
          });
        }

        await writePhoto(_png);
        await show(tester, photos: photos, auth: auth);
        await open(tester);
        final selection = find.byKey(const Key('return-review-select-81'));
        final details = find.byKey(const Key('return-review-evidence-81'));
        final zoomAction = find.byKey(
          ValueKey('evidence-zoom-${set.photos.last.id}'),
        );
        final zoomImage = find.byWidgetPredicate(
          (w) => w is Image && w.semanticLabel == '사진 $number 확대',
        );
        await _showBulk(tester);
        await _tapVisible(tester, selection);
        await tester.ensureVisible(details);
        await tester.pumpAndSettle();
        final scroll = Scrollable.of(tester.element(details)).position;
        final offset = scroll.pixels;
        expect(find.byType(ExpansionTile), findsNothing);
        await tester.tap(details);
        await tester.pumpAndSettle();
        expect(find.text('사진 판정 근거'), findsOneWidget);
        if (number > 1) {
          await _tapVisible(
            tester,
            find.byKey(ValueKey('evidence-photo-option-$number')),
          );
        }
        await _until(tester, () => zoomAction.evaluate().isNotEmpty);
        await tester.ensureVisible(zoomAction);
        await tester.pumpAndSettle();
        await tester.runAsync(file.delete);
        await tester.tap(zoomAction);
        await tester.pumpAndSettle();
        expect(find.text('복귀 사진 $number'), findsOneWidget);
        final retry = find.text('사진 $number 다시 읽기');
        await _until(tester, () => retry.hitTestable().evaluate().isNotEmpty);
        expect(find.text('사진 $number · 파일 누락'), findsOneWidget);
        await writePhoto([..._png, 0]);
        await tester.tap(retry);
        await _until(
          tester,
          () => find.text('사진 $number · 읽기 실패').evaluate().isNotEmpty,
        );
        expect(zoomImage, findsNothing);
        await writePhoto(_png);
        await tester.tap(retry);
        final raw = find.descendant(
          of: zoomImage,
          matching: find.byType(RawImage),
        );
        await _until(
          tester,
          () =>
              raw.evaluate().isNotEmpty &&
              tester.widget<RawImage>(raw).image != null,
        );
        final image = tester.widget<Image>(zoomImage).image as ResizeImage;
        expect((image.imageProvider as FileImage).file.path, file.path);
        await _tapVisible(tester, find.byKey(const Key('stage-photo-back')));
        await tester.pumpAndSettle();
        await _tapVisible(tester, find.text('복귀 점검으로 돌아가기'));
        await tester.pumpAndSettle();
        expect(scroll.pixels, offset);
        expect(
          find.byKey(const Key('return-review-select-all')),
          findsOneWidget,
        );
        expect(tester.widget<CheckboxListTile>(selection).value, isTrue);
        final saved = (await pumpStorageOperation(
          tester,
          () => repo.listItems('alice', 41),
        ))!;
        expect(saved.firstWhere((i) => i.id == 81).returnChecked, isFalse);
        expect(gateway.calls, 0);
        if (format == _ReviewFormat.open) {
          await _tapVisible(
            tester,
            find.byKey(const Key('return-review-cancel')),
          );
          await tester.pumpAndSettle();
          await pumpStorageOperation(
            tester,
            () => repo.publishPhotoSet(
              set,
              'f' * 48,
              set.photos.reversed.toList(),
              isCurrent: () => true,
            ),
          );
          await open(tester);
          expect(find.text('사진 · 재분석 필요'), findsOneWidget);
          await _tapVisible(tester, details);
          await tester.pumpAndSettle();
          expect(find.text('AI 사진 판정 · 재분석 필요'), findsOneWidget);
          expect(find.textContaining('복귀 사진의 칫솔'), findsWidgets);
          expect(find.text('사진 판정 수정/복원'), findsNothing);
          await tester.tap(find.byType(BackButtonIcon));
          await tester.pumpAndSettle();
          expect(selection, findsOneWidget);
        } else if (format == _ReviewFormat.single) {
          final oldOpen = tester.widget<TextButton>(details).onPressed!;
          auth.switchTo('bob');
          auth.switchTo('alice');
          await tester.idle();
          oldOpen();
          await _until(
            tester,
            () => find.text('기존 제주 여행').evaluate().isNotEmpty,
          );
          expect(find.byType(ReturnReviewDialog), findsNothing);
          expect(zoomImage, findsNothing);
        }
      },
    );
  }

  reviewTest('saved returning analysis opens review without AI prechecking', (
    tester,
  ) async {
    await show(tester);
    await tester.scrollUntilVisible(
      find.byKey(const Key('analysis-start-returning')),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(
      tester.element(find.byKey(const Key('analysis-start-returning'))),
      alignment: .5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('analysis-start-returning')));
    await _until(tester, () => gateway.calls == 1);
    gateway.response.complete(
      AnalysisResponse({
        AnalysisKind.toothbrush: const AnalysisFinding(
          AnalysisVerdict.seen,
          '칫솔 형태',
        ),
      }),
    );
    await _until(
      tester,
      () => find.byKey(const Key('return-review-save')).evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
    expect(find.text('사진 판정: 확인됨'), findsWidgets);
    expect(find.text('칫솔 형태').hitTestable(), findsNothing);
    await _tapVisible(
      tester,
      find.byKey(const Key('return-review-evidence-81')),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('칫솔 형태'));
    await tester.pumpAndSettle();
    expect(find.text('칫솔 형태').hitTestable(), findsOneWidget);
    await _tapVisible(tester, find.text('복귀 점검으로 돌아가기'));
    await tester.pumpAndSettle();
    final item = find.byKey(const Key('return-review-select-81'));
    expect(tester.widget<CheckboxListTile>(item).value, isFalse);
    await _showBulk(tester);
    await _tapVisible(
      tester,
      find.byKey(const Key('return-review-select-all')),
    );
    await _tapVisible(tester, find.byKey(const Key('return-review-save')));
    await _until(
      tester,
      () => find.byKey(const Key('return-review-save')).evaluate().isEmpty,
    );
    final items = (await pumpStorageOperation(
      tester,
      () => repo.listItems('alice', 41),
    ))!;
    expect(
      items.where((i) => i.returnTarget).every((i) => i.returnChecked),
      isTrue,
    );
    expect(items.firstWhere((i) => i.id == 81).departureChecked, isTrue);
    expect(gateway.calls, 1);
  });

  reviewTest(
    'saved verdict and restore retain the direct draft and allow save',
    (tester) async {
      final photos = PhotoCoordinator(
        repository: repo,
        files: PhotoFileStore(dir),
        gateway: _NoPicker(),
      );
      addTearDown(photos.dispose);
      await pumpStorageOperation(tester, () async {
        await photos.setOwner('alice');
        await _saveFindings(repo, _ReviewFormat.open);
      });
      await show(tester, photos: photos, openVerdictEditor: true);
      await open(tester);
      final direct = find.byKey(const Key('return-review-select-81'));
      final progress = find.byKey(const Key('return-review-percent'));
      final evidence = find.byKey(const Key('return-review-evidence-81'));
      final edit = find.text('사진 판정 수정/복원');
      await _tapVisible(tester, direct);
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(progress).data, '100%');
      await _tapVisible(tester, evidence);
      await tester.pumpAndSettle();
      final editTile = find.widgetWithText(ListTile, '사진 판정 수정/복원');
      await _until(
        tester,
        () =>
            editTile.evaluate().isNotEmpty &&
            tester.widget<ListTile>(editTile).onTap != null,
      );
      await _tapVisible(tester, edit);
      await tester.pumpAndSettle();
      await _tapVisible(
        tester,
        find.widgetWithText(RadioListTile<AnalysisVerdict>, '판단 불확실'),
      );
      await _tapVisible(tester, find.text('판정 저장'));
      await _until(
        tester,
        () => find.text('사용자가 수정한 판정').evaluate().isNotEmpty,
      );
      await tester.binding.handlePopRoute();
      await _until(
        tester,
        () => find.text('사진 판정: 판단 불확실 · 사용자 수정').evaluate().isNotEmpty,
      );
      expect(tester.widget<Text>(progress).data, '100%');
      expect(tester.widget<CheckboxListTile>(direct).value, isTrue);
      final original = (await pumpStorageOperation(
        tester,
        () => repo.listItems('alice', 41),
      ))!;
      expect(
        original.firstWhere((item) => item.id == 81).returnChecked,
        isFalse,
      );
      await _tapVisible(tester, evidence);
      await tester.pumpAndSettle();
      await _until(tester, () => find.text('사진 판정 근거').evaluate().isNotEmpty);
      await tester.scrollUntilVisible(
        edit,
        140,
        scrollable: find.descendant(
          of: find.byKey(const PageStorageKey(false)),
          matching: find.byType(Scrollable),
        ),
      );
      await _tapVisible(tester, edit);
      await tester.pumpAndSettle();
      await _tapVisible(tester, find.text('원래 AI 판정 복원'));
      await _until(tester, () => find.text('사진 판정 근거').evaluate().isNotEmpty);
      await _tapVisible(tester, find.text('복귀 점검으로 돌아가기'));
      await _until(tester, () => find.text('사진 판정: 확인됨').evaluate().isNotEmpty);
      expect(tester.widget<Text>(progress).data, '100%');
      await _tapVisible(tester, find.byKey(const Key('return-review-save')));
      await _until(
        tester,
        () => find.byKey(const Key('return-review-save')).evaluate().isEmpty,
      );
      final saved = (await pumpStorageOperation(
        tester,
        () => repo.prepareReturnReview('alice', 41),
      ))!;
      expect(
        saved.items.firstWhere((item) => item.id == 81).returnChecked,
        isTrue,
      );
      expect(saved.openAnalysis!.results[81]!.override, isNull);
      expect(gateway.calls, 0);
    },
  );

  reviewTest('failed save retains choices and retries atomically', (
    tester,
  ) async {
    await show(tester);
    final db = await pumpStorageOperation(
      tester,
      () => databaseFactoryFfi.openDatabase('${dir.path}/test.db'),
    );
    await pumpStorageOperation(
      tester,
      () => db!.execute(
        "CREATE TRIGGER fail_review BEFORE UPDATE OF return_checked ON packing_items WHEN NEW.id=84 BEGIN SELECT RAISE(ABORT,'test'); END",
      ),
    );
    await open(tester);
    await _showBulk(tester);
    await _tapVisible(tester, find.byKey(const Key('return-review-clear-all')));
    await _tapVisible(tester, find.byKey(const Key('return-review-select-81')));
    await _tapVisible(tester, find.byKey(const Key('return-review-save')));
    await _until(
      tester,
      () => find.byKey(const Key('return-review-error')).evaluate().isNotEmpty,
    );
    expect(
      tester
          .widget<CheckboxListTile>(
            find.byKey(const Key('return-review-select-81')),
          )
          .value,
      isTrue,
    );
    expect(
      tester
          .widget<CheckboxListTile>(
            find.byKey(const Key('return-review-select-84')),
          )
          .value,
      isFalse,
    );
    expect(repo.storageHealth.isPaused, isTrue);
    // Inspect this isolated fault fixture without bypassing the modal's
    // production recovery action or accidentally resuming storage early.
    expect(
      (await pumpStorageOperation(
        tester,
        () => db!.query(
          'packing_items',
          columns: ['return_checked'],
          where: 'id=?',
          whereArgs: [81],
        ),
      ))!.single['return_checked'],
      0,
    );
    await pumpStorageOperation(
      tester,
      () => db!.execute('DROP TRIGGER fail_review'),
    );
    await _tapVisible(tester, find.byKey(const Key('return-review-save')));
    await _until(
      tester,
      () => find.byKey(const Key('return-review-save')).evaluate().isEmpty,
    );
    final saved = (await pumpStorageOperation(
      tester,
      () => repo.listItems('alice', 41),
    ))!;
    expect(saved.firstWhere((i) => i.id == 81).returnChecked, isTrue);
    expect(saved.firstWhere((i) => i.id == 84).returnChecked, isFalse);
  });

  reviewTest(
    'returning response after stage round trip does not open old review',
    (tester) async {
      await show(tester);
      await tester.scrollUntilVisible(
        find.byKey(const Key('analysis-start-returning')),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(
        tester.element(find.byKey(const Key('analysis-start-returning'))),
        alignment: .5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('analysis-start-returning')));
      await _until(tester, () => gateway.calls == 1);
      await tester.scrollUntilVisible(
        find.byKey(const Key('stage-departure')),
        -180,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(
        tester.element(find.byKey(const Key('stage-departure'))),
        alignment: .5,
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const Key('stage-departure')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const Key('stage-return')));
      await tester.pump(const Duration(milliseconds: 400));
      gateway.response.complete(
        AnalysisResponse({
          AnalysisKind.toothbrush: const AnalysisFinding(
            AnalysisVerdict.seen,
            '칫솔 형태',
          ),
        }),
      );
      await _until(tester, () => !analysis.busy);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('return-review-save')), findsNothing);
    },
  );

  reviewTest('stale targets keep draft open and require a fresh review', (
    tester,
  ) async {
    await show(tester);
    await open(tester);
    await pumpStorageOperation(
      tester,
      () => repo.setReturnTarget('alice', 41, 84, false),
    );
    await _showBulk(tester);
    await _tapVisible(
      tester,
      find.byKey(const Key('return-review-select-all')),
    );
    await _tapVisible(tester, find.byKey(const Key('return-review-save')));
    await _until(
      tester,
      () => find.byKey(const Key('return-review-error')).evaluate().isNotEmpty,
    );
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('return-review-save')))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<CheckboxListTile>(
            find.byKey(const Key('return-review-select-81')),
          )
          .value,
      isTrue,
    );
    expect(
      (await pumpStorageOperation(
        tester,
        () => repo.listItems('alice', 41),
      ))!.firstWhere((i) => i.id == 81).returnChecked,
      isFalse,
    );
    await _tapVisible(tester, find.byKey(const Key('return-review-cancel')));
    await tester.pumpAndSettle();
    await open(tester);
    expect(find.byKey(const Key('return-review-select-84')), findsNothing);
  });

  reviewTest('saving guards duplicate taps and back without losing the draft', (
    tester,
  ) async {
    final review = await tester.runAsync(
      () => repo.prepareReturnReview('alice', 41),
    );
    final pending = Completer<void>();
    var calls = 0;
    addTearDown(() async => tester.pumpWidget(const SizedBox.shrink()));
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => pushOpenPreparation<bool>(
                context,
                ReturnReviewDialog(
                  review: review!,
                  onApply: (_, _) {
                    calls++;
                    return pending.future;
                  },
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('return-review-save')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('return-review-save')));
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byKey(const Key('return-review-save')), findsOneWidget);
    expect(calls, 1);
    expect(
      tester
          .widget<TextButton>(find.byKey(const Key('return-review-cancel')))
          .onPressed,
      isNull,
    );
    pending.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('return-review-save')), findsNothing);
  });

  reviewTest('manual review fits small screen with large text and keyboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.view.resetViewInsets();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    await show(tester);
    await open(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('return-review-select-84')),
      160,
      scrollable: find.byType(Scrollable).last,
    );
    expect(tester.takeException(), isNull);
    await _tapVisible(tester, find.byKey(const Key('return-review-cancel')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('return-review-save')), findsNothing);
  });
}
