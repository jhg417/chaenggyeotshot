import 'package:flutter/material.dart';

import 'journey_style.dart';

class ConfirmationDialog extends StatefulWidget {
  const ConfirmationDialog({
    super.key,
    required this.title,
    required this.message,
    required this.onConfirm,
    this.subject,
    this.confirmLabel = '삭제',
  });
  final String title;
  final String message;
  final String? subject;
  final String confirmLabel;
  final Future<void> Function() onConfirm;
  @override
  State<ConfirmationDialog> createState() => _ConfirmationDialogState();
}

class _ConfirmationDialogState extends State<ConfirmationDialog> {
  bool _busy = false;
  String? _error;
  Future<void> _delete() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onConfirm();
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '삭제하지 못했어요. 다시 시도해주세요.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: DeletePrompt(
      title: widget.title,
      subject: widget.subject,
      message: widget.message,
      confirmLabel: widget.confirmLabel,
      busy: _busy,
      error: _error,
      onCancel: () => Navigator.of(context).pop(false),
      onConfirm: _delete,
    ),
  );
}

/// The caller owns confirmation, saving and error recovery.
class DeletePrompt extends StatelessWidget {
  const DeletePrompt({
    super.key,
    required this.title,
    required this.message,
    required this.confirmLabel,
    required this.onCancel,
    required this.onConfirm,
    this.subject,
    this.busy = false,
    this.error,
  });

  final String title;
  final String? subject;
  final String message;
  final String confirmLabel;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;
  final bool busy;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final paper = journeySheetColors(theme.colorScheme);
    const padding = EdgeInsets.symmetric(horizontal: 6, vertical: 12);
    const target = Size(0, 48);
    return AlertDialog(
      backgroundColor: paper.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      scrollable: true,
      titlePadding: const EdgeInsets.fromLTRB(22, 24, 22, 0),
      title: Text(
        title,
        style: theme.textTheme.titleLarge?.copyWith(
          color: paper.onSurface,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
      contentPadding: const EdgeInsets.fromLTRB(22, 12, 22, 22),
      contentTextStyle: theme.textTheme.bodyMedium?.copyWith(
        color: paper.onSurfaceVariant,
        height: 1.5,
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (subject case final name?) ...[
            Text(
              name,
              style: theme.textTheme.titleMedium?.copyWith(
                color: paper.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
          ],
          Text(message),
          if (error case final failure?)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  failure,
                  style: TextStyle(
                    color: paper.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ],
      ),
      actionsPadding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
      actions: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: paper.primary,
                    backgroundColor: paper.surfaceContainer,
                    minimumSize: target,
                    padding: padding,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: busy ? null : onCancel,
                  child: const Text('취소'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: paper.error,
                    foregroundColor: paper.onError,
                    minimumSize: target,
                    padding: padding,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: busy ? null : onConfirm,
                  child: Text(
                    busy ? '삭제 중…' : confirmLabel,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
