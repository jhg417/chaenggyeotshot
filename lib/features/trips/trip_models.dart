enum ChecklistStage { departure, returning }

class Trip {
  const Trip({
    required this.id,
    required this.name,
    this.itemCount = 0,
    this.completedCount = 0,
    int? departureItemCount,
    int? returnItemCount,
    this.returnCompletedCount = 0,
  }) : departureItemCount = departureItemCount ?? itemCount,
       returnItemCount = returnItemCount ?? itemCount;
  final int id;
  final String name;
  final int itemCount;
  final int completedCount;
  final int departureItemCount;
  final int returnItemCount;
  final int returnCompletedCount;
}

class PackingItem {
  const PackingItem({
    required this.id,
    required this.tripId,
    required this.name,
    required this.quantity,
    required this.memo,
    this.departureChecked = false,
    this.returnChecked = false,
    this.returnTarget = true,
    this.isReturnOnly = false,
  });
  final int id;
  final int tripId;
  final String name;
  final int quantity;
  final String memo;
  final bool departureChecked;
  final bool returnChecked;
  final bool returnTarget;
  final bool isReturnOnly;
  bool isTargetFor(ChecklistStage stage) =>
      stage == ChecklistStage.departure ? !isReturnOnly : returnTarget;
  bool isCheckedFor(ChecklistStage stage) =>
      stage == ChecklistStage.departure ? departureChecked : returnChecked;
}
