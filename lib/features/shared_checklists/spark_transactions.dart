part of 'firebase_shared_gateway.dart';

typedef _Data = Map<String, dynamic>;
typedef _Doc = DocumentReference<_Data>;

// Each retry reads fresh server state. No queued offline writes or local trip
// references. The same invariants are checked independently in firestore.rules.
class _SparkTransaction {
  _SparkTransaction(this.db, this.tx, this.uid, this.input);

  final FirebaseFirestore db;
  final Transaction tx;
  final String uid;
  final Map<String, Object?> input;
  static const _denied = FirebaseSharedGateway._denied;
  static const _lifetime = Duration(hours: 48);
  static const _unavailable = SharedFailure(
    '만료되거나 사용할 수 없는 초대예요.',
    code: 'failed-precondition',
  );
  static final _idPattern = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
  static final _tokenPattern = RegExp(r'^[A-Za-z0-9_-]{43}$');
  static String _digest(String text) =>
      sha256.convert(utf8.encode(text)).toString();
  static String _random(int bytes) {
    final rng = Random.secure();
    return base64UrlEncode(List.generate(bytes, (_) => rng.nextInt(256)))
        .replaceAll('=', '');
  }

  static Never _fail(String code) => throw FirebaseSharedGateway._failure(code);

  String _id(String field) {
    final value = input[field];
    if (value is! String || !_idPattern.hasMatch(value)) {
      _fail('invalid-argument');
    }
    return value;
  }

  _Doc _list(String id) => db.collection('sharedLists').doc(id);
  _Doc _member(_Doc list, String user) => list.collection('members').doc(user);
  _Doc _index(_Doc list, String user) =>
      db.collection('sharedUsers').doc(user).collection('lists').doc(list.id);
  _Doc _invite(String digest) => db.collection('sharedInvites').doc(digest);
  _Doc _registry(_Doc list) => list.collection('ownerPrivate').doc('invites');
  Future<_Data?> _read(_Doc ref) async => (await tx.get(ref)).data();

  void _enrol(_Doc list, String name, String role, String generation) {
    final member = {'role': role, 'active': true, 'generation': generation};
    tx.set(_member(list, uid), member);
    tx.set(_index(list, uid), {'name': name, ...member});
  }

  Future<_Data> execute(String action) async {
    if (action == 'publish') return _publish();
    if (action == 'previewInvite' || action == 'acceptInvite') {
      return _resolve(action == 'acceptInvite');
    }
    final list = _list(_id('listId'));
    final state = await _read(list);
    final me = await _read(_member(list, uid));
    final owner = state?['ownerUid'] == uid && me?['role'] == 'owner';
    if (state == null ||
        state['active'] != true ||
        me?['active'] != true ||
        me?['generation'] != _id('generation') ||
        (!owner && action != 'setCheck' && action != 'leave')) {
      throw _denied;
    }
    switch (action) {
      case 'listInvites':
      case 'issueInvite':
      case 'revokeInvite':
        return _invites(action, list, state);
      case 'setCheck':
      case 'saveItem':
      case 'deleteItem':
        return _once(
          action,
          () => action == 'setCheck'
              ? _check(list)
              : _edit(list, state, action == 'deleteItem'),
        );
      case 'removeMember':
      case 'leave':
        final target = action == 'leave' ? uid : _id('memberId');
        if (target == state['ownerUid']) throw _denied;
        if ((state['memberIds'] as List).contains(target)) {
          tx.delete(_member(list, target));
          tx.delete(_index(list, target));
          tx.update(list, {
            'memberIds': FieldValue.arrayRemove([target]),
            'memberCount': FieldValue.increment(-1),
            'lastMember': target,
          });
        }
        return {};
      case 'close':
        final registry = await _read(_registry(list));
        for (final user in List<String>.from(state['memberIds'] as List)) {
          tx.delete(_index(list, user));
          tx.delete(_member(list, user));
        }
        for (final key in List<String>.from(state['itemIds'] as List)) {
          tx.delete(list.collection('items').doc(key));
        }
        for (final digest in _digests(registry)) {
          tx.set(_invite(digest), {'status': 'retired'});
        }
        if (registry != null) tx.delete(_registry(list));
        // Keep an unreadable tombstone so this ID cannot be reused.
        tx.set(list, {
          'active': false,
          'closedAt': FieldValue.serverTimestamp(),
        });
        return {};
      default:
        _fail('invalid-argument');
    }
  }

  // A private receipt never grants list access. Validate membership before
  // returning a retry, including after a connection was lost during commit.
  Future<_Data> _once(String action, Future<_Data> Function() apply) async {
    final key = _digest(jsonEncode([uid, _id('requestId')]));
    final receipt = db
        .collection('sharedUsers')
        .doc(uid)
        .collection('receipts')
        .doc(key);
    final hash = _digest(jsonEncode([action, input]));
    final old = await _read(receipt);
    if (old != null) {
      if (old['hash'] != hash) _fail('invalid-argument');
      if (DateTime.now().difference((old['createdAt'] as Timestamp).toDate()) >=
          const Duration(days: 7)) {
        throw _unavailable;
      }
      final previous = Map<String, dynamic>.from(old['result'] as Map);
      if (action == 'publish') {
        final idx = await _read(
          _index(_list(previous['listId'] as String), uid),
        );
        if (idx?['role'] != 'owner' || idx?['active'] != true) {
          throw _unavailable;
        }
      }
      return previous;
    }
    final result = await apply();
    tx.set(receipt, {
      'hash': hash,
      'result': result,
      'createdAt': FieldValue.serverTimestamp(),
    });
    return result;
  }

  _Data _fields(Map fields) => {
    'name': (fields['name'] as String).trim(),
    'quantity': fields['quantity'],
    'category': fields['category'],
    'returnTarget': fields['returnTarget'],
    'returnOnly': fields['returnOnly'],
  };

  _Data _initial(Map fields, int position, {bool publish = false}) => {
    ..._fields(fields),
    'position': position,
    'departureChecked': publish && fields['departureChecked'] == true,
    'returnChecked': publish && fields['returnChecked'] == true,
    'departureRevision': 0,
    'returnRevision': 0,
  };

  Future<_Data> _publish() async {
    final name = (input['name'] as String).trim();
    final items = List<Map>.from(input['items'] as List);
    if (items.length > 100) _fail('invalid-argument');
    final result = await _once('publish', () async {
      final list = db.collection('sharedLists').doc();
      // A single publication can create 100 documents. Keep the original
      // per-account 6 publications / 15 minutes limit, including across devices.
      final limit = db
          .collection('sharedUsers')
          .doc(uid)
          .collection('limits')
          .doc('publish');
      final previous = await _read(limit);
      final start = previous?['start'] as Timestamp?;
      final reset =
          start == null ||
          DateTime.now().difference(start.toDate()) >=
              const Duration(minutes: 15);
      final count = reset ? 1 : (previous!['count'] as int) + 1;
      if (count > 6) _fail('resource-exhausted');
      tx.set(limit, {
        'listId': list.id,
        'start': reset ? FieldValue.serverTimestamp() : start,
        'count': count,
      });
      final docs = [for (final _ in items) list.collection('items').doc()];
      tx.set(list, {
        'active': true,
        'ownerUid': uid,
        'name': name,
        'createdAt': FieldValue.serverTimestamp(),
        'memberIds': [uid],
        'memberCount': 1,
        'nextPosition': items.length,
        'itemIds': [for (final doc in docs) doc.id],
        'itemCount': items.length,
      });
      _enrol(list, name, 'owner', _random(24));
      for (var i = 0; i < items.length; i++) {
        tx.set(docs[i], _initial(items[i], i, publish: true));
      }
      return {'listId': list.id};
    });
    return result;
  }

  static List<String> _digests(_Data? registry) =>
      List<String>.from(registry?['digests'] as List? ?? const []);
  static int _expiry(_Data invite) =>
      (invite['createdAt'] as Timestamp).millisecondsSinceEpoch +
      _lifetime.inMilliseconds;

  Future<_Data> _invites(String action, _Doc list, _Data state) async {
    final registry = _registry(list);
    final keys = _digests(await _read(registry));
    final active = <String, _Data>{};
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final key in keys) {
      final info = await _read(_invite(key));
      if (info != null && info['status'] == 'open' && _expiry(info) > now) {
        active[key] = info;
      }
    }
    if (action == 'listInvites') {
      return {
        'invites': [
          for (final info in active.values)
            {'id': info['inviteId'], 'expiresAtMs': _expiry(info)},
        ],
      };
    }
    if (action == 'revokeInvite') {
      final id = _id('inviteId');
      for (final entry in active.entries) {
        if (entry.value['inviteId'] == id) {
          tx.update(_invite(entry.key), {'status': 'revoked'});
        }
      }
      return {};
    }
    if (state['memberCount'] >= 8 || active.length >= 7) {
      _fail('resource-exhausted');
    }
    // Remove old names and recipient IDs without making the address reusable.
    for (final previous in keys.where((k) => !active.containsKey(k))) {
      tx.set(_invite(previous), {'status': 'retired'});
    }
    final token = _random(32);
    final key = _digest(token);
    final inviteId = _random(16);
    tx.set(_invite(key), {
      'inviteId': inviteId,
      'listId': list.id,
      'name': state['name'],
      'status': 'open',
      'createdAt': FieldValue.serverTimestamp(),
    });
    tx.set(registry, {
      'digests': [...active.keys, key],
    });
    return {'inviteId': inviteId, 'token': token};
  }

  Future<_Data> _resolve(bool accept) async {
    final token = input['token'];
    if (token is! String || !_tokenPattern.hasMatch(token)) throw _unavailable;
    final key = _digest(token);
    final ref = _invite(key);
    // Only an exact lookup can read the invitation. The server enforces expiry
    // even if the device clock is wrong. The raw link never goes to Firestore.
    final invite = await _read(ref);
    if (invite == null) throw _unavailable;
    final list = _list(invite['listId'] as String);
    final index = await _read(_index(list, uid));
    final name = invite['name'] as String;
    if (invite['status'] != 'open' &&
        !(invite['status'] == 'used' &&
            invite['usedBy'] == uid &&
            index?['generation'] == key)) {
      throw _unavailable;
    }
    if (!accept) return {'name': name};
    if (index?['active'] != true) {
      // The recipient cannot read the list before joining. Use transforms,
      // checked together with the new member and the consumed invite by Rules.
      tx.update(ref, {'status': 'used', 'usedBy': uid, 'usedGeneration': key});
      tx.update(list, {
        'memberCount': FieldValue.increment(1),
        'memberIds': FieldValue.arrayUnion([uid]),
        'lastMember': uid,
      });
      _enrol(list, name, 'member', key);
    }
    return {'listId': list.id};
  }

  Future<_Data> _check(_Doc list) async {
    final item = list.collection('items').doc(_id('itemId'));
    final old = await _read(item);
    final departure = input['stage'] == 'departure';
    if (!departure && input['stage'] != 'returning') _fail('invalid-argument');
    if (old == null ||
        (departure ? old['returnOnly'] == true : old['returnTarget'] != true)) {
      throw _unavailable;
    }
    final prefix = departure ? 'departure' : 'return';
    final field = '${prefix}Checked', counter = '${prefix}Revision';
    final version = old[counter] as int;
    final checked = input['checked'] as bool;
    if (checked == old[field]) return {'checked': checked, 'revision': version};
    if (input['revision'] != version) _fail('aborted');
    tx.update(item, {
      field: checked,
      counter: version + 1,
      'writer': uid,
      'generation': input['generation'],
    });
    return {'checked': checked, 'revision': version + 1};
  }

  Future<_Data> _edit(_Doc list, _Data state, bool delete) async {
    final items = list.collection('items');
    final editing = input['itemId'] != null;
    final ref = editing ? items.doc(_id('itemId')) : items.doc();
    final old = editing ? await _read(ref) : null;
    if (delete) {
      if (!editing) _fail('invalid-argument');
      if (old != null) {
        tx.delete(ref);
        tx.update(list, {
          'lastItem': ref.id,
          'itemIds': FieldValue.arrayRemove([ref.id]),
          'itemCount': FieldValue.increment(-1),
        });
      }
      return {};
    }
    if (!editing) {
      if (state['itemCount'] >= 100) _fail('resource-exhausted');
      tx.set(ref, _initial(input, state['nextPosition'] as int));
      tx.update(list, {
        'lastItem': ref.id,
        'itemIds': FieldValue.arrayUnion([ref.id]),
        'itemCount': FieldValue.increment(1),
        'nextPosition': FieldValue.increment(1),
      });
    } else {
      if (old == null) _fail('not-found');
      tx.update(ref, {
        ..._fields(input),
        'departureRevision':
            (old['departureRevision'] as int) +
            (old['returnOnly'] == input['returnOnly'] ? 0 : 1),
        'returnRevision':
            (old['returnRevision'] as int) +
            (old['returnTarget'] == input['returnTarget'] ? 0 : 1),
      });
    }
    return {'itemId': ref.id};
  }
}
