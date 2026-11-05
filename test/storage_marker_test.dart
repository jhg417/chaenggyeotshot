import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:chaenggyeotshot/features/storage/storage_failure.dart';
import 'package:chaenggyeotshot/features/storage/storage_marker.dart';

void main() {
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('storage-marker-');
  });
  tearDown(() async => dir.delete(recursive: true));
  test('safe marker survives restart with no user values', () async {
    final file = '${dir.path}/support/marker.json';
    final store = FileStorageMarkerStore(file);
    await store.write(
      const StorageMarker(
        expectExisting: true,
        initialized: true,
        checkRequired: true,
        cause: StorageFailureCause.resultUnknown,
      ),
    );
    final marker = await FileStorageMarkerStore(file).read();
    expect(marker!.expectExisting, true);
    expect(marker.initialized, true);
    expect(marker.checkRequired, true);
    expect(marker.cause, StorageFailureCause.resultUnknown);
    expect(await File('$file.pending').exists(), false);
  });
  test(
    'damaged marker and interrupted publication cannot count as first install',
    () async {
      final file = '${dir.path}/marker.json';
      final store = FileStorageMarkerStore(file);
      await File(file).writeAsString('broken');
      await expectLater(store.read(), throwsA(isA<StorageFailure>()));
      await store.write(
        const StorageMarker(initialized: true, expectExisting: true),
      );
      await File('$file.pending').writeAsString('interrupted');
      await expectLater(store.read(), throwsA(isA<StorageFailure>()));
    },
  );
  test(
    'marker rejects symbolic link before reading or overwriting target',
    () async {
      final target = File('${dir.path}/target')..writeAsStringSync('preserve');
      final link = Link('${dir.path}/link');
      try {
        await link.create(target.path);
      } on FileSystemException {
        return;
      }
      final store = FileStorageMarkerStore(link.path);
      await expectLater(store.read(), throwsA(isA<StorageFailure>()));
      await expectLater(
        store.write(const StorageMarker()),
        throwsA(isA<StorageFailure>()),
      );
      expect(await target.readAsString(), 'preserve');
    },
  );
}
