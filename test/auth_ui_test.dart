import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:chaenggyeotshot/app.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';

import 'support/delegating_repository.dart';

class FakeAuth implements AuthGateway {
  @override
  Future<void> sendPasswordResetEmail(String email) async {}

  AuthUser? current;
  final events = StreamController<AuthUser?>.broadcast();
  Completer<void>? pending;
  String? failure;
  int submissions = 0;
  @override
  Stream<AuthUser?> authStateChanges() async* {
    yield current;
    yield* events.stream;
  }

  void switchTo(String? uid) {
    current = uid == null ? null : AuthUser(id: uid, email: '$uid@example.com');
    events.add(current);
  }

  @override
  Future<void> signIn(String email, String password) async {
    submissions++;
    await pending?.future;
    if (failure != null) throw AuthFailure(failure!);
    switchTo(email.split('@').first);
  }

  @override
  Future<void> register(String email, String password) =>
      signIn(email, password);
  @override
  Future<void> signOut() async => switchTo(null);
}

class FailingWriteRepository extends DelegatingRepository {
  FailingWriteRepository(super.inner);
  @override
  Future<List<Trip>> listTrips(String ownerId) => inner.listTrips(ownerId);
  @override
  Future<Trip> createTrip(String ownerId, String name) =>
      inner.createTrip(ownerId, name);
  @override
  Future<List<PackingItem>> listItems(String ownerId, int tripId) =>
      inner.listItems(ownerId, tripId);
  @override
  Future<PackingItem> addItem(
    String ownerId,
    int tripId,
    String name,
    int quantity,
    String memo,
  ) async {
    throw StateError('disk unavailable');
  }
}

class DelayedWriteRepository extends FailingWriteRepository {
  DelayedWriteRepository(super.inner, {required this.fail});
  final bool fail;
  final pending = Completer<void>();

  @override
  Future<PackingItem> addItem(
    String ownerId,
    int tripId,
    String name,
    int quantity,
    String memo,
  ) async {
    await pending.future;
    if (fail) throw StateError('disk unavailable');
    return inner.addItem(ownerId, tripId, name, quantity, memo);
  }
}

class _DelayedTripList extends DelegatingRepository {
  _DelayedTripList(super.inner);
  final result = Completer<List<Trip>>();
  bool first = true;

  @override
  Future<List<Trip>> listTrips(String ownerId) {
    if (!first) return inner.listTrips(ownerId);
    first = false;
    return result.future;
  }
}

class _RetryTripList extends DelegatingRepository {
  _RetryTripList(super.inner);
  final second = Completer<List<Trip>>();
  int reads = 0;

  @override
  Future<List<Trip>> listTrips(String ownerId) async {
    reads++;
    if (reads == 1) throw StateError('internal read failure');
    if (reads == 2) return second.future;
    return inner.listTrips(ownerId);
  }
}

class _DelayedTripCreate extends DelegatingRepository {
  _DelayedTripCreate(super.inner);
  final firstSave = Completer<void>();
  int saves = 0;

  @override
  Future<Trip> createTrip(String ownerId, String name) async {
    if (++saves == 1) await firstSave.future;
    return inner.createTrip(ownerId, name);
  }
}

void main() {
  late FakeAuth auth;
  late SqliteTripRepository repository;
  setUpAll(sqfliteFfiInit);
  setUp(() async {
    auth = FakeAuth();
    repository = await SqliteTripRepository.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
  });
  tearDown(() async {
    await auth.events.close();
    await repository.close();
  });

  Future<void> start(
    WidgetTester tester, {
    TripRepository? storage,
    bool loggedIn = false,
  }) async {
    if (loggedIn) {
      auth.current = const AuthUser(id: 'alice', email: 'alice@example.com');
    }
    await tester.pumpWidget(
      ChaenggyeotshotApp(auth: auth, repository: storage ?? repository),
    );
    await tester.pumpAndSettle();
  }

  Future<void> createTrip(WidgetTester tester) async {
    await tester.tap(find.text('첫 여행 만들기'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('trip-name')), ' 제주 여행 ');
    await tester.pump();
    final plannedSave = find.byKey(const Key('trip-create-save'));
    await tester.tap(
      plannedSave.evaluate().isEmpty ? find.text('저장') : plannedSave,
    );
    await tester.pumpAndSettle();
    final trip = (await repository.listTrips('alice')).single;
    expect(trip.itemCount, 0);
    expect(find.byKey(const Key('travel-dashboard')), findsOneWidget);
    expect(find.text('제주 여행'), findsOneWidget);
    expect(find.byKey(const Key('add-item')), findsNothing);
    await tester.tap(find.byKey(Key('trip-card-${trip.id}')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('add-item')), findsOneWidget);
  }

  testWidgets(
    'password visibility can be changed without losing input or signing in',
    (tester) async {
      await start(tester);
      expect(find.text('떠나는 순간부터, 돌아오는 순간까지.'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('email')),
        'alice@example.com',
      );
      await tester.enterText(
        find.byKey(const Key('password')),
        'private-input',
      );
      await tester.tap(find.byTooltip('비밀번호 보기'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('password')))
            .controller!
            .text,
        'private-input',
      );
      expect(
        tester
            .widget<EditableText>(
              find.descendant(
                of: find.byKey(const Key('password')),
                matching: find.byType(EditableText),
              ),
            )
            .obscureText,
        isFalse,
      );
      await tester.tap(find.byTooltip('비밀번호 숨기기'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EditableText>(
              find.descendant(
                of: find.byKey(const Key('password')),
                matching: find.byType(EditableText),
              ),
            )
            .obscureText,
        isTrue,
      );
      expect(auth.submissions, 0);
      await tester.tap(find.text('회원가입').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('confirm-password')),
        'private-input',
      );
      await tester.tap(find.byTooltip('비밀번호 확인 보기'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EditableText>(
              find.descendant(
                of: find.byKey(const Key('confirm-password')),
                matching: find.byType(EditableText),
              ),
            )
            .obscureText,
        isFalse,
      );
      expect(auth.submissions, 0);
    },
  );

  testWidgets('registration keyboard next keeps focus in the password fields', (
    tester,
  ) async {
    await start(tester);
    await tester.tap(find.text('회원가입'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('password')), 'sample');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    final confirm = find.byKey(const Key('confirm-password'));
    final editor = find.descendant(
      of: confirm,
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(editor).focusNode.hasFocus, isTrue);
    await tester.enterText(confirm, 'different');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('비밀번호가 일치하지 않아요.'), findsOneWidget);
    expect(auth.submissions, 0);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(confirm, findsNothing);
    expect(find.byKey(const Key('forgot-password')), findsOneWidget);
  });

  for (final fail in [false, true]) {
    testWidgets(
      'system back cannot dismiss a pending item save (failure: $fail)',
      (tester) async {
        final delayed = DelayedWriteRepository(repository, fail: fail);
        await start(tester, storage: delayed, loggedIn: true);
        await createTrip(tester);
        await tester.tap(find.byKey(const Key('add-item')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(const Key('item-name')), '수건');
        await tester.pump();
        await tester.tap(find.byKey(const Key('packing-item-save')));
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        final formWasKept = find
            .byKey(const Key('item-name'))
            .evaluate()
            .isNotEmpty;
        delayed.pending.complete();
        await tester.pumpAndSettle();
        expect(
          formWasKept,
          isTrue,
          reason: 'Android system back must respect the saving dialog PopScope',
        );
        final trip = (await repository.listTrips('alice')).single;
        if (fail) {
          expect(find.byKey(const Key('item-name')), findsOneWidget);
          expect(
            find.text(
              const StorageFailure(StorageFailureCause.resultUnknown).message,
            ),
            findsOneWidget,
          );
          expect(await repository.listItems('alice', trip.id), isEmpty);
        } else {
          expect(find.byKey(const Key('item-name')), findsNothing);
          expect(find.text('수건'), findsOneWidget);
          expect(find.text('1개'), findsOneWidget);
          expect(
            (await repository.listItems('alice', trip.id)).single.name,
            '수건',
          );
        }
      },
    );
  }

  testWidgets(
    'registration validates confirmation and signs into the new account',
    (tester) async {
      await start(tester);
      expect(find.text('로그인'), findsWidgets);
      await tester.tap(find.text('회원가입'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('email')),
        ' alice@example.com ',
      );
      await tester.enterText(find.byKey(const Key('password')), 'secret123');
      await tester.enterText(
        find.byKey(const Key('confirm-password')),
        'different',
      );
      await tester.tap(find.byKey(const Key('auth-submit')));
      await tester.pumpAndSettle();
      expect(find.text('비밀번호가 일치하지 않아요.'), findsOneWidget);
      expect(auth.submissions, 0);
      await tester.enterText(
        find.byKey(const Key('confirm-password')),
        'secret123',
      );
      await tester.tap(find.byKey(const Key('auth-submit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('travel-dashboard')), findsOneWidget);
      expect(auth.submissions, 1);
    },
  );

  testWidgets('login pending blocks duplicates and failure preserves input', (
    tester,
  ) async {
    await start(tester);
    await tester.enterText(find.byKey(const Key('email')), 'alice@example.com');
    await tester.enterText(find.byKey(const Key('password')), 'secret123');
    auth.pending = Completer<void>();
    auth.failure = '이메일 또는 비밀번호를 확인해주세요.';
    await tester.tap(find.byKey(const Key('auth-submit')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('auth-submit')));
    expect(auth.submissions, 1);
    auth.pending!.complete();
    await tester.pumpAndSettle();
    expect(find.text(auth.failure!), findsOneWidget);
    expect(find.text('alice@example.com'), findsOneWidget);
    expect(find.byKey(const Key('travel-dashboard')), findsNothing);
  });

  testWidgets('travel and item registration validates and saves to SQLite', (
    tester,
  ) async {
    await start(tester, loggedIn: true);
    await createTrip(tester);
    await tester.tap(find.byKey(const Key('add-item')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('item-name')), ' 충전기 ');
    await tester.enterText(find.byKey(const Key('item-quantity')), '0');
    await tester.pumpAndSettle();
    expect(find.text('수량은 1 이상의 정수로 입력해주세요.'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('packing-item-save')))
          .onPressed,
      isNull,
    );
    await tester.enterText(find.byKey(const Key('item-quantity')), '2');
    await tester.enterText(find.byKey(const Key('item-memo')), ' 숙소용\nC타입 ');
    await tester.pump();
    await tester.tap(find.byKey(const Key('packing-item-save')));
    await tester.pumpAndSettle();
    expect(find.text('충전기'), findsOneWidget);
    expect(find.text('2개'), findsOneWidget);
    final trips = await repository.listTrips('alice');
    expect(trips.single.itemCount, 1);
    final items = await repository.listItems('alice', trips.single.id);
    expect(items.single.quantity, 2);
    expect(items.single.memo, '숙소용\nC타입');
  });

  for (final fail in [false, true]) {
    testWidgets(
      'first journey waits for a confirmed empty list (read failure: $fail)',
      (tester) async {
        final delayed = _DelayedTripList(repository);
        auth.current = const AuthUser(id: 'alice', email: 'alice@example.com');
        await tester.pumpWidget(
          ChaenggyeotshotApp(auth: auth, repository: delayed),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(find.text('First journey.'), findsNothing);
        expect(find.byKey(const Key('create-trip')), findsNothing);
        if (fail) {
          delayed.result.completeError(StateError('read failed'));
          await tester.pumpAndSettle();
          expect(find.text('First journey.'), findsNothing);
          await tester.tap(find.text('다시 불러오기'));
          await tester.pumpAndSettle();
          expect(find.text('First journey.'), findsOneWidget);
          expect(find.text('첫 여행 만들기'), findsOneWidget);
        } else {
          final existing = await repository.createTrip('alice', '기존 여행');
          delayed.result.complete([existing]);
          await tester.pumpAndSettle();
          expect(find.text('First journey.'), findsNothing);
          expect(find.text('기존 여행'), findsOneWidget);
        }
      },
    );
  }

  testWidgets(
    'retry is single flight, repeated failure never shows onboarding and recovery reloads SQLite',
    (tester) async {
      await repository.createTrip('alice', '저장된 여행');
      final storage = _RetryTripList(repository);
      await start(tester, loggedIn: true, storage: storage);
      expect(find.text('여행을 불러오지 못했어요.'), findsOneWidget);
      expect(find.text('여행 정보를 다시 불러와 주세요.'), findsOneWidget);
      expect(find.textContaining('internal'), findsNothing);
      expect(find.text('First journey.'), findsNothing);
      final retry = find.text('다시 불러오기');
      await tester.tap(retry);
      await tester.tap(retry);
      await tester.pump();
      expect(storage.reads, 2);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(retry, findsNothing);
      expect(find.text('First journey.'), findsNothing);
      const failure = StorageFailure(StorageFailureCause.noSpace);
      storage.second.completeError(failure);
      await tester.pumpAndSettle();
      final description = find.byWidgetPredicate(
        (widget) => widget is Text && widget.semanticsLabel == failure.message,
      );
      expect(description, findsOneWidget);
      expect(
        tester.widget<Text>(description).data!.replaceAll('\n', ' '),
        failure.message,
      );
      expect(find.text('First journey.'), findsNothing);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(storage.reads, 3);
      expect(find.text('저장된 여행'), findsOneWidget);
      expect(find.text('First journey.'), findsNothing);
      expect(retry, findsNothing);
    },
  );

  testWidgets(
    'first journey is scrollable at 320dp and 160% without creating data',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await start(tester, loggedIn: true);
      expect(
        find.byKey(const Key('account-menu')).hitTestable(),
        findsOneWidget,
      );
      final last = find.text('한 번 더 확인해요.');
      await tester.ensureVisible(last);
      await tester.pumpAndSettle();
      expect(
        tester.getBottomLeft(last).dy,
        lessThan(tester.getTopLeft(find.byKey(const Key('travel-home'))).dy),
      );
      final create = find.text('첫 여행 만들기');
      await tester.ensureVisible(create);
      await tester.pumpAndSettle();
      expect(create.hitTestable(), findsOneWidget);
      expect(await repository.listTrips('alice'), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('cancel and empty names create no records', (tester) async {
    await start(tester, loggedIn: true);
    await tester.tap(find.text('첫 여행 만들기'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('trip-name')), '   ');
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('trip-create-save')))
          .onPressed,
      isNull,
    );
    expect(find.text('여행 이름을 입력해주세요.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('trip-create-close')));
    await tester.pumpAndSettle();
    expect(await repository.listTrips('alice'), isEmpty);
    expect(find.text('First journey.'), findsOneWidget);
    expect(find.byKey(const Key('travel-dashboard')), findsOneWidget);
  });

  testWidgets(
    'first trip opens its summary and Korean back from the cover returns to it',
    (tester) async {
      tester.platformDispatcher.localesTestValue = const [Locale('ko', 'KR')];
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      await start(tester, loggedIn: true);
      await createTrip(tester);
      expect(find.byKey(const Key('travel-dashboard')), findsNothing);
      expect(
        Localizations.localeOf(tester.element(find.text('제주 여행'))).languageCode,
        'ko',
      );
      await tester.tap(find.byTooltip('뒤로'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('travel-dashboard')), findsOneWidget);
      expect(find.text('제주 여행'), findsOneWidget);
      expect(await repository.listTrips('alice'), hasLength(1));
    },
  );

  testWidgets(
    'trip creation failure keeps the input and opens only after retry succeeds',
    (tester) async {
      final delayed = _DelayedTripCreate(repository);
      await start(tester, storage: delayed, loggedIn: true);
      await tester.tap(find.text('첫 여행 만들기'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('trip-name')), '당일 여행');
      await tester.tap(find.text('저장'));
      await tester.pump();
      delayed.firstSave.completeError(
        const RegistrationException('저장에 실패했어요.'),
      );
      await tester.pumpAndSettle();
      expect(find.text('당일 여행'), findsOneWidget);
      expect(find.text('저장에 실패했어요.'), findsOneWidget);
      expect(find.byKey(const Key('add-item')), findsNothing);
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('add-item')), findsNothing);
      expect(find.byKey(const Key('travel-dashboard')), findsOneWidget);
      expect(find.text('당일 여행'), findsOneWidget);
      expect(await repository.listTrips('alice'), hasLength(1));
    },
  );

  testWidgets(
    'a late create cannot open a trip in a new session of the same account',
    (tester) async {
      final delayed = _DelayedTripCreate(repository);
      await start(tester, storage: delayed, loggedIn: true);
      await tester.tap(find.text('첫 여행 만들기'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('trip-name')), '첫 세션');
      await tester.tap(find.text('저장'));
      await tester.pump();
      auth.switchTo('bob');
      auth.switchTo('alice');
      await tester.pumpAndSettle();
      delayed.firstSave.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('travel-dashboard')), findsOneWidget);
      expect(find.byKey(const Key('add-item')), findsNothing);
      expect(await repository.listTrips('bob'), isEmpty);
    },
  );

  testWidgets('failed item save keeps dialog and input for retry', (
    tester,
  ) async {
    await start(
      tester,
      storage: FailingWriteRepository(repository),
      loggedIn: true,
    );
    await createTrip(tester);
    await tester.tap(find.byKey(const Key('add-item')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('item-name')), '여권');
    await tester.pump();
    await tester.tap(find.byKey(const Key('packing-item-save')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        const StorageFailure(StorageFailureCause.resultUnknown).message,
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('item-name')), findsOneWidget);
    expect(find.text('여권'), findsOneWidget);
    final trip = (await repository.listTrips('alice')).single;
    expect(await repository.listItems('alice', trip.id), isEmpty);
  });

  testWidgets('account change removes an open private form and detail route', (
    tester,
  ) async {
    await start(tester, loggedIn: true);
    await createTrip(tester);
    await tester.tap(find.byKey(const Key('add-item')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('item-name')), '개인 메모');
    auth.switchTo('bob');
    await tester.pumpAndSettle();
    expect(find.text('제주 여행'), findsNothing);
    expect(find.text('개인 메모'), findsNothing);
    expect(find.byKey(const Key('travel-dashboard')), findsOneWidget);
    await tester.tap(find.byKey(const Key('account-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('로그아웃'));
    await tester.pumpAndSettle();
    expect(find.text('로그인'), findsWidgets);
    expect(find.text('제주 여행'), findsNothing);
    expect((await repository.listTrips('alice')).length, 1);
    expect(await repository.listTrips('bob'), isEmpty);
  });
}
