import 'package:firebase_auth/firebase_auth.dart';

import 'auth_gateway.dart';

class FirebaseAuthGateway implements AuthGateway {
  FirebaseAuthGateway(this._auth);
  final FirebaseAuth _auth;

  @override
  Stream<AuthUser?> authStateChanges() => _auth.authStateChanges().map(
    (user) =>
        user == null ? null : AuthUser(id: user.uid, email: user.email ?? ''),
  );

  Future<void> _request(Future<void> Function() action) async {
    try {
      await action();
    } on FirebaseAuthException catch (error) {
      throw AuthFailure(authErrorMessage(error.code));
    }
  }

  @override
  Future<void> signIn(String email, String password) => _request(() async {
    await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
  });

  @override
  Future<void> register(String email, String password) => _request(() async {
    await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
  });

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    try {
      await _auth.setLanguageCode('ko');
      await _auth.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (error) {
      if (error.code == 'user-not-found' || error.code == 'user-disabled') {
        return;
      }
      throw AuthFailure(switch (error.code) {
        'invalid-email' => '이메일 주소를 확인해주세요.',
        'network-request-failed' => '인터넷 연결을 확인하고 다시 시도해주세요.',
        'too-many-requests' => '요청이 많아요. 잠시 후 다시 시도해주세요.',
        'operation-not-allowed' ||
        'invalid-api-key' ||
        'app-not-authorized' => '재설정 연결을 준비 중이에요. 잠시 후 다시 시도해주세요.',
        _ => '요청을 처리하지 못했어요. 잠시 후 다시 시도해주세요.',
      }, code: error.code == 'too-many-requests' ? 'reset-rate-limited' : null);
    }
  }

  @override
  Future<void> signOut() => _request(_auth.signOut);
}

String authErrorMessage(String code) => switch (code) {
  'invalid-email' => '이메일 주소를 확인해주세요.',
  'email-already-in-use' => '이미 가입된 이메일이에요. 로그인해주세요.',
  'weak-password' => '비밀번호가 보안 기준에 맞지 않아요. 더 긴 비밀번호를 사용해주세요.',
  'invalid-credential' ||
  'wrong-password' ||
  'user-not-found' ||
  'invalid-login-credentials' => '이메일 또는 비밀번호를 확인해주세요.',
  'network-request-failed' => '인터넷 연결을 확인하고 다시 시도해주세요.',
  'too-many-requests' => '요청이 많아요. 잠시 후 다시 시도해주세요.',
  'user-disabled' => '사용할 수 없는 계정이에요. 관리자에게 문의해주세요.',
  'operation-not-allowed' ||
  'invalid-api-key' ||
  'app-not-authorized' => '로그인 연결을 준비 중이에요. 잠시 후 다시 시도해주세요.',
  _ => '요청을 처리하지 못했어요. 잠시 후 다시 시도해주세요.',
};
