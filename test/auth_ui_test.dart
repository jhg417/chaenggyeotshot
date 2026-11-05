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
    await tester.tap(find.text('여행 만들기'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('trip-name')), ' 제주 여행 ');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('제주 여행'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'password visibility can be changed without losing input or signing in',
    (tester) async {
      await start(tester);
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
        await tester.tap(find.text('저장'));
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
      expect(find.text('나의 여행'), findsOneWidget);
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
    expect(find.text('나의 여행'), findsNothing);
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
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(find.text('수량은 1 이상의 정수로 입력해주세요.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('item-quantity')), '2');
    await tester.enterText(find.byKey(const Key('item-memo')), ' 숙소용\nC타입 ');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(find.text('충전기'), findsOneWidget);
    expect(find.text('2개'), findsOneWidget);
    expect(find.text('숙소용\nC타입'), findsOneWidget);
    final trips = await repository.listTrips('alice');
    expect(trips.single.itemCount, 1);
    final items = await repository.listItems('alice', trips.single.id);
    expect(items.single.quantity, 2);
  });

  testWidgets('cancel and empty names create no records', (tester) async {
    await start(tester, loggedIn: true);
    await tester.tap(find.text('여행 만들기'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('trip-name')), '   ');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(find.text('여행 이름을 입력해주세요.'), findsOneWidget);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(await repository.listTrips('alice'), isEmpty);
  });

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
    await tester.tap(find.text('저장'));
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
    expect(find.text('나의 여행'), findsOneWidget);
    await tester.tap(find.byTooltip('로그아웃'));
    await tester.pumpAndSettle();
    expect(find.text('로그인'), findsWidgets);
    expect(find.text('제주 여행'), findsNothing);
    expect((await repository.listTrips('alice')).length, 1);
    expect(await repository.listTrips('bob'), isEmpty);
  });
}
