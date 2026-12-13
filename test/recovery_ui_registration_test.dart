import 'dart:io';

import 'package:chaenggyeotshot/features/trips/registration_dialog.dart';
import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'unknown create requires real list check and explicit duplicate acknowledgement',
    (t) async {
      int creates = 0, reads = 0;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RegistrationDialog(
              item: false,
              initialName: '제주',
              onSave: (_, quantity, memo) async {
                creates++;
                throw const StorageFailure(StorageFailureCause.resultUnknown);
              },
              onCheckSavedList: () async {
                reads++;
                return ['제주'];
              },
            ),
          ),
        ),
      );
      await t.tap(find.widgetWithText(FilledButton, '저장'));
      await t.pumpAndSettle();
      expect(creates, 1);
      expect(reads, 0);
      expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, '새로 등록'))
            .onPressed,
        isNull,
      );
      await t.tap(find.text('목록 확인'));
      await t.pumpAndSettle();
      expect(reads, 1);
      expect(creates, 1);
      expect(find.text('• 제주'), findsOneWidget);
      await t.tap(find.text('입력으로 돌아가기'));
      await t.pumpAndSettle();
      expect(find.text('제주'), findsOneWidget);
      await t.tap(find.byType(Checkbox));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, '새로 등록'));
      await t.pumpAndSettle();
      expect(creates, 2);
    },
  );
  testWidgets('local failure actions fit 320px text two with keyboard', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(320, 568));
    t.platformDispatcher.textScaleFactorTestValue = 2;
    t.view.viewInsets = const FakeViewPadding(bottom: 250);
    addTearDown(() async {
      await t.binding.setSurfaceSize(null);
      t.platformDispatcher.clearTextScaleFactorTestValue();
      t.view.resetViewInsets();
    });
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          resizeToAvoidBottomInset: false,
          body: RegistrationDialog(
            item: true,
            initialName: '충전기',
            onSave: (_, quantity, memo) async =>
                throw const StorageFailure(StorageFailureCause.noSpace),
          ),
        ),
      ),
    );
    await t.tap(find.byKey(const Key('packing-item-save')));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(
      find.byKey(const Key('packing-item-close')).hitTestable(),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('packing-item-save')).hitTestable(),
      findsOneWidget,
    );
  });
  testWidgets('no space keeps entered fields and gives local recovery action', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          resizeToAvoidBottomInset: false,
          body: RegistrationDialog(
            item: true,
            initialName: '충전기',
            initialQuantity: 2,
            initialMemo: '파란색',
            onSave: (_, quantity, memo) async =>
                throw const FileSystemException(
                  'private path must not appear',
                  '',
                  OSError('not displayed', 28),
                ),
          ),
        ),
      ),
    );
    await t.tap(find.byKey(const Key('packing-item-save')));
    await t.pumpAndSettle();
    expect(find.textContaining('저장 공간이 부족'), findsOneWidget);
    expect(find.text('충전기'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('파란색'), findsOneWidget);
    expect(find.textContaining('private path'), findsNothing);
    expect(find.byType(RegistrationDialog), findsOneWidget);
  });
}
