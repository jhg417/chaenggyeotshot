import 'dart:typed_data';

import 'package:chaenggyeotshot/features/travel_assistant/assistant_header.dart';
import 'package:chaenggyeotshot/features/travel_assistant/assistant_keyboard.dart';
import 'package:chaenggyeotshot/features/travel_assistant/assistant_widgets.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sample the system path across skipped insets, without replaying a newer one', () {
    final close = AssistantImeMotion(
      1000,
      200,
      Float64List.fromList([800, 120, 0]),
    );
    final open = AssistantImeMotion(
      1300,
      200,
      Float64List.fromList([0, 680, 800]),
    );
    expect(close.heightAt(1000, 800, 60), 800);
    // A clock jump cannot move an editor by more than the display budget.
    expect(close.heightAt(1050, 800, 60), closeTo(743.33, .01));
    expect(close.heightAt(1050, 800, 120), closeTo(771.67, .01));
    expect(close.heightAt(1050, 300, 60), 300);
    expect(close.heightAt(1150, 120, 60), closeTo(110, .01));
    expect(close.heightAt(1240, 35, 60), 35);
    expect(open.heightAt(1350, 0, 60), closeTo(56.67, .01));
    expect(open.heightAt(1350, 600, 60), 600);
    expect(open.heightAt(1500, 800, 60), 800);
    expect(open.heightAt(1310, 5, 0), 5);
  });

  testWidgets(
    'cover follows reversals without a second layout after IME exit',
    (t) async {
      final inset = ValueNotifier<double>(0);
      addTearDown(inset.dispose);
      const reserved = 96.0;
      await t.pumpWidget(
        MaterialApp(
          home: ValueListenableBuilder<double>(
            valueListenable: inset,
            builder: (_, bottom, child) =>
                AssistantInset(bottom: bottom, child: child!),
            child: const Scaffold(
              bottomNavigationBar: SizedBox(height: reserved),
              body: AssistantViewport(
                reserved: reserved,
                child: AssistantFrame(
                  trip: Trip(id: 1, name: '여행', coverCredit: '표지'),
                  onBack: null,
                  onChooseTrip: null,
                  action: SizedBox.shrink(),
                  child: SizedBox.expand(),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final pane = find.byKey(const ValueKey('assistant-content'));
      final initial = t.getRect(pane);
      final content = t.element(pane);
      for (final bottom in [
        24.0,
        153.0,
        294.0,
        116.0,
        221.0,
        97.0,
        58.0,
        0.0,
      ]) {
        inset.value = bottom;
        await t.pump(const Duration(milliseconds: 16));
        expect(t.element(pane), same(content));
        final rect = t.getRect(pane);
        final extra = (bottom - reserved).clamp(0.0, bottom);
        expect(rect.bottom, closeTo(initial.bottom - extra, .01));
        expect(
          rect.top,
          closeTo((initial.top - extra).clamp(56, initial.top), .01),
        );
      }
      await t.pumpAndSettle();
      expect(t.getRect(pane), initial);
    },
  );

  for (final safe in [24.0, 48.0]) {
    testWidgets(
      'composer and clipped tabs share the same edge with $safe dp safe area',
      (t) async {
        await t.binding.setSurfaceSize(const Size(320, 704));
        addTearDown(() => t.binding.setSurfaceSize(null));
        final controller = TextEditingController();
        final scroll = ScrollController(initialScrollOffset: 256);
        final frame = ValueNotifier<double>(0);
        addTearDown(controller.dispose);
        addTearDown(scroll.dispose);
        addTearDown(frame.dispose);
        final reserved = 64 + safe;
        const bar = Key('bar');
        const field = Key('travel-assistant-question');
        await t.pumpWidget(
          MaterialApp(
            home: ValueListenableBuilder<double>(
              valueListenable: frame,
              builder: (context, inset, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(1.6),
                  disableAnimations: true,
                  viewPadding: EdgeInsets.only(bottom: safe),
                  padding: EdgeInsets.only(
                    bottom: (safe - inset).clamp(0, safe),
                  ),
                  viewInsets: EdgeInsets.only(bottom: inset),
                ),
                child: AssistantKeyboardBoundary(active: true, child: child!),
              ),
              child: Scaffold(
                resizeToAvoidBottomInset: false,
                bottomNavigationBar: Builder(
                  builder: (context) => ClipRect(
                    key: bar,
                    clipper: AssistantVisibleTabs(AssistantInset.of(context)),
                    child: SizedBox(height: reserved),
                  ),
                ),
                body: AssistantViewport(
                  reserved: reserved,
                  child: Column(
                    children: [
                      Expanded(
                        child: ListView.builder(
                          controller: scroll,
                          itemCount: 60,
                          itemBuilder: (_, i) => Text('이전 답변 $i'),
                        ),
                      ),
                      AssistantComposer(
                        question: controller,
                        onTap: () {},
                        readOnly: false,
                        onAsk: () {},
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await t.showKeyboard(find.byKey(field));
        final state = t.state<EditableTextState>(find.byType(EditableText));
        final text = '런던에 갈 때 어떤 옷이 좋을까요? ' * 7 + 'ㅊ';
        final draft = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
          composing: TextRange(start: text.length - 1, end: text.length),
        );
        t.testTextInput.updateEditingValue(draft);
        await t.pumpAndSettle();
        final saved = scroll.offset;
        expect(saved, greaterThan(0));
        for (final height in [
          1.0,
          70.0,
          168.0,
          278.0,
          349.0,
          264.0,
          322.0,
          108.0,
          32.0,
          0.0,
        ]) {
          frame.value = height;
          await t.pump(const Duration(milliseconds: 16));
          final rect = t.getRect(find.byType(AssistantComposer));
          final editor = t.element(find.byType(EditableText));
          // The viewport consumes the IME once. The editor must not see
          // another keyboard inside the already shortened viewport.
          expect(MediaQuery.viewInsetsOf(editor).bottom, 0);
          expect(
            AssistantOcclusion.read(editor),
            closeTo((height - reserved).clamp(0.0, height), .01),
          );
          final tabs = t.widget<ClipRect>(find.byKey(bar));
          final visible = tabs.clipper!
              .getClip(t.getSize(find.byKey(bar)))
              .height;
          expect(rect.bottom + visible, closeTo(704 - height, .01));
          expect(controller.value, draft);
          expect(
            t.state<EditableTextState>(find.byType(EditableText)),
            same(state),
          );
          expect(scroll.offset, saved);
          expect(t.takeException(), isNull);
        }
      },
    );
  }
}
