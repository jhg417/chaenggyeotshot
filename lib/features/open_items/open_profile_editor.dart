import 'package:flutter/material.dart';

import '../analysis/analysis_models.dart';
import '../bundles/bundle_coordinator.dart';
import '../bundles/bundle_widgets.dart';
import '../storage/storage_failure.dart';
import '../trips/trip_models.dart';
import 'open_models.dart';

/// Explicit name confirmation inside target selection; never auto-selects on load.
class OpenProfileEditor extends StatefulWidget {
  const OpenProfileEditor({
    super.key,
    required this.coordinator,
    required this.tripId,
    required this.stage,
    required this.item,
    this.profile,
    required this.enabled,
    required this.onSavingChanged,
    required this.onSaved,
  });
  final BundleCoordinator coordinator;
  final int tripId;
  final ChecklistStage stage;
  final PackingItem item;
  final OpenProfile? profile;
  final bool enabled;
  final ValueChanged<bool> onSavingChanged;
  final VoidCallback onSaved;
  @override
  State<OpenProfileEditor> createState() => _OpenProfileEditorState();
}

class _OpenProfileEditorState extends State<OpenProfileEditor> {
  late final _name = TextEditingController(
    text: widget.profile?.comparisonName ?? widget.item.name,
  );
  late final _hint = TextEditingController(text: widget.profile?.hint ?? '');
  final _form = GlobalKey<FormState>();
  bool _expanded = false, _saving = false;
  String? _error;
  @override
  void dispose() {
    _name.dispose();
    _hint.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !widget.enabled) return;
    if (_name.text.trim().isEmpty ||
        _name.text.trim().runes.length > 80 ||
        _hint.text.trim().runes.length > 160) {
      setState(() {
        _expanded = true;
        _error = '이름은 1~80자, 힌트는 160자 이하로 입력해주세요.';
      });
      return;
    }
    final c = widget.coordinator, generation = c.contextGeneration;
    setState(() {
      _saving = true;
      _error = null;
    });
    widget.onSavingChanged(true);
    try {
      await resumeBundleStorageForRetry(c);
      if (!c.current(generation)) {
        throw const AnalysisFailure('SESSION_CHANGED');
      }
      await c.saveOpenProfile(
        widget.tripId,
        widget.item.id,
        _name.text,
        hint: _hint.text,
      );
      if (!mounted || !c.current(generation)) return;
      setState(() => _expanded = false);
      widget.onSaved();
    } catch (failure) {
      if (mounted) {
        setState(
          () => _error = failure is AnalysisFailure
              ? failure.storageFailure?.message ?? failure.message
              : StorageFailure.classify(failure, write: true).message,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
        widget.onSavingChanged(false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_expanded &&
              _name.text.trim() !=
                  (widget.profile?.comparisonName ?? widget.item.name))
            Text('확인할 이름: ${_name.text.trim()}'),
          if (_expanded) ...[
            TextFormField(
              key: Key('open-inline-name-${widget.item.id}'),
              controller: _name,
              enabled: widget.enabled && !_saving,
              decoration: const InputDecoration(labelText: '사진에서 찾을 물품 이름'),
            ),
            const SizedBox(height: 8),
            TextFormField(
              key: Key('open-inline-hint-${widget.item.id}'),
              controller: _hint,
              enabled: widget.enabled && !_saving,
              maxLines: null,
              decoration: const InputDecoration(labelText: '외형 힌트 (선택)'),
            ),
          ],
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (widget.profile == null || _expanded)
                FilledButton.tonal(
                  key: Key('open-confirm-name-${widget.item.id}'),
                  onPressed: widget.enabled && !_saving ? _save : null,
                  child: Text(
                    _saving
                        ? '저장 중…'
                        : _expanded
                        ? '확인하고 저장'
                        : '이 이름으로 확인',
                  ),
                ),
              TextButton(
                onPressed: widget.enabled && !_saving
                    ? () => setState(() => _expanded = !_expanded)
                    : null,
                child: Text(
                  _expanded
                      ? '입력 접기'
                      : widget.profile == null
                      ? '이름·힌트 수정'
                      : '대조 정보 수정',
                ),
              ),
            ],
          ),
          if (_error != null)
            Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
  );
}
