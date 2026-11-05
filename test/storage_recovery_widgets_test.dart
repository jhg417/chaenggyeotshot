import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/storage/storage_health.dart';
import 'package:chaenggyeotshot/features/storage/storage_widgets.dart';
import 'package:chaenggyeotshot/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'startup storage failure offers explicit check and resume without internet or reset advice',
    (t) async {
      final health = StorageHealth();
      await health.reportFailure(
        const StorageFailure(StorageFailureCause.databaseCorrupt),
      );
      var checks = 0, resumes = 0;
      await t.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: StorageRecoveryPanel(
              health: health,
              startup: true,
              onCheck: () async {
                checks++;
                await health.recheck(() async {});
              },
              onResume: () async {
                resumes++;
                await health.resume();
              },
            ),
          ),
        ),
      );
      expect(find.text('저장 자료 확인'), findsOneWidget);
      expect(find.textContaining('인터넷'), findsNothing);
      expect(find.text('초기화'), findsNothing);
      expect(
        t
            .widget<FilledButton>(find.byKey(const Key('storage-resume')))
            .onPressed,
        isNull,
      );
      await t.tap(find.byKey(const Key('storage-check')));
      await t.pumpAndSettle();
      expect(checks, 1);
      expect(
        t
            .widget<FilledButton>(find.byKey(const Key('storage-resume')))
            .onPressed,
        isNotNull,
      );
      await t.tap(find.byKey(const Key('storage-resume')));
      await t.pumpAndSettle();
      expect(resumes, 1);
      expect(health.isPaused, isFalse);
      await t.pumpWidget(const SizedBox());
      health.dispose();
    },
  );
  testWidgets(
    'failed recheck retains paused state and has retry without fake success',
    (t) async {
      final health = StorageHealth();
      await health.reportFailure(
        const StorageFailure(StorageFailureCause.noSpace),
      );
      await t.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: StorageRecoveryPanel(
              health: health,
              onCheck: () async =>
                  throw const StorageFailure(StorageFailureCause.noSpace),
              onResume: () async => health.resume(),
            ),
          ),
        ),
      );
      await t.tap(find.byKey(const Key('storage-check')));
      await t.pumpAndSettle();
      expect(health.isPaused, isTrue);
      expect(find.textContaining('복구 완료'), findsNothing);
      expect(
        t
            .widget<FilledButton>(find.byKey(const Key('storage-resume')))
            .onPressed,
        isNull,
      );
      await t.pumpWidget(const SizedBox());
      health.dispose();
    },
  );
  testWidgets('large font 320px with keyboard can reach storage actions', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final health = StorageHealth();
    await health.reportFailure(
      const StorageFailure(StorageFailureCause.incompatibleData),
    );
    await t.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(2),
            viewInsets: const EdgeInsets.only(bottom: 180),
          ),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: StorageRecoveryPanel(
              health: health,
              startup: true,
              onCheck: () async {},
              onResume: () async {},
            ),
          ),
        ),
      ),
    );
    await t.ensureVisible(find.byKey(const Key('storage-check')));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    health.dispose();
  });
}
