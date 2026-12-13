import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'shared_gateway.dart';

part 'spark_transactions.dart';

class FirebaseSharedGateway implements SharedChecklistGateway {
  FirebaseSharedGateway({
    required this._auth,
    required this._db,
    required this._ownerId,
    required this._isSessionCurrent,
    required this._address,
    this._ensureReady,
  });

  final FirebaseAuth _auth;
  final FirebaseFirestore _db;
  final String _ownerId;
  final bool Function() _isSessionCurrent;
  final SharedInviteAddress _address;
  final Future<void> Function()? _ensureReady;

  bool get _current =>
      _isSessionCurrent() && _auth.currentUser?.uid == _ownerId;
  static const _denied = SharedFailure(
    '이 공유 목록에 접근할 수 없어요.',
    code: 'permission-denied',
  );
  static const _offline = SharedFailure(
    '연결을 확인한 뒤 다시 시도해주세요.',
    code: 'unavailable',
  );

  @override
  String inviteLink(String token) => _address.build(token);

  @override
  String? parseInviteLink(String input) => _address.parse(input);

  @override
  Stream<List<SharedListSummary>> watchLists() async* {
    if (!_current) throw _denied;
    try {
      await _ensureReady?.call();
      if (!_current) throw _denied;
      await for (final snapshot
          in _db
              .collection('sharedUsers/$_ownerId/lists')
              .where('active', isEqualTo: true)
              .snapshots(includeMetadataChanges: true)) {
        if (!_current) throw _denied;
        if (snapshot.metadata.hasPendingWrites) continue;
        if (snapshot.metadata.isFromCache) {
          yield* Stream<List<SharedListSummary>>.error(_offline);
          continue;
        }
        yield [
          for (final doc in snapshot.docs)
            SharedListSummary(
              id: doc.id,
              name: doc.data()['name'] as String,
              role: doc.data()['role'] as String,
              generation: doc.data()['generation'] as String,
            ),
        ]..sort((a, b) => a.name.compareTo(b.name));
      }
    } on FirebaseException catch (error) {
      throw _failure(error.code);
    }
  }

  @override
  Stream<SharedChecklist?> watchList(String listId) {
    if (!_current || !_validId.hasMatch(listId)) {
      return Stream.error(_denied);
    }
    final list = _db.collection('sharedLists').doc(listId);
    final membership = list.collection('members').doc(_ownerId);
    Map<String, dynamic>? listData, myMembership;
    List<SharedItem>? items;
    List<SharedMember>? members;
    final subscriptions = <StreamSubscription<Object?>>[];
    late final StreamController<SharedChecklist?> result;
    Timer? leaseCheck;
    var stopped = false;
    var finished = false;
    var verifying = false;
    var established = false;
    String? pinnedGeneration;

    Future<void> releaseSubscriptions() async {
      leaseCheck?.cancel();
      await Future.wait(
        subscriptions.map((subscription) => subscription.cancel()),
      );
    }

    void fail(Object error) {
      if (stopped || finished) return;
      final failure = error is SharedFailure
          ? error
          : (error is FirebaseException ? _failure(error.code) : _offline);
      finished = true;
      listData = null;
      myMembership = null;
      items = null;
      members = null;
      unawaited(releaseSubscriptions());
      if (failure.code == 'permission-denied' || !_current) {
        result.addError(_denied);
      } else {
        result.add(null);
      }
    }

    bool acceptSnapshot(SnapshotMetadata metadata) {
      if (stopped || finished) return false;
      if (metadata.hasPendingWrites) return false;
      if (!metadata.isFromCache) return true;
      if (established) fail(_offline);
      return false;
    }

    void publish() {
      if (stopped || finished) return;
      if (!_current) {
        fail(_denied);
        return;
      }
      final info = listData;
      final me = myMembership;
      final visibleItems = items;
      final visibleMembers = members;
      if (info == null ||
          me == null ||
          visibleItems == null ||
          visibleMembers == null) {
        result.add(null);
        return;
      }
      established = true;
      result.add(
        SharedChecklist(
          id: listId,
          name: info['name'] as String,
          role: me['role'] as String,
          generation: me['generation'] as String,
          ownerUid: info['ownerUid'] as String,
          items: List.unmodifiable(visibleItems),
          members: List.unmodifiable(visibleMembers),
        ),
      );
    }

    void guard(Map<String, dynamic>? data) {
      if (data?['active'] != true) {
        fail(_denied);
      }
    }

    Future<void> verifyConnection() async {
      if (stopped || finished || verifying) return;
      verifying = true;
      try {
        final confirmed = await Future.wait([
          list.get(const GetOptions(source: Source.server)),
          membership.get(const GetOptions(source: Source.server)),
        ]).timeout(const Duration(seconds: 6));
        if (stopped || finished) return;
        guard(confirmed.first.data());
        guard(confirmed.last.data());
        if (finished) return;
        final generation = confirmed.last.data()?['generation'];
        if (pinnedGeneration != null && pinnedGeneration != generation) {
          fail(_denied);
        }
      } catch (error) {
        fail(error);
      } finally {
        verifying = false;
      }
    }

    Future<void> startWatching() async {
      try {
        await _ensureReady?.call();
        if (stopped) return;
        if (!_current) {
          fail(_denied);
          return;
        }
        subscriptions.add(
          list.snapshots(includeMetadataChanges: true).listen((snapshot) {
            if (!acceptSnapshot(snapshot.metadata)) return;
            listData = snapshot.data();
            guard(listData);
            publish();
          }, onError: fail),
        );
        subscriptions.add(
          membership.snapshots(includeMetadataChanges: true).listen((snapshot) {
            if (!acceptSnapshot(snapshot.metadata)) return;
            myMembership = snapshot.data();
            guard(myMembership);
            final generation = myMembership?['generation'];
            if (generation is! String ||
                (pinnedGeneration != null && pinnedGeneration != generation)) {
              fail(_denied);
            }
            if (finished) return;
            pinnedGeneration = generation as String;
            publish();
          }, onError: fail),
        );
        subscriptions.add(
          list
              .collection('items')
              .snapshots(includeMetadataChanges: true)
              .listen((snapshot) {
                if (!acceptSnapshot(snapshot.metadata)) return;
                try {
                  final ordered = snapshot.docs.toList()
                    ..sort((a, b) {
                      final order = ((a.data()['position'] as num?) ?? 0)
                          .compareTo((b.data()['position'] as num?) ?? 0);
                      return order == 0 ? a.id.compareTo(b.id) : order;
                    });
                  items = ordered.map(_item).toList(growable: false);
                  publish();
                } catch (error) {
                  fail(error);
                }
              }, onError: fail),
        );
        subscriptions.add(
          list
              .collection('members')
              .where('active', isEqualTo: true)
              .snapshots(includeMetadataChanges: true)
              .listen((snapshot) {
                if (!acceptSnapshot(snapshot.metadata)) return;
                members = [
                  for (final doc in snapshot.docs)
                    SharedMember(
                      id: doc.id,
                      role: doc.data()['role'] as String,
                      label: (doc.data()['label'] as String?) ?? '',
                    ),
                ];
                publish();
              }, onError: fail),
        );
        leaseCheck = Timer.periodic(const Duration(seconds: 15), (_) {
          unawaited(verifyConnection());
        });
      } catch (error) {
        fail(error);
      }
    }

    result = StreamController(
      onListen: () => unawaited(startWatching()),
      onCancel: () async {
        stopped = true;
        await releaseSubscriptions();
      },
    );
    return result.stream;
  }

  static final _validId = RegExp(r'^[A-Za-z0-9_-]{1,100}$');

  static SharedItem _item(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    return SharedItem(
      id: doc.id,
      name: data['name'] as String,
      quantity: data['quantity'] as int,
      category: data['category'] as String,
      returnTarget: data['returnTarget'] as bool,
      returnOnly: data['returnOnly'] as bool,
      departureChecked: data['departureChecked'] as bool,
      returnChecked: data['returnChecked'] as bool,
      departureRevision: data['departureRevision'] as int,
      returnRevision: data['returnRevision'] as int,
    );
  }

  @override
  Future<Map<String, Object?>> call(
    String action,
    Map<String, Object?> data,
  ) async {
    if (!_current) throw _denied;
    // Android can report an aborted Dart callback as a generic native error.
    // Preserve the reason, but always throw inside the transaction to roll back.
    SharedFailure? cause;
    try {
      await _ensureReady?.call();
      if (!_current) throw _denied;
      final response = await _db.runTransaction<Map<String, Object?>>((
        transaction,
      ) async {
        cause = null;
        try {
          if (!_current) throw _denied;
          final result = await _SparkTransaction(
            _db,
            transaction,
            _ownerId,
            data,
          ).execute(action);
          if (!_current) throw _denied;
          return result;
        } on SharedFailure catch (error) {
          cause = error;
          rethrow;
        } on FirebaseException catch (error) {
          cause = _failure(error.code);
          rethrow;
        }
      }, timeout: const Duration(seconds: 18));
      if (!_current) throw _denied;
      return response;
    } on FirebaseException catch (error) {
      if (!_current) throw _denied;
      final failure = cause ?? _failure(error.code);
      if ((action == 'acceptInvite' || action == 'previewInvite') &&
          failure.code == 'permission-denied') {
        throw _failure('failed-precondition');
      }
      throw failure;
    }
  }

  static SharedFailure _failure(String code) => switch (code) {
    'permission-denied' || 'unauthenticated' => _denied,
    'unavailable' ||
    'deadline-exceeded' ||
    'network-request-failed' => SharedFailure(_offline.message, code: code),
    'aborted' => SharedFailure('다른 변경이 먼저 반영됐어요. 현재 상태를 확인해주세요.', code: code),
    'failed-precondition' ||
    'not-found' => SharedFailure('만료되거나 사용할 수 없는 초대 또는 목록이에요.', code: code),
    'resource-exhausted' => SharedFailure('인원·항목·요청 한도에 도달했어요.', code: code),
    'invalid-argument' => SharedFailure('입력 내용을 확인해주세요.', code: code),
    'already-exists' => SharedFailure('이미 처리한 요청이에요. 화면을 갱신해주세요.', code: code),
    _ => SharedFailure('공유 요청을 확인하지 못했어요. 다시 시도해주세요.', code: code),
  };
}
