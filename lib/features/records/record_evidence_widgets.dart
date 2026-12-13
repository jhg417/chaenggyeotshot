import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../analysis/analysis_models.dart';
import '../photos/evidence_photo_controls.dart';
import '../photos/photo_models.dart';
import '../photos/photo_widgets.dart';
import '../photos/photo_zoom_viewer.dart';
import '../trips/trip_controller.dart';
import 'record_evidence_coordinator.dart';
import 'record_evidence_models.dart';
import 'record_style.dart';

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
    this.onPhotoReadChanged,
    this.selectedPhotoIndex,
  });
  final RecordEvidence? evidence;
  final bool evidenceError;
  final TripController session;
  final RecordEvidenceCoordinator? coordinator;
  final void Function(
    int number,
    RecordPhotoRead source,
    RecordReadState state,
  )?
  onPhotoReadChanged;
  final int? selectedPhotoIndex;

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
    final bundle = stored.bundle;
    final position = selectedPhotoIndex;
    final counts = <AnalysisVerdict, int>{};
    for (final result in stored.results.values) {
      if (result.state != RecordAiResultState.result) continue;
      final verdict = result.effective!;
      counts[verdict] = (counts[verdict] ?? 0) + 1;
    }
    final muted = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: recordColors(context).onSurfaceVariant);
    final images = [
      if (bundle != null) ...[
        for (final (i, entry) in bundle.photos.indexed)
          if (position == null || position == i)
            (
              index: i,
              status: entry.status,
              photo: entry.photo,
              token: entry.token,
            ),
      ] else if (stored.photo case final photo?)
        (
          index: 0,
          status: stored.photoStatus,
          photo: photo,
          token: stored.photoToken,
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (position == null && bundle != null)
          Text('기록 당시 사진 ${bundle.photos.length}장 중 ${bundle.savedCount}장 보관'),
        if (position != null &&
            images.isEmpty &&
            stored.photoStatus == RecordPhotoStatus.none)
          const Text('사진 없는 점검 기록')
        else if (bundle == null &&
            (position == null || stored.photoStatus != RecordPhotoStatus.saved))
          Text(recordPhotoLabel(stored.photoStatus)),
        for (final image in images)
          AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            switchInCurve: Curves.easeOut,
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.topCenter,
              fit: StackFit.passthrough,
              children: [
                // Keep the same keyed parent as a photo fades out. Remounting
                // an outgoing preview would trigger another file read.
                for (final child in [...previous, ?current])
                  ExcludeSemantics(
                    key: child.key,
                    excluding: child != current,
                    child: IgnorePointer(
                      ignoring: child != current,
                      child: child,
                    ),
                  ),
              ],
            ),
            child: image.status != RecordPhotoStatus.saved
                ? Text(
                    bundle == null
                        ? '사진 파일은 제외하고 당시 정보와 판정 근거를 보관했어요.'
                        : '사진 ${image.index + 1} · 파일 제외\n${recordPhotoLabel(image.status)}',
                    style: muted,
                  )
                : coordinator == null ||
                      image.token == null ||
                      image.token!.isEmpty
                ? _RecordReadFailure(
                    hasVerdict: stored.resultCount + stored.staleCount > 0,
                  )
                : _RecordPhoto(
                    key: ValueKey((image.index, image.token)),
                    evidence: bundle == null
                        ? stored
                        : RecordEvidence(
                            format: 1,
                            photoStatus: image.status,
                            photo: image.photo,
                            photoToken: image.token,
                          ),
                    coordinator: coordinator!,
                    session: session,
                    hasVerdict: stored.resultCount + stored.staleCount > 0,
                    position: bundle == null ? null : image.index,
                    onReadChanged: onPhotoReadChanged,
                  ),
          ),
        const SizedBox(height: 20),
        Text(
          '저장 당시 판정',
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          stored.resultCount == 0
              ? '저장 당시 유효한 사진 판정이 없어요.'
              : '기록 전체 · 유효 판정 ${stored.resultCount}개',
          style: muted,
        ),
        if (stored.results.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                for (final verdict in AnalysisVerdict.values)
                  if (counts[verdict] case final count?)
                    Text('${verdict.label} $count개'),
                if (stored.unanalyzedCount > 0)
                  Text('미분석 ${stored.unanalyzedCount}개'),
                if (stored.unmappedCount > 0)
                  Text('종류 미지정/지원 외 ${stored.unmappedCount}개'),
              ],
            ),
          ),
        if (stored.staleCount > 0)
          Text(
            '지난 분석 ${stored.staleCount}항목 · 저장 당시 유효 판정에서 제외됐어요.',
            style: muted,
          ),
        if (stored.comparisonState != 'not_requested')
          Text(
            '저장 당시 대조 상태: ${recordAnalysisStateLabel(stored.comparisonState)}',
            style: muted,
          ),
        if (stored.discoveryState != 'not_requested' &&
            stored.discoveryState != 'not_applicable')
          Text(
            '저장 당시 출발 생성 상태: ${recordAnalysisStateLabel(stored.discoveryState)}',
            style: muted,
          ),
        if (stored.comparisonFailureCode != null ||
            stored.discoveryFailureCode != null)
          const Text('분석 실패는 물품이 없다는 판정이 아니에요.'),
        if (stored.catalogChanged)
          const Text('저장 당시 분석 종류가 변경되어 새 분석이 필요한 상태였어요.'),
      ],
    );
  }
}

enum RecordPhotoRead { thumbnail, zoom }

enum RecordReadState { loading, readable, failed }

/// Session-only observations. A saved attachment is not proof of a readable
/// file, and a cached preview cannot clear an independent zoom failure.
class RecordPhotoReads extends ChangeNotifier {
  final _states = <(int, RecordPhotoRead), RecordReadState>{};

  void report(int number, RecordPhotoRead source, RecordReadState state) {
    final key = (number, source);
    if (_states[key] == state) return;
    _states[key] = state;
    notifyListeners();
  }

  Set<int> get failedNumbers => {
    for (final entry in _states.entries)
      if (entry.value == RecordReadState.failed) entry.key.$1,
  };

  String photoLabel(
    int number,
    RecordPhotoStatus status, {
    required bool selected,
  }) {
    if (status != RecordPhotoStatus.saved) return recordPhotoLabel(status);
    final preview = _states[(number, RecordPhotoRead.thumbnail)];
    if (preview == RecordReadState.failed) return '읽기 불가';
    if (selected && preview == RecordReadState.loading) return '불러오는 중';
    if (_states[(number, RecordPhotoRead.zoom)] == RecordReadState.failed) {
      return '확대 불가';
    }
    // Switching away can stop a pending preview before it reports a result.
    return preview == RecordReadState.readable ? '정상' : '미확인';
  }

  String label(RecordEvidence evidence, {int? selected}) {
    final bundle = evidence.bundle;
    final total = bundle?.photos.length ?? (evidence.photo == null ? 0 : 1);
    if (total == 0) return '사진 없는 점검 기록';
    final saved =
        bundle?.savedCount ??
        (evidence.photoStatus == RecordPhotoStatus.saved ? 1 : 0);
    if (saved == 0) return '기록 사진 $total장 · 파일 제외';
    const preview = RecordPhotoRead.thumbnail;
    if (selected != null &&
        _states[(selected, preview)] == RecordReadState.loading) {
      return '기록 사진을 불러오는 중';
    }
    final failed = failedNumbers.length;
    if (failed == total) {
      return total == 1 ? '기록 사진 1장 · 읽기 불가' : '기록 사진 $total장 · 모두 읽기 불가';
    }
    if (failed > 0) return '기록 사진 $total장 · $failed장 읽기 불가';
    if (saved < total) return '기록 사진 $total장 · ${total - saved}장 파일 제외';
    // Only the selected photo is loaded. Don't infer the state of other slots.
    for (var i = 1; i <= total; i++) {
      if (_states[(i, preview)] != RecordReadState.readable) {
        return '기록 사진 $total장';
      }
    }
    return '기록 당시 사진 · $total장 보관';
  }
}

class RecordPhotoDetails extends StatelessWidget {
  const RecordPhotoDetails({
    super.key,
    required this.evidence,
    required this.position,
    required this.reads,
  });
  final RecordEvidence evidence;
  final int position;
  final RecordPhotoReads reads;

  @override
  Widget build(BuildContext context) {
    final bundle = evidence.bundle;
    final entry = bundle?.photos.elementAtOrNull(position);
    final photo = entry?.photo ?? evidence.photo;
    final colors = recordColors(context);
    final muted = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: colors.onSurfaceVariant);
    String accessLabel(int index) {
      final status = reads.photoLabel(
        index + 1,
        bundle?.photos[index].status ?? evidence.photoStatus,
        selected: index == position,
      );
      return '사진 ${index + 1} · $status';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (photo != null) ...[
          ListenableBuilder(
            listenable: reads,
            builder: (context, _) => Text(
              reads.label(evidence, selected: position + 1),
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          ExpansionTile(
            key: const PageStorageKey('record-photo-details'),
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 12),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            title: Text('당시 사진 정보', style: muted),
            children: [
              ListenableBuilder(
                listenable: reads,
                builder: (context, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    for (var i = 0; i < (bundle?.photos.length ?? 1); i++)
                      Text(accessLabel(i)),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '${bundle == null ? '' : '사진 ${position + 1} · '}${photo.source == PhotoSource.camera ? '카메라' : '앨범'}',
              ),
              Text(
                '앱 추가 시각 ${evidenceTime(photo.addedAtUtcMs, photo.utcOffsetMinutes)}',
                style: muted,
              ),
              if (bundle != null)
                Text(
                  '묶음 확정 시각 ${evidenceTime(bundle.confirmedAtUtcMs, bundle.utcOffsetMinutes)}',
                  style: muted,
                ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline, size: 18, color: colors.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '사진 판정은 실제 수납·소유·정확한 수량을 보장하지 않아요. 직접 체크와 별개예요.\n현재 준비물이나 사진을 바꿔도 이 기록은 바뀌지 않아요.',
                style: muted,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

String recordAnalysisStateLabel(String state) => switch (state) {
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
  const RecordAiResultView({
    super.key,
    required this.result,
    this.itemLabel,
    this.finding,
  });
  final RecordAiResult result;
  final String? itemLabel;
  final RecordPhotoFinding? finding;

  @override
  Widget build(BuildContext context) {
    final colors = recordColors(context);
    final theme = Theme.of(context).textTheme;
    final stale = result.state == RecordAiResultState.stale;
    final analyzed = result.state == RecordAiResultState.result || stale;
    final verdict = finding?.verdict ?? result.effective;
    final status = switch (result.state) {
      RecordAiResultState.unmapped => '종류 미지정 / 지원 외',
      RecordAiResultState.unanalyzed => '미분석',
      RecordAiResultState.stale => '지난 분석',
      RecordAiResultState.result => verdict!.label,
    };
    final label = itemLabel;
    final summary = Row(
      children: [
        Expanded(child: Text(label ?? '판정 상세', style: theme.titleSmall)),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            status,
            textAlign: TextAlign.end,
            style: theme.bodyMedium?.copyWith(
              fontWeight: analyzed ? FontWeight.w600 : FontWeight.w400,
              color: analyzed && !stale
                  ? colors.primary
                  : colors.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
    if (!analyzed) {
      return label == null
          ? Text('사진 판정: $status')
          : Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: summary,
            );
    }
    final reason =
        finding?.reason ?? (result.bundle == null ? result.reason : null);
    final saved =
        '사진 판정: ${result.effective!.label}${result.override == null ? '' : ' · 사용자 수정'}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (stale && label == null)
          const Text('지난 분석 · 저장 당시 사진·대조 정보와 일치하지 않아요.'),
        if (label == null) Text(saved),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 12),
          title: summary,
          minTileHeight: 48,
          subtitle: label != null && result.override != null
              ? Text(
                  '저장 당시 사용자 수정 · ${result.override!.label}',
                  style: theme.bodySmall,
                )
              : null,
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (stale && label != null)
              const Text('지난 분석 · 저장 당시 사진·대조 정보와 일치하지 않아요.'),
            if (reason != null && reason.isNotEmpty) ...[
              EvidenceExplanation(reason),
              const SizedBox(height: 10),
            ],
            if (result.indistinguishable)
              const Text('이름이 같은 물품을 사진에서 구별하기 어려웠어요.'),
            Text(
              '${finding == null ? '' : '기록 전체 · '}${result.bundle == null ? '원래 AI' : '원래 묶음 판정'}: ${result.original!.label}',
            ),
            if (result.override != null)
              Text('사용자 수정: ${result.override!.label}'),
            if (result.comparisonName != null || result.kindLabel != null)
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
                if (finding == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '${result.state == RecordAiResultState.stale ? '이전 분석 사진' : '사진'} ${f.slot.substring(1)} · 원래 AI: ${f.verdict.label}\n근거: ${f.reason}',
                    ),
                  ),
            ],
            Text(
              '출처: ${switch (result.origin) {
                RecordResultOrigin.legacySingle => '지난 분석 · 단일 사진',
                RecordResultOrigin.legacyBundle => '지난 분석 · 묶음 사진',
                RecordResultOrigin.openDiscovery => '자유 품목 · 출발 사진 목록 생성',
                RecordResultOrigin.openComparison => '자유 품목 · 목록 대조',
                _ => result.source?.name == 'discovery' ? '출발 사진 목록 생성' : '목록 대조',
              }}',
            ),
            if ((result.model?.isNotEmpty ?? false) ||
                result.completedAtUtcMs != null ||
                result.userUpdatedAtUtcMs != null)
              ExpansionTile(
                key: PageStorageKey((
                  'record-analysis-info',
                  result.itemId,
                  result.sourceLocalId,
                  result.completedAtUtcMs,
                )),
                tilePadding: EdgeInsets.zero,
                title: const Text('분석 정보'),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (result.model?.isNotEmpty ?? false)
                    Text('설정 모델: ${result.model}'),
                  if (result.completedAtUtcMs != null)
                    Text(
                      '분석 완료 시각: ${evidenceTime(result.completedAtUtcMs!, 0)}',
                    ),
                  if (result.userUpdatedAtUtcMs != null)
                    Text(
                      '수정 시각: ${evidenceTime(result.userUpdatedAtUtcMs!, 0)}',
                    ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

class RecordPhotoPlaceholder extends StatelessWidget {
  const RecordPhotoPlaceholder({
    super.key,
    required this.height,
    this.radius = 12,
  });
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = recordColors(context);
    return Container(
      width: double.infinity,
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Icon(
        Icons.image_outlined,
        color: colors.onSurfaceVariant,
        semanticLabel: '기록 사진 불러오는 중',
      ),
    );
  }
}

class RecordPhotoFrame extends StatelessWidget {
  const RecordPhotoFrame({
    super.key,
    required this.height,
    required this.ready,
    required this.cached,
    required this.child,
  });
  final double height;
  final bool ready, cached;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!ready) return RecordPhotoPlaceholder(height: height);
    return ColoredBox(
      color: recordColors(context).surfaceContainer,
      child: cached || MediaQuery.disableAnimationsOf(context)
          ? child
          : TweenAnimationBuilder<double>(
              duration: const Duration(milliseconds: 150),
              tween: Tween(begin: 0, end: 1),
              curve: Curves.easeOut,
              child: child,
              builder: (_, opacity, child) =>
                  Opacity(opacity: opacity, child: child),
            ),
    );
  }
}

ButtonStyle _recordPhotoAction(ColorScheme colors) => TextButton.styleFrom(
  minimumSize: const Size(0, 48),
  padding: const EdgeInsets.symmetric(horizontal: 12),
  backgroundColor: colors.surfaceContainer,
  foregroundColor: colors.onSurface,
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
);

class _RecordReadFailure extends StatelessWidget {
  const _RecordReadFailure({
    required this.hasVerdict,
    this.number,
    this.onRetry,
  });
  final bool hasVerdict;
  final int? number;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = recordColors(context);
    final muted = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: colors.onSurfaceVariant);
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.info_outline,
                size: 18,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('기록 사진을 불러올 수 없어요.', style: muted),
                    if (hasVerdict)
                      Text('저장된 사진 정보와 AI 판정은 유지돼요.', style: muted),
                  ],
                ),
              ),
            ],
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 12),
            TextButton.icon(
              style: _recordPhotoAction(colors),
              icon: const Icon(Icons.refresh_rounded, size: 20),
              label: Text('사진 $number 다시 읽기'),
              onPressed: onRetry,
            ),
          ],
        ],
      ),
    );
  }
}

class _RecordPhoto extends StatefulWidget {
  const _RecordPhoto({
    super.key,
    required this.evidence,
    required this.coordinator,
    required this.session,
    required this.hasVerdict,
    this.position,
    this.onReadChanged,
  });
  final RecordEvidence evidence;
  final RecordEvidenceCoordinator coordinator;
  final TripController session;
  final bool hasVerdict;
  final int? position;
  final void Function(
    int number,
    RecordPhotoRead source,
    RecordReadState state,
  )?
  onReadChanged;
  @override
  State<_RecordPhoto> createState() => _RecordPhotoState();
}

class _RecordPhotoState extends State<_RecordPhoto>
    with AutomaticKeepAliveClientMixin {
  late Future<String> _path = widget.coordinator.photoPath(widget.evidence);
  ImageProvider? _provider;
  final _reportedReads = <RecordPhotoRead, RecordReadState>{};
  bool _retrying = false;

  @override
  bool get wantKeepAlive => true;

  void _readStatus(RecordPhotoRead source, RecordReadState state) {
    if (_reportedReads[source] == state) return;
    _reportedReads[source] = state;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          widget.session.active &&
          widget.coordinator.active &&
          _reportedReads[source] == state) {
        widget.onReadChanged?.call((widget.position ?? 0) + 1, source, state);
      }
    });
  }

  void _reread() {
    if (_retrying || !widget.session.active || !widget.coordinator.active) {
      return;
    }
    _retrying = true;
    _provider?.evict();
    setState(() {
      _provider = null;
      _path = widget.coordinator.photoPath(widget.evidence);
      _path.ignore();
    });
  }

  Widget _failure() {
    _retrying = false;
    _readStatus(RecordPhotoRead.thumbnail, RecordReadState.failed);
    return _RecordReadFailure(
      number: (widget.position ?? 0) + 1,
      hasVerdict: widget.hasVerdict,
      onRetry: widget.session.active && widget.coordinator.active
          ? _reread
          : null,
    );
  }

  @override
  void dispose() {
    _provider?.evict();
    super.dispose();
  }

  bool _opening = false;

  Future<void> _open(String path) async {
    if (_opening || !widget.session.active || !widget.coordinator.active) {
      return;
    }
    _opening = true;
    try {
      await Navigator.of(context).push<void>(
        recordRoute(
          context,
          (_) => RecordPhotoPage(
            path: path,
            photo: widget.evidence.photo!,
            session: widget.session,
            number: (widget.position ?? 0) + 1,
            onReadChanged: (failed) => _readStatus(
              RecordPhotoRead.zoom,
              failed ? RecordReadState.failed : RecordReadState.readable,
            ),
          ),
        ),
      );
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final colors = recordColors(context);
    final height = (MediaQuery.sizeOf(context).height * .27).clamp(
      158.0,
      216.0,
    );
    return FutureBuilder<String>(
      future: _path,
      builder: (context, snapshot) {
        if (!widget.session.active || !widget.coordinator.active) {
          return const SizedBox.shrink();
        }
        // A new Future can retain the old error until the retry completes.
        if (snapshot.connectionState != ConnectionState.done) {
          _readStatus(RecordPhotoRead.thumbnail, RecordReadState.loading);
          return Column(
            children: [
              RecordPhotoPlaceholder(height: height),
              SizedBox(
                height: 56,
                child: Center(
                  child: Text(
                    '기록 사진을 불러오는 중',
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: colors.onSurfaceVariant),
                  ),
                ),
              ),
            ],
          );
        }
        if (snapshot.hasError) return _failure();
        final path = snapshot.requireData;
        _provider ??= _boundedProvider(path, widget.evidence.photo!.info, 512);
        return Image(
          image: _provider!,
          height: height,
          width: double.infinity,
          fit: BoxFit.contain,
          excludeFromSemantics: true,
          errorBuilder: (_, error, stack) => _failure(),
          frameBuilder: (_, child, frame, synchronous) {
            if (frame != null) {
              _retrying = false;
              _readStatus(RecordPhotoRead.thumbnail, RecordReadState.readable);
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Semantics(
                    button: true,
                    label: '기록 당시 사진 ${(widget.position ?? 0) + 1} 크게 보기',
                    child: InkWell(
                      key: widget.position == null
                          ? const Key('record-photo-enlarge')
                          : Key('record-photo-enlarge-${widget.position}'),
                      onTap: () => _open(path),
                      child: RecordPhotoFrame(
                        height: height,
                        ready: frame != null,
                        cached: synchronous,
                        child: child,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  style: _recordPhotoAction(colors),
                  icon: const Icon(Icons.zoom_in, size: 20),
                  label: const Text('사진 확대 보기', textAlign: TextAlign.center),
                  onPressed: () => _open(path),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

ImageProvider _boundedProvider(String path, PhotoImageInfo info, int side) {
  final scale = math.min(1.0, side / math.max(info.width, info.height));
  return ResizeImage(
    FileImage(File(path)),
    width: math.max(1, (info.width * scale).floor()),
    height: math.max(1, (info.height * scale).floor()),
  );
}

class RecordPhotoPage extends StatefulWidget {
  const RecordPhotoPage({
    super.key,
    required this.path,
    required this.photo,
    required this.session,
    required this.number,
    this.onReadChanged,
  });
  final String path;
  final StagePhoto photo;
  final TripController session;
  final int number;
  final ValueChanged<bool>? onReadChanged;
  @override
  State<RecordPhotoPage> createState() => _RecordPhotoPageState();
}

class _RecordPhotoPageState extends State<RecordPhotoPage> {
  late final _provider = _boundedProvider(widget.path, widget.photo.info, 2048);
  int _readVersion = 0;
  @override
  void dispose() {
    _provider.evict();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: recordCharcoal,
    appBar: recordAppBar(context, '기록 당시 사진 ${widget.number}'),
    body: !widget.session.active
        ? const SizedBox.shrink()
        : Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  '앱 추가 시각 ${evidenceTime(widget.photo.addedAtUtcMs, widget.photo.utcOffsetMinutes)}',
                  style: const TextStyle(color: Colors.white70),
                ),
              ),
              Expanded(
                child: Theme(
                  data: ThemeData.from(
                    colorScheme: const ColorScheme.dark(
                      primary: Colors.white,
                      onSurface: Colors.white,
                      surface: recordCharcoal,
                    ),
                  ),
                  child: PhotoZoomViewer(
                    fullScreenControls: true,
                    child: Center(
                      child: Image(
                        key: ValueKey(_readVersion),
                        image: _provider,
                        semanticLabel: '저장 당시 점검 사진 확대',
                        frameBuilder: (_, child, frame, synchronouslyLoaded) {
                          if (frame != null || synchronouslyLoaded) {
                            widget.onReadChanged?.call(false);
                          }
                          return child;
                        },
                        errorBuilder: (_, error, stack) {
                          widget.onReadChanged?.call(true);
                          return PhotoReadFailure(
                            number: widget.number,
                            error: error,
                            onRetry: () async {
                              await _provider.evict();
                              if (mounted && widget.session.active) {
                                setState(() => ++_readVersion);
                              }
                            },
                          );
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
