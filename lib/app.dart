import 'dart:async';

import 'package:flutter/material.dart';

import 'features/auth/auth_gateway.dart';
import 'features/auth/auth_page.dart';
import 'features/trips/trip_repository.dart';
import 'features/trips/trip_workspace.dart';
import 'theme/app_theme.dart';
import 'features/photos/photo_coordinator.dart';
import 'features/analysis/analysis_coordinator.dart';
import 'features/bundles/bundle_coordinator.dart';
import 'features/bundles/bundle_repository.dart';

class ChaenggyeotshotApp extends StatelessWidget {
  const ChaenggyeotshotApp({
    super.key,
    required this.auth,
    required this.repository,
    this.photos,
    this.createAnalysis,
  });
  final AuthGateway auth;
  final TripRepository repository;
  final PhotoCoordinator? photos;
  final AnalysisCoordinator Function(String ownerId)? createAnalysis;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: '챙겼샷',
    debugShowCheckedModeBanner: false,
    theme: buildAppTheme(),
    home: AuthGate(
      auth: auth,
      repository: repository,
      photos: photos,
      createAnalysis: createAnalysis,
    ),
  );
}

class AuthGate extends StatefulWidget {
  const AuthGate({
    super.key,
    required this.auth,
    required this.repository,
    this.photos,
    this.createAnalysis,
  });
  final AuthGateway auth;
  final TripRepository repository;
  final PhotoCoordinator? photos;
  final AnalysisCoordinator Function(String ownerId)? createAnalysis;
  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool _receivedSession = false;
  String? _ownerId;
  int _sessionGeneration = 0;
  AnalysisCoordinator? _analysis;
  BundleCoordinator? _bundles;
  late final Stream<AuthUser?> _session = widget.auth.authStateChanges().map((
    user,
  ) {
    if (!_receivedSession || _ownerId != user?.id) {
      _receivedSession = true;
      _ownerId = user?.id;
      ++_sessionGeneration;
      // Invalidate on the auth event, before StreamBuilder can coalesce frames.
      _bundles?.dispose();
      _analysis?.dispose();
      _analysis = user == null ? null : widget.createAnalysis?.call(user.id);
      final generation = _sessionGeneration;
      _bundles =
          user != null &&
              widget.photos != null &&
              widget.repository is BundleRepository
          ? BundleCoordinator(
              ownerId: user.id,
              repository: widget.repository as BundleRepository,
              photos: widget.photos!,
              legacy: _analysis,
              gateway: _analysis == null
                  ? null
                  : bundleGateway(_analysis!.gateway),
              isSessionCurrent: () =>
                  mounted && generation == _sessionGeneration,
            )
          : null;
    }
    unawaited(widget.photos?.setOwner(user?.id));
    return user;
  });
  @override
  void dispose() {
    _bundles?.dispose();
    _analysis?.dispose();
    super.dispose();
  }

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
      final analysis = _analysis;
      final sessionGeneration = _sessionGeneration;
      return user == null
          ? AuthPage(
              key: ValueKey(('auth', sessionGeneration)),
              auth: widget.auth,
            )
          : TripWorkspace(
              key: ValueKey((user.id, _sessionGeneration)),
              user: user,
              isSessionCurrent: () =>
                  mounted && _sessionGeneration == sessionGeneration,
              auth: widget.auth,
              repository: widget.repository,
              photos: widget.photos,
              bundles: _bundles,
              createAnalysis: analysis == null ? null : (_) => analysis,
            );
    },
  );
}
