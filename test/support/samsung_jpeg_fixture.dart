import 'dart:convert';
import 'dart:typed_data';

// Synthetic 2x1 image and numeric metadata, never a user photograph.
Uint8List samsungStillJpeg({
  List<(int, String, String)> fields = const [
    (0x0a01, 'Image_UTC_Data', '1000000000000'),
    (0x0aa1, 'MCC_Data', '000'),
    (0x0c61, 'Camera_Capture_Mode_Info', '0'),
  ],
}) {
  final image = base64Decode(_jpeg);
  final records = [
    for (final (type, name, value) in fields)
      Uint8List.fromList([
        ...(ByteData(8)
              ..setUint16(2, type, Endian.little)
              ..setUint32(4, name.length, Endian.little))
            .buffer
            .asUint8List(),
        ...ascii.encode(name),
        ...ascii.encode(value),
      ]),
  ];
  final header = ByteData(12 + fields.length * 12 + 8);
  header.buffer.asUint8List().setRange(0, 4, ascii.encode('SEFH'));
  header.setUint32(4, 107, Endian.little);
  header.setUint32(8, fields.length, Endian.little);
  var remaining = records.fold(0, (total, record) => total + record.length);
  for (var i = 0; i < fields.length; i++) {
    header.setUint16(12 + i * 12 + 2, fields[i].$1, Endian.little);
    header.setUint32(12 + i * 12 + 4, remaining, Endian.little);
    header.setUint32(12 + i * 12 + 8, records[i].length, Endian.little);
    remaining -= records[i].length;
  }
  header.setUint32(
    header.lengthInBytes - 8,
    header.lengthInBytes - 8,
    Endian.little,
  );
  header.buffer.asUint8List().setRange(
    header.lengthInBytes - 4,
    header.lengthInBytes,
    ascii.encode('SEFT'),
  );
  return Uint8List.fromList([
    ...image,
    ...records.expand((record) => record),
    ...header.buffer.asUint8List(),
  ]);
}

const _jpeg =
    '/9j/4AAQSkZJRgABAQEAYABgAAD/2wBDAAMCAgMCAgMDAwMEAwMEBQgFBQQEBQoHBwYIDAoMDAsKCwsNDhIQDQ4RDgsLEBYQERMUFRUVDA8XGBYUGBIUFRT/2wBDAQMEBAUEBQkFBQkUDQsNFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBT/wAARCAABAAIDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwDxqiiivuz+VD//2Q==';
