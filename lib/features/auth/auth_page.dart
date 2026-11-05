import 'dart:async';

import 'package:flutter/material.dart';

import 'auth_gateway.dart';
import 'password_reset_form.dart';

class AuthPage extends StatefulWidget {
  const AuthPage({super.key, required this.auth, this.now = DateTime.now});
  final AuthGateway auth;
  final DateTime Function() now;
  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> with WidgetsBindingObserver {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _register = false;
  bool _busy = false;
  bool _showPassword = false;
  bool _showConfirmation = false;
  String? _error;
  final _resetForm = GlobalKey<FormState>();
  final _resetEmail = TextEditingController();
  bool _resetMode = false;
  bool _resetVisited = false;
  bool _resetBusy = false;
  bool _resetAccepted = false;
  String? _resetError;
  String? _acceptedEmail;
  int _resetViewGeneration = 0;
  DateTime? _resetAvailableAt;
  Timer? _resetTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  int get _remainingSeconds {
    final remaining =
        _resetAvailableAt?.difference(widget.now()).inMilliseconds ?? 0;
    return remaining <= 0 ? 0 : (remaining + 999) ~/ 1000;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) setState(() {});
  }

  void _showReset() {
    if (_busy) return;
    if (!_resetVisited) {
      _resetEmail.text = _email.text;
      _resetVisited = true;
    }
    setState(() {
      ++_resetViewGeneration;
      _resetMode = true;
      _showPassword = false;
      _showConfirmation = false;
      _resetAccepted = false;
      _resetError = null;
    });
  }

  void _returnToLogin() {
    if (_resetAccepted && _acceptedEmail != null) {
      _email.text = _acceptedEmail!;
      _password.clear();
    }
    setState(() {
      ++_resetViewGeneration;
      _resetMode = false;
      _resetAccepted = false;
      _resetError = null;
    });
  }

  void _startResetCooldown() {
    _resetAvailableAt = widget.now().add(const Duration(seconds: 60));
    _resetTimer?.cancel();
    _resetTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_remainingSeconds == 0) timer.cancel();
      if (mounted && _resetMode) setState(() {});
    });
  }

  Future<void> _sendReset() async {
    if (!_resetMode ||
        _resetBusy ||
        _busy ||
        _remainingSeconds > 0 ||
        !_resetForm.currentState!.validate()) {
      return;
    }
    final generation = _resetViewGeneration;
    final email = _resetEmail.text.trim();
    FocusScope.of(context).unfocus();
    setState(() {
      _resetBusy = true;
      _resetAccepted = false;
      _acceptedEmail = null;
      _resetError = null;
    });
    bool isCurrentView() =>
        mounted && _resetMode && generation == _resetViewGeneration;
    try {
      await widget.auth.sendPasswordResetEmail(email);
      if (!mounted) return;
      _startResetCooldown();
      if (isCurrentView()) {
        _resetAccepted = true;
        _acceptedEmail = email;
      }
    } on AuthFailure catch (failure) {
      if (!mounted) return;
      if (failure.code == 'reset-rate-limited') _startResetCooldown();
      if (isCurrentView()) _resetError = failure.message;
    } catch (_) {
      if (isCurrentView()) _resetError = '요청을 처리하지 못했어요. 잠시 후 다시 시도해주세요.';
    } finally {
      if (mounted) setState(() => _resetBusy = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _resetTimer?.cancel();
    _resetEmail.dispose();
    _email.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final email = _email.text.trim();
      if (_register) {
        await widget.auth.register(email, _password.text);
      } else {
        await widget.auth.signIn(email, _password.text);
      }
    } on AuthFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } catch (_) {
      if (mounted) setState(() => _error = '로그인하지 못했어요. 잠시 후 다시 시도해주세요.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_resetMode,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop && _resetMode) _returnToLogin();
    },
    child: Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: _resetMode
                    ? PasswordResetForm(
                        formKey: _resetForm,
                        email: _resetEmail,
                        busy: _resetBusy,
                        accepted: _resetAccepted,
                        remainingSeconds: _remainingSeconds,
                        error: _resetError,
                        onSubmit: _sendReset,
                        onBack: _returnToLogin,
                        onEmailChanged: (_) => setState(() {
                          _resetAccepted = false;
                          _acceptedEmail = null;
                          _resetError = null;
                        }),
                      )
                    : Form(
                        key: _form,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Icon(
                              Icons.luggage_outlined,
                              size: 64,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              '챙겼샷',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.headlineLarge,
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              '여행의 시작, 준비물부터 차근차근',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 32),
                            Text(
                              _register ? '회원가입' : '로그인',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 20),
                            TextFormField(
                              key: const Key('email'),
                              controller: _email,
                              enabled: !_busy,
                              decoration: const InputDecoration(
                                labelText: '이메일',
                              ),
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.email],
                              autocorrect: false,
                              validator: (value) =>
                                  RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                      .hasMatch(value!.trim())
                                  ? null
                                  : '이메일 주소를 확인해주세요.',
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              key: const Key('password'),
                              controller: _password,
                              enabled: !_busy,
                              obscureText: !_showPassword,
                              decoration: InputDecoration(
                                labelText: '비밀번호',
                                helperText: _register
                                    ? '보안 기준에 맞지 않으면 가입 시 안내해요.'
                                    : null,
                                helperMaxLines: 3,
                                suffixIcon: IconButton(
                                  tooltip: _showPassword
                                      ? '비밀번호 숨기기'
                                      : '비밀번호 보기',
                                  onPressed: _busy
                                      ? null
                                      : () => setState(
                                          () => _showPassword = !_showPassword,
                                        ),
                                  icon: Icon(
                                    _showPassword
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                  ),
                                ),
                              ),
                              autofillHints: [
                                _register
                                    ? AutofillHints.newPassword
                                    : AutofillHints.password,
                              ],
                              textInputAction: _register
                                  ? TextInputAction.next
                                  : TextInputAction.done,
                              onFieldSubmitted: (_) {
                                if (!_register) _submit();
                              },
                              validator: (value) =>
                                  value!.isEmpty ? '비밀번호를 입력해주세요.' : null,
                            ),
                            if (_register) ...[
                              const SizedBox(height: 16),
                              TextFormField(
                                key: const Key('confirm-password'),
                                controller: _confirmation,
                                enabled: !_busy,
                                obscureText: !_showConfirmation,
                                decoration: InputDecoration(
                                  labelText: '비밀번호 확인',
                                  suffixIcon: IconButton(
                                    tooltip: _showConfirmation
                                        ? '비밀번호 확인 숨기기'
                                        : '비밀번호 확인 보기',
                                    onPressed: _busy
                                        ? null
                                        : () => setState(
                                            () => _showConfirmation =
                                                !_showConfirmation,
                                          ),
                                    icon: Icon(
                                      _showConfirmation
                                          ? Icons.visibility_off_outlined
                                          : Icons.visibility_outlined,
                                    ),
                                  ),
                                ),
                                textInputAction: TextInputAction.done,
                                onFieldSubmitted: (_) => _submit(),
                                validator: (value) => value == _password.text
                                    ? null
                                    : '비밀번호가 일치하지 않아요.',
                              ),
                            ],
                            if (_error != null) ...[
                              const SizedBox(height: 16),
                              Text(
                                _error!,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                                semanticsLabel: _error,
                              ),
                            ],
                            const SizedBox(height: 24),
                            FilledButton(
                              key: const Key('auth-submit'),
                              onPressed: _busy ? null : _submit,
                              child: Text(
                                _busy
                                    ? '처리 중…'
                                    : _register
                                    ? '가입하기'
                                    : '로그인',
                              ),
                            ),
                            if (!_register)
                              TextButton(
                                key: const Key('forgot-password'),
                                onPressed: _busy ? null : _showReset,
                                child: const Text('비밀번호를 잊으셨나요?'),
                              ),
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => setState(() {
                                      _register = !_register;
                                      _showPassword = false;
                                      _showConfirmation = false;
                                      _error = null;
                                      _confirmation.clear();
                                      _form.currentState!.reset();
                                    }),
                              child: Text(_register ? '로그인으로 돌아가기' : '회원가입'),
                            ),
                          ],
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
