import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_files.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late PhotoFileStore source;
  late RecordEvidenceFiles files;
  late StagePhoto photo;
  const id = '111111111111111111111111111111111111111111111111';
  const first = '222222222222222222222222222222222222222222222222';
  const second = '333333333333333333333333333333333333333333333333';
  final bytes = base64Decode(
    'UklGRiIAAABXRUJQVlA4IBYAAAAwAQCdASoBAAEADsD+JaQAA3AAAAAA',
  );
  setUp(() async {
    root = await Directory.systemTemp.createTemp('record-evidence-files-');
    source = PhotoFileStore(root);
    files = RecordEvidenceFiles(source);
    final info = await source.importPhoto(XFile.fromData(bytes), id);
    await source.publish(id);
    photo = StagePhoto(
      id: id,
      ownerId: 'A',
      tripId: 1,
      stage: ChecklistStage.departure,
      source: PhotoSource.gallery,
      addedAtUtcMs: 1,
      utcOffsetMinutes: 540,
      info: info,
    );
  });
  tearDown(() async {
    if (!p.isWithin(Directory.systemTemp.path, root.path) ||
        !p.basename(root.path).startsWith('record-evidence-files-')) {
      throw StateError('Unexpected test directory');
    }
    await root.delete(recursive: true);
  });

  test('retry publishes a flushed ready copy after transient publication failure without source', () async {
    final faultSource = _FaultSource(root);
    final faultFiles = RecordEvidenceFiles(faultSource);
    faultSource.copies.failPublish = true;
    faultFiles.protect(first);
    try {
      await expectLater(
        faultFiles.copy(photo, first),
        throwsA(isA<PhotoFailure>()),
      );
      expect(await faultSource.copies.stagingFile(first).readAsBytes(), bytes);
      expect(await faultFiles.objectFile(first).exists(), isFalse);
      await source.cleanup({});
      expect(await source.objectFile(id).exists(), isFalse);
      await faultFiles.copy(photo, first);
      expect(await faultFiles.objectFile(first).readAsBytes(), bytes);
      expect(faultSource.copies.imports, 1);
      expect(await faultSource.copies.stagingFile(first).exists(), isFalse);
    } finally {
      faultFiles.release(first);
    }
  });
  test('partial stream failure removes real part file and allows the same token retry', () async {
    final faultSource = _FaultSource(root);
    final faultFiles = RecordEvidenceFiles(faultSource);
    faultSource.copies.failRead = true;
    await expectLater(
      faultFiles.copy(photo, first),
      throwsA(isA<PhotoFailure>()),
    );
    final staging = Directory(
      p.join(root.path, 'photos', 'records', 'staging'),
    );
    expect(await staging.list().toList(), isEmpty);
    expect(await faultFiles.objectFile(first).exists(), isFalse);
    expect(await source.objectFile(id).readAsBytes(), bytes);
    await faultFiles.copy(photo, first);
    expect(await faultFiles.objectFile(first).readAsBytes(), bytes);
  });

  test('independent original copies survive current photo cleanup and sibling deletion', () async {
    await files.copy(photo, first);
    await files.copy(photo, second);
    await source.cleanup({});
    expect(await files.objectFile(first).readAsBytes(), bytes);
    expect(await files.objectFile(second).readAsBytes(), bytes);
    await files.cleanup({second});
    expect(await files.objectFile(first).exists(), isFalse);
    expect(await files.objectFile(second).readAsBytes(), bytes);
    expect(
      p.dirname(files.objectFile(second).path),
      p.join(root.path, 'photos', 'records', 'objects'),
    );
  });

  test('source pin also blocks cleanup from a new store instance', () async {
    final entered = Completer<void>(), release = Completer<void>();
    final pinned = source.withPinnedSource(photo, (_) async {
      entered.complete();
      await release.future;
      expect(await source.objectFile(id).readAsBytes(), bytes);
    });
    await entered.future;
    final cleanup = PhotoFileStore(root).cleanup({});
    await Future<void>.delayed(Duration.zero);
    expect(await source.objectFile(id).exists(), isTrue);
    release.complete();
    await pinned;
    await cleanup;
    expect(await source.objectFile(id).exists(), isFalse);
  });

  test(
    'active copy tokens are shared across new UID service instances',
    () async {
      files.protect(first);
      await files.copy(photo, first);
      await RecordEvidenceFiles(PhotoFileStore(root)).cleanup({});
      expect(await files.objectFile(first).exists(), isTrue);
      files.release(first);
      await files.cleanup({});
      expect(await files.objectFile(first).exists(), isFalse);
    },
  );

  test('corrupt source and unsafe token never create a record photo', () async {
    await expectLater(
      files.copy(photo, '../outside'),
      throwsA(isA<PhotoFailure>()),
    );
    await source.objectFile(id).writeAsString('corrupt');
    await expectLater(files.copy(photo, first), throwsA(isA<PhotoFailure>()));
    expect(await files.objectFile(first).exists(), isFalse);
  });
}

class _FaultSource extends PhotoFileStore {
  _FaultSource(this.root) : super(root);
  final Directory root;
  late final copies = _FaultCopies(root, super.recordCopies());
  @override
  PhotoFileStore recordCopies() => copies;
}

class _FaultCopies extends PhotoFileStore {
  _FaultCopies(super.root, this.inner);
  final PhotoFileStore inner;
  bool failPublish = false, failRead = false;
  int imports = 0;
  @override
  File objectFile(String token) => inner.objectFile(token);
  @override
  File stagingFile(String token) => inner.stagingFile(token);
  @override
  Future<PhotoImageInfo> importPhoto(XFile input, String token) {
    imports++;
    if (failRead) {
      failRead = false;
      return inner.importPhoto(_FailingRead(input.path), token);
    }
    return inner.importPhoto(input, token);
  }

  @override
  Future<void> publish(String token) async {
    if (failPublish) {
      failPublish = false;
      throw const PhotoFailure('synthetic publication failure');
    }
    await inner.publish(token);
  }

  @override
  Future<void> validateStored(StagePhoto photo) => inner.validateStored(photo);
}

class _FailingRead extends XFile {
  _FailingRead(super.path);
  @override
  Stream<Uint8List> openRead([int? start, int? end]) async* {
    yield Uint8List.fromList([1, 2, 3, 4]);
    throw const FileSystemException('synthetic partial read failure');
  }
}
