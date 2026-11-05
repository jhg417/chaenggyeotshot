import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chaenggyeotshot/features/analysis/analysis_image.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/storage/storage_health.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:chaenggyeotshot/features/records/record_evidence_files.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late PhotoFileStore files;
  late StorageHealth health;
  late StagePhoto photo;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('recovery-io-');
    health = StorageHealth();
    files = PhotoFileStore(root, storageHealth: health);
    final info = await files.importPhoto(
      XFile.fromData(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
        ),
      ),
      'a' * 48,
    );
    await files.publish('a' * 48);
    photo = StagePhoto(
      id: 'a' * 48,
      ownerId: 'test',
      tripId: 1,
      stage: ChecklistStage.departure,
      source: PhotoSource.gallery,
      addedAtUtcMs: 1,
      utcOffsetMinutes: 0,
      info: info,
    );
  });
  tearDown(() => root.delete(recursive: true));

  test('missing stored photo preserves a typed missing cause', () async {
    await files.objectFile(photo.id).delete();
    await expectLater(
      files.validateStored(photo),
      throwsA(
        isA<PhotoFailure>().having(
          (e) => e.storageFailure?.cause,
          'cause',
          StorageFailureCause.missingPhoto,
        ),
      ),
    );
  });

  test(
    'invalid stored bytes preserve format cause instead of OS read cause',
    () async {
      await files.objectFile(photo.id).writeAsBytes([1, 2, 3]);
      await expectLater(
        files.validateStored(photo),
        throwsA(
          isA<PhotoFailure>().having(
            (e) => e.storageFailure?.cause,
            'cause',
            StorageFailureCause.invalidPhoto,
          ),
        ),
      );
    },
  );

  test(
    'analysis preparation reports missing photo without invalid input',
    () async {
      await files.objectFile(photo.id).delete();
      await expectLater(
        StoredAnalysisImageSource(files).prepare(photo),
        throwsA(
          isA<AnalysisFailure>().having(
            (e) => e.storageFailure?.cause,
            'cause',
            StorageFailureCause.missingPhoto,
          ),
        ),
      );
    },
  );

  test(
    'protected storage blocks publication and skips current and record cleanup',
    () async {
      final token = 'b' * 48;
      final records = RecordEvidenceFiles(files);
      await records.copy(photo, token);
      await health.reportFailure(
        const StorageFailure(StorageFailureCause.databaseCorrupt),
      );
      await expectLater(files.publish(photo.id), throwsA(isA<PhotoFailure>()));
      await files.cleanup({});
      var queries = 0;
      await records.cleanupReferenced(() async {
        queries++;
        return {};
      });
      expect(queries, 0);
      expect(await files.objectFile(photo.id).exists(), isTrue);
      expect(await records.objectFile(token).exists(), isTrue);
    },
  );

  test('protection entering import preserves partial file and prevents publication', () async {
    final token = 'c' * 48;
    final bytes = await files.objectFile(photo.id).readAsBytes();
    final input = _StreamFile(bytes.length, () async* {
      yield bytes.sublist(0, 8);
      await health.reportFailure(
        const StorageFailure(StorageFailureCause.databaseCorrupt),
      );
      yield bytes.sublist(8);
    });
    await expectLater(
      files.importPhoto(input, token),
      throwsA(isA<PhotoFailure>()),
    );
    expect(
      await File('${root.path}/photos/staging/$token.part').exists(),
      isTrue,
    );
    expect(await files.stagingFile(token).exists(), isFalse);
    expect(await files.objectFile(token).exists(), isFalse);
    expect(health.activeOperations, 0);
  });

  test(
    'structured source read error remains unreadable instead of invalid format',
    () async {
      final input = _StreamFile(64, () async* {
        throw const FileSystemException(
          'private path must stay hidden',
          '/private',
          OSError('denied', 13),
        );
      });
      await expectLater(
        files.importPhoto(input, 'd' * 48),
        throwsA(
          isA<PhotoFailure>().having(
            (e) => e.storageFailure?.cause,
            'cause',
            StorageFailureCause.unreadablePhoto,
          ),
        ),
      );
      expect(health.isPaused, isFalse);
    },
  );

  test(
    'space failure retains prepared partial file under common protection',
    () async {
      final token = 'f' * 48;
      final input = _StreamFile(64, () async* {
        yield [1, 2, 3];
        throw const FileSystemException(
          'not for display',
          '/private',
          OSError('full', 28),
        );
      });
      await expectLater(
        files.importPhoto(input, token),
        throwsA(
          isA<PhotoFailure>().having(
            (e) => e.storageFailure?.cause,
            'cause',
            StorageFailureCause.noSpace,
          ),
        ),
      );
      expect(health.isPaused, isTrue);
      expect(
        await File('${root.path}/photos/staging/$token.part').exists(),
        isTrue,
      );
    },
  );

  test('duplicate comparison preserves missing file cause instead of leaking an OS exception', () async {
    await expectLater(
      files.sameBytes(files.objectFile('0' * 48), files.objectFile(photo.id)),
      throwsA(
        isA<PhotoFailure>().having(
          (e) => e.storageFailure?.cause,
          'cause',
          StorageFailureCause.missingPhoto,
        ),
      ),
    );
  });

  test('record copy uncertainty is pinned until a successful all account reference read', () async {
    final records = RecordEvidenceFiles(files), token = 'e' * 48;
    await records.copy(photo, token);
    records.retainUncertain('request', [token]);
    await records.cleanup({});
    expect(await records.objectFile(token).exists(), isTrue);
    await expectLater(
      records.cleanupReferenced(() async => throw StateError('refs')),
      throwsStateError,
    );
    expect(await records.objectFile(token).exists(), isTrue);
    await records.cleanupReferenced(() async => <String>{});
    expect(await records.objectFile(token).exists(), isFalse);
  });
}

class _StreamFile extends XFile {
  _StreamFile(this.size, this.stream) : super('');
  final int size;
  final Stream<List<int>> Function() stream;
  @override
  Future<int> length() async => size;
  @override
  Stream<Uint8List> openRead([int? start, int? end]) =>
      stream().map(Uint8List.fromList);
}
