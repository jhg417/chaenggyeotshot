import 'package:flutter/material.dart';

import 'features/auth/auth_gateway.dart';
import 'features/auth/auth_page.dart';
import 'features/trips/trip_repository.dart';
import 'features/trips/trip_workspace.dart';

class ChaenggyeotshotApp extends StatelessWidget {
  const ChaenggyeotshotApp({
    super.key,
    required this.auth,
    required this.repository,
  });
  final AuthGateway auth;
  final TripRepository repository;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: '챙겼샷',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff18786c)),
      scaffoldBackgroundColor: const Color(0xfff7f9f8),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
      useMaterial3: true,
    ),
    home: AuthGate(auth: auth, repository: repository),
  );
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key, required this.auth, required this.repository});
  final AuthGateway auth;
  final TripRepository repository;
  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  late final Stream<AuthUser?> _session = widget.auth.authStateChanges();
  @override
  Widget build(BuildContext context) => StreamBuilder<AuthUser?>(
    stream: _session,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const Scaffold(
          body: Center(child: Text('로그인 상태를 확인하지 못했어요. 앱을 다시 실행해주세요.')),
        );
      }
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      final user = snapshot.data;
      return user == null
          ? AuthPage(auth: widget.auth)
          : TripWorkspace(
              key: ValueKey(user.id),
              user: user,
              auth: widget.auth,
              repository: widget.repository,
            );
    },
  );
}
