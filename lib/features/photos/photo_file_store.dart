import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;

import 'photo_models.dart';
import '../storage/storage_failure.dart';
import '../storage/storage_health.dart';

const _maximumBytes = 20 * 1024 * 1024;
const _maximumPixels = 50 * 1000 * 1000;
const _previewSide = 2048;
final _tokenPattern = RegExp(r'^[0-9a-f]{48}$');
final _stagingPattern = RegExp(r'^([0-9a-f]{48})\.(part|ready)$');
final _objectPattern = RegExp(r'^([0-9a-f]{48})\.img$');
typedef VoidPhotoLease = void Function();

String newPhotoToken() {
  final random = Random.secure();
  return List.generate(
    24,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

class PhotoFileStore {
  PhotoFileStore(Directory root, {this.storageHealth})
    : _root = Directory(p.normalize(root.absolute.path)),
      _records = false;
  PhotoFileStore._recordCopies(PhotoFileStore source)
    : _root = source._root,
      storageHealth = source.storageHealth,
      _records = true;

  final Directory _root;
  final bool _records;
  final StorageHealth? storageHealth;

  /// The marker lock is released before file IO or a repository is awaited.
  Future<T> _write<T>(Future<T> Function() action) async {
    try {
      Future<T> work() async {
        try {
          return await action();
        } on PhotoFailure catch (failure) {
          if (failure.storageFailure != null) throw failure.storageFailure!;
          rethrow;
        }
      }

      final health = storageHealth;
      return health == null
          ? await work()
          : await health.run(
              work,
              write: true,
              isBenign: (e) => e is PhotoFailure,
            );
    } on StorageFailure catch (failure) {
      throw PhotoFailure(failure.message, storageFailure: failure);
    }
  }

  static final _sourceGates = <String, _PhotoFileGate>{};
  static final _leases = <String, Map<String, int>>{};

  /// Protects uncommitted objects as well as current sources across all stores.
  VoidPhotoLease pinIds(Iterable<String> ids) {
    final tokens = ids.toSet();
    final counts = _leases.putIfAbsent(storageKey, () => {});
    for (final id in tokens) {
      counts[id] = (counts[id] ?? 0) + 1;
    }
    var released = false;
    return () {
      if (released) return;
      released = true;
      for (final id in tokens) {
        final n = counts[id]!;
        if (n == 1) {
          counts.remove(id);
        } else {
          counts[id] = n - 1;
        }
      }
    };
  }

  Future<bool> sameBytes(File a, File b) async {
    RandomAccessFile? left, right;
    try {
      if (await a.length() != await b.length()) return false;
      left = await a.open();
      right = await b.open();
      while (true) {
        final x = await left.read(65536), y = await right.read(65536);
        if (x.length != y.length) return false;
        for (var i = 0; i < x.length; i++) {
          if (x[i] != y[i]) return false;
        }
        if (x.isEmpty) return true;
      }
    } on FileSystemException catch (error) {
      final failure = StorageFailure.classify(error, photo: true);
      throw PhotoFailure(failure.message, storageFailure: failure);
    } finally {
      await left?.close();
      await right?.close();
    }
  }

  String get storageKey => _records
      ? p.join(_root.path, 'photos', 'records')
      : p.join(_root.path, 'photos');
  PhotoFileStore recordCopies() => PhotoFileStore._recordCopies(this);
  Directory get _photos => Directory(storageKey);
  Directory get _staging => Directory(p.join(_photos.path, 'staging'));
  Directory get _objects => Directory(p.join(_photos.path, 'objects'));

  File stagingFile(String token) => _file(_staging, token, 'ready');
  File objectFile(String id) => _file(_objects, id, 'img');
  File _partFile(String token) => _file(_staging, token, 'part');

  File _file(Directory directory, String token, String suffix) {
    if (!_tokenPattern.hasMatch(token)) {
      throw const PhotoFailure('사진 식별자가 올바르지 않아요. 다시 선택해주세요.');
    }
    return File(p.join(directory.path, '$token.$suffix'));
  }

  Future<PhotoImageInfo> importPhoto(
    XFile input,
    String token,
  ) => _write(() async {
    final part = _partFile(token);
    final ready = stagingFile(token);
    var ownsPart = false;
    try {
      int inputLength;
      try {
        inputLength = await input.length();
      } catch (error) {
        final failure = StorageFailure.classify(error, photo: true);
        throw PhotoFailure(failure.message, storageFailure: failure);
      }
      _checkLength(inputLength);
      await _directory(_staging, create: true);
      if (await _type(part.path) != FileSystemEntityType.notFound ||
          await _type(ready.path) != FileSystemEntityType.notFound ||
          await _type(objectFile(token).path) !=
              FileSystemEntityType.notFound) {
        throw const PhotoFailure('이미 처리한 사진 요청이에요. 다시 선택해주세요.');
      }
      final output = await part.open(mode: FileMode.writeOnly);
      ownsPart = true;
      var copied = 0;
      try {
        await for (final chunk in input.openRead().handleError((Object error) {
          final failure = StorageFailure.classify(error, photo: true);
          throw PhotoFailure(failure.message, storageFailure: failure);
        })) {
          storageHealth?.ensureAvailable();
          copied += chunk.length;
          _checkLength(copied, allowEmpty: true);
          await output.writeFrom(chunk);
        }
        _checkLength(copied);
        await output.flush();
      } finally {
        await output.close();
      }
      final info = await _inspect(part);
      storageHealth?.ensureAvailable();
      await part.rename(ready.path);
      ownsPart = false;
      return info;
    } on PhotoFailure catch (error) {
      if (error.storageFailure != null) {
        await storageHealth?.reportFailure(error.storageFailure!);
      }
      rethrow;
    } catch (error) {
      final failure = StorageFailure.classify(error, write: true);
      await storageHealth?.reportFailure(failure);
      throw PhotoFailure(failure.message, storageFailure: failure);
    } finally {
      // Never remove a previously published object, even after a late cancel.
      if (ownsPart && (storageHealth?.canCleanup ?? true)) {
        await _bestEffortDelete(part);
      }
    }
  });

  Future<void> publish(String token) => _write(() async {
    final ready = stagingFile(token);
    final object = objectFile(token);
    try {
      await _directory(_staging, create: true);
      await _directory(_objects, create: true);
      final objectType = await _type(object.path);
      final readyType = await _type(ready.path);
      if (objectType == FileSystemEntityType.file &&
          readyType == FileSystemEntityType.notFound) {
        // Publication can have succeeded before the SQLite commit failed.
        await _inspect(object);
        return;
      }
      if (objectType != FileSystemEntityType.notFound ||
          readyType != FileSystemEntityType.file) {
        throw const PhotoFailure('사진 파일을 준비하지 못했어요. 다시 선택해주세요.');
      }
      await _inspect(ready);
      storageHealth?.ensureAvailable();
      await ready.rename(object.path);
    } on PhotoFailure {
      rethrow;
    } catch (error) {
      final failure = StorageFailure.classify(error, write: true);
      throw PhotoFailure(failure.message, storageFailure: failure);
    }
  });

  Future<void> discard(String token) async {
    if (!(storageHealth?.canCleanup ?? true)) return;
    await _write(() async {
      final ready = stagingFile(token);
      final part = _partFile(token);
      if (!await _directory(_staging, create: false)) return;
      await _deleteRegular(ready);
      await _deleteRegular(part);
    });
  }

  Future<void> cleanup(Set<String> protectedIds) => _sourceGate.run(() async {
    if (!(storageHealth?.canCleanup ?? true)) return;
    await _write(() async {
      for (final entry in [
        (_staging, _stagingPattern),
        (_objects, _objectPattern),
      ]) {
        final (directory, pattern) = entry;
        if (!await _directory(directory, create: false)) continue;
        await for (final entity in directory.list(followLinks: false)) {
          if (!(storageHealth?.canCleanup ?? true)) return;
          final match = pattern.firstMatch(p.basename(entity.path));
          if (match == null ||
              protectedIds.contains(match.group(1)) ||
              (_leases[storageKey]?[match.group(1)] ?? 0) > 0) {
            continue;
          }
          // Direct, recognized files only. No recursion, links or arbitrary IDs.
          await _deleteRegular(File(entity.path));
        }
      }
    });
  });

  _PhotoFileGate get _sourceGate =>
      _sourceGates.putIfAbsent(p.normalize(storageKey), _PhotoFileGate.new);

  /// Keeps current-photo cleanup from removing the source during an exact copy.
  /// The gate is shared by every store for the same trusted application root.
  Future<T> withPinnedSource<T>(
    StagePhoto photo,
    Future<T> Function(File source) action,
  ) => _sourceGate.run(() async {
    await validateStored(photo);
    return action(objectFile(photo.id));
  });

  Future<void> validateStored(StagePhoto photo) async {
    final file = objectFile(photo.id);
    try {
      if (!await _directory(_objects, create: false) ||
          await _type(file.path) != FileSystemEntityType.file) {
        throw const PhotoFailure(
          '보관한 사진 파일이 없어요. 사진을 다시 선택해주세요.',
          storageFailure: StorageFailure(StorageFailureCause.missingPhoto),
        );
      }
      final info = await _inspect(file);
      if (info.byteLength != photo.info.byteLength ||
          info.mimeType != photo.info.mimeType ||
          info.width != photo.info.width ||
          info.height != photo.info.height) {
        throw const PhotoFailure(
          '보관한 사진 정보를 확인해주세요. 사진을 다시 선택해주세요.',
          storageFailure: StorageFailure(StorageFailureCause.invalidPhoto),
        );
      }
    } on PhotoFailure {
      rethrow;
    } catch (error) {
      final failure = StorageFailure.classify(error, photo: true);
      throw PhotoFailure(failure.message, storageFailure: failure);
    }
  }

  Future<PhotoImageInfo> _inspect(File file) async {
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? image;
    try {
      _checkLength(await file.length());
      final builder = BytesBuilder(copy: false);
      var length = 0;
      await for (final chunk in file.openRead()) {
        length += chunk.length;
        _checkLength(length, allowEmpty: true);
        builder.add(chunk);
      }
      _checkLength(length);
      final bytes = builder.takeBytes();
      final mime = _sniff(bytes);
      buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final width = descriptor.width;
      final height = descriptor.height;
      if (width <= 0 || height <= 0 || width * height > _maximumPixels) {
        throw const PhotoFailure('사진은 5천만 화소 이하로 선택해주세요.');
      }
      final scale = min(1.0, _previewSide / max(width, height));
      codec = await descriptor.instantiateCodec(
        targetWidth: max(1, (width * scale).floor()),
        targetHeight: max(1, (height * scale).floor()),
      );
      if (codec.frameCount != 1) {
        throw const PhotoFailure('움직이는 사진은 사용할 수 없어요. 정지 사진을 선택해주세요.');
      }
      image = (await codec.getNextFrame()).image;
      return PhotoImageInfo(
        mimeType: mime,
        byteLength: length,
        width: width,
        height: height,
      );
    } on PhotoFailure catch (error) {
      throw PhotoFailure(
        error.message,
        storageFailure:
            error.storageFailure ??
            const StorageFailure(StorageFailureCause.invalidPhoto),
      );
    } on FileSystemException catch (error) {
      final failure = StorageFailure.classify(error, photo: true);
      throw PhotoFailure(failure.message, storageFailure: failure);
    } catch (_) {
      throw const PhotoFailure(
        '사진 형식을 읽을 수 없어요. 다른 사진을 선택해주세요.',
        storageFailure: StorageFailure(StorageFailureCause.invalidPhoto),
      );
    } finally {
      image?.dispose();
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
    }
  }

  // The caller supplies the trusted app root (Android may alias its ancestors).
  // Reject links at that root and throughout our private directories.
  Future<bool> _directory(Directory directory, {required bool create}) async {
    final atRoot = p.equals(directory.path, _root.path);
    if (!atRoot && !p.isWithin(_root.path, directory.path)) {
      throw const PhotoFailure('사진 보관 경로가 올바르지 않아요.');
    }
    if (!atRoot && !await _directory(directory.parent, create: create)) {
      return false;
    }
    final type = await _type(directory.path);
    if (type == FileSystemEntityType.directory) return true;
    if (type == FileSystemEntityType.notFound && create) {
      await directory.create(recursive: atRoot);
      return true;
    }
    if (type == FileSystemEntityType.notFound) return false;
    throw const PhotoFailure('사진 보관 폴더에 접근할 수 없어요. 다시 시도해주세요.');
  }

  Future<FileSystemEntityType> _type(String path) =>
      FileSystemEntity.type(path, followLinks: false);

  Future<void> _deleteRegular(File file) async {
    if (await _type(file.path) == FileSystemEntityType.file) {
      if (!(storageHealth?.canCleanup ?? true)) return;
      await file.delete();
    }
  }

  Future<void> _bestEffortDelete(File file) async {
    try {
      await _deleteRegular(file);
    } catch (_) {
      // A later protected cleanup can retry; keep the original import error.
    }
  }
}

void _checkLength(int length, {bool allowEmpty = false}) {
  if (length > _maximumBytes) {
    throw const PhotoFailure('사진은 20MiB 이하로 선택해주세요.');
  }
  if (length < 0 || (!allowEmpty && length == 0)) {
    throw const PhotoFailure('내용이 없는 사진이에요. 다른 사진을 선택해주세요.');
  }
}

class _PhotoFileGate {
  Future<void> _tail = Future<void>.value();
  Future<T> run<T>(Future<T> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }
}

String _sniff(Uint8List bytes) {
  if (bytes.length >= 3 &&
      bytes[0] == 0xff &&
      bytes[1] == 0xd8 &&
      bytes[2] == 0xff) {
    _validateJpeg(bytes);
    return 'image/jpeg';
  }
  if (_hasBytes(bytes, 0, [137, 80, 78, 71, 13, 10, 26, 10])) {
    var offset = 8;
    var hasHeader = false;
    var hasData = false;
    final view = ByteData.sublistView(bytes);
    while (offset + 12 <= bytes.length) {
      final length = view.getUint32(offset);
      final end = offset + 12 + length;
      if (end > bytes.length) break;
      final type = String.fromCharCodes(bytes.sublist(offset + 4, offset + 8));
      if (!hasHeader && (type != 'IHDR' || length != 13)) break;
      hasHeader = true;
      if (type == 'acTL' || type == 'fcTL' || type == 'fdAT') {
        throw const PhotoFailure('움직이는 사진은 사용할 수 없어요. 정지 사진을 선택해주세요.');
      }
      if (type == 'IDAT') hasData = true;
      if (type == 'IEND') {
        if (length == 0 && end == bytes.length && hasData) return 'image/png';
        break;
      }
      offset = end;
    }
    throw const PhotoFailure('PNG 사진이 손상되었어요. 다른 사진을 선택해주세요.');
  }
  if (_hasBytes(bytes, 0, [82, 73, 70, 70]) &&
      _hasBytes(bytes, 8, [87, 69, 66, 80]) &&
      bytes.length >= 20) {
    final view = ByteData.sublistView(bytes);
    if (view.getUint32(4, Endian.little) + 8 != bytes.length) {
      throw const PhotoFailure('WebP 사진이 손상되었어요. 다른 사진을 선택해주세요.');
    }
    var offset = 12;
    var imageChunks = 0;
    while (offset + 8 <= bytes.length) {
      final type = String.fromCharCodes(bytes.sublist(offset, offset + 4));
      final length = view.getUint32(offset + 4, Endian.little);
      final end = offset + 8 + length + (length % 2);
      if (end > bytes.length) break;
      if (type == 'VP8 ' || type == 'VP8L') imageChunks++;
      if (type == 'ANIM' ||
          type == 'ANMF' ||
          (type == 'VP8X' && length >= 1 && bytes[offset + 8] & 2 != 0)) {
        throw const PhotoFailure('움직이는 사진은 사용할 수 없어요. 정지 사진을 선택해주세요.');
      }
      offset = end;
    }
    if (offset == bytes.length && imageChunks == 1) return 'image/webp';
    throw const PhotoFailure('WebP 사진이 손상되었어요. 다른 사진을 선택해주세요.');
  }
  throw const PhotoFailure('JPEG, PNG 또는 정지 WebP 사진을 선택해주세요.');
}

void _validateJpeg(Uint8List bytes) {
  var offset = 2;
  var inScan = false;
  var frames = 0;
  final view = ByteData.sublistView(bytes);
  while (offset < bytes.length) {
    if (inScan) {
      while (offset < bytes.length && bytes[offset] != 0xff) {
        offset++;
      }
    }
    if (offset >= bytes.length || bytes[offset] != 0xff) break;
    while (offset < bytes.length && bytes[offset] == 0xff) {
      offset++;
    }
    if (offset >= bytes.length) break;
    final marker = bytes[offset++];
    if (inScan && (marker == 0 || (marker >= 0xd0 && marker <= 0xd7))) {
      continue;
    }
    inScan = false;
    if (marker == 0xd9) {
      if (frames == 1 &&
          (offset == bytes.length ||
              _hasStaticSamsungMetadata(bytes, offset))) {
        return;
      }
      break;
    }
    if (marker == 0xd8 || marker == 0 || (marker >= 0xd0 && marker <= 0xd7)) {
      break;
    }
    if (marker == 1) continue;
    if (offset + 2 > bytes.length) break;
    final length = view.getUint16(offset);
    if (length < 2 || offset + length > bytes.length) break;
    if (marker == 0xe2 && _hasBytes(bytes, offset + 2, [77, 80, 70, 0])) {
      throw const PhotoFailure('여러 장이 포함된 사진은 사용할 수 없어요. 사진 한 장을 선택해주세요.');
    }
    if (marker >= 0xc0 &&
        marker <= 0xcf &&
        marker != 0xc4 &&
        marker != 0xc8 &&
        marker != 0xcc) {
      frames++;
      if (frames > 1) break;
    }
    offset += length;
    inScan = marker == 0xda;
  }
  throw const PhotoFailure('JPEG 사진이 손상되었거나 여러 장이 포함되어 있어요. 다른 사진을 선택해주세요.');
}

// Samsung still JPEGs may append numeric SEF records after the image's EOI.
// Validate the complete trailer; do not accept arbitrary trailing bytes/video.
bool _hasStaticSamsungMetadata(Uint8List bytes, int imageEnd) {
  const fields = {
    0x0a01: 'Image_UTC_Data',
    0x0aa1: 'MCC_Data',
    0x0c61: 'Camera_Capture_Mode_Info',
  };
  final footer = bytes.length - 8;
  if (footer - imageEnd < 12 ||
      !_hasBytes(bytes, footer + 4, 'SEFT'.codeUnits)) {
    return false;
  }
  final view = ByteData.sublistView(bytes);
  final header = footer - view.getUint32(footer, Endian.little);
  if (header < imageEnd ||
      header + 12 > footer ||
      !_hasBytes(bytes, header, 'SEFH'.codeUnits)) {
    return false;
  }
  final count = view.getUint32(header + 8, Endian.little);
  if (count < 1 ||
      count > fields.length ||
      header + 12 + count * 12 != footer) {
    return false;
  }
  final ranges = <(int, int)>[];
  final seen = <int>{};
  for (var index = 0; index < count; index++) {
    final entry = header + 12 + index * 12;
    final type = view.getUint16(entry + 2, Endian.little);
    final name = fields[type];
    final start = header - view.getUint32(entry + 4, Endian.little);
    final length = view.getUint32(entry + 8, Endian.little);
    final end = start + length;
    if (name == null ||
        !seen.add(type) ||
        start < imageEnd ||
        length < 8 ||
        end > header) {
      return false;
    }
    if (view.getUint16(start + 2, Endian.little) != type ||
        view.getUint32(start + 4, Endian.little) != name.length ||
        !_hasBytes(bytes, start + 8, name.codeUnits)) {
      return false;
    }
    final payload = start + 8 + name.length;
    if (payload >= end || end - payload > 20) return false;
    for (var offset = payload; offset < end; offset++) {
      if (bytes[offset] < 48 || bytes[offset] > 57) return false;
    }
    ranges.add((start, end));
  }
  ranges.sort((a, b) => a.$1.compareTo(b.$1));
  var cursor = imageEnd;
  for (final (start, end) in ranges) {
    if (start != cursor) return false;
    cursor = end;
  }
  return cursor == header;
}

bool _hasBytes(Uint8List bytes, int offset, List<int> expected) {
  if (offset + expected.length > bytes.length) return false;
  for (var index = 0; index < expected.length; index++) {
    if (bytes[offset + index] != expected[index]) return false;
  }
  return true;
}
