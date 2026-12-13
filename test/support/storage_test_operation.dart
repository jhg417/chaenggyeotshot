import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

/// Progresses widget-owned storage work and the real SQLite/file scheduler.
/// Keep assertions outside [action]; it should only return operation results.
Future<T?> pumpStorageOperation<T>(
  WidgetTester tester,
  Future<T> Function() action, {
  int maxFrames = 300,
}) async {
  T? value;
  Object? failure;
  StackTrace? stack;
  var done = false;
  unawaited(
    Future<T>.sync(action).then<void>(
      (result) {
        value = result;
        done = true;
      },
      onError: (Object error, StackTrace trace) {
        failure = error;
        stack = trace;
        done = true;
      },
    ),
  );
  for (var frame = 0; frame < maxFrames && !done; frame++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  if (!done) {
    fail('Storage operation did not finish while both schedulers progressed.');
  }
  if (failure != null) Error.throwWithStackTrace(failure!, stack!);
  return value;
}
