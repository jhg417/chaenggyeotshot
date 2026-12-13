import 'dart:async';

import 'package:flutter/material.dart';

import 'auth_layout.dart';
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
  final _confirmationFocus = FocusNode();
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
    _confirmationFocus.dispose();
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

  void _toggleRegister() {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    _form.currentState!.reset();
    setState(() {
      _register = !_register;
      _showPassword = _showConfirmation = false;
      _error = null;
      _confirmation.clear();
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_resetMode && !_register,
    onPopInvokedWithResult: (didPop, result) {
      if (didPop) return;
      if (_resetMode) {
        _returnToLogin();
      } else if (_register) {
        _toggleRegister();
      }
    },
    child: AuthLayout(
      busy: _busy,
      onBack: _resetMode
          ? _returnToLogin
          : _register
          ? _toggleRegister
          : null,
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
          : _credentials(context),
    ),
  );

  Widget _credentials(BuildContext context) => Form(
    key: _form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_register)
          const AuthHeading('새로운 여정을 시작해요.', '첫 여행을 준비해 보세요.')
        else
          const AuthHeading('다시 만나서 반가워요.', '여행 준비를 이어가 보세요.'),
        const SizedBox(height: 22),
        TextFormField(
          key: const Key('email'),
          controller: _email,
          enabled: !_busy,
          decoration: const InputDecoration(
            labelText: '이메일',
            prefixIcon: Icon(Icons.mail_outline_rounded, size: 21),
          ),
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.email],
          autocorrect: false,
          validator: (value) =>
              RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value!.trim())
              ? null
              : '이메일 주소를 확인해주세요.',
        ),
        const SizedBox(height: 14),
        _passwordField(confirmation: false),
        if (_register) ...[
          const SizedBox(height: 14),
          _passwordField(confirmation: true),
          const SizedBox(height: 22),
        ] else
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              key: const Key('forgot-password'),
              onPressed: _busy ? null : _showReset,
              child: const Text(
                '비밀번호를 잊으셨나요?',
                style: TextStyle(color: authMuted),
              ),
            ),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ),
        FilledButton(
          key: const Key('auth-submit'),
          onPressed: _busy ? null : _submit,
          child: Semantics(
            liveRegion: true,
            child: Text(
              _busy
                  ? '처리 중…'
                  : _register
                  ? '가입하기'
                  : '로그인',
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              _register ? '이미 계정이 있으신가요?' : '처음이신가요?',
              style: const TextStyle(color: authMuted),
            ),
            TextButton(
              onPressed: _busy ? null : _toggleRegister,
              child: Text(_register ? '로그인' : '회원가입'),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _passwordField({required bool confirmation}) {
    final visible = confirmation ? _showConfirmation : _showPassword;
    final label = confirmation ? '비밀번호 확인' : '비밀번호';
    final next = _register && !confirmation;
    return TextFormField(
      key: Key(confirmation ? 'confirm-password' : 'password'),
      controller: confirmation ? _confirmation : _password,
      focusNode: confirmation ? _confirmationFocus : null,
      enabled: !_busy,
      obscureText: !visible,
      decoration: InputDecoration(
        labelText: label,
        helperText: next ? '보안 기준에 맞지 않으면 가입 시 안내해요.' : null,
        helperMaxLines: 3,
        prefixIcon: const Icon(Icons.lock_outline_rounded, size: 21),
        suffixIcon: IconButton(
          tooltip: '$label ${visible ? '숨기기' : '보기'}',
          onPressed: _busy
              ? null
              : () => setState(() {
                  if (confirmation) {
                    _showConfirmation = !visible;
                  } else {
                    _showPassword = !visible;
                  }
                }),
          icon: AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 140),
            child: Icon(
              visible
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              size: 21,
              key: ValueKey(visible),
            ),
          ),
        ),
      ),
      autofillHints: [
        _register ? AutofillHints.newPassword : AutofillHints.password,
      ],
      textInputAction: next ? TextInputAction.next : TextInputAction.done,
      // Keep the IME's next action on the fields, skipping the visibility control.
      onEditingComplete: next ? _confirmationFocus.requestFocus : null,
      onFieldSubmitted: (_) {
        if (!next) _submit();
      },
      validator: (value) {
        if (confirmation) {
          return value == _password.text ? null : '비밀번호가 일치하지 않아요.';
        }
        return value!.isEmpty ? '비밀번호를 입력해주세요.' : null;
      },
    );
  }
}
