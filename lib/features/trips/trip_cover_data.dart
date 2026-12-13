import 'dart:typed_data';

/// A bounded, offline copy of the cover chosen on the create-trip form.
class TripCoverData {
  const TripCoverData(this.bytes, {this.credit = '', this.landmarkName});
  // Only used while choosing a new cover. Saved photos keep their original credit.
  final String? landmarkName;
  static const maxBytes = 850000;
  final Uint8List bytes;
  final String credit;
}
