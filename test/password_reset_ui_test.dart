import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/auth/auth_page.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/theme/app_theme.dart';

class ResetAuth implements AuthGateway {
  final requests = <String>[];
  Completer<void>? pending;
  Object? failure;
  final events = StreamController<AuthUser?>.broadcast(sync: true);
  AuthUser? current;
  @override
  Stream<AuthUser?> authStateChanges() async* {
    yield current;
    yield* events.stream;
  }

  void switchTo(String? id) {
    current = id == null ? null : AuthUser(id: id, email: '$id@example.test');
    events.add(current);
  }

  @override
  Future<void> signIn(String email, String password) async {}
  @override
  Future<void> register(String email, String password) async {}
  @override
  Future<void> signOut() async {}

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    requests.add(email);
    await pending?.future;
    if (failure != null) throw failure!;
  }
}

void main() {
  Future<void> start(
    WidgetTester tester,
    ResetAuth auth, {
    DateTime Function()? now,
    double scale = 1,
  }) async {
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await auth.events.close();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: AuthPage(auth: auth, now: now ?? DateTime.now),
      ),
    );
  }

  Future<void> tap(WidgetTester tester, String key) async {
    final finder = find.byKey(Key(key));
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester) => tap(tester, 'forgot-password');
  Future<void> send(
    WidgetTester tester, [
    String email = 'person@example.test',
  ]) async {
    await tester.enterText(find.byKey(const Key('reset-email')), email);
    await tap(tester, 'reset-submit');
  }

  FilledButton submit(WidgetTester tester) =>
      tester.widget(find.byKey(const Key('reset-submit')));

  testWidgets('login opens reset with email only and cancel preserves input', (
    tester,
  ) async {
    final auth = ResetAuth();
    await start(tester, auth);
    await tester.enterText(
      find.byKey(const Key('email')),
      'person@example.test',
    );
    await tester.enterText(find.byKey(const Key('password')), 'typed password');
    await tester.tap(find.byKey(const Key('forgot-password')));
    await tester.pumpAndSettle();
    expect(find.text('비밀번호 재설정'), findsOneWidget);
    expect(find.byKey(const Key('password')), findsNothing);
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('reset-email')))
          .controller!
          .text,
      'person@example.test',
    );
    await tester.tap(find.byKey(const Key('reset-back')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('password')))
          .controller!
          .text,
      'typed password',
    );
    expect(auth.requests, isEmpty);
  });

  testWidgets(
    'invalid addresses never submit and corrected trim is requested once',
    (tester) async {
      final auth = ResetAuth();
      await start(tester, auth);
      await open(tester);
      await send(tester, '');
      await send(tester, 'bad address');
      expect(auth.requests, isEmpty);
      expect(find.text('이메일 주소를 확인해주세요.'), findsOneWidget);
      await send(tester, '  Person@example.test  ');
      expect(auth.requests, ['Person@example.test']);
      expect(find.text('이메일을 확인해주세요'), findsOneWidget);
      expect(find.textContaining('가입된 계정 없음'), findsNothing);
    },
  );

  testWidgets(
    '60 seconds survives edits and navigation and never auto resends',
    (tester) async {
      var now = DateTime(2026, 11, 1);
      final auth = ResetAuth();
      await start(tester, auth, now: () => now);
      await open(tester);
      await send(tester);
      expect(submit(tester).onPressed, isNull);
      await tester.enterText(
        find.byKey(const Key('reset-email')),
        'other@example.test',
      );
      await tester.pump();
      expect(find.text('이메일을 확인해주세요'), findsNothing);
      await tap(tester, 'reset-back');
      await open(tester);
      expect(submit(tester).onPressed, isNull);
      now = now.add(const Duration(seconds: 59));
      await tester.pump(const Duration(seconds: 59));
      expect(submit(tester).onPressed, isNull);
      expect(auth.requests.length, 1);
      now = now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(submit(tester).onPressed, isNotNull);
      expect(auth.requests.length, 1);
      await tap(tester, 'reset-submit');
      expect(auth.requests, ['person@example.test', 'other@example.test']);
    },
  );

  testWidgets('resume recalculates remaining wait against deadline', (
    tester,
  ) async {
    var now = DateTime(2026, 11, 1);
    final auth = ResetAuth();
    await start(tester, auth, now: () => now);
    await open(tester);
    await send(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    now = now.add(const Duration(minutes: 2));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(submit(tester).onPressed, isNotNull);
    expect(auth.requests.length, 1);
  });

  for (final failure in <Object>[
    const AuthFailure('인터넷 연결을 확인하고 다시 시도해주세요.'),
    StateError('provider detail'),
  ]) {
    testWidgets(
      'failure preserves email and permits manual retry (${failure.runtimeType})',
      (tester) async {
        final auth = ResetAuth()..failure = failure;
        await start(tester, auth);
        await open(tester);
        await send(tester, ' retry@example.test ');
        expect(
          tester
              .widget<TextFormField>(find.byKey(const Key('reset-email')))
              .controller!
              .text,
          ' retry@example.test ',
        );
        expect(find.text('이메일을 확인해주세요'), findsNothing);
        expect(find.textContaining('provider detail'), findsNothing);
        expect(submit(tester).onPressed, isNotNull);
        auth.failure = null;
        await tap(tester, 'reset-submit');
        expect(auth.requests.length, 2);
        expect(find.text('이메일을 확인해주세요'), findsOneWidget);
      },
    );
  }

  testWidgets('rate limit applies 60 seconds without accepting the request', (
    tester,
  ) async {
    var now = DateTime(2026, 11, 1);
    final auth = ResetAuth()
      ..failure = const AuthFailure(
        '요청이 많아요. 잠시 후 다시 시도해주세요.',
        code: 'reset-rate-limited',
      );
    await start(tester, auth, now: () => now);
    await open(tester);
    await send(tester);
    expect(submit(tester).onPressed, isNull);
    expect(find.text('이메일을 확인해주세요'), findsNothing);
    await tap(tester, 'reset-back');
    await open(tester);
    expect(submit(tester).onPressed, isNull);
    now = now.add(const Duration(seconds: 60));
    await tester.pump(const Duration(seconds: 60));
    expect(submit(tester).onPressed, isNotNull);
    expect(auth.requests.length, 1);
  });

  for (final fails in [false, true]) {
    testWidgets(
      'late result cannot overwrite login or duplicate a reopened request ($fails)',
      (tester) async {
        final auth = ResetAuth()..pending = Completer<void>();
        await start(tester, auth);
        await tester.enterText(
          find.byKey(const Key('password')),
          'login input',
        );
        await open(tester);
        await send(tester);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(auth.requests.length, 1);
        expect(submit(tester).onPressed, isNull);
        await tap(tester, 'reset-back');
        await open(tester);
        expect(submit(tester).onPressed, isNull);
        await tap(tester, 'reset-back');
        if (fails) auth.failure = const AuthFailure('late reset error');
        auth.pending!.complete();
        await tester.pumpAndSettle();
        expect(find.text('late reset error'), findsNothing);
        expect(find.text('이메일을 확인해주세요'), findsNothing);
        expect(
          tester
              .widget<TextFormField>(find.byKey(const Key('password')))
              .controller!
              .text,
          'login input',
        );
        expect(auth.requests.length, 1);
      },
    );
  }

  testWidgets(
    'success return pre-fills requested email and clears only old password',
    (tester) async {
      final auth = ResetAuth();
      await start(tester, auth);
      await tester.enterText(find.byKey(const Key('password')), 'old input');
      await open(tester);
      await send(tester, ' new@example.test ');
      await tap(tester, 'reset-back');
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('email')))
            .controller!
            .text,
        'new@example.test',
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('password')))
            .controller!
            .text,
        isEmpty,
      );
    },
  );

  testWidgets('system back returns from reset to existing login', (
    tester,
  ) async {
    final auth = ResetAuth();
    await start(tester, auth);
    await open(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('reset-email')), findsNothing);
    expect(find.byKey(const Key('auth-submit')), findsOneWidget);
  });

  testWidgets(
    'coalesced null account null discards old reset state and late failure',
    (tester) async {
      sqfliteFfiInit();
      final repository = await SqliteTripRepository.open(
        factory: databaseFactoryFfiNoIsolate,
        databasePath: inMemoryDatabasePath,
      );
      final auth = ResetAuth()..pending = Completer<void>();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await auth.events.close();
        await repository.close();
      });
      await tester.pumpWidget(
        ChaenggyeotshotApp(auth: auth, repository: repository),
      );
      await tester.pumpAndSettle();
      await open(tester);
      await send(tester);
      auth.switchTo('other');
      auth.switchTo(null);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('reset-email')), findsNothing);
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('email')))
            .controller!
            .text,
        isEmpty,
      );
      auth.failure = const AuthFailure('old private error');
      auth.pending!.complete();
      await tester.pumpAndSettle();
      expect(find.text('old private error'), findsNothing);
    },
  );

  testWidgets('320px large text with keyboard keeps send and back reachable', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final auth = ResetAuth();
    await start(tester, auth, scale: 2);
    await open(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    addTearDown(tester.view.resetViewInsets);
    await send(tester);
    expect(find.text('이메일을 확인해주세요'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tap(tester, 'reset-back');
    expect(find.byKey(const Key('email')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
