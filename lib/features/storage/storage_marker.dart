import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import 'storage_failure.dart';

class StorageMarker {
  const StorageMarker({
    this.expectExisting = false,
    this.initialized = false,
    this.checkRequired = false,
    this.cause,
  });
  final bool expectExisting, initialized, checkRequired;
  final StorageFailureCause? cause;
  Map<String, Object?> toJson() => {
    'format': 1,
    'expectExisting': expectExisting,
    'initialized': initialized,
    'checkRequired': checkRequired,
    'cause': cause?.name,
  };
  factory StorageMarker.fromJson(Object? value) {
    if (value is! Map ||
        value.length != 5 ||
        value['format'] != 1 ||
        value['expectExisting'] is! bool ||
        value['initialized'] is! bool ||
        value['checkRequired'] is! bool) {
      throw const StorageFailure(StorageFailureCause.markerFailure);
    }
    final name = value['cause'];
    final matches = StorageFailureCause.values.where((e) => e.name == name);
    if (name != null && matches.length != 1) {
      throw const StorageFailure(StorageFailureCause.markerFailure);
    }
    return StorageMarker(
      expectExisting: value['expectExisting'] as bool,
      initialized: value['initialized'] as bool,
      checkRequired: value['checkRequired'] as bool,
      cause: name == null ? null : matches.single,
    );
  }
}

abstract class StorageMarkerStore {
  Future<StorageMarker?> read();
  Future<void> write(StorageMarker marker);
}

class MemoryStorageMarkerStore implements StorageMarkerStore {
  StorageMarker? value;
  @override
  Future<StorageMarker?> read() async => value;
  @override
  Future<void> write(StorageMarker marker) async {
    value = marker;
  }
}

class FileStorageMarkerStore implements StorageMarkerStore {
  FileStorageMarkerStore(String filePath)
    : filePath = path.normalize(path.absolute(filePath));
  final String filePath;
  Future<void> _safe() async {
    // Reject every existing link component, including an intermediate directory.
    var cursor = filePath;
    while (true) {
      if (await FileSystemEntity.type(cursor, followLinks: false) ==
          FileSystemEntityType.link) {
        throw const StorageFailure(StorageFailureCause.markerFailure);
      }
      final parent = path.dirname(cursor);
      if (parent == cursor) break;
      cursor = parent;
    }
    if (await FileSystemEntity.type('$filePath.pending', followLinks: false) ==
        FileSystemEntityType.link) {
      throw const StorageFailure(StorageFailureCause.markerFailure);
    }
  }

  @override
  Future<StorageMarker?> read() async {
    try {
      await _safe();
      if (await File('$filePath.pending').exists()) {
        throw const StorageFailure(StorageFailureCause.markerFailure);
      }
      final file = File(filePath);
      if (!await file.exists()) {
        if (await File('$filePath.pending').exists()) {
          throw const StorageFailure(StorageFailureCause.markerFailure);
        }
        return null;
      }
      if (await file.length() > 1024) {
        throw const StorageFailure(StorageFailureCause.markerFailure);
      }
      return StorageMarker.fromJson(jsonDecode(await file.readAsString()));
    } catch (e) {
      if (e is StorageFailure) rethrow;
      if (e is FileSystemException) throw StorageFailure.classify(e);
      throw const StorageFailure(StorageFailureCause.markerFailure);
    }
  }

  @override
  Future<void> write(StorageMarker marker) async {
    try {
      await _safe();
      await Directory(path.dirname(filePath)).create(recursive: true);
      await _safe();
      final temp = File('$filePath.pending');
      await temp.writeAsString(jsonEncode(marker.toJson()), flush: true);
      // Same-directory rename atomically replaces the published marker.
      await temp.rename(filePath);
    } catch (e) {
      throw StorageFailure.classify(e);
    }
  }
}
