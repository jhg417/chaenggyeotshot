import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:chaenggyeotshot/features/auth/auth_gateway.dart';
import 'package:chaenggyeotshot/features/auth/firebase_auth_gateway.dart';

class _SdkAuth extends Fake implements FirebaseAuth {
  final actions = <String>[];
  String? failure;
  bool failLanguage = false;

  @override
  Future<void> setLanguageCode(String? languageCode) async {
    actions.add('language:$languageCode');
    if (failLanguage) throw FirebaseAuthException(code: 'internal-error');
  }

  @override
  Future<void> sendPasswordResetEmail({
    required String email,
    ActionCodeSettings? actionCodeSettings,
  }) async {
    expect(actionCodeSettings, isNull);
    actions.add('reset:$email');
    if (failure != null) {
      throw FirebaseAuthException(code: failure!, message: 'provider detail');
    }
  }

  @override
  Future<UserCredential> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async => throw FirebaseAuthException(code: 'wrong-password');
}

void main() {
  test(
    'reset sends one trimmed address in Korean with default web action',
    () async {
      final sdk = _SdkAuth();
      final gateway = FirebaseAuthGateway(sdk);
      await gateway.sendPasswordResetEmail('  Person@example.test  ');
      expect(sdk.actions, ['language:ko', 'reset:Person@example.test']);
    },
  );

  for (final code in ['user-not-found', 'user-disabled']) {
    test('reset keeps account status undisclosed for $code', () async {
      final sdk = _SdkAuth()..failure = code;
      await FirebaseAuthGateway(sdk)
          .sendPasswordResetEmail('person@example.test');
      expect(sdk.actions.length, 2);
    });
  }

  for (final scenario in <(String, String, String?)>[
    ('invalid-email', '이메일 주소를 확인해주세요.', null),
    ('network-request-failed', '인터넷 연결을 확인하고 다시 시도해주세요.', null),
    ('too-many-requests', '요청이 많아요. 잠시 후 다시 시도해주세요.', 'reset-rate-limited'),
    ('operation-not-allowed', '재설정 연결을 준비 중이에요. 잠시 후 다시 시도해주세요.', null),
    ('invalid-api-key', '재설정 연결을 준비 중이에요. 잠시 후 다시 시도해주세요.', null),
    ('internal-error', '요청을 처리하지 못했어요. 잠시 후 다시 시도해주세요.', null),
  ]) {
    test(
      'reset maps ${scenario.$1} without exposing provider details',
      () async {
        final sdk = _SdkAuth()..failure = scenario.$1;
        await expectLater(
          FirebaseAuthGateway(sdk)
              .sendPasswordResetEmail('person@example.test'),
          throwsA(
            isA<AuthFailure>()
                .having((e) => e.message, 'safe message', scenario.$2)
                .having((e) => e.code, 'domain code', scenario.$3),
          ),
        );
        expect(sdk.actions.length, 2);
      },
    );
  }

  test(
    'language failure does not send a second or unlocalized request',
    () async {
      final sdk = _SdkAuth()..failLanguage = true;
      await expectLater(
        FirebaseAuthGateway(sdk).sendPasswordResetEmail('person@example.test'),
        throwsA(isA<AuthFailure>()),
      );
      expect(sdk.actions, ['language:ko']);
    },
  );

  test('existing sign-in error mapping is preserved', () async {
    await expectLater(
      FirebaseAuthGateway(_SdkAuth()).signIn('person@example.test', 'wrong'),
      throwsA(
        isA<AuthFailure>().having(
          (e) => e.message,
          'login message',
          '이메일 또는 비밀번호를 확인해주세요.',
        ),
      ),
    );
    expect(const AuthFailure('existing call').code, isNull);
  });
}
