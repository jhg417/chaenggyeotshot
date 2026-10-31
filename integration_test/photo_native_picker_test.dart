import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_gateway.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

// Opt-in: an operator must capture/accept a camera photo, then cancel gallery.
// Uses no user DB, account or checklist. Never deletes a provider original.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'real Android camera import and gallery cancellation',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: Center(child: Text('격리된 시스템 사진 입력 시험'))),
        ),
      );
      final gateway = ImagePickerPhotoGateway();
      debugPrint('PHOTO_NATIVE_CAMERA_READY');
      final captured = await gateway.pick(PhotoSource.camera);
      expect(captured, isNotNull);
      final root = Directory(
        path.join(
          (await getApplicationDocumentsDirectory()).path,
          'photo-native-picker-${DateTime.now().microsecondsSinceEpoch}',
        ),
      );
      final store = PhotoFileStore(root);
      try {
        final info = await store.importPhoto(captured!, newPhotoToken());
        expect(info.mimeType, 'image/jpeg');
        expect(info.width * info.height, greaterThan(0));
        debugPrint('PHOTO_NATIVE_CAMERA_VALIDATED');
        debugPrint('PHOTO_NATIVE_GALLERY_READY');
        expect(await gateway.pick(PhotoSource.gallery), isNull);
        debugPrint('PHOTO_NATIVE_GALLERY_CANCELLED');
      } finally {
        if (await root.exists()) await root.delete(recursive: true);
      }
    },
    skip: !const bool.fromEnvironment('NATIVE_PHOTO_PICKER_TEST'),
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
