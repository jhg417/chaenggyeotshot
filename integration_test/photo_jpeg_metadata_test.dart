import 'dart:convert';
import 'dart:io';

import 'package:chaenggyeotshot/features/analysis/analysis_image.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../test/support/samsung_jpeg_fixture.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'native Samsung still JPEG imports, persists and prepares analysis without modifying source',
    (tester) async {
      final documents = await getApplicationDocumentsDirectory();
      final root = Directory(
        path.join(
          documents.path,
          'photo-sef-test-${DateTime.now().microsecondsSinceEpoch}',
        ),
      );
      await root.create();
      final store = PhotoFileStore(Directory(path.join(root.path, 'private')));
      final source = File(path.join(root.path, 'source.jpg'));
      final bytes = samsungStillJpeg();
      await source.writeAsBytes(bytes);
      try {
        final token = newPhotoToken();
        final info = await store.importPhoto(XFile(source.path), token);
        expect(info.mimeType, 'image/jpeg');
        expect((info.width, info.height), (2, 1));
        await store.publish(token);
        final photo = StagePhoto(
          id: token,
          ownerId: 'sef-fixture',
          tripId: 1,
          stage: ChecklistStage.departure,
          source: PhotoSource.gallery,
          addedAtUtcMs: 1,
          utcOffsetMinutes: 540,
          info: info,
        );
        final reopened = PhotoFileStore(
          Directory(path.join(root.path, 'private')),
        );
        await reopened.validateStored(photo);
        final derivative = await StoredAnalysisImageSource(reopened)
            .prepare(photo);
        expect(derivative.take(8).toList(), [137, 80, 78, 71, 13, 10, 26, 10]);
        expect(latin1.decode(derivative), isNot(contains('Image_UTC_Data')));
        expect(await source.readAsBytes(), bytes);
        expect(await reopened.objectFile(token).readAsBytes(), bytes);
        await expectLater(
          reopened.importPhoto(
            XFile.fromData(
              samsungStillJpeg(fields: [(0x0a30, 'MotionPhoto_Data', '123')]),
            ),
            newPhotoToken(),
          ),
          throwsA(isA<PhotoFailure>()),
        );
      } finally {
        if (!path.isWithin(documents.path, root.path) ||
            !path.basename(root.path).startsWith('photo-sef-test-')) {
          throw StateError('Unexpected isolated photo test root');
        }
        await root.delete(recursive: true);
      }
    },
  );
}
