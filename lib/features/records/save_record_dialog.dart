import 'package:flutter/material.dart';

import '../../widgets/review_page_layout.dart';

import '../photos/photo_models.dart';
import '../storage/storage_failure.dart';
import '../trips/item_review_labels.dart';
import '../trips/trip_detail_controller.dart';
import '../trips/trip_repository.dart';
import 'inspection_record.dart';
import 'record_controller.dart';
import 'record_evidence_coordinator.dart';
import 'record_evidence_models.dart';
import 'record_style.dart';

class SaveRecordPage extends StatefulWidget {
  const SaveRecordPage({super.key, required this.detail, this.evidence});
  final TripDetailController detail;
  final RecordEvidenceCoordinator? evidence;
  @override
  State<SaveRecordPage> createState() => _SaveRecordPageState();
}

class _SaveRecordPageState extends State<SaveRecordPage> {
  late final _attempt = RecordSaveAttempt(
    session: widget.detail.session,
    tripId: widget.detail.trip.id,
    stage: widget.detail.stage,
    evidence: widget.evidence,
  );
  late final _name = widget.detail.trip.name;
  late final _items = List.of(widget.detail.items);
  bool _busy = false;
  bool _preparing = false;
  bool _photoFailed = false;
  bool _invalidated = false;
  String? _error;

  Future<void> _resumeForRetry() async {
    final repository = widget.detail.session.repository;
    if (repository is SqliteTripRepository &&
        repository.storageHealth.isPaused) {
      await repository.recheckStorage();
      if (!widget.detail.session.active || !mounted) {
        throw const RecordEvidenceSessionChanged();
      }
      await repository.resumeStorage();
    }
  }

  @override
  void initState() {
    super.initState();
    widget.detail.addListener(_detailChanged);
    if (widget.evidence != null) _prepare();
  }

  void _detailChanged() {
    if (_invalidated ||
        (widget.detail.stage == _attempt.stage && !widget.detail.deleted)) {
      return;
    }
    _invalidated = true;
    _attempt.dispose();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop();
      }
    });
  }

  Future<void> _prepare({bool retry = false}) async {
    setState(() {
      _preparing = true;
      _error = null;
    });
    try {
      if (retry) await _resumeForRetry();
      await _attempt.prepare();
      if (mounted && widget.detail.session.active) {
        setState(() => _preparing = false);
      }
    } catch (failure) {
      if (mounted && widget.detail.session.active) {
        setState(() {
          _preparing = false;
          _error = StorageFailure.classify(failure).message;
        });
      }
    }
  }

  @override
  void dispose() {
    widget.detail.removeListener(_detailChanged);
    _attempt.dispose();
    super.dispose();
  }

  Future<void> _save({bool omitPhoto = false}) async {
    if (_busy || _preparing || _invalidated || !widget.detail.session.active) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _resumeForRetry();
      final record = await _attempt.save(omitPhoto: omitPhoto);
      if (mounted && widget.detail.session.active) {
        Navigator.of(context).pop(record);
      }
    } on RecordEvidenceChanged {
      try {
        await _attempt.refresh();
        if (mounted && widget.detail.session.active) {
          setState(() {
            _busy = false;
            _photoFailed = false;
            _error = '점검 상태가 바뀌었어요. 최신 요약을 확인한 뒤 다시 저장해주세요.';
          });
        }
      } catch (failure) {
        if (mounted && widget.detail.session.active) {
          setState(() {
            _busy = false;
            _error = StorageFailure.classify(failure).message;
          });
        }
      }
    } catch (failure) {
      if (mounted && widget.detail.session.active) {
        setState(() {
          _busy = false;
          _photoFailed = failure is PhotoFailure;
          final cause = failure is PhotoFailure
              ? failure.storageFailure
              : failure is StorageFailure
              ? failure
              : null;
          _error = failure is RecordBundleCopyFailure
              ? '${cause?.message ?? '사진 보관에 실패했어요.'} 사진 ${failure.failedPositions.map((p) => p + 1).join(', ')} · 다른 사진과 입력은 유지했어요. 다시 시도하거나 문제 사진만 제외할 수 있어요. 제외해도 기록 저장 공간이 필요해요.'
              : failure is RegistrationException
              ? failure.message
              : failure is PhotoFailure
              ? '${cause?.message ?? '사진을 보관하지 못했어요.'} 다시 시도하거나 사진 제외를 선택해주세요. 유효한 사진 판정 텍스트는 유지돼요. 제외해도 기록 저장 공간이 필요해요.'
              : StorageFailure.classify(failure, write: true).message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final draft = _attempt.draft;
    final items = draft?.items ?? _items;
    final targets = items
        .where((item) => item.isTargetFor(_attempt.stage))
        .toList();
    final qualifiers = duplicateItemQualifiers(items);
    final incomplete = [
      for (final item in targets)
        if (!item.isCheckedFor(_attempt.stage))
          [item.name, ?qualifiers[item.id]].join(' · '),
    ];
    final stage = stageLabel(_attempt.stage);
    final done = targets.length - incomplete.length;
    final fraction = targets.isEmpty ? 0.0 : done / targets.length;
    final photos = draft?.photos.length ?? 0;
    final evidence = draft?.evidence;
    final disabled =
        _busy || _preparing || _invalidated || !widget.detail.session.active;
    final colors = recordColors(context);
    final theme = Theme.of(context);
    final body = theme.textTheme.bodyMedium?.copyWith(
      color: colors.onSurfaceVariant,
    );
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        backgroundColor: colors.surface,
        appBar: recordAppBar(context, '$stage 기록 저장'),
        body: SafeArea(
          top: false,
          child: ReviewPageLayout(
            scrollKey: const Key('record-save-scroll'),
            header: const SizedBox.shrink(),
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(draft?.tripName ?? _name, style: body),
                      const SizedBox(height: 6),
                      Text(
                        '지금의 점검을 남겨요.',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 20),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.surfaceContainer,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                spacing: 8,
                                children: [
                                  Text(
                                    '$stage 점검',
                                    style: theme.textTheme.titleMedium,
                                  ),
                                  Text(
                                    '${(fraction * 100).round()}%',
                                    style: theme.textTheme.titleMedium,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '$done/${targets.length}개 직접 확인',
                                style: body,
                              ),
                              const SizedBox(height: 10),
                              RecordProgressLine(value: fraction),
                              const SizedBox(height: 8),
                              Text(
                                '완료 $done개 · 미완료 ${incomplete.length}개',
                                style: body,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (_preparing)
                        const Text('저장 요약을 확인하는 중…')
                      else if (draft != null || widget.evidence == null)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            photos == 0
                                ? Icons.no_photography_outlined
                                : Icons.photo_library_outlined,
                          ),
                          title: Text(
                            photos == 0 ? '사진 없는 기록' : '기록에 포함할 사진 $photos장',
                          ),
                          subtitle: Text(
                            [
                              photos == 0
                                  ? '직접 체크 상태를 보관해요.'
                                  : '사진을 저장 당시 사본으로 보관해요.',
                              if (evidence != null && evidence.resultCount > 0)
                                '유효 사진 판정 ${evidence.resultCount}항목',
                              if (evidence != null && evidence.staleCount > 0)
                                '지난 사진 판정 ${evidence.staleCount}항목',
                            ].join('\n'),
                            style: body,
                          ),
                        ),
                      if (evidence?.comparisonState == 'pending' ||
                          evidence?.discoveryState == 'pending')
                        Text(
                          '새 결과는 아직 저장되지 않았어요. 현재 저장된 판정만 기록해요.',
                          style: body,
                        ),
                      const SizedBox(height: 8),
                      if (incomplete.isNotEmpty)
                        ExpansionTile(
                          key: const Key('record-save-incomplete'),
                          tilePadding: EdgeInsets.zero,
                          expandedAlignment: Alignment.centerLeft,
                          expandedCrossAxisAlignment: CrossAxisAlignment.start,
                          expansionAnimationStyle:
                              MediaQuery.disableAnimationsOf(context)
                              ? AnimationStyle.noAnimation
                              : const AnimationStyle(
                                  duration: Duration(milliseconds: 200),
                                ),
                          title: Text('미완료 준비물 · ${incomplete.length}개'),
                          subtitle: Text(
                            incomplete.length <= 3
                                ? incomplete.join(', ')
                                : '${incomplete.take(3).join(', ')} 외 ${incomplete.length - 3}개',
                            style: body,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          children: [
                            for (final name in incomplete)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Text(name),
                              ),
                          ],
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Text(
                            targets.isEmpty ? '점검 대상이 없어요.' : '모든 준비물을 확인했어요.',
                            style: body,
                          ),
                        ),
                      const SizedBox(height: 16),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.info_outline,
                            size: 17,
                            color: colors.onSurfaceVariant,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '현재 점검 상태를 기록으로 보관해요. 기록을 저장해도 현재 체크는 바뀌지 않아요.',
                              style: body,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        _error!,
                        style: TextStyle(color: colors.error),
                      ),
                    ),
                    if (widget.evidence != null && draft == null)
                      TextButton(
                        onPressed: disabled
                            ? null
                            : () => _prepare(retry: true),
                        child: const Text('요약 다시 불러오기'),
                      ),
                  ],
                  if (_photoFailed)
                    TextButton(
                      key: const Key('record-omit-photo'),
                      onPressed: disabled ? null : () => _save(omitPhoto: true),
                      child: Text(
                        draft?.evidence.bundle == null
                            ? '사진 제외하고 저장'
                            : '문제 사진 제외하고 저장',
                      ),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                            backgroundColor: colors.surfaceContainer,
                            foregroundColor: colors.onSurface,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: _busy
                              ? null
                              : () => Navigator.of(context).pop(),
                          child: const Text('취소'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: FilledButton(
                          key: const Key('record-confirm-save'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                            backgroundColor: colors.primary,
                            foregroundColor: colors.onPrimary,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed:
                              disabled ||
                                  targets.isEmpty ||
                                  (widget.evidence != null && draft == null)
                              ? null
                              : _save,
                          child: Text(
                            _busy ? '기록 저장 중…' : '이 상태로 저장',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
