import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'photo_models.dart';

abstract class PhotoGateway {
  Future<XFile?> pick(PhotoSource source);
  Future<XFile?> recover();
}

/// Optional capability; legacy gateways and test doubles remain valid.
abstract interface class MultiPhotoGateway {
  Future<List<XFile>> pickMany(int limit);
  Future<List<XFile>> recoverMany();
}

extension PhotoGatewayLists on PhotoGateway {
  Future<List<XFile>> selectMany(int limit) async {
    final gateway = this;
    if (gateway is MultiPhotoGateway) {
      return (gateway as MultiPhotoGateway).pickMany(limit);
    }
    final file = await pick(PhotoSource.gallery);
    return file == null ? [] : [file];
  }

  Future<List<XFile>> recoverList() async {
    final gateway = this;
    if (gateway is MultiPhotoGateway) {
      return (gateway as MultiPhotoGateway).recoverMany();
    }
    final file = await recover();
    return file == null ? [] : [file];
  }
}

class ImagePickerPhotoGateway implements PhotoGateway, MultiPhotoGateway {
  ImagePickerPhotoGateway({ImagePicker? picker})
    : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<List<XFile>> pickMany(int limit) async {
    try {
      // image_picker requires a limit >=2; the app still enforces remaining1.
      return await _picker.pickMultiImage(
        limit: limit < 2 ? 2 : limit,
        requestFullMetadata: false,
      );
    } on PlatformException catch (e) {
      throw _platformFailure(e);
    } catch (_) {
      throw const PhotoFailure('사진 선택을 시작하지 못했어요. 다시 시도해주세요.');
    }
  }

  @override
  Future<List<XFile>> recoverMany() async {
    try {
      final result = await _picker.retrieveLostData();
      if (result.isEmpty) return [];
      if (result.exception != null) throw _platformFailure(result.exception!);
      if (result.type == RetrieveType.video ||
          result.type == RetrieveType.media) {
        throw const PhotoFailure('정지 사진을 다시 선택해주세요.');
      }
      return result.files ?? (result.file == null ? [] : [result.file!]);
    } on PhotoFailure {
      rethrow;
    } catch (_) {
      throw const PhotoFailure('이전 사진을 복구하지 못했어요. 다시 선택해주세요.');
    }
  }

  @override
  Future<XFile?> pick(PhotoSource source) async {
    try {
      return await _picker.pickImage(
        source: source == PhotoSource.camera
            ? ImageSource.camera
            : ImageSource.gallery,
        requestFullMetadata: false,
      );
    } on PlatformException catch (error) {
      throw _platformFailure(error);
    } on MissingPluginException {
      throw const PhotoFailure('사진 기능을 열 수 없어요. 앱을 다시 실행해주세요.');
    } catch (_) {
      throw const PhotoFailure('사진 촬영·선택을 시작하지 못했어요. 다시 시도해주세요.');
    }
  }

  @override
  Future<XFile?> recover() async {
    try {
      // Only the app-level coordinator calls this once at startup.
      final result = await _picker.retrieveLostData();
      if (result.isEmpty) return null;
      if (result.exception != null) throw _platformFailure(result.exception!);
      if (result.type == RetrieveType.video ||
          result.type == RetrieveType.media ||
          (result.files?.length ?? 0) > 1) {
        throw const PhotoFailure('사진 한 장만 복구할 수 있어요. 사진을 다시 선택해주세요.');
      }
      final files = result.files;
      return files != null && files.isNotEmpty ? files.single : result.file;
    } on PhotoFailure {
      rethrow;
    } on PlatformException catch (error) {
      throw _platformFailure(error);
    } on MissingPluginException {
      throw const PhotoFailure('사진 복구 기능을 사용할 수 없어요. 사진을 다시 선택해주세요.');
    } catch (_) {
      throw const PhotoFailure('이전 사진을 복구하지 못했어요. 사진을 다시 선택해주세요.');
    }
  }

  PhotoFailure _platformFailure(PlatformException error) {
    final code = error.code.toLowerCase();
    if (code.contains('access_denied') ||
        code.contains('permission') ||
        code.contains('restricted')) {
      return const PhotoFailure('사진 접근 권한이 필요해요. 권한을 확인하거나 사진 없이 점검해주세요.');
    }
    if (code.contains('camera') &&
        (code.contains('unavailable') ||
            code.contains('not_available') ||
            code.contains('no_available'))) {
      return const PhotoFailure('사용할 수 있는 카메라가 없어요. 사진 선택을 이용해주세요.');
    }
    if (code.contains('already_active') || code.contains('multiple_request')) {
      return const PhotoFailure('사진 선택이 이미 열려 있어요. 현재 요청을 마친 뒤 다시 시도해주세요.');
    }
    return const PhotoFailure('사진을 가져오지 못했어요. 다시 시도하거나 사진 없이 점검해주세요.');
  }
}
