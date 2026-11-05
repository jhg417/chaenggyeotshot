import 'dart:math' as math;
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../photos/photo_file_store.dart';
import '../photos/photo_models.dart';
import '../storage/storage_failure.dart';
import 'analysis_models.dart';

abstract interface class AnalysisImageSource {
  Future<Uint8List> prepare(StagePhoto photo);
}

class StoredAnalysisImageSource implements AnalysisImageSource {
  StoredAnalysisImageSource(this.files);
  final PhotoFileStore files;
  @override
  Future<Uint8List> prepare(StagePhoto photo) async {
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    try {
      await files.validateStored(photo);
      final builder = BytesBuilder(copy: false);
      var length = 0;
      await for (final chunk in files.objectFile(photo.id).openRead()) {
        length += chunk.length;
        if (length > 20 * 1024 * 1024) {
          throw const AnalysisFailure('INVALID_INPUT');
        }
        builder.add(chunk);
      }
      if (length != photo.info.byteLength) {
        throw const AnalysisFailure('INVALID_INPUT');
      }
      buffer = await ui.ImmutableBuffer.fromUint8List(builder.takeBytes());
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      if (descriptor.width != photo.info.width ||
          descriptor.height != photo.info.height) {
        throw const AnalysisFailure('INVALID_INPUT');
      }
      for (final side in [1536, 1024]) {
        final scale = math.min(
          1.0,
          side / math.max(descriptor.width, descriptor.height),
        );
        final codec = await descriptor.instantiateCodec(
          targetWidth: math.max(1, (descriptor.width * scale).floor()),
          targetHeight: math.max(1, (descriptor.height * scale).floor()),
        );
        ui.Image? image;
        try {
          if (codec.frameCount != 1) {
            throw const AnalysisFailure('INVALID_INPUT');
          }
          image = (await codec.getNextFrame()).image;
          final encoded = await image.toByteData(
            format: ui.ImageByteFormat.png,
          );
          if (encoded != null && encoded.lengthInBytes <= 4 * 1024 * 1024) {
            return Uint8List.fromList(
              encoded.buffer.asUint8List(
                encoded.offsetInBytes,
                encoded.lengthInBytes,
              ),
            );
          }
        } finally {
          image?.dispose();
          codec.dispose();
        }
      }
      throw const AnalysisFailure('IMAGE_TOO_LARGE');
    } on AnalysisFailure {
      rethrow;
    } on PhotoFailure catch (error) {
      throw AnalysisFailure(
        'INVALID_INPUT',
        storageFailure: error.storageFailure,
      );
    } on FileSystemException catch (error) {
      throw AnalysisFailure(
        'INVALID_INPUT',
        storageFailure: StorageFailure.classify(error, photo: true),
      );
    } catch (_) {
      throw const AnalysisFailure('INVALID_INPUT');
    } finally {
      descriptor?.dispose();
      buffer?.dispose();
    }
  }
}

/// Carries local IO failures through legacy analysis failure codes unchanged.
StorageFailure? analysisStorageFailure(Object error) => switch (error) {
  StorageFailure failure => failure,
  PhotoFailure failure => failure.storageFailure,
  AnalysisFailure failure => failure.storageFailure,
  _ => null,
};
