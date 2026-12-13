import 'dart:io';

import 'package:chaenggyeotshot/features/storage/storage_failure.dart';

import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_models.dart';
import 'package:chaenggyeotshot/features/open_items/open_models.dart';
import 'package:chaenggyeotshot/features/trips/return_review_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/analysis_fixture.dart';

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory dir;
  late SqliteTripRepository repo;
  late Database db;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('return-review-');
    final file = '${dir.path}/review.db';
    await createAnalysisV5(file);
    repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: file,
    );
    db = await databaseFactoryFfi.openDatabase(file);
  });
  tearDown(() async {
    await repo.close();
    await dir.delete(recursive: true);
  });
  Future<ReturnCheckReview> review() => repo.prepareReturnReview('alice', 41);
  Map<int, bool> choices(ReturnCheckReview review) => {
    for (final item in review.items) item.id: item.returnChecked,
  };
  Future<void> apply(
    ReturnCheckReview review,
    Map<int, bool> chosen, {
    bool Function()? guard,
  }) async {
    await repo.applyReturnReview(
      review,
      chosen,
      isCurrent: guard ?? () => true,
    );
  }

  test('snapshot includes every return target and never derives checks from seen verdict', () async {
    await repo.setReturnChecked('alice', 41, 81, false);
    await repo.setAnalysisKind('alice', 41, 81, AnalysisKind.toothbrush);
    final request = await repo.beginAnalysis(
      'alice',
      41,
      ChecklistStage.returning,
      'review-source',
    );
    await repo.publishAnalysis(
      request,
      AnalysisResponse({
        AnalysisKind.toothbrush: const AnalysisFinding(
          AnalysisVerdict.seen,
          '칫솔이 보임',
        ),
      }),
      isCurrent: () => true,
    );
    final snapshot = await review();
    final targets = (await repo.listItems(
      'alice',
      41,
    )).where((item) => item.returnTarget).toList();
    expect(
      snapshot.items.map((item) => item.id),
      targets.map((item) => item.id),
    );
    expect(
      snapshot.items.map((item) => item.returnChecked),
      targets.map((item) => item.returnChecked),
    );
    expect(snapshot.analysis.results[81]!.effective, AnalysisVerdict.seen);
    expect(
      snapshot.items.firstWhere((item) => item.id == 81).returnChecked,
      isFalse,
    );
    expect(
      snapshot.items.any(
        (item) => snapshot.analysis.mappingFor(item.id).kind == null,
      ),
      isTrue,
    );
    expect(snapshot.photo!.stage, ChecklistStage.returning);
    await expectLater(
      repo.prepareReturnReview('bob', 41),
      throwsA(isA<TripAccessException>()),
    );
  });

  test('only changed checks are written and all other persisted values survive with retry', () async {
    final snapshot = await review();
    final changed = snapshot.items.first;
    final untouched = snapshot.items.last;
    expect(changed.id, isNot(untouched.id));
    final before = await originalValues(db);
    final chosen = choices(snapshot)..[changed.id] = !changed.returnChecked;
    await repo.setReturnChecked(
      'alice',
      41,
      untouched.id,
      !untouched.returnChecked,
    );
    await apply(snapshot, chosen);
    await apply(snapshot, chosen);
    final after = await repo.listItems('alice', 41);
    expect(
      after.firstWhere((item) => item.id == changed.id).returnChecked,
      !changed.returnChecked,
    );
    expect(
      after.firstWhere((item) => item.id == untouched.id).returnChecked,
      !untouched.returnChecked,
    );
    final afterValues = await originalValues(db);
    for (final index in [0, 2, 3, 4, 5]) {
      expect(afterValues[index], before[index]);
    }
    final originalItems = before[1] as List;
    final currentItems = afterValues[1] as List;
    for (var i = 0; i < originalItems.length; i++) {
      expect(
        Map.of(currentItems[i] as Map)..remove('return_checked'),
        Map.of(originalItems[i] as Map)..remove('return_checked'),
      );
    }
    expect(await db.getVersion(), tripDatabaseVersion);
  });

  test('late lifecycle invalidation rolls back every changed check', () async {
    final snapshot = await review();
    final before = await originalValues(db);
    var calls = 0;
    await expectLater(
      apply(snapshot, {
        for (final item in snapshot.items) item.id: !item.returnChecked,
      }, guard: () => ++calls == 1),
      throwsA(isA<ReturnReviewStaleException>()),
    );
    expect(await originalValues(db), before);
  });

  test('a SQLite failure in the second changed row rolls back the first', () async {
    final snapshot = await review();
    final before = await originalValues(db);
    await db.execute(
      'CREATE TRIGGER reject_review BEFORE UPDATE OF return_checked ON packing_items WHEN NEW.id=${snapshot.items.last.id} BEGIN SELECT RAISE(ABORT, \'injected\'); END',
    );
    await expectLater(
      apply(snapshot, {
        for (final item in snapshot.items) item.id: !item.returnChecked,
      }),
      throwsA(
        isA<StorageFailure>().having(
          (e) => e.cause,
          'safe cause',
          StorageFailureCause.resultUnknown,
        ),
      ),
    );
    expect(await originalValues(db), before);
    expect(repo.storageHealth.isPaused, isTrue);
    await db.execute('DROP TRIGGER reject_review');
    await repo.recheckStorage();
    await repo.resumeStorage();
    expect(await originalValues(db), before);
  });

  test(
    'changed targets, properties, mapping or photo reject the whole old draft',
    () async {
      for (final mutate in <Future<void> Function()>[
        () async {
          await repo.updateItem('alice', 41, 81, '다른 이름', 4, '메모');
        },
        () async {
          await repo.setReturnTarget('alice', 41, 81, false);
        },
        () async {
          await repo.setAnalysisKind('alice', 41, 81, AnalysisKind.towel);
        },
        () async {
          await db.update('stage_photos', {
            'added_at_utc_ms': 2000,
          }, where: "trip_id=41 AND stage='returning'");
        },
      ]) {
        await repo.setReturnTarget('alice', 41, 81, true);
        final snapshot = await review();
        await mutate();
        final beforeApply = await originalValues(db);
        await expectLater(
          apply(snapshot, choices(snapshot)),
          throwsA(isA<ReturnReviewStaleException>()),
        );
        expect(await originalValues(db), beforeApply);
      }
    },
  );

  test('new analysis or verdict correction invalidates reference and cannot update checks', () async {
    await repo.setAnalysisKind('alice', 41, 81, AnalysisKind.toothbrush);
    final snapshot = await review();
    final request = await repo.beginAnalysis(
      'alice',
      41,
      ChecklistStage.returning,
      'new-reference',
    );
    await expectLater(
      apply(snapshot, choices(snapshot)),
      throwsA(isA<ReturnReviewStaleException>()),
    );
    await repo.publishAnalysis(
      request,
      AnalysisResponse({
        AnalysisKind.toothbrush: const AnalysisFinding(
          AnalysisVerdict.seen,
          '칫솔이 보임',
        ),
      }),
      isCurrent: () => true,
    );
    final next = await review();
    await repo.setAnalysisVerdict(
      'alice',
      41,
      ChecklistStage.returning,
      next.analysis.results[81]!,
      AnalysisVerdict.uncertain,
    );
    await expectLater(
      apply(next, choices(next)),
      throwsA(isA<ReturnReviewStaleException>()),
    );
  });

  test('verdict refresh permits only the saved verdict and original check baseline', () async {
    const stage = ChecklistStage.returning;
    await repo.saveOpenProfile('alice', 41, 81, '칫솔');
    final request = await repo.beginOpenAnalysis(
      'alice',
      41,
      stage,
      'return-review-owned-verdict',
      BundlePurpose.comparison,
      itemIds: [81],
    );
    await repo.publishOpenAnalysis(
      request,
      OpenAnalysisResponse(
        purpose: BundlePurpose.comparison,
        photoFindings: {
          'P1': {'T1': const AnalysisFinding(AnalysisVerdict.seen, '칫솔이 보임')},
        },
      ),
      isCurrent: () => true,
    );
    final before = await review();
    final original = before.openAnalysis!.results[81]!;
    await repo.setOpenVerdict(
      'alice',
      41,
      stage,
      original,
      AnalysisVerdict.uncertain,
      isCurrent: () => true,
    );
    final next = await review();
    final saved = next.openAnalysis!.results[81]!;
    expect(before.acceptsSavedVerdict(next, saved), isTrue);
    expect(before.acceptsSavedVerdict(next, original), isFalse);
    await expectLater(
      apply(before, choices(before)),
      throwsA(isA<ReturnReviewStaleException>()),
    );
    final item = next.items.firstWhere((item) => item.id == 81);
    await repo.setReturnChecked('alice', 41, 81, !item.returnChecked);
    expect(before.acceptsSavedVerdict(await review(), saved), isFalse);
    await repo.setReturnChecked('alice', 41, 81, item.returnChecked);
    await repo.setReturnTarget('alice', 41, 84, false);
    expect(before.acceptsSavedVerdict(await review(), saved), isFalse);
  });

  test(
    'missing or foreign choice ids are rejected before any writes',
    () async {
      final snapshot = await review();
      final before = await originalValues(db);
      for (final chosen in [<int, bool>{}, choices(snapshot)..[999] = true]) {
        await expectLater(
          apply(snapshot, chosen),
          throwsA(isA<ReturnReviewStaleException>()),
        );
        expect(await originalValues(db), before);
      }
    },
  );
}
