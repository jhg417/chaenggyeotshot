import 'dart:io';
import 'dart:ui' as ui;

import 'package:chaenggyeotshot/features/analysis/analysis_image.dart';
import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/photos/photo_file_store.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final dimensions in [
    (width: 2800, height: 120, expectedWidth: 1024, expectedHeight: 43),
    (width: 120, height: 2800, expectedWidth: 43, expectedHeight: 1024),
    (width: 640, height: 480, expectedWidth: 640, expectedHeight: 480),
  ]) {
    test(
      'default analysis PNG is capped at 1024 without upscaling or overwriting ${dimensions.width}x${dimensions.height}',
      () async {
        final dir = await Directory.systemTemp.createTemp('analysis-image-');
        try {
          final recorder = ui.PictureRecorder();
          final canvas = ui.Canvas(recorder);
          canvas.drawColor(const ui.Color(0xff345fc6), ui.BlendMode.src);
          final picture = recorder.endRecording();
          final image = await picture.toImage(
            dimensions.width,
            dimensions.height,
          );
          picture.dispose();
          final data = (await image.toByteData(format: ui.ImageByteFormat.png))!
              .buffer
              .asUint8List();
          image.dispose();
          final files = PhotoFileStore(dir);
          final id = 'a' * 48;
          final file = files.objectFile(id);
          await file.parent.create(recursive: true);
          await file.writeAsBytes(data);
          final photo = StagePhoto(
            id: id,
            ownerId: 'u',
            tripId: 1,
            stage: ChecklistStage.departure,
            source: PhotoSource.gallery,
            addedAtUtcMs: 1,
            utcOffsetMinutes: 0,
            info: PhotoImageInfo(
              mimeType: 'image/png',
              byteLength: data.length,
              width: dimensions.width,
              height: dimensions.height,
            ),
          );
          final bytes = await StoredAnalysisImageSource(files).prepare(photo);
          final codec = await ui.instantiateImageCodec(bytes);
          final decoded = (await codec.getNextFrame()).image;
          expect(decoded.width, dimensions.expectedWidth);
          expect(decoded.height, dimensions.expectedHeight);
          expect(decoded.width, lessThanOrEqualTo(1024));
          expect(decoded.height, lessThanOrEqualTo(1024));
          expect(bytes.length, lessThanOrEqualTo(4 * 1024 * 1024));
          decoded.dispose();
          codec.dispose();
          expect(await file.readAsBytes(), data);
          await file.delete();
          await expectLater(
            () => StoredAnalysisImageSource(files).prepare(photo),
            throwsA(isA<AnalysisFailure>()),
          );
        } finally {
          await dir.delete(recursive: true);
        }
      },
    );
  }
}
