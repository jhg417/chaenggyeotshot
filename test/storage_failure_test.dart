import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:chaenggyeotshot/features/storage/storage_failure.dart';

class CodedDatabaseException implements DatabaseException {
  CodedDatabaseException(String? message, Object? data, {this.resultCode});
  final int? resultCode;
  @override
  int? getResultCode() => resultCode;
  @override
  String toString() => 'private SQL user inputs';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class NullCode extends CodedDatabaseException {
  NullCode() : super('secret', null);
}

class InvalidCode extends CodedDatabaseException {
  InvalidCode() : super(null, null);
  @override
  int? getResultCode() => throw StateError('unusable platform code');
}

void main() {
  test(
    'SQLite primary extended null classify without raw exception content',
    () {
      for (final c in [13, 13 + 256]) {
        expect(
          StorageFailure.classify(
            CodedDatabaseException('secret', null, resultCode: c),
          ).cause,
          StorageFailureCause.noSpace,
        );
      }
      for (final c in [11, 26, 11 + 256]) {
        expect(
          StorageFailure.classify(
            CodedDatabaseException('secret', null, resultCode: c),
          ).cause,
          StorageFailureCause.databaseCorrupt,
        );
      }
      for (final c in [5, 6, 8, 10, 14]) {
        expect(
          StorageFailure.classify(
            CodedDatabaseException('secret', null, resultCode: c),
          ).cause,
          StorageFailureCause.access,
        );
      }
      final failure = StorageFailure.classify(NullCode(), write: true);
      expect(failure.cause, StorageFailureCause.resultUnknown);
      expect(failure.resultUncertain, true);
      expect(failure.toString(), isNot(contains('secret')));
      expect(failure.message, isNot(contains('SQL')));
    },
  );
  test('null message database code failure is safe', () {
    expect(
      StorageFailure.classify(
        CodedDatabaseException(null, null),
        write: true,
      ).resultUncertain,
      true,
    );
  });
  test('structured file causes separate missing space access and decode', () {
    expect(
      StorageFailure.classify(
        const FileSystemException('space text', '', OSError('unknown', 5)),
        photo: true,
      ).cause,
      StorageFailureCause.unreadablePhoto,
    );
    expect(
      StorageFailure.classify(
        const FileSystemException('', '', OSError('', 2)),
        photo: true,
      ).cause,
      StorageFailureCause.missingPhoto,
    );
    expect(
      StorageFailure.classify(
        const FileSystemException('', '', OSError('', 28)),
      ).cause,
      StorageFailureCause.noSpace,
    );
    expect(
      StorageFailure.classify(const FormatException(), photo: true).cause,
      StorageFailureCause.invalidPhoto,
    );
    expect(
      StorageFailure.classify(const FormatException()).cause,
      StorageFailureCause.incompatibleData,
    );
  });
}
