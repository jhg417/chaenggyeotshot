import 'dart:io';

import 'package:sqflite/sqflite.dart';

enum StorageFailureCause {
  missingPhoto,
  unreadablePhoto,
  invalidPhoto,
  noSpace,
  access,
  databaseCorrupt,
  incompatibleData,
  resultUnknown,
  markerFailure,
}

/// Safe public error: never contains SQL, paths, arguments or platform text.
class StorageFailure implements Exception {
  const StorageFailure(this.cause, {this.resultUncertain = false});
  final StorageFailureCause cause;
  final bool resultUncertain;
  bool get protectsDatabase => switch (cause) {
    StorageFailureCause.missingPhoto ||
    StorageFailureCause.unreadablePhoto ||
    StorageFailureCause.invalidPhoto => false,
    _ => true,
  };
  String get message =>
      resultUncertain || cause == StorageFailureCause.resultUnknown
      ? '저장 결과를 확인하지 못했어요. 목록을 다시 불러와 확인해주세요.'
      : switch (cause) {
          StorageFailureCause.missingPhoto =>
            '사진 파일을 찾지 못했어요. 다시 읽거나 현재 사진을 선택해주세요.',
          StorageFailureCause.unreadablePhoto =>
            '사진을 읽지 못했어요. 접근 상태를 확인한 뒤 다시 시도해주세요.',
          StorageFailureCause.invalidPhoto =>
            '사진 형식을 확인하지 못했어요. 다른 사진을 선택해주세요.',
          StorageFailureCause.noSpace =>
            '저장 공간이 부족해요. 기기에서 공간을 확보한 뒤 다시 시도해주세요.',
          StorageFailureCause.access => '저장 자료에 접근하지 못했어요. 자료 상태를 다시 확인해주세요.',
          _ => '저장 자료를 확인해야 해요. 자료를 삭제하지 않고 상태를 다시 확인할 수 있어요.',
        };
  static StorageFailure classify(
    Object error, {
    bool write = false,
    bool photo = false,
  }) {
    if (error is StorageFailure) return error;
    if (error is DatabaseException) {
      int? code;
      try {
        code = error.getResultCode();
      } catch (_) {
        /* platform did not supply a usable code */
      }
      return StorageFailure(
        switch (code == null ? null : code & 255) {
          13 => StorageFailureCause.noSpace,
          11 || 26 => StorageFailureCause.databaseCorrupt,
          5 || 6 || 8 || 14 || 10 => StorageFailureCause.access,
          _ =>
            write
                ? StorageFailureCause.resultUnknown
                : StorageFailureCause.access,
        },
        resultUncertain:
            write &&
            (code == null ||
                !{5, 6, 8, 13, 14, 11, 26, 19}.contains(code & 255)),
      );
    }
    if (error is FileSystemException) {
      if (Platform.isWindows && error.osError?.errorCode == 39) {
        return const StorageFailure(StorageFailureCause.noSpace);
      }
      return StorageFailure(switch (error.osError?.errorCode) {
        28 || 122 || 112 => StorageFailureCause.noSpace,
        2 || 3 =>
          photo ? StorageFailureCause.missingPhoto : StorageFailureCause.access,
        _ =>
          photo
              ? StorageFailureCause.unreadablePhoto
              : StorageFailureCause.access,
      });
    }
    if (error is FormatException ||
        error is TypeError ||
        error is ArgumentError) {
      return StorageFailure(
        photo
            ? StorageFailureCause.invalidPhoto
            : StorageFailureCause.incompatibleData,
      );
    }
    return StorageFailure(
      write ? StorageFailureCause.resultUnknown : StorageFailureCause.access,
      resultUncertain: write,
    );
  }

  @override
  String toString() => 'StorageFailure(${cause.name})';
}
