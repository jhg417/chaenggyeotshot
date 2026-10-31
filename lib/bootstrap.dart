import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'features/auth/auth_gateway.dart';
import 'features/auth/firebase_auth_gateway.dart';
import 'features/trips/trip_repository.dart';
import 'theme/app_theme.dart';
import 'features/photos/photo_coordinator.dart';
import 'features/photos/photo_file_store.dart';
import 'features/photos/photo_gateway.dart';
import 'features/analysis/analysis_coordinator.dart';
import 'features/analysis/analysis_gateway.dart';
import 'features/analysis/analysis_image.dart';
import 'features/analysis/firebase_analysis_gateway.dart';

class _Dependencies {
  const _Dependencies(
    this.auth,
    this.repository,
    this.photos,
    this.createAnalysis,
  );
  final AuthGateway auth;
  final SqliteTripRepository repository;
  final PhotoCoordinator photos;
  final AnalysisCoordinator Function(String ownerId) createAnalysis;
}

Future<_Dependencies> _initialize() async {
  const emulator = bool.fromEnvironment('USE_AUTH_EMULATOR');
  late final FirebaseApp app;
  if (emulator) {
    if (!kDebugMode) throw StateError('Auth Emulator requires debug mode.');
    app = await Firebase.initializeApp(demoProjectId: 'demo-chaenggyeotshot');
  } else {
    const apiKey = String.fromEnvironment('FIREBASE_API_KEY');
    const appId = String.fromEnvironment('FIREBASE_APP_ID');
    const senderId = String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
    const projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
    if ([apiKey, appId, senderId, projectId].any((value) => value.isEmpty)) {
      throw StateError(
        'Firebase client configuration is required. See README.md.',
      );
    }
    app = await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: apiKey,
        appId: appId,
        messagingSenderId: senderId,
        projectId: projectId,
      ),
    );
  }
  final auth = FirebaseAuth.instanceFor(app: app);
  if (emulator) {
    const host = String.fromEnvironment(
      'AUTH_EMULATOR_HOST',
      defaultValue: '10.0.2.2',
    );
    const port = int.fromEnvironment('AUTH_EMULATOR_PORT', defaultValue: 9099);
    await auth.useAuthEmulator(host, port);
  }
  final repository = await SqliteTripRepository.open();
  final photos = PhotoCoordinator(
    repository: repository,
    files: PhotoFileStore(await getApplicationDocumentsDirectory()),
    gateway: ImagePickerPhotoGateway(),
  );
  const enableAI = bool.fromEnvironment('ENABLE_FIREBASE_AI');
  final AnalysisGateway analysisGateway = enableAI && !emulator
      ? FirebaseAnalysisGateway.forApp(app, auth)
      : const UnavailableAnalysisGateway();
  return _Dependencies(
    FirebaseAuthGateway(auth),
    repository,
    photos,
    (ownerId) => AnalysisCoordinator(
      ownerId: ownerId,
      repository: repository,
      gateway: analysisGateway,
      images: StoredAnalysisImageSource(photos.files),
    ),
  );
}

class BootstrapApp extends StatefulWidget {
  const BootstrapApp({super.key});
  @override
  State<BootstrapApp> createState() => _BootstrapAppState();
}

class _BootstrapAppState extends State<BootstrapApp> {
  late Future<_Dependencies> _ready = _initialize();
  @override
  Widget build(BuildContext context) => FutureBuilder<_Dependencies>(
    future: _ready,
    builder: (context, snapshot) {
      final dependencies = snapshot.data;
      if (dependencies != null) {
        return ChaenggyeotshotApp(
          auth: dependencies.auth,
          repository: dependencies.repository,
          photos: dependencies.photos,
          createAnalysis: dependencies.createAnalysis,
        );
      }
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: '챙겼샷',
        theme: buildAppTheme(),
        home: Scaffold(
          body: SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: snapshot.hasError
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.cloud_off_outlined, size: 48),
                          const SizedBox(height: 16),
                          const Text(
                            '앱을 시작하지 못했어요.\n연결 상태를 확인하고 다시 시도해주세요.',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: () =>
                                setState(() => _ready = _initialize()),
                            child: const Text('다시 시도'),
                          ),
                        ],
                      )
                    : const CircularProgressIndicator(),
              ),
            ),
          ),
        ),
      );
    },
  );
}
