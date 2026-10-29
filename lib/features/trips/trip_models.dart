class Trip {
  const Trip({required this.id, required this.name, this.itemCount = 0});
  final int id;
  final String name;
  final int itemCount;
}

class PackingItem {
  const PackingItem({
    required this.id,
    required this.tripId,
    required this.name,
    required this.quantity,
    required this.memo,
  });
  final int id;
  final int tripId;
  final String name;
  final int quantity;
  final String memo;
}
