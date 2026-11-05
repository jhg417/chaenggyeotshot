import 'package:flutter/material.dart';

import '../photos/photo_models.dart';
import '../storage/storage_failure.dart';
import '../trips/trip_detail_controller.dart';
import '../trips/trip_repository.dart';
import 'inspection_record.dart';
import 'record_controller.dart';
import 'record_evidence_coordinator.dart';
import 'record_evidence_models.dart';

class SaveRecordDialog extends StatefulWidget {
  const SaveRecordDialog({super.key, required this.detail, this.evidence});
  final TripDetailController detail;
  final RecordEvidenceCoordinator? evidence;
  @override
  State<SaveRecordDialog> createState() => _SaveRecordDialogState();
}

class _SaveRecordDialogState extends State<SaveRecordDialog> {
  late final _attempt = RecordSaveAttempt(
    session: widget.detail.session,
    tripId: widget.detail.trip.id,
    stage: widget.detail.stage,
    evidence: widget.evidence,
  );
  late final _name = widget.detail.trip.name;
  late final _targets = List.of(widget.detail.targetItems);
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
      if (mounted) Navigator.of(context).pop();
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
    final targets = draft?.targets ?? _targets;
    final incomplete = targets
        .where((item) => !item.isCheckedFor(_attempt.stage))
        .toList(growable: false);
    final evidence = draft?.evidence;
    final disabled =
        _busy || _preparing || _invalidated || !widget.detail.session.active;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        title: Text('${stageLabel(_attempt.stage)} 기록 저장'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(draft?.tripName ?? _name),
            const SizedBox(height: 12),
            Text(
              '대상 ${targets.length}항목 · 완료 ${targets.length - incomplete.length} · 미완료 ${incomplete.length}',
            ),
            const SizedBox(height: 12),
            const Text('현재 상태를 기록으로 보관해요. 현재 체크는 바뀌지 않아요.'),
            const SizedBox(height: 8),
            if (_preparing)
              const Text('저장 요약을 확인하는 중…')
            else if (evidence != null) ...[
              Text(
                draft!.photos.isEmpty
                    ? '사진 없음 · 직접 체크 기록을 저장해요'
                    : '${stageLabel(_attempt.stage)} 사진 ${draft.photos.length}장 포함 · ${(draft.photos.fold<int>(0, (sum, p) => sum + p.info.byteLength) / (1024 * 1024)).toStringAsFixed(1)} MiB',
              ),
              Text(
                '유효 사진 판정 ${evidence.resultCount}항목 · 미분석/지원 외 ${targets.length - evidence.resultCount}항목',
              ),
              const Text('사진과 판정은 저장 당시 복사본이에요. 이후 결과로 기록이 바뀌지 않아요.'),
              if (evidence.comparisonState == 'pending' ||
                  evidence.discoveryState == 'pending')
                const Text('새 결과는 아직 저장되지 않았어요. 현재 저장된 판정만 기록해요.'),
            ] else if (widget.evidence == null) ...[
              const Text('점검 기록에는 체크 상태만 저장돼요. 사진은 포함되지 않아요.'),
              const Text('AI 사진 판정과 사용자 수정값도 점검 기록에 포함되지 않아요.'),
            ],
            if (incomplete.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text('미완료 ${incomplete.length}항목이 남아 있어요'),
              for (final item in incomplete)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('• ${item.name}'),
                ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 16),
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
              if (widget.evidence != null && draft == null)
                TextButton(
                  onPressed: disabled ? null : () => _prepare(retry: true),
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
          ],
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: const Text('취소'),
          ),
          FilledButton(
            key: const Key('record-confirm-save'),
            onPressed: disabled || (widget.evidence != null && draft == null)
                ? null
                : _save,
            child: Text(
              _busy
                  ? '기록 저장 중…'
                  : incomplete.isEmpty
                  ? '기록 저장'
                  : '이 상태로 저장',
            ),
          ),
        ],
      ),
    );
  }
}
