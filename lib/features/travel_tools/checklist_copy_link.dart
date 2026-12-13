import 'dart:convert';
import 'dart:math';

enum ChecklistCopyLinkIssue { malformed, unsupported, empty }

class ChecklistCopyLink {
  ChecklistCopyLink._(this.name, this.items, this.requestKey);

  final String name;
  final List<({String name, int quantity})> items;
  final String requestKey;

  static const prefix = 'chaenggyeotshot://copy/';
  static const maxLinkLength = 32768;
  static const maxItems = 100;
  static const _tooLong =
      '목록이 너무 길어 복사 링크를 만들 수 없어요. 이름을 줄이거나 준비물을 나누어 공유해주세요.';
  static final _fragment = RegExp(r'^[A-Za-z0-9_-]+$');
  static final _copyId = RegExp(r'^[0-9a-f]{32}$');
  static final _random = Random.secure();

  static bool _validName(String name) =>
      name.isNotEmpty && name == name.trim() && !name.contains('\u0000');

  static String create(String name, List<({String name, int quantity})> items) {
    if (items.isEmpty || items.length > maxItems) {
      throw const FormatException('복사할 준비물을 1~100개 선택해주세요.');
    }
    // Bound allocations before constructing the complete UTF-8 payload.
    final nameLength = items.fold(
      name.length,
      (sum, row) => sum + row.name.length,
    );
    if (nameLength > maxLinkLength * 3 ~/ 4) {
      throw const FormatException(_tooLong);
    }
    if (!_validName(name) ||
        items.any((item) => !_validName(item.name) || item.quantity < 1)) {
      throw const FormatException('목록 이름과 준비물 이름·수량을 확인해주세요.');
    }
    final id = List.generate(
      16,
      (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final bytes = utf8.encode(
      jsonEncode([
        1,
        id,
        name,
        [
          for (final item in items) [item.name, item.quantity],
        ],
      ]),
    );
    final encoded = base64Url.encode(bytes).replaceAll('=', '');
    final link = '$prefix#$encoded';
    if (link.length > maxLinkLength) throw const FormatException(_tooLong);
    return link;
  }

  static ChecklistCopyLink? parse(String raw) => inspect(raw).link;

  static ({ChecklistCopyLink? link, ChecklistCopyLinkIssue? issue}) inspect(
    String raw,
  ) {
    const malformed = (link: null, issue: ChecklistCopyLinkIssue.malformed);
    const unsupported = (link: null, issue: ChecklistCopyLinkIssue.unsupported);
    if (raw.length > maxLinkLength) return malformed;
    if (!raw.startsWith('$prefix#')) {
      if (!raw.startsWith(prefix) && Uri.tryParse(raw)?.hasScheme == true) {
        return unsupported;
      }
      return malformed;
    }
    final encoded = raw.substring(prefix.length + 1);
    if (!_fragment.hasMatch(encoded)) return malformed;
    try {
      final bytes = base64Url.decode(base64Url.normalize(encoded));
      final value = jsonDecode(utf8.decode(bytes));
      if (value is! List || value.length != 4) return malformed;
      final [version, id, name, rows] = value;
      if (version is! int ||
          id is! String ||
          !_copyId.hasMatch(id) ||
          name is! String ||
          !_validName(name) ||
          rows is! List ||
          rows.length > maxItems) {
        return malformed;
      }
      if (version != 1) return unsupported;
      if (rows.isEmpty) {
        return (link: null, issue: ChecklistCopyLinkIssue.empty);
      }
      final items = <({String name, int quantity})>[];
      for (final row in rows) {
        if (row case [String itemName, int quantity]
            when quantity > 0 && _validName(itemName)) {
          items.add((name: itemName, quantity: quantity));
        } else {
          return malformed;
        }
      }
      return (
        link: ChecklistCopyLink._(name, List.unmodifiable(items), 'copy-$id'),
        issue: null,
      );
    } on FormatException {
      return malformed;
    }
  }
}
