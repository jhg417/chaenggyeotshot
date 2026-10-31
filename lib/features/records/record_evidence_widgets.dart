import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../photos/photo_models.dart';
import '../trips/trip_controller.dart';
import 'record_evidence_coordinator.dart';
import 'record_evidence_models.dart';

String recordPhotoLabel(RecordPhotoStatus status) => switch (status) {
  RecordPhotoStatus.legacy => '기존 체크 기록 · 사진/AI 미포함',
  RecordPhotoStatus.saved => '사진 포함',
  RecordPhotoStatus.none => '사진 없음',
  RecordPhotoStatus.omittedByUser => '사진 파일 제외 · 사용자 선택',
  RecordPhotoStatus.omittedUnavailable => '사진 파일 제외 · 보관 불가',
};

String evidenceTime(int utcMs, int offset) {
  final date = DateTime.fromMillisecondsSinceEpoch(
    utcMs,
    isUtc: true,
  ).add(Duration(minutes: offset));
  String pad(int value) => value.toString().padLeft(2, '0');
  return '${date.year}.${pad(date.month)}.${pad(date.day)} '
      '${pad(date.hour)}:${pad(date.minute)} '
      '(UTC${offset < 0 ? '-' : '+'}${pad(offset.abs() ~/ 60)}:${pad(offset.abs() % 60)})';
}

/// Frozen evidence only. It never reads current trip analysis or changes checks.
class RecordEvidencePanel extends StatelessWidget {
  const RecordEvidencePanel({
    super.key,
    required this.evidence,
    required this.evidenceError,
    required this.session,
    this.coordinator,
  });
  final RecordEvidence? evidence;
  final bool evidenceError;
  final TripController session;
  final RecordEvidenceCoordinator? coordinator;

  @override
  Widget build(BuildContext context) {
    if (!session.active) return const SizedBox.shrink();
    final stored = evidence;
    if (evidenceError) {
      return const Text('기록 첨부를 읽을 수 없어요. 체크 기록은 아래에서 확인할 수 있어요.');
    }
    if (stored == null || stored.format == 0) {
      return const Text('기존 체크 기록 · 사진/AI 미포함');
    }
    final photo = stored.photo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(recordPhotoLabel(stored.photoStatus)),
        if (photo != null) ...[
          const SizedBox(height: 8),
          Text(
            '기록 당시 사진 · 앱 추가 시각 ${evidenceTime(photo.addedAtUtcMs, photo.utcOffsetMinutes)}',
          ),
          if (stored.photoStatus == RecordPhotoStatus.saved)
            if (coordinator != null)
              _RecordPhoto(
                evidence: stored,
                coordinator: coordinator!,
                session: session,
              )
            else
              const Text('기록 사진을 열 수 없어요'),
        ],
        const SizedBox(height: 8),
        Text(
          '유효 사진 판정 ${stored.resultCount}항목 · 미분석 ${stored.unanalyzedCount} · 종류 미지정/지원 외 ${stored.unmappedCount}',
        ),
        if (stored.comparisonState != 'not_requested')
          Text('저장 당시 대조 상태: ${_requestState(stored.comparisonState)}'),
        if (stored.discoveryState != 'not_requested' &&
            stored.discoveryState != 'not_applicable')
          Text('저장 당시 출발 생성 상태: ${_requestState(stored.discoveryState)}'),
        if (stored.comparisonFailureCode != null ||
            stored.discoveryFailureCode != null)
          const Text('분석 실패는 물품이 없다는 판정이 아니에요.'),
        if (stored.catalogChanged)
          const Text('저장 당시 분석 종류가 변경되어 새 분석이 필요한 상태였어요.'),
        const SizedBox(height: 8),
        const Text('사진 판정은 실제 수납·소유·정확한 수량을 보증하지 않아요. 직접 체크와 별개예요.'),
      ],
    );
  }
}

String _requestState(String state) => switch (state) {
  'succeeded' => '완료',
  'ready' => '후보 검토 대기',
  'applied' => '목록 추가 완료',
  'pending' => '새 결과가 아직 저장 확정되지 않음',
  'failed' => '실패',
  'cancelled' => '취소',
  'interrupted' => '중단',
  'discarded' => '입력 변경으로 폐기',
  _ => '요청 없음',
};

class RecordAiResultView extends StatelessWidget {
  const RecordAiResultView({super.key, required this.result});
  final RecordAiResult result;

  @override
  Widget build(BuildContext context) {
    if (result.state != RecordAiResultState.result) {
      return Text(
        result.state == RecordAiResultState.unmapped
            ? '사진 판정: 종류 미지정 / 지원 외'
            : '사진 판정: 미분석',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '사진 판정: ${result.effective!.label}${result.override == null ? '' : ' · 사용자 수정'}',
        ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 12),
          title: const Text('판정 상세'),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('원래 AI: ${result.original!.label}'),
            if (result.override != null)
              Text('사용자 수정: ${result.override!.label}'),
            Text('당시 종류: ${result.kindLabel}'),
            Text('근거: ${result.reason}'),
            Text(
              '출처: ${result.source?.name == 'discovery' ? '출발 사진 목록 생성' : '목록 대조'}',
            ),
            Text('설정 모델: ${result.model}'),
            if (result.completedAtUtcMs != null)
              Text('분석 완료 시각: ${evidenceTime(result.completedAtUtcMs!, 0)}'),
            if (result.userUpdatedAtUtcMs != null)
              Text('수정 시각: ${evidenceTime(result.userUpdatedAtUtcMs!, 0)}'),
            Text(
              '카탈로그: ${result.catalogVersion} · 프롬프트: ${result.promptVersion} · 형식: ${result.schemaVersion}',
            ),
          ],
        ),
      ],
    );
  }
}

class _RecordPhoto extends StatefulWidget {
  const _RecordPhoto({
    required this.evidence,
    required this.coordinator,
    required this.session,
  });
  final RecordEvidence evidence;
  final RecordEvidenceCoordinator coordinator;
  final TripController session;
  @override
  State<_RecordPhoto> createState() => _RecordPhotoState();
}

class _RecordPhotoState extends State<_RecordPhoto> {
  late final _path = widget.coordinator.photoPath(widget.evidence);
  ImageProvider? _provider;
  @override
  void dispose() {
    _provider?.evict();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    future: _path,
    builder: (context, snapshot) {
      if (!widget.session.active) return const SizedBox.shrink();
      if (snapshot.hasError) return const Text('기록 사진을 열 수 없어요');
      if (!snapshot.hasData) {
        return const Padding(
          padding: EdgeInsets.all(16),
          child: CircularProgressIndicator(),
        );
      }
      final path = snapshot.data!;
      _provider ??= _boundedProvider(path, widget.evidence.photo!.info, 512);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Image(
              image: _provider!,
              height: 180,
              fit: BoxFit.contain,
              semanticLabel: '저장 당시 점검 사진',
              errorBuilder: (_, error, stack) => const Text('기록 사진을 열 수 없어요'),
            ),
            TextButton.icon(
              key: const Key('record-photo-enlarge'),
              icon: const Icon(Icons.zoom_in),
              label: const Text('기록 사진 확대'),
              onPressed: () {
                if (!widget.session.active) return;
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => _RecordPhotoPage(
                      path: path,
                      photo: widget.evidence.photo!,
                      session: widget.session,
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      );
    },
  );
}

ImageProvider _boundedProvider(String path, PhotoImageInfo info, int side) {
  final scale = math.min(1.0, side / math.max(info.width, info.height));
  return ResizeImage(
    FileImage(File(path)),
    width: math.max(1, (info.width * scale).floor()),
    height: math.max(1, (info.height * scale).floor()),
  );
}

class _RecordPhotoPage extends StatefulWidget {
  const _RecordPhotoPage({
    required this.path,
    required this.photo,
    required this.session,
  });
  final String path;
  final StagePhoto photo;
  final TripController session;
  @override
  State<_RecordPhotoPage> createState() => _RecordPhotoPageState();
}

class _RecordPhotoPageState extends State<_RecordPhotoPage> {
  late final _provider = _boundedProvider(widget.path, widget.photo.info, 2048);
  @override
  void dispose() {
    _provider.evict();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('기록 당시 사진')),
    body: !widget.session.active
        ? const SizedBox.shrink()
        : Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  '앱 추가 시각 ${evidenceTime(widget.photo.addedAtUtcMs, widget.photo.utcOffsetMinutes)}',
                ),
              ),
              Expanded(
                child: InteractiveViewer(
                  child: Center(
                    child: Image(
                      image: _provider,
                      semanticLabel: '저장 당시 점검 사진 확대',
                      errorBuilder: (_, error, stack) =>
                          const Text('기록 사진을 열 수 없어요'),
                    ),
                  ),
                ),
              ),
            ],
          ),
  );
}
