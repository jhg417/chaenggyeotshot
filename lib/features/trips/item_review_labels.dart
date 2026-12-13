import 'trip_models.dart';

/// Distinguishes duplicate names using the full, unfiltered snapshot order.
Map<int, String> duplicateItemQualifiers(List<PackingItem> items) {
  final names = <String, int>{};
  final memos = <(String, String), int>{};
  for (final item in items) {
    names.update(item.name, (n) => n + 1, ifAbsent: () => 1);
    memos.update(
      (item.name, item.memo.trim()),
      (n) => n + 1,
      ifAbsent: () => 1,
    );
  }
  final qualifiers = <int, String>{};
  for (final (index, item) in items.indexed) {
    if (names[item.name] == 1) continue;
    final memo = item.memo.trim();
    qualifiers[item.id] = memo.isNotEmpty && memos[(item.name, memo)] == 1
        ? memo
        : '항목 ${index + 1}';
  }
  // A literal memo can equal another row's generated label. Number the whole
  // group so replacing one collision cannot collide with a third row's memo.
  final used = <String, Set<String>>{};
  final collisions = <String>{};
  for (final item in items) {
    final qualifier = qualifiers[item.id];
    if (qualifier != null &&
        !used.putIfAbsent(item.name, () => <String>{}).add(qualifier)) {
      collisions.add(item.name);
    }
  }
  for (final (index, item) in items.indexed) {
    if (collisions.contains(item.name)) {
      qualifiers[item.id] = '항목 ${index + 1}';
    }
  }
  return qualifiers;
}
