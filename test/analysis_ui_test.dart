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
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/analysis_fixture.dart';

class _Auth implements AuthGateway {
  @override
  Future<void> sendPasswordResetEmail(String email) async {}

  @override
  Stream<AuthUser?> authStateChanges() =>
      Stream.value(const AuthUser(id: 'alice', email: 'test@example.com'));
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

class _SwitchingAuth extends _Auth {
  final changes = StreamController<AuthUser?>(sync: true);
  @override
  Stream<AuthUser?> authStateChanges() => changes.stream;
}

class _Gateway implements AnalysisGateway {
  var response = Completer<AnalysisResponse>();
  int calls = 0;
  @override
  bool get configured => true;
  @override
  Future<AnalysisResponse> analyze(AnalysisInput input) {
    calls++;
    return response.future;
  }
}

Future<void> until(WidgetTester tester, bool Function() condition) async {
  for (var i = 0; i < 200; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 20));
    if (condition()) return;
  }
  fail(
    'Expected analysis UI state was not reached: ${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).join(" / ")}',
  );
}

// Let both the widget scheduler and real SQLite isolate make progress.
// A runAsync-only wait can strand a storage job owned by the widget scheduler.
Future<T?> pumpOperation<T>(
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
  await until(tester, () => done);
  if (failure != null) Error.throwWithStackTrace(failure!, stack!);
  return value;
}

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory dir;
  late SqliteTripRepository repo;
  late AnalysisCoordinator coordinator;
  late _Gateway gateway;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('analysis-ui-');
    final file = '${dir.path}/test.db';
    await createAnalysisV5(file);
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: file,
    );
    await repo.setAnalysisKind('alice', 41, 81, AnalysisKind.toothbrush);
    gateway = _Gateway();
    coordinator = AnalysisCoordinator(
      ownerId: 'alice',
      repository: repo,
      gateway: gateway,
      images: _Images(),
    );
  });
  tearDown(() async {
    coordinator.dispose();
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
  Future<void> show(WidgetTester tester) async {
    addTearDown(() async => tester.pumpWidget(const SizedBox.shrink()));
    await tester.pumpWidget(
      ChaenggyeotshotApp(
        auth: _Auth(),
        repository: repo,
        createAnalysis: (_) => coordinator,
      ),
    );
    await until(tester, () => find.text('기존 제주 여행').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('trip-card-41')));
    await until(
      tester,
      () => find.byType(CustomScrollView).evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('departure-comparison-expand')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(
      tester.element(find.byKey(const Key('departure-comparison-expand'))),
      alignment: .5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('departure-comparison-expand')));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 3000));
    await tester.pumpAndSettle();
  }

  for (final savePending in [false, true]) {
    testWidgets(
      'coalesced A B A authentication invalidates ${savePending ? 'save retry' : 'late response'} before another frame',
      (tester) async {
        final auth = _SwitchingAuth();
        final created = <AnalysisCoordinator>[];
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          for (final value in created) {
            value.dispose();
          }
          await auth.changes.close();
        });
        await tester.pumpWidget(
          ChaenggyeotshotApp(
            auth: auth,
            repository: repo,
            createAnalysis: (uid) {
              final value = created.isEmpty
                  ? coordinator
                  : AnalysisCoordinator(
                      ownerId: uid,
                      repository: repo,
                      gateway: gateway,
                      images: _Images(),
                    );
              created.add(value);
              return value;
            },
          ),
        );
        auth.changes.add(const AuthUser(id: 'alice', email: 'a@example.test'));
        await until(tester, () => find.text('기존 제주 여행').evaluate().isNotEmpty);
        await tester.pumpAndSettle();
        coordinator.transmissionAcknowledged = true;
        Database? db;
        if (savePending) {
          db = await pumpOperation(
            tester,
            () => databaseFactoryFfi.openDatabase('${dir.path}/test.db'),
          );
          await pumpOperation(
            tester,
            () => db!.execute(
              "CREATE TRIGGER fail_session_save BEFORE UPDATE OF original_verdict ON ai_analysis_items BEGIN SELECT RAISE(ABORT,'test'); END",
            ),
          );
        }
        bool? published;
        unawaited(
          coordinator
              .start(41, ChecklistStage.departure)
              .then((value) => published = value),
        );
        await until(tester, () => gateway.calls == 1);
        if (savePending) {
          gateway.response.complete(
            AnalysisResponse({
              AnalysisKind.toothbrush: const AnalysisFinding(
                AnalysisVerdict.seen,
                '칫솔 형태',
              ),
            }),
          );
          await until(tester, () => published != null);
          expect(
            coordinator.canRetrySave(41, ChecklistStage.departure),
            isTrue,
          );
          await pumpOperation(
            tester,
            () => db!.execute('DROP TRIGGER fail_session_save'),
          );
          // Explicitly recover the isolated storage fault before switching
          // accounts; this case still verifies the old session cannot retry.
          var recovered = false;
          Object? recoveryError;
          unawaited(() async {
            try {
              await repo.recheckStorage();
              await repo.resumeStorage();
              recovered = true;
            } catch (error) {
              recoveryError = error;
            }
          }());
          await until(tester, () => recovered || recoveryError != null);
          expect(recoveryError, isNull);
        }
        auth.changes.add(const AuthUser(id: 'bob', email: 'b@example.test'));
        auth.changes.add(const AuthUser(id: 'alice', email: 'a@example.test'));
        if (savePending) {
          expect(
            coordinator.canRetrySave(41, ChecklistStage.departure),
            isFalse,
          );
          expect(await coordinator.retrySave(), isFalse);
        } else {
          gateway.response.complete(
            AnalysisResponse({
              AnalysisKind.toothbrush: const AnalysisFinding(
                AnalysisVerdict.seen,
                '칫솔 형태',
              ),
            }),
          );
          await until(tester, () => published != null);
          expect(published, isFalse);
        }
        await until(tester, () => find.text('기존 제주 여행').evaluate().isNotEmpty);
        await tester.pumpAndSettle();
        expect(created.length, 3);
        expect(created.last.transmissionAcknowledged, isFalse);
        AnalysisOverview? currentView;
        unawaited(
          repo
              .getAnalysis('alice', 41, ChecklistStage.departure)
              .then((value) => currentView = value),
        );
        await until(tester, () => currentView != null);
        expect(currentView!.results, isEmpty);
        expect(gateway.calls, 1);
      },
    );
  }

  testWidgets(
    'analysis waiting does not lock checks and override/restore never changes completion',
    (tester) async {
      await show(tester);
      await tester.scrollUntilVisible(
        find.byKey(const Key('analysis-start-departure')),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await Scrollable.ensureVisible(
        tester.element(find.byKey(const Key('analysis-start-departure'))),
        alignment: .5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('analysis-start-departure')));
      await tester.pumpAndSettle();
      expect(find.text('외부 사진 전송'), findsOneWidget);
      await tester.tap(find.text('분석 시작'));
      await tester.pump(const Duration(milliseconds: 400));
      await until(tester, () => coordinator.busy);
      final checkedBefore = (await pumpOperation(
        tester,
        () => repo.listItems('alice', 41),
      ))!.first.departureChecked;
      await tester.scrollUntilVisible(
        find.byKey(const Key('check-81')),
        -180,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(
        tester.element(find.byKey(const Key('check-81'))),
        alignment: .5,
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('check-81')));
      await until(
        tester,
        () => !tester.widget<Checkbox>(find.byType(Checkbox).first).value!,
      );
      expect(checkedBefore, isTrue);
      gateway.response.complete(
        AnalysisResponse({
          AnalysisKind.toothbrush: const AnalysisFinding(
            AnalysisVerdict.seen,
            '칫솔 형태가 보임',
          ),
        }),
      );
      await until(
        tester,
        () =>
            !coordinator.busy &&
            find.byKey(const Key('analysis-result-81')).evaluate().isNotEmpty,
      );
      await tester.ensureVisible(find.byKey(const Key('analysis-result-81')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('analysis-result-81')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('verdict-not_seen')));
      await tester.tap(find.byKey(const Key('analysis-verdict-save')));
      await until(
        tester,
        () => find.byKey(const Key('analysis-verdict-save')).evaluate().isEmpty,
      );
      expect(
        (await pumpOperation(
          tester,
          () => repo.listItems('alice', 41),
        ))!.first.departureChecked,
        isFalse,
      );
      expect(
        coordinator
            .overview(41, ChecklistStage.departure)!
            .results[81]!
            .effective,
        AnalysisVerdict.notSeen,
      );
      await tester.tap(find.byKey(const Key('analysis-result-81')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('analysis-verdict-restore')));
      await until(
        tester,
        () => find
            .byKey(const Key('analysis-verdict-restore'))
            .evaluate()
            .isEmpty,
      );
      expect(
        coordinator
            .overview(41, ChecklistStage.departure)!
            .results[81]!
            .effective,
        AnalysisVerdict.seen,
      );
      expect(
        (await pumpOperation(
          tester,
          () => repo.listItems('alice', 41),
        ))!.first.departureChecked,
        isFalse,
      );
    },
  );

  testWidgets('catalog change explains why a saved verdict needs reanalysis', (
    tester,
  ) async {
    gateway.response.complete(
      AnalysisResponse({
        AnalysisKind.toothbrush: const AnalysisFinding(
          AnalysisVerdict.seen,
          '칫솔 형태',
        ),
      }),
    );
    await pumpOperation(
      tester,
      () => coordinator.start(41, ChecklistStage.departure),
    );
    await pumpOperation(tester, () async {
      final db = await databaseFactoryFfi.openDatabase('${dir.path}/test.db');
      await db.update('ai_analyses', {'catalog_version': 'previous-catalog'});
      await coordinator.load(41, ChecklistStage.departure);
    });
    await show(tester);
    await tester.scrollUntilVisible(
      find.byKey(const Key('analysis-start-departure')),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('종류 기준이 바뀌어 재분석이 필요해요.'), findsOneWidget);
    expect(
      coordinator.overview(41, ChecklistStage.departure)!.results,
      isEmpty,
    );
  });
  testWidgets(
    'saved verdict remains readable while reanalysis disables only editing',
    (tester) async {
      gateway.response.complete(
        AnalysisResponse({
          AnalysisKind.toothbrush: const AnalysisFinding(
            AnalysisVerdict.seen,
            '칫솔 형태',
          ),
        }),
      );
      await pumpOperation(
        tester,
        () => coordinator.start(41, ChecklistStage.departure),
      );
      await show(tester);
      gateway.response = Completer<AnalysisResponse>();
      final running = coordinator.start(41, ChecklistStage.departure);
      await until(tester, () => coordinator.busy);
      await tester.scrollUntilVisible(
        find.byKey(const Key('analysis-result-81')),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      expect(
        tester
            .widget<TextButton>(find.byKey(const Key('analysis-result-81')))
            .onPressed,
        isNotNull,
      );
      await tester.tap(find.byKey(const Key('analysis-result-81')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('원래 AI 판정: 확인됨'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('analysis-verdict-save')),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('닫기'));
      await tester.pump(const Duration(milliseconds: 400));
      gateway.response.complete(
        AnalysisResponse({
          AnalysisKind.toothbrush: const AnalysisFinding(
            AnalysisVerdict.uncertain,
            '가려짐',
          ),
        }),
      );
      await until(tester, () => !coordinator.busy);
      expect(await running, isTrue);
    },
  );
  testWidgets(
    'kind selection stays accessible with large text and keyboard and saves only mapping',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetViewInsets();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      await show(tester);
      await tester.scrollUntilVisible(
        find.byKey(const Key('item-menu-81')),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(
        tester.element(find.byKey(const Key('item-menu-81'))),
        alignment: .5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('item-menu-81')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('사진 분석 종류'));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 160);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('kind-power_bank')),
        160,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.byKey(const Key('kind-power_bank')));
      await tester.tap(find.byKey(const Key('analysis-kind-save-81')));
      await until(
        tester,
        () => find.byKey(const Key('analysis-kind-save-81')).evaluate().isEmpty,
      );
      expect(
        (await pumpOperation(
          tester,
          () => repo.getAnalysis('alice', 41, ChecklistStage.departure),
        ))!.mappingFor(81).kind,
        AnalysisKind.powerBank,
      );
      expect(
        (await pumpOperation(
          tester,
          () => repo.listItems('alice', 41),
        ))!.first.departureChecked,
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
