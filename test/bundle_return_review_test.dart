import 'dart:io';

import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_models.dart';
import 'package:chaenggyeotshot/features/photos/photo_models.dart';
import 'package:chaenggyeotshot/features/trips/return_review_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  test('bundle analysis and override stale return review without deriving direct checks', () async {
    final dir = await Directory.systemTemp.createTemp('bundle-return-');
    final repo = await SqliteTripRepository.open(
      factory: databaseFactoryFfi,
      databasePath: '${dir.path}/db',
    );
    try {
      final trip = await repo.createTrip('u', '여행'),
          item = await repo.addItem('u', 1, '수건', 2, '');
      await repo.setAnalysisKind('u', trip.id, item.id, AnalysisKind.towel);
      final expected = await repo.getPhotoSet(
        'u',
        trip.id,
        ChecklistStage.returning,
      );
      final photo = StagePhoto(
        id: 'a' * 48,
        ownerId: 'u',
        tripId: trip.id,
        stage: ChecklistStage.returning,
        source: PhotoSource.gallery,
        addedAtUtcMs: 1,
        utcOffsetMinutes: 0,
        info: const PhotoImageInfo(
          mimeType: 'image/png',
          byteLength: 10,
          width: 1,
          height: 1,
        ),
      );
      await repo.publishPhotoSet(expected, 'b' * 48, [
        photo,
      ], isCurrent: () => true);
      final review = await repo.prepareReturnReview('u', trip.id);
      final request = await repo.beginBundleAnalysis(
        'u',
        trip.id,
        ChecklistStage.returning,
        'c' * 48,
        BundlePurpose.comparison,
      );
      await repo.publishBundleAnalysis(
        request,
        BundleAnalysisResponse({
          'P1': {
            AnalysisKind.towel: const AnalysisFinding(
              AnalysisVerdict.seen,
              '수건 모양',
            ),
          },
        }),
        isCurrent: () => true,
      );
      await expectLater(
        repo.applyReturnReview(review, {item.id: true}, isCurrent: () => true),
        throwsA(isA<ReturnReviewStaleException>()),
      );
      expect(
        (await repo.listItems('u', trip.id)).single.returnChecked,
        isFalse,
      );
      final fresh = await repo.prepareReturnReview('u', trip.id);
      expect(
        (fresh as dynamic).bundleAnalysis.results[item.id].effective,
        AnalysisVerdict.seen,
      );
    } finally {
      await repo.close();
      await dir.delete(recursive: true);
    }
  });
}
