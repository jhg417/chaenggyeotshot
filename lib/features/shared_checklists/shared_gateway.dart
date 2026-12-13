abstract interface class SharedChecklistGateway {
  Stream<List<SharedListSummary>> watchLists();
  Stream<SharedChecklist?> watchList(String listId);
  Future<Map<String, Object?>> call(String action, Map<String, Object?> data);
  String inviteLink(String token);
  String? parseInviteLink(String input);
}

typedef SharedGatewayFactory = SharedChecklistGateway Function(
  String ownerId,
  bool Function() isSessionCurrent,
);

class SharedFailure implements Exception {
  const SharedFailure(this.message, {this.code = 'unknown'});

  final String message;
  final String code;
}

class SharedListSummary {
  const SharedListSummary({
    required this.id,
    required this.name,
    required this.role,
    required this.generation,
  });

  final String id, name, role, generation;
}

class SharedChecklist {
  const SharedChecklist({
    required this.id,
    required this.name,
    required this.role,
    required this.generation,
    required this.ownerUid,
    required this.items,
    required this.members,
  });

  final String id, name, role, generation, ownerUid;
  final List<SharedItem> items;
  final List<SharedMember> members;
}

class SharedMember {
  const SharedMember({required this.id, required this.role, this.label = ''});

  final String id, role, label;
}

class SharedItem {
  const SharedItem({
    required this.id,
    required this.name,
    required this.quantity,
    required this.category,
    required this.returnTarget,
    required this.returnOnly,
    required this.departureChecked,
    required this.returnChecked,
    required this.departureRevision,
    required this.returnRevision,
  });

  final String id, name, category;
  final int quantity, departureRevision, returnRevision;
  final bool returnTarget, returnOnly, departureChecked, returnChecked;
}

class SharedInviteAddress {
  const SharedInviteAddress(this.host);

  final String host;
  static const path = '/invite/';
  static final _token = RegExp(r'^[A-Za-z0-9_-]{43}$');

  String build(String token) {
    if (!_token.hasMatch(token)) {
      throw const FormatException('Invalid invitation');
    }
    return Uri(
      scheme: 'https',
      host: host,
      path: path,
      fragment: token,
    ).toString();
  }

  String? parse(String input) {
    if (input.length > 2048) return null;
    final uri = Uri.tryParse(input.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host != host ||
        uri.hasPort ||
        uri.userInfo.isNotEmpty ||
        uri.path != path ||
        uri.hasQuery ||
        !_token.hasMatch(uri.fragment)) {
      return null;
    }
    return uri.fragment;
  }
}
