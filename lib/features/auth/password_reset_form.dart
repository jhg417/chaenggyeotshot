import 'package:flutter/material.dart';

class PasswordResetForm extends StatelessWidget {
  const PasswordResetForm({
    super.key,
    required this.formKey,
    required this.email,
    required this.busy,
    required this.accepted,
    required this.remainingSeconds,
    required this.error,
    required this.onSubmit,
    required this.onBack,
    required this.onEmailChanged,
  });

  final GlobalKey<FormState> formKey;
  final TextEditingController email;
  final bool busy, accepted;
  final int remainingSeconds;
  final String? error;
  final VoidCallback onSubmit, onBack;
  final ValueChanged<String> onEmailChanged;

  @override
  Widget build(BuildContext context) => Form(
    key: formKey,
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
        const SizedBox(height: 32),
        Text('비밀번호 재설정', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        const Text('가입할 때 사용한 이메일을 입력해주세요. 메일의 링크에서 새 비밀번호를 설정할 수 있어요.'),
        const SizedBox(height: 20),
        TextFormField(
          key: const Key('reset-email'),
          controller: email,
          enabled: !busy,
          decoration: const InputDecoration(labelText: '이메일'),
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          textInputAction: TextInputAction.done,
          autocorrect: false,
          onChanged: onEmailChanged,
          onFieldSubmitted: (_) => onSubmit(),
          validator: (value) =>
              RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value!.trim())
              ? null
              : '이메일 주소를 확인해주세요.',
        ),
        if (accepted) ...[
          const SizedBox(height: 20),
          Semantics(
            liveRegion: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '이메일을 확인해주세요',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                const Text(
                  '재설정이 가능한 계정이면 입력한 주소로 안내 메일을 받을 수 있어요. 받은편지함과 스팸함을 확인해주세요.',
                ),
              ],
            ),
          ),
        ],
        if (error != null) ...[
          const SizedBox(height: 16),
          Semantics(
            liveRegion: true,
            child: Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ],
        const SizedBox(height: 24),
        FilledButton(
          key: const Key('reset-submit'),
          onPressed: busy || remainingSeconds > 0 ? null : onSubmit,
          child: Text(busy ? '요청 중…' : '재설정 메일 요청'),
        ),
        if (remainingSeconds > 0) ...[
          const SizedBox(height: 8),
          Text(
            '$remainingSeconds초 후 다시 요청할 수 있어요.',
            textAlign: TextAlign.center,
          ),
        ],
        TextButton(
          key: const Key('reset-back'),
          onPressed: onBack,
          child: const Text('로그인으로 돌아가기'),
        ),
      ],
    ),
  );
}
