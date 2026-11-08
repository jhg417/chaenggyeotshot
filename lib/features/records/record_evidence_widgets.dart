import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../photos/photo_models.dart';
import '../photos/photo_widgets.dart';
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

String recordAttachmentLabel(RecordEvidenceSummary? summary) =>
    (summary?.format == 2 || summary?.format == 3)
    ? '사진 ${summary!.photoCount}장 중 ${summary.savedPhotoCount}장 보관'
    : recordPhotoLabel(summary?.photoStatus ?? RecordPhotoStatus.legacy);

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
      return const Text('기록 첨부를 읽을 수 없어요. 직접 체크 기록은 유지돼요.');
    }
    if (stored == null || stored.format == 0) {
      return const Text('기존 체크 기록 · 사진/AI 미포함');
    }
    final photo = stored.photo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (coordinator != null &&
            (stored.photoStatus == RecordPhotoStatus.saved ||
                (stored.bundle?.savedCount ?? 0) > 0))
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('사진을 누르면 크게 볼 수 있어요'),
          ),
        if (stored.bundle != null) ...[
          Text(
            '기록 당시 사진 ${stored.bundle!.photos.length}장 중 ${stored.bundle!.savedCount}장 보관',
          ),
          for (final (position, p) in stored.bundle!.photos.indexed) ...[
            const SizedBox(height: 8),
            Text(
              '사진 ${position + 1}${p.status == RecordPhotoStatus.saved ? '' : ' · 파일 제외'}',
            ),

            if (p.status == RecordPhotoStatus.saved && coordinator != null)
              _RecordPhoto(
                evidence: RecordEvidence(
                  format: 1,
                  photoStatus: p.status,
                  photo: p.photo,
                  photoToken: p.token,
                ),
                coordinator: coordinator!,
                session: session,
                position: position,
              )
            else if (p.status != RecordPhotoStatus.saved)
              const Text('사진 파일은 제외하고 당시 정보와 판정 근거를 보관했어요.'),
          ],
        ] else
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
        if (stored.bundle != null)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('당시 사진 정보'),
            children: [
              for (final (i, p) in stored.bundle!.photos.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    '사진 ${i + 1} · 앱 추가 ${evidenceTime(p.photo.addedAtUtcMs, p.photo.utcOffsetMinutes)}',
                  ),
                ),
            ],
          ),
        const SizedBox(height: 8),
        Text(
          '유효 사진 판정 ${stored.resultCount}항목 · 미분석 ${stored.unanalyzedCount} · 종류 미지정/지원 외 ${stored.unmappedCount}',
        ),
        if (stored.staleCount > 0)
          Text('이전 참고 판정 ${stored.staleCount}항목 · 현재 유효 판정에 포함하지 않아요.'),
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
    if (result.state != RecordAiResultState.result &&
        result.state != RecordAiResultState.stale) {
      return Text(
        result.state == RecordAiResultState.unmapped
            ? '사진 판정: 종류 미지정 / 지원 외'
            : '사진 판정: 미분석',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (result.state == RecordAiResultState.stale)
          const Text('이전 참고 판정 · 현재 사진/대조 정보와 일치하지 않아요.'),
        Text(
          '사진 판정: ${result.effective!.label}${result.override == null ? '' : ' · 사용자 수정'}',
        ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 12),
          title: const Text('판정 상세'),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${result.bundle == null ? '원래 AI' : '원래 묶음 판정'}: ${result.original!.label}',
            ),
            if (result.override != null)
              Text('사용자 수정: ${result.override!.label}'),
            Text(
              result.comparisonName == null
                  ? '당시 종류: ${result.kindLabel}'
                  : '당시 대조 이름: ${result.comparisonName}',
            ),
            if (result.comparisonHint?.isNotEmpty ?? false)
              Text('당시 구별 힌트: ${result.comparisonHint}'),
            if (result.origin == RecordResultOrigin.openDiscovery)
              Text('원래 AI 제안 이름: ${result.originalName}'),
            if (result.bundle != null) ...[
              for (final f in result.bundle!.findings)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '${result.state == RecordAiResultState.stale ? '이전 분석 사진' : '사진'} ${f.slot.substring(1)} · 원래 AI: ${f.verdict.label}\n근거: ${f.reason}',
                  ),
                ),
              Text('묶음 정리 규칙: ${result.bundle!.aggregationVersion}'),
            ] else
              Text('근거: ${result.reason}'),
            Text(
              '출처: ${switch (result.origin) {
                RecordResultOrigin.legacySingle => '이전 6종 기준 · 단일 사진',
                RecordResultOrigin.legacyBundle => '이전 6종 기준 · 묶음 사진',
                RecordResultOrigin.openDiscovery => '자유 품목 · 출발 사진 목록 생성',
                RecordResultOrigin.openComparison => '자유 품목 · 목록 대조',
                _ => result.source?.name == 'discovery' ? '출발 사진 목록 생성' : '목록 대조',
              }}',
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
    this.position,
  });
  final RecordEvidence evidence;
  final RecordEvidenceCoordinator coordinator;
  final TripController session;
  final int? position;
  @override
  State<_RecordPhoto> createState() => _RecordPhotoState();
}

class _RecordPhotoState extends State<_RecordPhoto> {
  late Future<String> _path = widget.coordinator.photoPath(widget.evidence);
  ImageProvider? _provider;
  void _reread() {
    if (!widget.session.active) return;
    _provider?.evict();
    setState(() {
      _provider = null;
      _path = widget.coordinator.photoPath(widget.evidence);
      _path.ignore();
    });
  }

  Widget _failure(Object error) => PhotoReadFailure(
    number: (widget.position ?? 0) + 1,
    error: error,
    onRetry: widget.session.active ? _reread : null,
  );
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
      if (snapshot.hasError) return _failure(snapshot.error!);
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
        child: Semantics(
          button: true,
          label: '기록 당시 사진 ${(widget.position ?? 0) + 1} 크게 보기',
          child: InkWell(
            key: widget.position == null
                ? const Key('record-photo-enlarge')
                : Key('record-photo-enlarge-${widget.position}'),
            onTap: () {
              if (!widget.session.active) return;
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => _RecordPhotoPage(
                    path: path,
                    photo: widget.evidence.photo!,
                    session: widget.session,
                    number: (widget.position ?? 0) + 1,
                  ),
                ),
              );
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Image(
                  image: _provider!,
                  height: 200,
                  fit: BoxFit.contain,
                  excludeFromSemantics: true,
                  errorBuilder: (_, error, stack) => _failure(error),
                ),
              ],
            ),
          ),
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
    required this.number,
  });
  final String path;
  final StagePhoto photo;
  final TripController session;
  final int number;
  @override
  State<_RecordPhotoPage> createState() => _RecordPhotoPageState();
}

class _RecordPhotoPageState extends State<_RecordPhotoPage> {
  late final _provider = _boundedProvider(widget.path, widget.photo.info, 2048);
  int _readVersion = 0;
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
                      key: ValueKey(_readVersion),
                      image: _provider,
                      semanticLabel: '저장 당시 점검 사진 확대',
                      errorBuilder: (_, error, stack) => PhotoReadFailure(
                        number: widget.number,
                        error: error,
                        onRetry: () async {
                          await _provider.evict();
                          if (mounted && widget.session.active) {
                            setState(() => ++_readVersion);
                          }
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
  );
}
