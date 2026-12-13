import 'package:flutter/material.dart';

import '../analysis/analysis_models.dart';
import '../bundles/bundle_coordinator.dart';
import '../bundles/bundle_widgets.dart';
import '../photos/photo_models.dart';
import '../storage/storage_failure.dart';
import '../trips/journey_style.dart';
import '../trips/packing_item_category_field.dart';
import '../trips/packing_quantity_stepper.dart';
import '../trips/trip_create_form_widgets.dart';
import '../trips/trip_models.dart';
import 'open_models.dart';
import 'open_preparation_layout.dart';

String _normalized(String name) =>
    name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

enum _CandidateInput { name, quantity, confirmation, duplicate }

class _CandidateDraft {
  _CandidateDraft(this.candidate, bool conflict)
    : name = TextEditingController(text: candidate.name),
      normalizedName = _normalized(candidate.name),
      category = candidate.suggestedCategory ?? PackingCategory.unclassified,
      selected = candidate.aggregate == AnalysisVerdict.seen && !conflict;
  final OpenCandidate candidate;
  final TextEditingController name;
  String normalizedName;
  PackingCategory category;
  final quantity = TextEditingController(text: '1'),
      memo = TextEditingController();
  final focus = {
    for (final input in _CandidateInput.values) input: FocusNode(),
  };
  bool selected, confirmed = false, expanded = false, duplicate = false;

  int get quantityValue => int.tryParse(quantity.text) ?? 0;

  String? get nameError {
    final value = name.text.trim();
    if (value.isEmpty) return '준비물 이름을 입력해주세요.';
    if (value.runes.length > 80) return '이름을 80자 이내로 입력해주세요.';
    if (RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]').hasMatch(value)) {
      return '이름에서 사용할 수 없는 문자를 지워주세요.';
    }
    return null;
  }

  String get displayName =>
      nameError == null ? name.text.trim() : candidate.name;

  void dispose() {
    for (final node in focus.values) {
      node.dispose();
    }
    name.dispose();
    quantity.dispose();
    memo.dispose();
  }
}

class OpenDiscoveryDialog extends StatefulWidget {
  const OpenDiscoveryDialog({
    super.key,
    required this.review,
    required this.onApply,
    this.tripName = '',
    this.coordinator,
  });
  final OpenReview review;
  final String tripName;
  final BundleCoordinator? coordinator;
  final Future<OpenReceipt> Function(OpenReview, List<OpenChoice>) onApply;
  @override
  State<OpenDiscoveryDialog> createState() => _OpenDiscoveryDialogState();
}

class _OpenDiscoveryDialogState extends State<OpenDiscoveryDialog> {
  late final _drafts = [
    for (final c in widget.review.response.candidates)
      _CandidateDraft(
        c,
        widget.review.conflictsFor(c.name).isNotEmpty ||
            widget.review.response.candidates.any(
              (o) =>
                  o.key != c.key && _normalized(o.name) == _normalized(c.name),
            ),
      ),
  ];
  bool _saving = false;
  String? _error;
  late final int? _photoGeneration;
  @override
  void initState() {
    super.initState();
    _photoGeneration = widget.coordinator?.contextGeneration;
    widget.coordinator?.addListener(_refreshEvidence);
  }

  void _refreshEvidence() {
    if (mounted) setState(() {});
  }

  bool _currentPhoto(StagePhoto photo) {
    final c = widget.coordinator;
    final generation = _photoGeneration;
    final set = widget.review.request.set;
    return mounted &&
        c != null &&
        generation != null &&
        c.current(generation) &&
        c.ownerId == set.ownerId &&
        set.stage == ChecklistStage.departure &&
        photo.ownerId == set.ownerId &&
        photo.tripId == set.tripId &&
        photo.stage == set.stage &&
        c.openOverview(set.tripId, set.stage)?.set.contextKey == set.contextKey;
  }

  void _openPhoto(int index, String? subject, AnalysisFinding? finding) {
    final photo = widget.review.request.set.photos[index];
    if (_saving || !_currentPhoto(photo)) return;
    showStagePhotoZoom(
      context,
      widget.coordinator!.photos.files,
      photo,
      index + 1,
      photoContext: '분석 당시',
      isCurrent: () => _currentPhoto(photo),
      box: finding?.verdict == AnalysisVerdict.seen ? finding?.box : null,
      markerLabel: subject,
      markerColor: const Color(0xff865018),
    );
  }

  String _candidateSubject(_CandidateDraft draft) {
    final duplicate =
        _drafts
            .where((other) => other.normalizedName == draft.normalizedName)
            .length >
        1;
    return '${draft.displayName}${duplicate ? ' · 후보 ${_drafts.indexOf(draft) + 1}' : ''}';
  }

  bool _conflict(_CandidateDraft d) =>
      widget.review.conflictsFor(d.name.text).isNotEmpty ||
      _drafts.any(
        (other) => other != d && other.normalizedName == d.normalizedName,
      );

  void _nameChanged(_CandidateDraft draft, String value) {
    final previous = draft.normalizedName;
    final next = _normalized(value);
    setState(() {
      if (previous == next) return;
      draft.normalizedName = next;
      // Only these two groups gain or lose a matching candidate.
      for (final other in _drafts) {
        if (other.normalizedName == previous || other.normalizedName == next) {
          other.duplicate = false;
          if (_conflict(other)) other.selected = false;
        }
      }
    });
  }

  (_CandidateDraft, _CandidateInput)? _firstMissing(
    Iterable<_CandidateDraft> selected,
  ) {
    for (final draft in selected) {
      if (draft.nameError != null) return (draft, _CandidateInput.name);
      if (draft.quantityValue < 1) return (draft, _CandidateInput.quantity);
      if (!draft.confirmed) return (draft, _CandidateInput.confirmation);
      if (_conflict(draft) && !draft.duplicate) {
        return (draft, _CandidateInput.duplicate);
      }
    }
    return null;
  }

  void _showInput(_CandidateDraft draft, _CandidateInput input) {
    void focusInput() {
      if (!mounted || _saving) return;
      final node = draft.focus[input]!;
      final target = node.context;
      if (target == null) return;
      node.requestFocus();
      Scrollable.ensureVisible(target, alignment: 0.5);
    }

    if (!draft.expanded && input == _CandidateInput.name) {
      setState(() => draft.expanded = true);
      WidgetsBinding.instance.addPostFrameCallback((_) => focusInput());
    } else {
      focusInput();
    }
  }

  @override
  void dispose() {
    widget.coordinator?.removeListener(_refreshEvidence);
    for (final d in _drafts) {
      d.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final selected = _drafts.where((d) => d.selected);
    if (selected.isEmpty) return;
    final missing = _firstMissing(selected);
    if (missing != null) {
      _showInput(missing.$1, missing.$2);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (widget.coordinator != null) {
        await resumeBundleStorageForRetry(widget.coordinator!);
      }
      final receipt = await widget.onApply(widget.review, [
        for (final d in _drafts)
          OpenChoice(
            candidateKey: d.candidate.key,
            name: d.name.text,
            quantity: d.quantityValue,
            memo: d.memo.text,
            selected: d.selected,
            allowDuplicate: d.duplicate,
            quantityConfirmed: d.confirmed,
            category: d.category,
          ),
      ]);
      if (mounted) Navigator.pop(context, receipt);
    } catch (failure) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = failure is AnalysisFailure
              ? failure.storageFailure?.message ?? failure.message
              : StorageFailure.classify(failure, write: true).message;
        });
      }
    }
  }

  Widget _reviewAction(List<_CandidateDraft> selected) {
    final missing = _firstMissing(selected);
    final confirmed = selected.where((draft) => draft.confirmed).length;
    final label = _saving
        ? const Text('저장 중…')
        : selected.isEmpty
        ? const Text('추가할 준비물을 선택하세요')
        : missing == null
        ? Text('선택한 ${selected.length}개 추가')
        : Text(
            '미확인 항목 확인',
            semanticsLabel: [
              if (missing.$2 == _CandidateInput.confirmation)
                '수량 확인 $confirmed/${selected.length} ·',
              _candidateSubject(missing.$1),
              switch (missing.$2) {
                _CandidateInput.name => '이름 고치기',
                _CandidateInput.quantity => '수량 고치기',
                _CandidateInput.confirmation => '확인하기',
                _CandidateInput.duplicate => '별도 추가 확인하기',
              },
            ].join(' '),
          );
    return FilledButton(
      key: const Key('open-review-action'),
      style: openPreparationButtonStyle(),
      onPressed: _saving || selected.isEmpty ? null : _save,
      child: label,
    );
  }

  Widget _candidateRow(BuildContext context, _CandidateDraft draft) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final existing = widget.review.conflictsFor(draft.name.text).isNotEmpty;
    final subject = _candidateSubject(draft);
    void select(bool? value) => setState(() => draft.selected = value == true);
    return Row(
      children: [
        Checkbox(
          key: Key('open-select-${draft.candidate.key}'),
          value: draft.selected,
          onChanged: _saving ? null : select,
          semanticLabel: '$subject 목록에 추가',
        ),
        Expanded(
          child: InkWell(
            excludeFromSemantics: true,
            onTap: _saving ? null : () => select(!draft.selected),
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      subject,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (existing)
                          '이미 등록된 이름'
                        else if (_conflict(draft))
                          '같은 이름의 후보',
                        if (draft.category != PackingCategory.unclassified)
                          draft.category.label,
                        'AI ${draft.candidate.aggregate.label}',
                      ].join(' · '),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Semantics(
          expanded: draft.expanded,
          child: IconButton(
            key: Key('open-expand-${draft.candidate.key}'),
            tooltip: '${draft.displayName} 상세 ${draft.expanded ? '접기' : '펼치기'}',
            onPressed: _saving
                ? null
                : () {
                    if (draft.expanded) FocusScope.of(context).unfocus();
                    setState(() => draft.expanded = !draft.expanded);
                  },
            icon: AnimatedRotation(
              turns: draft.expanded ? .5 : 0,
              duration: _duration(context, 160),
              child: const Icon(Icons.expand_more),
            ),
          ),
        ),
      ],
    );
  }

  Duration _duration(BuildContext context, int milliseconds) =>
      MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : Duration(milliseconds: milliseconds);

  Widget _quantityControls(BuildContext context, _CandidateDraft draft) {
    final colors = Theme.of(context).colorScheme;
    final valid = draft.quantityValue >= 1;
    final key = draft.candidate.key;
    final stepper = PackingQuantityStepper(
      controller: draft.quantity,
      inputKey: Key('open-quantity-$key'),
      focusNode: draft.focus[_CandidateInput.quantity],
      label: '${_candidateSubject(draft)} 수량',
      showUnit: true,
      textInputAction: TextInputAction.done,
      enabled: !_saving,
      onChanged: () => setState(() => draft.confirmed = false),
    );
    final confirmation = Semantics(
      toggled: draft.confirmed,
      child: FilledButton.icon(
        key: Key('open-confirm-quantity-$key'),
        focusNode: draft.focus[_CandidateInput.confirmation],
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          backgroundColor: draft.confirmed ? colors.primary : colors.surface,
          foregroundColor: draft.confirmed
              ? colors.onPrimary
              : colors.onSurface,
          side: BorderSide(
            color: draft.confirmed ? colors.primary : colors.outlineVariant,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ).copyWith(animationDuration: _duration(context, 150)),
        icon: Icon(
          draft.confirmed ? Icons.check_circle : Icons.radio_button_unchecked,
          size: 18,
        ),
        label: Text(
          draft.confirmed ? '수량 확인됨' : '수량 확인',
          textAlign: TextAlign.center,
        ),
        onPressed: _saving || !valid
            ? null
            : () => setState(() => draft.confirmed = !draft.confirmed),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final scale = MediaQuery.textScalerOf(context).scale(14);
              if (constraints.maxWidth < 308 || scale > 19) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [stepper, const SizedBox(height: 8), confirmation],
                );
              }
              return Row(
                children: [
                  SizedBox(width: 164, child: stepper),
                  const SizedBox(width: 10),
                  Expanded(child: confirmation),
                ],
              );
            },
          ),
          if (!valid)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '1 이상의 정수를 입력해주세요.',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: colors.error),
              ),
            ),
        ],
      ),
    );
  }

  Widget _duplicateControl(_CandidateDraft draft) => CheckboxListTile(
    key: Key('open-duplicate-${draft.candidate.key}'),
    focusNode: draft.focus[_CandidateInput.duplicate],
    controlAffinity: ListTileControlAffinity.leading,
    contentPadding: EdgeInsets.zero,
    value: draft.duplicate,
    title: Text(
      '별도 항목 추가',
      semanticsLabel: '${_candidateSubject(draft)} 별도 항목 추가',
    ),
    subtitle: const Text('기존 항목과 수량은 그대로 두고 새 항목을 추가해요.'),
    onChanged: _saving
        ? null
        : (value) => setState(() => draft.duplicate = value == true),
  );

  Widget _candidateDetails(BuildContext context, _CandidateDraft draft) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final set = widget.review.request.set;
    final subject = _candidateSubject(draft);
    final key = draft.candidate.key;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 10, 4, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          for (final evidence in draft.candidate.observations.entries)
            Builder(
              builder: (context) {
                final index = set.slots.indexOf(evidence.key);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '사진 ${evidence.key.substring(1)} · 원래 AI ${evidence.value.verdict.label}',
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      evidence.value.reason,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    if (index >= 0 && _currentPhoto(set.photos[index]))
                      TextButton.icon(
                        key: Key('open-photo-$key-${evidence.key}'),
                        onPressed: _saving
                            ? null
                            : () => _openPhoto(index, subject, evidence.value),
                        icon: const Icon(Icons.zoom_in, size: 18),
                        label: Text(
                          '사진 ${index + 1} 보기',
                          semanticsLabel: '$subject 사진 ${index + 1} 보기',
                        ),
                      ),
                  ],
                );
              },
            ),
          TripCreationField(
            label: '준비물 이름',
            child: TextFormField(
              key: Key('open-name-$key'),
              controller: draft.name,
              focusNode: draft.focus[_CandidateInput.name],
              enabled: !_saving,
              decoration: InputDecoration(
                hintText: '준비물 이름',
                errorText: draft.selected ? draft.nameError : null,
                errorMaxLines: 3,
              ),
              onChanged: (value) => _nameChanged(draft, value),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ExcludeSemantics(
                child: Text('카테고리', style: theme.textTheme.titleSmall),
              ),
              const SizedBox(height: 6),
              PackingItemCategoryField(
                key: Key('open-category-$key'),
                value: draft.category,
                onChanged: _saving
                    ? null
                    : (value) => setState(() => draft.category = value),
              ),
            ],
          ),
          TripCreationField(
            label: '메모 (선택)',
            child: TextFormField(
              key: Key('open-memo-$key'),
              controller: draft.memo,
              enabled: !_saving,
              maxLines: null,
              decoration: const InputDecoration(hintText: '메모 (선택)'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _reviewBody(BuildContext context, int selected, int confirmed) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final photoIndexes = [
      for (final (index, photo) in widget.review.request.set.photos.indexed)
        if (_currentPhoto(photo)) index,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'AI가 찾은 준비물',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          _drafts.isEmpty
              ? '사진에서 준비물 후보를 찾지 못했어요. 수동으로 추가하거나 사진을 바꿔 다시 분석할 수 있어요.'
              : '목록에 추가할 물건과 수량을 확인해 주세요.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        if (_drafts.isNotEmpty) ...[
          const SizedBox(height: 16),
          _ReviewSummary(
            found: _drafts.length,
            selected: selected,
            confirmed: confirmed,
          ),
          const SizedBox(height: 12),
          for (final (index, draft) in _drafts.indexed) ...[
            if (index > 0) const Divider(height: 17),
            _candidateRow(context, draft),
            AnimatedSize(
              duration: _duration(context, 160),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: draft.selected
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _quantityControls(context, draft),
                        if (_conflict(draft)) _duplicateControl(draft),
                      ],
                    )
                  : const SizedBox.shrink(),
            ),
            AnimatedSize(
              duration: _duration(context, 200),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: draft.expanded
                  ? _candidateDetails(context, draft)
                  : const SizedBox.shrink(),
            ),
          ],
        ],
        if (photoIndexes.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text(
            '분석에 사용한 사진',
            style: theme.textTheme.titleSmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          _analysisPhotos(context, photoIndexes),
        ],
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline, size: 17, color: colors.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'AI가 발견한 물건은 준비물 후보예요. 실제 물건과 수량을 직접 확인해 주세요.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _analysisPhotos(BuildContext context, List<int> indexes) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    const gap = 8.0;
    final style = TextButton.styleFrom(
      minimumSize: const Size(0, 48),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      backgroundColor: colors.surfaceContainer,
      disabledBackgroundColor: colors.surfaceContainer,
      foregroundColor: colors.onSurface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      animationDuration: _duration(context, 100),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final minimumWidth =
            48 + 3 * MediaQuery.textScalerOf(context).scale(14);
        final columns = ((constraints.maxWidth + gap) / (minimumWidth + gap))
            .floor()
            .clamp(1, 3);
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final index in indexes)
              SizedBox(
                width: width,
                child: TextButton.icon(
                  key: ValueKey('open-analysis-photo-${index + 1}'),
                  style: style,
                  onPressed: _saving
                      ? null
                      : () => _openPhoto(index, null, null),
                  icon: const Icon(Icons.photo_outlined, size: 20),
                  label: Text(
                    '사진 ${index + 1}',
                    textAlign: TextAlign.center,
                    semanticsLabel: '분석 당시 사진 ${index + 1} 보기',
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final selected = _drafts.where((draft) => draft.selected).toList();
    final confirmed = selected.where((draft) => draft.confirmed).length;
    final remaining = selected.length - confirmed;
    final theme = Theme.of(context);
    return PopScope(
      canPop: !_saving,
      child: OpenPreparationLayout(
        title: '출발 사진 검토',
        tripName: widget.tripName,
        stage: widget.review.request.set.stage,
        backTooltip: '검토 취소',
        onBack: _saving ? null : () => Navigator.pop(context),
        scrollKey: const Key('open-review-scroll'),
        forceScroll: _error != null,
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 684),
            child: _reviewBody(context, selected.length, confirmed),
          ),
        ),
        actions: Align(
          alignment: Alignment.center,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 684),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_error case final error?) ...[
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      error,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                  const SizedBox(height: 8),
                ] else if (remaining > 0 && !_saving) ...[
                  Text(
                    '아직 $remaining개 항목의 수량 확인이 필요해요.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
                _reviewAction(selected),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReviewSummary extends StatelessWidget {
  const _ReviewSummary({
    required this.found,
    required this.selected,
    required this.confirmed,
  });

  final int found, selected, confirmed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final foundLabel = MediaQuery.textScalerOf(context).scale(12) > 18
        ? '발견 후보'
        : '발견한 후보';
    return Semantics(
      container: true,
      liveRegion: true,
      label: '발견한 후보 $found개 · 추가 선택 $selected개 · 수량 확인 $confirmed/$selected',
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 11),
            child: Column(
              children: [
                Table(
                  defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                  children: [
                    TableRow(
                      children: [
                        for (final label in [foundLabel, '추가 선택', '수량 확인'])
                          Text(
                            label,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                    TableRow(
                      children: [
                        for (final value in [
                          '$found개',
                          '$selected개',
                          '$confirmed/$selected',
                        ])
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              value,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TweenAnimationBuilder<double>(
                  tween: Tween(end: selected == 0 ? 0 : confirmed / selected),
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  builder: (_, progress, _) => LinearProgressIndicator(
                    value: progress,
                    minHeight: 3,
                    color: journeyPreparationAccent,
                    backgroundColor: colors.outlineVariant,
                    borderRadius: BorderRadius.circular(4),
                    stopIndicatorRadius: 0,
                    trackGap: 0,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
