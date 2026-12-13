import 'package:chaenggyeotshot/features/shared_checklists/firebase_shared_gateway.dart';
import 'package:chaenggyeotshot/features/shared_checklists/shared_gateway.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const _project = 'demo-chaenggyeotshot-share';

Future<({FirebaseSharedGateway gateway, String uid})> _client(
  String name,
) async {
  final app = await Firebase.initializeApp(name: name, demoProjectId: _project);
  expect(app.options.projectId, _project);
  final auth = FirebaseAuth.instanceFor(app: app);
  await auth.useAuthEmulator('127.0.0.1', 9099, automaticHostMapping: false);
  final db = FirebaseFirestore.instanceFor(app: app);
  db.settings = const Settings(persistenceEnabled: false);
  db.useFirestoreEmulator('127.0.0.1', 8087, automaticHostMapping: false);
  final session = await auth.createUserWithEmailAndPassword(
    email: 'spark-${DateTime.now().microsecondsSinceEpoch}@example.test',
    password: 'emulator-only-password',
  );
  final uid = session.user!.uid;
  return (
    gateway: FirebaseSharedGateway(
      auth: auth,
      db: db,
      ownerId: uid,
      isSessionCurrent: () => true,
      address: const SharedInviteAddress('invite.example.invalid'),
    ),
    uid: uid,
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Spark sharing through the actual Android gateway', (
    tester,
  ) async {
    expect(const bool.fromEnvironment('USE_SHARED_EMULATORS'), isTrue);
    final owner = await _client('[DEFAULT]');
    final guest = await _client('guest');
    final a = owner.gateway, b = guest.gateway;
    const data = {
      'name': '칫솔',
      'quantity': 2,
      'category': 'toiletries',
      'returnOnly': false,
      'returnTarget': true,
    };
    const publish = {
      'name': '동행 시험',
      'requestId': 'publish01',
      'items': [
        {...data, 'departureChecked': false, 'returnChecked': false},
      ],
    };
    final id = (await a.call('publish', publish))['listId'] as String;
    expect((await a.call('publish', publish))['listId'], id);
    Future<SharedChecklist> read(
      FirebaseSharedGateway client, {
      bool Function(SharedChecklist)? where,
    }) async {
      final state = await client
          .watchList(id)
          .firstWhere((s) => s != null && (where == null || where(s)))
          .timeout(const Duration(seconds: 12));
      return state!;
    }

    final initial = await read(a);
    final fields = {'listId': id, 'generation': initial.generation};
    final item = initial.items.single.id;
    expect(initial.items.single.quantity, 2);
    debugPrint('SPARK published and read');
    final bad = await a.call('issueInvite', fields);
    await a.call('revokeInvite', {...fields, 'inviteId': bad['inviteId']});
    await expectLater(
      b.call('acceptInvite', {'token': bad['token']}),
      throwsA(isA<SharedFailure>()),
    );
    final invite = await a.call('issueInvite', fields);
    final url = a.inviteLink(invite['token'] as String);
    final link = {'token': b.parseInviteLink(url)};
    expect(
      ((await a.call('listInvites', fields))['invites'] as List).length,
      1,
    );
    expect((await b.call('previewInvite', link))['name'], '동행 시험');
    expect((await b.call('acceptInvite', link))['listId'], id);
    expect((await b.call('acceptInvite', link))['listId'], id);
    final joined = await read(b);
    expect(joined.members.length, 2);
    final guestFields = {'listId': id, 'generation': joined.generation};
    debugPrint('SPARK invited and joined');
    final received = read(b, where: (s) => s.items.single.departureChecked);
    final check = {
      ...fields,
      'itemId': item,
      'stage': 'departure',
      'checked': true,
      'revision': 0,
      'requestId': 'c1',
    };
    expect((await a.call('setCheck', check))['revision'], 1);
    expect((await a.call('setCheck', check))['revision'], 1);
    expect((await received).items.single.returnChecked, false);
    await expectLater(
      b.call('setCheck', {
        ...check,
        ...guestFields,
        'checked': false,
        'requestId': 'conflict',
      }),
      throwsA(isA<SharedFailure>().having((f) => f.code, 'code', 'aborted')),
    );
    final returning = read(a, where: (s) => s.items.single.returnChecked);
    await b.call('setCheck', {
      ...check,
      ...guestFields,
      'stage': 'returning',
      'requestId': 'c2',
    });
    expect((await returning).items.single.departureChecked, true);
    debugPrint('SPARK two-way checks, conflict and retry');
    final add = {...fields, ...data, 'name': '우산', 'requestId': 'add'};
    final added = await a.call('saveItem', add);
    expect((await a.call('saveItem', add))['itemId'], added['itemId']);
    await a.call('saveItem', {
      ...add,
      'requestId': 'edit',
      'itemId': item,
      'returnTarget': false,
    });
    final edited = await read(b, where: (s) => s.items.length == 2);
    expect(edited.items.first.returnRevision, 2);
    expect(edited.items.first.returnChecked, true);
    await a.call('deleteItem', {...fields, ...added, 'requestId': 'delete'});
    await a.call('removeMember', {...fields, 'memberId': guest.uid});
    await expectLater(
      b.call('acceptInvite', link),
      throwsA(isA<SharedFailure>()),
    );
    final next = await a.call('issueInvite', fields);
    await b.call('acceptInvite', {'token': next['token']});
    final again = await read(b);
    expect(again.generation, isNot(joined.generation));
    await expectLater(
      b.call('leave', guestFields),
      throwsA(isA<SharedFailure>()),
    );
    await b.call('leave', {'listId': id, 'generation': again.generation});
    await a.call('close', fields);
    await expectLater(
      a.call('publish', publish),
      throwsA(isA<SharedFailure>()),
    );
    final full = await a.call('publish', {
      ...publish,
      'requestId': 'hundred',
      'items': List.filled(100, (publish['items'] as List).single),
    });
    final fullId = full['listId'] as String;
    final fullState = await a.watchList(fullId).firstWhere((s) => s != null);
    expect(fullState!.items.length, 100);
    final control = {'listId': fullId, 'generation': fullState.generation};
    for (var n = 0; n < 7; n++) {
      await a.call('issueInvite', control);
    }
    await expectLater(
      a.call('issueInvite', control),
      throwsA(
        isA<SharedFailure>().having(
          (f) => f.code,
          'limit',
          'resource-exhausted',
        ),
      ),
    );
    await a.call('close', control);
    debugPrint('SPARK 100 items, 7 open invitations, limit and atomic close');
    expect(
      await a
          .watchLists()
          .where((s) => s.isEmpty)
          .handleError((_) {})
          .first
          .timeout(const Duration(seconds: 12)),
      isEmpty,
    );
    debugPrint('SPARK owner edits, removal, rejoin, leave and close');
  });
}
