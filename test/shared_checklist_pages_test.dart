import 'dart:async';

import 'package:chaenggyeotshot/features/shared_checklists/shared_gateway.dart';
import 'package:chaenggyeotshot/features/shared_checklists/shared_pages.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Gateway implements SharedChecklistGateway {
  final lists = StreamController<List<SharedListSummary>>.broadcast(sync: true);
  final list = StreamController<SharedChecklist?>.broadcast(sync: true);
  final calls = <(String, Map<String, Object?>)>[];
  bool issued = false;
  bool holdCheck = false;
  final check = Completer<Map<String, Object?>>();

  @override
  Stream<List<SharedListSummary>> watchLists() => lists.stream;

  @override
  Stream<SharedChecklist?> watchList(String id) => list.stream;

  @override
  Future<Map<String, Object?>> call(
    String action,
    Map<String, Object?> data,
  ) async {
    calls.add((action, data));
    if (action == 'issueInvite') issued = true;
    if (action == 'revokeInvite') issued = false;
    return switch (action) {
      'listInvites' => {
        'invites': [
          if (issued) {'id': 'sample-id', 'expiresAtMs': 1800000000000},
        ],
      },
      'issueInvite' => {'inviteId': 'sample-id', 'token': 'sample-token'},

      'publish' || 'acceptInvite' => {'listId': 'list'},
      'previewInvite' => {'name': '함께 갈 여행'},
      'setCheck' when holdCheck => check.future,
      _ => {},
    };
  }

  @override
  String inviteLink(String token) => 'https://example.invalid/invite#$token';

  @override
  String? parseInviteLink(String input) =>
      input.startsWith('https://example.invalid/invite#')
      ? Uri.parse(input).fragment
      : null;
}

void main() {
  testWidgets('publishing sends only the selected items and approved fields', (
    tester,
  ) async {
    final gateway = _Gateway();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return TextButton(
              onPressed: () => publishSharedChecklist(
                context,
                gateway: gateway,
                trip: const Trip(id: 42, name: '가방 준비'),
                items: const [
                  PackingItem(
                    id: 400,
                    tripId: 42,
                    name: '장갑',
                    quantity: 2,
                    memo: '개인 메모',
                    departureChecked: true,
                    isImportant: true,
                  ),
                ],
                isCurrent: () => true,
              ),
              child: const Text('열기'),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    expect(find.textContaining('개인 메모'), findsNothing);
    expect(gateway.calls, isEmpty);
    await tester.tap(find.byKey(const ValueKey('publish-shared-list')));
    await tester.pumpAndSettle();
    final (action, payload) = gateway.calls.single;
    expect(action, 'publish');
    expect(payload['items'], [
      {
        'name': '장갑',
        'quantity': 2,
        'category': 'unclassified',
        'returnTarget': true,
        'returnOnly': false,
        'departureChecked': true,
        'returnChecked': false,
      },
    ]);
  });

  testWidgets('opening an invite previews it without consuming it', (
    tester,
  ) async {
    final gateway = _Gateway();
    await tester.pumpWidget(
      MaterialApp(
        home: SharedListsPage(
          gateway: gateway,
          ownerId: 'owner',
          isCurrent: () => true,
          initialLink: gateway.inviteLink('token'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('함께 갈 여행'), findsOneWidget);
    expect(gateway.calls.map((entry) => entry.$1), ['previewInvite']);
    await tester.tap(find.text('취소'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(gateway.calls.map((entry) => entry.$1), ['previewInvite']);
  });

  testWidgets(
    'owner opens an invitation without issuing a link and can issue and revoke explicitly',
    (tester) async {
      final gateway = _Gateway();
      await tester.pumpWidget(
        MaterialApp(
          home: SharedDetailPage(
            gateway: gateway,
            listId: 'list',
            isCurrent: () => true,
          ),
        ),
      );
      gateway.list.add(
        const SharedChecklist(
          id: 'list',
          name: '동행 여행',
          role: 'owner',
          generation: 'g',
          ownerUid: 'me',
          items: [],
          members: [SharedMember(id: 'me', role: 'owner')],
        ),
      );
      await tester.pump();
      await tester.tap(find.text('초대 관리'));
      await tester.pumpAndSettle();
      expect(find.text('나 포함 1명'), findsOneWidget);
      expect(gateway.calls.map((call) => call.$1), ['listInvites']);
      await tester.tap(find.text('초대 링크 만들기'));
      await tester.pumpAndSettle();
      expect(find.text('링크 보내기'), findsOneWidget);
      await tester.ensureVisible(find.text('초대 취소'));
      await tester.tap(find.text('초대 취소'));
      await tester.pumpAndSettle();
      expect(find.text('링크 보내기'), findsNothing);
      expect(gateway.calls.map((call) => call.$1), [
        'listInvites',
        'issueInvite',
        'listInvites',
        'revokeInvite',
        'listInvites',
      ]);
    },
  );

  testWidgets('shared checks wait for snapshots and keep stages separate', (
    tester,
  ) async {
    final gateway = _Gateway()..holdCheck = true;
    SharedChecklist details({bool checked = false}) => SharedChecklist(
      id: 'list',
      name: '의류',
      role: 'member',
      generation: 'participation1',
      ownerUid: 'owner',
      items: [
        SharedItem(
          id: 'item',
          name: '장갑',
          category: 'clothing',
          quantity: 1,
          returnTarget: true,
          returnOnly: false,
          departureChecked: checked,
          returnChecked: false,
          departureRevision: checked ? 1 : 0,
          returnRevision: 0,
        ),
      ],
      members: const [
        SharedMember(id: 'owner', role: 'owner'),
        SharedMember(id: 'guest', role: 'member'),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SharedDetailPage(
          gateway: gateway,
          listId: 'list',
          isCurrent: () => true,
        ),
      ),
    );
    gateway.list.add(details());
    await tester.pump();
    final check = find.byKey(const ValueKey('shared-check-item'));
    bool? checked() => tester.widget<Checkbox>(check).value;
    expect(find.text('초대 관리'), findsNothing);
    expect(checked(), isFalse);
    await tester.tap(check);
    await tester.pump();
    final (action, fields) = gateway.calls.single;
    expect(action, 'setCheck');
    expect(fields, containsPair('stage', 'departure'));
    expect(fields, containsPair('checked', true));
    expect(fields, containsPair('revision', 0));
    expect(fields, containsPair('generation', 'participation1'));
    expect(checked(), isFalse);
    gateway.check.complete({'checked': true, 'revision': 1});
    await tester.pump();
    expect(checked(), isFalse);
    gateway.list.add(details(checked: true));
    await tester.pump();
    expect(checked(), isTrue);
    await tester.tap(find.text('복귀 점검'));
    await tester.pump();
    expect(checked(), isFalse);
    gateway.list.add(null);
    await tester.pump();
    expect(check, findsNothing);
    expect(find.text('다시 연결'), findsOneWidget);
  });
}
