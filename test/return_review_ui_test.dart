import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_coordinator.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_gateway.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_image.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/features/trips/return_review_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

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

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory dir;
  late SqliteTripRepository repo;
  late AnalysisCoordinator analysis;
  late _Gateway gateway;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('return-review-ui-');
    await createAnalysisV5('${dir.path}/test.db');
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

  Future<void> show(WidgetTester tester, {bool returning = true}) async {
    await tester.pumpWidget(
      ChaenggyeotshotApp(
        auth: _Auth(),
        repository: repo,
        createAnalysis: (_) => analysis,
      ),
    );
    await _until(tester, () => find.text('기존 제주 여행').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    await tester.tap(find.text('기존 제주 여행'));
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
    await tester.scrollUntilVisible(
      find.byKey(const Key('return-review-open')),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(
      tester.element(find.byKey(const Key('return-review-open'))),
      alignment: .5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('return-review-open')));
    await _until(
      tester,
      () => find.byKey(const Key('return-review-save')).evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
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
      await tester.tap(find.byKey(const Key('return-review-select-all')));
      await tester.tap(find.byKey(const Key('return-review-cancel')));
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
    await tester.tap(find.byKey(const Key('return-review-details-81')));
    await tester.pumpAndSettle();
    expect(find.text('칫솔 형태').hitTestable(), findsOneWidget);
    expect(
      tester
          .widget<CheckboxListTile>(
            find.byKey(const Key('return-review-select-81')),
          )
          .value,
      isFalse,
    );
    await tester.tap(find.byKey(const Key('return-review-details-81')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('return-review-select-all')));
    await tester.tap(find.byKey(const Key('return-review-save')));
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
    await tester.tap(find.byKey(const Key('return-review-clear-all')));
    await tester.tap(find.byKey(const Key('return-review-select-81')));
    await tester.tap(find.byKey(const Key('return-review-save')));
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
    await tester.tap(find.byKey(const Key('return-review-save')));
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
    await tester.tap(find.byKey(const Key('return-review-select-all')));
    await tester.tap(find.byKey(const Key('return-review-save')));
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
    await tester.tap(find.byKey(const Key('return-review-cancel')));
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
              onPressed: () => showDialog<bool>(
                context: context,
                barrierDismissible: false,
                builder: (_) => ReturnReviewDialog(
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
    await tester.tap(find.byKey(const Key('return-review-cancel')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('return-review-save')), findsNothing);
  });
}
