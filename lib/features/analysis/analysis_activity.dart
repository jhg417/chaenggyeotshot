import '../trips/trip_models.dart';

enum AnalysisStep { preparing, waiting, saving }

/// Presentation of one request; never persisted or used to grant write access.
class AnalysisActivity {
  AnalysisActivity({
    required this.tripId,
    required this.stage,
    required this.step,
    Iterable<String> photoIds = const [],
  }) : photoIds = List.unmodifiable(photoIds);

  final int tripId;
  final ChecklistStage stage;
  final AnalysisStep step;
  final List<String> photoIds;

  String get label => switch (step) {
    AnalysisStep.preparing => '사진 준비 중',
    AnalysisStep.waiting => '사진 ${photoIds.length}장을 함께 분석 중',
    AnalysisStep.saving => '받은 결과 확인·저장 중',
  };

  bool matchesPhotos(Iterable<String> ids) {
    final other = ids.toList();
    return photoIds.isNotEmpty &&
        photoIds.length == other.length &&
        Iterable<int>.generate(other.length)
            .every((i) => photoIds[i] == other[i]);
  }
}
