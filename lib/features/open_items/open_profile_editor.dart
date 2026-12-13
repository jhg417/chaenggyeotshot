import 'package:flutter/material.dart';

import '../analysis/analysis_models.dart';
import '../bundles/bundle_coordinator.dart';
import '../bundles/bundle_widgets.dart';
import '../storage/storage_failure.dart';
import '../trips/trip_create_form_widgets.dart';
import '../trips/trip_models.dart';
import 'open_models.dart';
import 'open_preparation_layout.dart';

Future<bool?> showOpenProfileDialog(
  BuildContext context,
  BundleCoordinator coordinator,
  int tripId,
  PackingItem item,
  ChecklistStage stage, {
  String tripName = '',
  bool Function()? isCurrent,
  ValueChanged<bool>? onPushing,
}) {
  final generation = coordinator.contextGeneration;
  return pushOpenPreparation(
    context,
    Builder(
      builder: (pageContext) => OpenProfileEditor(
        coordinator: coordinator,
        tripId: tripId,
        tripName: tripName,
        stage: stage,
        item: item,
        profile: coordinator
            .openOverview(tripId, stage)
            ?.profiles
            .where((profile) => profile.itemId == item.id)
            .firstOrNull,
        isCurrent: () =>
            coordinator.current(generation) &&
            context.mounted &&
            (isCurrent?.call() ?? true),
        onCancel: () => Navigator.pop(pageContext, false),
        onSaved: () => Navigator.pop(pageContext, true),
      ),
    ),
    onPushing: onPushing,
  );
}

class OpenProfileEditor extends StatefulWidget {
  const OpenProfileEditor({
    super.key,
    required this.coordinator,
    required this.tripId,
    required this.tripName,
    required this.stage,
    required this.item,
    required this.profile,
    required this.isCurrent,
    required this.onCancel,
    required this.onSaved,
    this.onSavingChanged,
  });

  final BundleCoordinator coordinator;
  final int tripId;
  final String tripName;
  final ChecklistStage stage;
  final PackingItem item;
  final OpenProfile? profile;
  final bool Function() isCurrent;
  final VoidCallback onCancel, onSaved;
  final ValueChanged<bool>? onSavingChanged;

  @override
  State<OpenProfileEditor> createState() => _OpenProfileEditorState();
}

class _OpenProfileEditorState extends State<OpenProfileEditor> {
  late final _name = TextEditingController(
    text: widget.profile?.comparisonName ?? widget.item.name,
  );
  late final _hint = TextEditingController(text: widget.profile?.hint ?? '');
  final _form = GlobalKey<FormState>();
  final _nameFocus = FocusNode(), _hintFocus = FocusNode();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _hint.dispose();
    _nameFocus.dispose();
    _hintFocus.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !widget.isCurrent() || !_form.currentState!.validate()) {
      return;
    }
    final focused = _hintFocus.hasFocus ? _hintFocus : _nameFocus;
    setState(() {
      _saving = true;
      _error = null;
    });
    widget.onSavingChanged?.call(true);
    var saved = false;
    try {
      await resumeBundleStorageForRetry(widget.coordinator);
      if (!mounted || !widget.isCurrent()) return;
      await widget.coordinator.saveOpenProfile(
        widget.tripId,
        widget.item.id,
        _name.text,
        hint: _hint.text,
      );
      saved = mounted && widget.isCurrent();
    } catch (failure) {
      if (mounted && widget.isCurrent()) {
        setState(() {
          _error = failure is AnalysisFailure
              ? failure.storageFailure?.message ?? failure.message
              : StorageFailure.classify(failure, write: true).message;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted ||
              !widget.isCurrent() ||
              _saving ||
              ModalRoute.of(context)?.isCurrent != true) {
            return;
          }
          focused.requestFocus();
          if (focused.context case final field?) {
            Scrollable.ensureVisible(field, alignment: .5);
          }
        });
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
        widget.onSavingChanged?.call(false);
      }
    }
    if (saved && mounted) {
      FocusScope.of(context).unfocus();
      widget.onSaved();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = !_saving && widget.isCurrent();
    return PopScope(
      canPop: !_saving,
      child: OpenPreparationLayout(
        title: '대조 정보 수정',
        tripName: widget.tripName,
        stage: widget.stage,
        onBack: _saving ? null : widget.onCancel,
        scrollKey: PageStorageKey('open-profile-${widget.item.id}'),
        body: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.item.name, style: theme.textTheme.headlineSmall),
              const SizedBox(height: 8),
              Text(
                '대조 이름과 힌트는 준비물에 저장돼요. 이 물품을 선택해 분석에 동의하면 사진과 함께 Google AI에 보내요.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),
              TripCreationField(
                label: '대조 이름',
                isRequired: true,
                child: TextFormField(
                  key: Key('open-inline-name-${widget.item.id}'),
                  controller: _name,
                  focusNode: _nameFocus,
                  enabled: enabled,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(hintText: '사진에서 찾을 물품 이름'),
                  validator: (value) =>
                      value == null ||
                          value.trim().isEmpty ||
                          value.trim().runes.length > 80
                      ? '이름을 1~80자로 입력해주세요.'
                      : null,
                ),
              ),
              const SizedBox(height: 16),
              TripCreationField(
                label: '외형 힌트 (선택)',
                child: TextFormField(
                  key: Key('open-inline-hint-${widget.item.id}'),
                  controller: _hint,
                  focusNode: _hintFocus,
                  enabled: enabled,
                  minLines: 2,
                  maxLines: null,
                  decoration: const InputDecoration(
                    hintText: '예: 파란색 뚜껑, 은색 본체',
                  ),
                  validator: (value) => (value?.trim().runes.length ?? 0) > 160
                      ? '힌트는 160자 이하로 입력해주세요.'
                      : null,
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      _error!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                ),
            ],
          ),
        ),
        actions: FilledButton(
          key: Key('open-confirm-name-${widget.item.id}'),
          style: openPreparationButtonStyle(),
          onPressed: enabled ? _save : null,
          child: Text(_saving ? '저장 중…' : '대조 정보 적용'),
        ),
      ),
    );
  }
}
