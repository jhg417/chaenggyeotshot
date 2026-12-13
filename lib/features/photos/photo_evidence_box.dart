/// Location of one visibly identified object in the analysis image.
/// Coordinates are y/x edges in [0, 1000], measured from the displayed image.
class PhotoEvidenceBox {
  const PhotoEvidenceBox._(this.top, this.left, this.bottom, this.right);

  final int top, left, bottom, right;

  static PhotoEvidenceBox? fromJson(Object? value) {
    if (value is! List ||
        value.length != 4 ||
        !value.every((edge) => edge is int && edge >= 0 && edge <= 1000)) {
      return null;
    }
    final [top, left, bottom, right] = value.cast<int>();
    if (top >= bottom || left >= right) return null;
    return PhotoEvidenceBox._(top, left, bottom, right);
  }

  List<int> toJson() => [top, left, bottom, right];
}
