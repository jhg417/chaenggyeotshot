import 'dart:ui' show SemanticsAction;

import 'package:chaenggyeotshot/features/trips/checklist_widgets.dart';
import 'package:chaenggyeotshot/features/trips/trip_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_detail_controller.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:chaenggyeotshot/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);
  for (final stage in ChecklistStage.values) {
    for (final scale in [1.0, 1.6]) {
      testWidgets(
        'photo taps do not change saved checks or progress · $stage · $scale',
        (t) async {
          t.view.devicePixelRatio = 1;
          t.view.physicalSize = const Size(320, 640);
          t.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(t.view.reset);
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
          final db = await SqliteTripRepository.open(
            factory: databaseFactoryFfiNoIsolate,
            databasePath: inMemoryDatabasePath,
          );
          addTearDown(db.close);
          const owner = 'photo-touch-test';
          final trip = await db.createTrip(owner, '시험 여행');
          final item = await db.addItem(owner, trip.id, '칫솔', 1, '세면 가방');
          final session = TripController(ownerId: owner, repository: db);
          addTearDown(session.dispose);
          final detail = TripDetailController(session: session, trip: trip);
          addTearDown(detail.dispose);
          await detail.load();
          detail.changeStage(stage);
          final check = find.byKey(Key('check-${item.id}'));
          final toggle = find.byKey(Key('item-toggle-${item.id}'));
          final status = find.byKey(Key('item-photo-status-${item.id}'));
          final button = find.byKey(Key('item-photo-open-${item.id}'));
          var writes = 0, opens = 0;
          Future<void> render({required bool evidence}) async {
            await t.pumpWidget(
              MaterialApp(
                theme: buildAppTheme(),
                home: Scaffold(
                  body: ListenableBuilder(
                    listenable: detail,
                    builder: (context, _) => ChecklistItemTile(
                      item: detail.items.single,
                      stage: stage,
                      compact: true,
                      packing: true,
                      photoStatus: evidence ? '사진: 확인됨' : '사진: 대조 이름 미확인',
                      onPhotoEvidence: evidence ? () => opens++ : null,
                      onChanged: (checked) async {
                        writes++;
                        await detail.setChecked(item.id, checked);
                      },
                      onEdit: null,
                      onDelete: null,
                    ),
                  ),
                ),
              ),
            );
            await t.pumpAndSettle();
          }

          Future<void> verify(bool checked) async {
            await t.pumpAndSettle();
            expect(t.widget<Checkbox>(check).value, checked);
            expect(detail.progress, checked ? 1 : 0);
            final row = (await db.listItems(owner, trip.id)).single;
            expect(
              row.departureChecked,
              checked && stage == ChecklistStage.departure,
            );
            expect(
              row.returnChecked,
              checked && stage == ChecklistStage.returning,
            );
          }

          await render(evidence: false);
          final text = find.text('사진: 대조 이름 미확인');
          expect(button, findsNothing);
          expect(
            t
                .getSemantics(status)
                .getSemanticsData()
                .hasAction(SemanticsAction.tap),
            isFalse,
          );
          expect(t.getSemantics(toggle).value, isNot(contains('사진:')));
          await t.tap(text);
          await verify(false);
          await t.tapAt(t.getTopLeft(text) + const Offset(2, -2));
          await t.tap(find.text(item.memo));
          await verify(false);
          expect([writes, opens], [0, 0]);

          await t.tap(find.text(item.name));
          await verify(true);
          await render(evidence: true);
          expect(t.getSize(button).shortestSide, greaterThanOrEqualTo(48));
          expect(t.getSemantics(status).id, isNot(t.getSemantics(toggle).id));
          expect(
            t
                .getSemantics(status)
                .getSemanticsData()
                .hasAction(SemanticsAction.tap),
            isTrue,
          );
          final verdict = find.text('사진: 확인됨');
          await t.tapAt(
            t.getCenter(verdict).translate(t.getSize(verdict).width / 2 + 3, 0),
          );
          await verify(true);
          expect(opens, 0);
          await t.tap(verdict);
          await t.tap(button);
          await verify(true);
          expect([writes, opens], [1, 2]);
          await t.tap(check);
          await verify(false);
          expect([writes, opens], [2, 2]);
          expect(t.takeException(), isNull);
          await t.pumpWidget(const SizedBox.shrink());
        },
      );
    }
  }
}
