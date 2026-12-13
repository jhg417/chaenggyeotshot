import 'dart:convert';
import 'dart:typed_data';

import '../photos/photo_models.dart';
import '../photos/photo_evidence_box.dart';
import '../storage/storage_failure.dart';
import '../trips/trip_models.dart';

const analysisCatalogVersion = 'trial-v1';
const analysisPromptVersion = 'packing-presence-v1';
const analysisModel = 'gemini-3.5-flash-lite';

enum AnalysisKind {
  towel('towel', '수건', '수건'),
  toothbrush('toothbrush', '칫솔', '케이스 안을 포함한 칫솔'),
  waterBottle('water_bottle', '물병', '생수·음료 페트병을 포함한 물병'),
  foldingUmbrella('folding_umbrella', '접이식 우산', '접이식 우산'),
  charger('charger', '충전기', '플러그형 전원 어댑터. 케이블 단독과 충전기 세트 제외'),
  powerBank('power_bank', '보조배터리', '휴대용 보조배터리');

  const AnalysisKind(this.key, this.label, this.definition);
  final String key;
  final String label;
  final String definition;
  static AnalysisKind? fromKey(String? key) {
    for (final kind in values) {
      if (kind.key == key) return kind;
    }
    return null;
  }
}

enum AnalysisVerdict {
  seen('seen', '확인됨'),
  notSeen('not_seen', '확인되지 않음'),
  uncertain('uncertain', '판단 불확실');

  const AnalysisVerdict(this.key, this.label);
  final String key;
  final String label;
  static AnalysisVerdict fromKey(String key) => values.firstWhere(
    (value) => value.key == key,
    orElse: () => throw const AnalysisFailure('INVALID_AI_RESPONSE'),
  );
}

enum AnalysisRunState {
  pending,
  succeeded,
  failed,
  cancelled,
  interrupted,
  discarded,
}

class AnalysisFailure implements Exception {
  const AnalysisFailure(this.code, {this.storageFailure});
  final String code;
  final StorageFailure? storageFailure;
  String get message =>
      storageFailure?.message ??
      switch (code) {
        'NO_PHOTO' => '확정한 사진을 먼저 추가해주세요.',
        'NO_KINDS' => '사진 분석 종류를 먼저 설정해주세요.',
        'BUSY' => '진행 중인 분석을 먼저 마쳐주세요.',
        'INVALID_INPUT' => '사진과 분석 종류를 확인해주세요.',
        'IMAGE_TOO_LARGE' => '전송할 사진을 줄이지 못했어요. 다른 사진을 선택해주세요.',
        'AUTH_REQUIRED' || 'SESSION_CHANGED' => '로그인 상태가 바뀌었어요. 다시 확인해주세요.',
        'APP_CHECK_FAILED' ||
        'AI_NOT_CONFIGURED' => 'AI 연결 준비가 필요해요. 설정 안내를 확인해주세요.',
        'RATE_LIMITED' => 'AI 사용 한도에 도달했어요. 잠시 후 다시 시도해주세요.',
        'MODEL_UNAVAILABLE' || 'USAGE_UNAVAILABLE' => 'AI 모델과 이용 조건을 확인해주세요.',
        'BLOCKED' => 'AI가 이 사진을 분석하지 못했어요. 다른 사진이나 수동 점검을 이용해주세요.',
        'INVALID_AI_RESPONSE' => '분석 결과가 완전하지 않아 적용하지 않았어요.',
        'ANALYSIS_TIMEOUT' => '분석 결과를 기다리는 시간이 지났어요. 수동 점검을 계속할 수 있어요.',
        'NETWORK_ERROR' => '분석 결과를 받지 못했어요. 연결 상태를 확인해주세요.',
        'RESULT_SAVE_FAILED' => '결과를 저장하지 못했어요. 다시 저장할 수 있어요.',
        'SAVE_FAILED' => '저장하지 못했어요. 입력을 유지했으니 다시 시도해주세요.',
        'CANCELLED' => '분석을 취소했어요. 이미 보낸 요청의 처리는 계속될 수 있어요.',
        'INTERRUPTED' => '이전 분석이 중단됐어요. 자동으로 다시 요청하지 않아요.',
        _ => '사진이나 분석 대상이 바뀌었어요. 현재 상태에서 다시 확인해주세요.',
      };
}

class AnalysisFinding {
  const AnalysisFinding(this.verdict, this.reason, {this.box});
  final AnalysisVerdict verdict;
  final String reason;
  final PhotoEvidenceBox? box;
}

class AnalysisResponse {
  AnalysisResponse(
    Map<AnalysisKind, AnalysisFinding> findings, {
    this.modelVersion,
    this.responseId,
  }) : findings = Map.unmodifiable(findings);
  final Map<AnalysisKind, AnalysisFinding> findings;
  final String? modelVersion;
  final String? responseId;
  void requireKinds(List<AnalysisKind> kinds) {
    if (kinds.isEmpty ||
        kinds.length > 6 ||
        kinds.toSet().length != kinds.length ||
        findings.length != kinds.length ||
        !findings.keys.every(kinds.contains) ||
        findings.values.any(
          (f) => f.reason.trim().isEmpty || f.reason.runes.length > 120,
        )) {
      throw const AnalysisFailure('INVALID_AI_RESPONSE');
    }
  }
}

AnalysisResponse parseAnalysisResponse(String text, List<AnalysisKind> kinds) {
  try {
    if (utf8.encode(text).length > 32768) throw const FormatException();
    final json = jsonDecode(text);
    if (json is! Map<String, dynamic> ||
        json.length != 2 ||
        json['schemaVersion'] != 1 ||
        json['results'] is! List) {
      throw const FormatException();
    }
    final findings = <AnalysisKind, AnalysisFinding>{};
    for (final row in json['results'] as List) {
      if (row is! Map<String, dynamic> ||
          row.length != 3 ||
          row['kind'] is! String ||
          row['verdict'] is! String ||
          row['reason'] is! String) {
        throw const FormatException();
      }
      final kind = AnalysisKind.fromKey(row['kind'] as String);
      if (kind == null || findings.containsKey(kind)) {
        throw const FormatException();
      }
      findings[kind] = AnalysisFinding(
        AnalysisVerdict.fromKey(row['verdict'] as String),
        (row['reason'] as String).trim(),
      );
    }
    final response = AnalysisResponse(findings);
    response.requireKinds(kinds);
    return response;
  } catch (_) {
    throw const AnalysisFailure('INVALID_AI_RESPONSE');
  }
}

class AnalysisMapping {
  const AnalysisMapping(this.itemId, this.kind, this.revision);
  final int itemId;
  final AnalysisKind? kind;
  final int revision;
}

class AnalysisRequest {
  AnalysisRequest({
    required this.id,
    required this.ownerId,
    required this.tripId,
    required this.stage,
    required this.photo,
    required this.requestId,
    required this.inputKey,
    required this.mappings,
    this.catalogVersion = analysisCatalogVersion,
    this.model = analysisModel,
  });
  final int id;
  final String ownerId;
  final int tripId;
  final ChecklistStage stage;
  final StagePhoto photo;
  final String requestId;
  final String inputKey;
  final List<AnalysisMapping> mappings;
  final String catalogVersion;
  final String model;
  List<AnalysisKind> get kinds =>
      orderedKinds(mappings.map((m) => m.kind).whereType<AnalysisKind>());
}

List<AnalysisKind> orderedKinds(Iterable<AnalysisKind> kinds) {
  final set = kinds.toSet();
  return List.unmodifiable(AnalysisKind.values.where(set.contains));
}

enum AnalysisResultSource { comparison, discovery }

class AnalysisItemResult {
  const AnalysisItemResult({
    required this.analysisId,
    required this.itemId,
    required this.photoId,
    required this.kind,
    required this.revision,
    required this.original,
    required this.reason,
    required this.completedAtUtcMs,
    required this.model,
    this.override,
    this.photoAddedAtUtcMs,
    this.source = AnalysisResultSource.comparison,
  });
  final AnalysisResultSource source;
  final int analysisId;
  final int itemId;
  final String photoId;
  final AnalysisKind kind;
  final int revision;
  final AnalysisVerdict original;
  final String reason;
  final AnalysisVerdict? override;
  final int completedAtUtcMs;
  final String model;
  final int? photoAddedAtUtcMs;
  AnalysisVerdict get effective => override ?? original;
}

class AnalysisOverview {
  AnalysisOverview({
    required this.photoId,
    required List<AnalysisMapping> mappings,
    required Map<int, AnalysisItemResult> results,
    this.latestState,
    this.latestRequestId,
    this.latestFailureCode,
    this.catalogChanged = false,
  }) : mappings = List.unmodifiable(mappings),
       results = Map.unmodifiable(results);
  final String? photoId;
  final List<AnalysisMapping> mappings;
  final Map<int, AnalysisItemResult> results;
  final AnalysisRunState? latestState;
  final String? latestRequestId;
  final String? latestFailureCode;
  final bool catalogChanged;
  List<AnalysisKind> get kinds =>
      orderedKinds(mappings.map((m) => m.kind).whereType<AnalysisKind>());
  AnalysisMapping mappingFor(int itemId) => mappings.firstWhere(
    (m) => m.itemId == itemId,
    orElse: () => AnalysisMapping(itemId, null, 0),
  );
}

class AnalysisInput {
  AnalysisInput({
    required this.ownerId,
    required this.kinds,
    required this.image,
  });
  final String ownerId;
  final List<AnalysisKind> kinds;
  final Uint8List image;
}
