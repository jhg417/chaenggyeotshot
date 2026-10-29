import 'package:flutter/material.dart';

import '../trips/trip_detail_controller.dart';
import '../trips/trip_repository.dart';
import 'inspection_record.dart';
import 'record_controller.dart';

class SaveRecordDialog extends StatefulWidget {
  const SaveRecordDialog({super.key, required this.detail});
  final TripDetailController detail;
  @override
  State<SaveRecordDialog> createState() => _SaveRecordDialogState();
}

class _SaveRecordDialogState extends State<SaveRecordDialog> {
  late final _attempt = RecordSaveAttempt(
    session: widget.detail.session,
    tripId: widget.detail.trip.id,
    stage: widget.detail.stage,
  );
  late final _name = widget.detail.trip.name;
  late final _targets = List.of(widget.detail.targetItems);
  bool _busy = false;
  String? _error;
  Future<void> _save() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final record = await _attempt.save();
      if (mounted) Navigator.of(context).pop(record);
    } catch (failure) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = failure is RegistrationException
              ? failure.message
              : '기록을 저장하지 못했어요. 다시 시도해주세요.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final incomplete = _targets
        .where((item) => !item.isCheckedFor(_attempt.stage))
        .toList(growable: false);
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: Text('${stageLabel(_attempt.stage)} 기록 저장'),
        content: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .55,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_name),
                const SizedBox(height: 12),
                Text(
                  '대상 ${_targets.length}항목 · 완료 ${_targets.length - incomplete.length} · 미완료 ${incomplete.length}',
                ),
                const SizedBox(height: 12),
                const Text('현재 상태를 기록으로 보관해요. 현재 체크는 바뀌지 않아요.'),
                if (incomplete.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text('미완료 ${incomplete.length}항목이 남아 있어요'),
                  for (final item in incomplete)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('• ${item.name}'),
                    ),
                ],
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: _busy ? null : _save,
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
