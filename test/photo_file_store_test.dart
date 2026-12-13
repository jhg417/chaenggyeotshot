import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;

import 'support/samsung_jpeg_fixture.dart';

const _token = '0123456789abcdef0123456789abcdef0123456789abcdef';
const _other = 'abcdef0123456789abcdef0123456789abcdef0123456789';
const _limit = 20 * 1024 * 1024;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temporary;
  late PhotoFileStore store;
  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('photo-store-');
    store = PhotoFileStore(Directory(p.join(temporary.path, 'app')));
  });
  tearDown(() async {
    if (!p.isWithin(Directory.systemTemp.path, temporary.absolute.path) ||
        !p.basename(temporary.path).startsWith('photo-store-')) {
      throw StateError('Unexpected photo test directory');
    }
    await temporary.delete(recursive: true);
  });

  test(
    'imports actual PNG bytes and publishes without touching source',
    () async {
      final original = File(p.join(temporary.path, 'wrong-extension.jpg'));
      final bytes = _png();
      await original.writeAsBytes(bytes);
      final info = await store.importPhoto(
        XFile(original.path, mimeType: 'image/jpeg'),
        _token,
      );
      expect(info.mimeType, 'image/png');
      expect(info.byteLength, bytes.length);
      expect((info.width, info.height), (1, 1));
      expect(await store.stagingFile(_token).readAsBytes(), bytes);
      await store.publish(_token);
      expect(await store.stagingFile(_token).exists(), isFalse);
      expect(await store.objectFile(_token).readAsBytes(), bytes);
      await store.publish(
        _token,
      ); // DB confirmation can retry after publication.
      await store.discard(
        _token,
      ); // Late cancellation must not remove an object.
      expect(await store.objectFile(_token).readAsBytes(), bytes);
      expect(await original.readAsBytes(), bytes);
    },
  );

  test(
    'imports JPEG and static WebP independently of extension and MIME',
    () async {
      for (final fixture in [
        (_jpeg, 'image/jpeg', 2),
        (_webp, 'image/webp', 1),
      ]) {
        final (encoded, mime, width) = fixture;
        final info = await store.importPhoto(
          XFile.fromData(
            base64Decode(encoded),
            mimeType: 'application/octet-stream',
          ),
          _token,
        );
        expect(info.mimeType, mime);
        expect((info.width, info.height), (width, 1));
        await store.discard(_token);
      }
    },
  );

  test('imports a single JPEG with Samsung static metadata and preserves every source byte', () async {
    final bytes = samsungStillJpeg();
    final source = File(p.join(temporary.path, 'samsung.jpg'));
    await source.writeAsBytes(bytes);
    final info = await store.importPhoto(XFile(source.path), _token);
    expect(info.mimeType, 'image/jpeg');
    expect((info.width, info.height), (2, 1));
    expect(info.byteLength, bytes.length);
    await store.publish(_token);
    await store.validateStored(_photo(info));
    expect(await source.readAsBytes(), bytes);
    expect(await store.objectFile(_token).readAsBytes(), bytes);
  });

  test('rejects unknown or malformed JPEG trailers, motion data and concatenated photos', () async {
    final valid = samsungStillJpeg();
    final header =
        valid.length -
        8 -
        ByteData.sublistView(valid).getUint32(valid.length - 8, Endian.little);
    final badOffset = Uint8List.fromList(valid);
    ByteData.sublistView(badOffset)
        .setUint32(header + 16, 0xffffffff, Endian.little);
    final badLength = Uint8List.fromList(valid);
    ByteData.sublistView(badLength)
        .setUint32(header + 20, 0xffffffff, Endian.little);
    final duplicateRange = Uint8List.fromList(valid);
    duplicateRange.setRange(
      header + 24,
      header + 36,
      valid.sublist(header + 12, header + 24),
    );
    final extraCount = Uint8List.fromList(valid);
    ByteData.sublistView(extraCount).setUint32(header + 8, 4, Endian.little);
    final wrongName = samsungStillJpeg(
      fields: [(0x0a01, 'MotionPhoto_Data', '123')],
    );
    for (final bytes in <Uint8List>[
      badOffset,
      badLength,
      duplicateRange,
      extraCount,
      wrongName,
      valid.sublist(0, valid.length - 1),
      Uint8List.fromList([...base64Decode(_jpeg), ...valid]),
      samsungStillJpeg(fields: [(0x0a30, 'MotionPhoto_Data', '123')]),
      samsungStillJpeg(fields: [(0x0a01, 'Image_UTC_Data', 'not-a-number')]),
      Uint8List.fromList([
        ...base64Decode(_jpeg),
        ...ascii.encode('unrecognized SEFT'),
      ]),
    ]) {
      await expectLater(
        store.importPhoto(XFile.fromData(bytes), _token),
        throwsA(isA<PhotoFailure>()),
      );
      expect(await store.stagingFile(_token).exists(), isFalse);
    }
  });

  test(
    'rejects empty, oversized and growing streams with no candidate',
    () async {
      for (final input in <XFile>[
        XFile.fromData(Uint8List(0)),
        XFile.fromData(Uint8List(1), length: _limit + 1),
        _StreamFile(_png().length, () async* {
          yield _png();
          yield Uint8List(_limit);
        }),
      ]) {
        await expectLater(
          store.importPhoto(input, _token),
          throwsA(isA<PhotoFailure>()),
        );
        expect(await store.stagingFile(_token).exists(), isFalse);
        expect(
          await File(
            p.join(p.dirname(store.stagingFile(_token).path), '$_token.part'),
          ).exists(),
          isFalse,
        );
      }
    },
  );

  test(
    'accepts exactly 20MiB and preserves intrinsic size above preview size',
    () async {
      final bytes = _png(width: 2049, paddingTo: _limit);
      final info = await store.importPhoto(XFile.fromData(bytes), _token);
      expect(info.byteLength, _limit);
      expect((info.width, info.height), (2049, 1));
    },
  );

  test(
    'rejects unsupported, animated, oversized pixel and corrupt images',
    () async {
      final cases = <Uint8List>[
        Uint8List.fromList(ascii.encode('GIF89a pretend image')),
        Uint8List.fromList([0xff, 0xd8, 0xff, 0x00]),
        _png(animated: true),
        _png(width: 10001, height: 5000, headerOnly: true),
        _webpAnimationHeader(),
        _png().sublist(0, 40),
        base64Decode(_jpeg).sublist(0, base64Decode(_jpeg).length - 2),
        Uint8List.fromList([...base64Decode(_jpeg), ...base64Decode(_jpeg)]),
      ];
      for (final bytes in cases) {
        await expectLater(
          store.importPhoto(XFile.fromData(bytes), _token),
          throwsA(isA<PhotoFailure>()),
        );
        expect(await store.stagingFile(_token).exists(), isFalse);
      }
    },
  );

  test('failed source stream closes and removes partial copy', () async {
    final source = _StreamFile(100, () async* {
      yield _png();
      throw const FileSystemException('test read failed');
    });
    await expectLater(
      store.importPhoto(source, _token),
      throwsA(isA<PhotoFailure>()),
    );
    expect(
      await Directory(p.dirname(store.stagingFile(_token).path))
          .list()
          .toList(),
      isEmpty,
    );
    await store.importPhoto(XFile.fromData(_png()), _token);
    expect(await store.stagingFile(_token).exists(), isTrue);
  });

  test('rejects traversal tokens before creating files', () async {
    for (final token in [
      '../outside',
      '/outside',
      r'..\outside',
      'A' * 48,
      'a' * 47,
      '$_token.img',
    ]) {
      await expectLater(
        store.importPhoto(XFile.fromData(_png()), token),
        throwsA(isA<PhotoFailure>()),
      );
      expect(() => store.objectFile(token), throwsA(isA<PhotoFailure>()));
    }
    expect(await Directory(p.join(temporary.path, 'app')).exists(), isFalse);
    final tokens = List.generate(50, (_) => newPhotoToken());
    expect(tokens.toSet(), hasLength(50));
    expect(
      tokens.every((token) => RegExp(r'^[0-9a-f]{48}$').hasMatch(token)),
      isTrue,
    );
  });

  test(
    'cleanup protects references and pending tokens and ignores unknown files',
    () async {
      await store.importPhoto(XFile.fromData(_png()), _token);
      await store.publish(_token);
      await store.importPhoto(XFile.fromData(_png()), _other);
      final orphan = 'b' * 48;
      await store.importPhoto(XFile.fromData(_png()), orphan);
      await store.publish(orphan);
      final unknown = File(
        p.join(p.dirname(store.objectFile(_token).path), 'user-original.jpg'),
      );
      await unknown.writeAsString('original');
      final nested = Directory(p.join(p.dirname(unknown.path), 'nested'));
      await nested.create();
      final nestedFile = File(p.join(nested.path, '$orphan.img'));
      await nestedFile.writeAsString('nested');
      await store.cleanup({_token, _other, '../outside'});
      expect(await store.objectFile(_token).exists(), isTrue);
      expect(await store.stagingFile(_other).exists(), isTrue);
      expect(await store.objectFile(orphan).exists(), isFalse);
      expect(await unknown.readAsString(), 'original');
      expect(await nestedFile.readAsString(), 'nested');
    },
  );

  test('stored validation rejects missing, altered and corrupt file without deletion', () async {
    final info = await store.importPhoto(XFile.fromData(_png()), _token);
    await store.publish(_token);
    final photo = _photo(info);
    await store.validateStored(photo);
    await store.objectFile(_token).writeAsBytes(_png(width: 2));
    await expectLater(
      store.validateStored(photo),
      throwsA(isA<PhotoFailure>()),
    );
    await store
        .objectFile(_token)
        .writeAsBytes(List.filled(info.byteLength, 0));
    await expectLater(
      store.validateStored(photo),
      throwsA(isA<PhotoFailure>()),
    );
    expect(await store.objectFile(_token).exists(), isTrue);
    await store.objectFile(_token).delete();
    await expectLater(
      store.validateStored(photo),
      throwsA(isA<PhotoFailure>()),
    );
  });

  test('reused token cannot overwrite a staged or published file', () async {
    final original = _png();
    await store.importPhoto(XFile.fromData(original), _token);
    await expectLater(
      store.importPhoto(XFile.fromData(_png(width: 2)), _token),
      throwsA(isA<PhotoFailure>()),
    );
    expect(await store.stagingFile(_token).readAsBytes(), original);
    await store.publish(_token);
    await expectLater(
      store.importPhoto(XFile.fromData(_png(width: 2)), _token),
      throwsA(isA<PhotoFailure>()),
    );
    expect(await store.objectFile(_token).readAsBytes(), original);
  });

  test(
    'linked private directory is rejected without changing its target',
    () async {
      final app = Directory(p.join(temporary.path, 'app'));
      final outside = Directory(p.join(temporary.path, 'originals'));
      await app.create();
      await outside.create();
      final original = File(p.join(outside.path, '$_token.ready'));
      await original.writeAsString('keep original');
      final link = Link(p.join(app.path, 'photos'));
      try {
        await link.create(outside.path);
      } on FileSystemException {
        markTestSkipped('Host does not permit creation of test symbolic links');
        return;
      }
      try {
        await expectLater(
          store.importPhoto(XFile.fromData(_png()), _token),
          throwsA(isA<PhotoFailure>()),
        );
        await expectLater(store.cleanup({}), throwsA(isA<PhotoFailure>()));
        expect(await original.readAsString(), 'keep original');
      } finally {
        await link.delete();
      }
    },
  );

  test('one remaining slot opens a single gallery picker, retaining cancel and metadata settings', () async {
    final picker = _Picker();
    final gateway = ImagePickerPhotoGateway(picker: picker);
    expect(await gateway.selectMany(1), isEmpty);
    expect(picker.lastSource, ImageSource.gallery);
    expect(picker.fullMetadata, isFalse);
    picker.singleResult = XFile('replacement.png');
    expect((await gateway.selectMany(1)).single.path, 'replacement.png');
  });

  test(
    'native gateway preserves cancellation and translates platform failures',
    () async {
      final picker = _Picker();
      final gateway = ImagePickerPhotoGateway(picker: picker);
      expect(await gateway.pick(PhotoSource.gallery), isNull);
      expect(picker.lastSource, ImageSource.gallery);
      expect(picker.fullMetadata, isFalse);
      picker.error = PlatformException(code: 'camera_access_denied');
      await expectLater(
        gateway.pick(PhotoSource.camera),
        throwsA(isA<PhotoFailure>()),
      );
      picker.error = PlatformException(code: 'no_available_camera');
      await expectLater(
        gateway.pick(PhotoSource.camera),
        throwsA(isA<PhotoFailure>()),
      );
      picker.error = null;
      picker.lost = LostDataResponse(
        files: [XFile('one'), XFile('two')],
        type: RetrieveType.image,
      );
      await expectLater(gateway.recover(), throwsA(isA<PhotoFailure>()));
      picker.lost = LostDataResponse(
        files: [XFile('one')],
        type: RetrieveType.image,
      );
      expect((await gateway.recover())?.path, 'one');
      picker.lost = LostDataResponse.empty();
      expect(await gateway.recover(), isNull);
    },
  );
}

StagePhoto _photo(PhotoImageInfo info) => StagePhoto(
  id: _token,
  ownerId: 'owner',
  tripId: 1,
  stage: ChecklistStage.departure,
  source: PhotoSource.gallery,
  addedAtUtcMs: 1,
  utcOffsetMinutes: 540,
  info: info,
);

class _StreamFile extends XFile {
  _StreamFile(this.reportedLength, this.stream) : super.fromData(Uint8List(0));
  final int reportedLength;
  final Stream<Uint8List> Function() stream;
  @override
  Future<int> length() async => reportedLength;
  @override
  Stream<Uint8List> openRead([int? start, int? end]) => stream();
}

class _Picker extends ImagePicker {
  ImageSource? lastSource;
  XFile? singleResult;
  bool? fullMetadata;
  PlatformException? error;
  LostDataResponse lost = LostDataResponse.empty();
  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    lastSource = source;
    fullMetadata = requestFullMetadata;
    if (error != null) throw error!;
    return singleResult;
  }

  @override
  Future<LostDataResponse> retrieveLostData() async => lost;
}

// Synthetic PNG fixtures contain no user photos. CRCs and chunks are valid.
Uint8List _png({
  int width = 1,
  int height = 1,
  bool animated = false,
  bool headerOnly = false,
  int? paddingTo,
}) {
  final header = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8)
    ..setUint8(9, 6);
  final chunks = <List<int>>[
    [137, 80, 78, 71, 13, 10, 26, 10],
    _chunk('IHDR', header.buffer.asUint8List()),
    if (animated)
      _chunk('acTL', (ByteData(8)..setUint32(0, 1)).buffer.asUint8List()),
    _chunk(
      'IDAT',
      zlib.encode(Uint8List(headerOnly ? 5 : height * (1 + width * 4))),
    ),
  ];
  final beforeEnd = chunks.fold(0, (length, bytes) => length + bytes.length);
  if (paddingTo != null) {
    chunks.add(_chunk('paDd', Uint8List(paddingTo - beforeEnd - 24)));
  }
  chunks.add(_chunk('IEND', []));
  return Uint8List.fromList(chunks.expand((bytes) => bytes).toList());
}

List<int> _chunk(String name, List<int> content) {
  final bytes = Uint8List(12 + content.length);
  ByteData.sublistView(bytes).setUint32(0, content.length);
  bytes.setRange(4, 8, ascii.encode(name));
  bytes.setRange(8, 8 + content.length, content);
  var crc = 0xffffffff;
  for (var index = 4; index < 8 + content.length; index++) {
    crc ^= bytes[index];
    for (var bit = 0; bit < 8; bit++) {
      crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xedb88320 : crc >> 1;
    }
  }
  ByteData.sublistView(bytes).setUint32(8 + content.length, crc ^ 0xffffffff);
  return bytes;
}

Uint8List _webpAnimationHeader() {
  final bytes = Uint8List(30);
  bytes.setRange(0, 4, ascii.encode('RIFF'));
  ByteData.sublistView(bytes).setUint32(4, 22, Endian.little);
  bytes.setRange(8, 16, ascii.encode('WEBPVP8X'));
  ByteData.sublistView(bytes).setUint32(16, 10, Endian.little);
  bytes[20] = 2;
  return bytes;
}

// 2x1 teal JPEG generated with System.Drawing and a 1x1 static WebP fixture.
const _jpeg =
    '/9j/4AAQSkZJRgABAQEAYABgAAD/2wBDAAMCAgMCAgMDAwMEAwMEBQgFBQQEBQoHBwYIDAoMDAsKCwsNDhIQDQ4RDgsLEBYQERMUFRUVDA8XGBYUGBIUFRT/2wBDAQMEBAUEBQkFBQkUDQsNFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBT/wAARCAABAAIDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwDxqiiivuz+VD//2Q==';
const _webp = 'UklGRiIAAABXRUJQVlA4IBYAAAAwAQCdASoBAAEADsD+JaQAA3AAAAAA';
