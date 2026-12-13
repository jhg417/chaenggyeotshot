import 'package:flutter/material.dart';

import '../bundles/bundle_coordinator.dart';
import '../bundles/bundle_models.dart';
import '../trips/item_review_labels.dart';
import '../trips/trip_models.dart';
import 'open_models.dart';
import 'open_preparation_layout.dart';
import 'open_profile_editor.dart';

class OpenTargetSelection {
  OpenTargetSelection(this.overview, Iterable<int> itemIds)
    : itemIds = List.unmodifiable(itemIds);
  final OpenOverview overview;
  final List<int> itemIds;
}

class OpenTransmissionPage extends StatefulWidget {
  const OpenTransmissionPage({
    super.key,
    required this.coordinator,
    required this.tripId,
    required this.tripName,
    required this.stage,
    required this.purpose,
    required this.initial,
    required this.items,
    required this.allItems,
    required this.isCurrent,
  });

  final BundleCoordinator coordinator;
  final int tripId;
  final String tripName;
  final ChecklistStage stage;
  final BundlePurpose purpose;
  final OpenOverview initial;
  final List<PackingItem> items, allItems;
  final bool Function() isCurrent;

  @override
  State<OpenTransmissionPage> createState() => _OpenTransmissionPageState();
}

enum _Step { consent, targets, profile }

class _OpenTransmissionPageState extends State<OpenTransmissionPage> {
  late OpenOverview _overview = widget.initial;
  late final _qualifiers = duplicateItemQualifiers(widget.allItems);
  late Set<int> _selected = {
    if (_comparison && _eligible.length <= openMaximumSubjects) ..._eligible,
  };
  Set<int> _draft = {};
  final _storage = PageStorageBucket();
  _Step _step = _Step.consent;
  PackingItem? _editing;
  bool _saving = false, _submitted = false, _forward = true;

  bool get _comparison => widget.purpose == BundlePurpose.comparison;
  Map<int, OpenProfile> get _profiles => {
    for (final p in _overview.profiles) p.itemId: p,
  };
  List<int> get _eligible {
    final verified = _profiles;
    return [
      for (final item in widget.items)
        if (verified.containsKey(item.id)) item.id,
    ];
  }

  Iterable<int> get _selectedIds => _eligible.where(_selected.contains);

  bool get _valid =>
      widget.isCurrent() &&
      widget.coordinator
              .openOverview(widget.tripId, widget.stage)
              ?.set
              .contextKey ==
          widget.initial.set.contextKey;

  void _back() {
    if (_saving || _submitted) return;
    if (_step == _Step.consent) {
      Navigator.pop(context);
    } else {
      setState(() {
        _forward = false;
        _step = _step == _Step.profile ? _Step.targets : _Step.consent;
        _editing = null;
      });
    }
  }

  void _changeTargets() => setState(() {
    _draft = {..._selected};
    _forward = true;
    _step = _Step.targets;
  });

  void _edit(PackingItem item) => setState(() {
    _editing = item;
    _forward = true;
    _step = _Step.profile;
  });

  void _profileSaved() {
    final updated = widget.coordinator.openOverview(
      widget.tripId,
      widget.stage,
    );
    setState(() {
      if (updated != null &&
          updated.set.contextKey == widget.initial.set.contextKey) {
        final id = _editing!.id;
        final newlyConfirmed = !_profiles.containsKey(id);
        _overview = updated;
        final eligible = _eligible.toSet();
        _draft.removeWhere((id) => !eligible.contains(id));
        _selected.removeWhere((id) => !eligible.contains(id));
        if (newlyConfirmed &&
            eligible.contains(id) &&
            _draft.length < openMaximumSubjects) {
          _draft.add(id);
        }
      }
      _editing = null;
      _forward = false;
      _step = _Step.targets;
    });
  }

  void _applyTargets() {
    if (!_valid || _draft.isEmpty || _draft.length > openMaximumSubjects) {
      return;
    }
    setState(() {
      _selected = {..._draft};
      _forward = false;
      _step = _Step.consent;
    });
  }

  bool get _canSend =>
      _valid &&
      !_submitted &&
      widget.coordinator.configured &&
      !widget.coordinator.busy &&
      widget.coordinator.draft == null &&
      _overview.set.photos.isNotEmpty &&
      (!_comparison ||
          (_selected.isNotEmpty && _selected.length <= openMaximumSubjects));

  void _confirm() {
    if (!_canSend) return;
    _submitted = true;
    Navigator.pop(context, OpenTargetSelection(_overview, _selectedIds));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.coordinator,
    builder: (context, _) {
      final page = switch (_step) {
        _Step.consent => _consent(context),
        _Step.targets => _targets(context),
        _Step.profile => OpenProfileEditor(
          coordinator: widget.coordinator,
          tripId: widget.tripId,
          tripName: widget.tripName,
          stage: widget.stage,
          item: _editing!,
          profile: _profiles[_editing!.id],
          isCurrent: () => _valid,
          onCancel: _back,
          onSaved: _profileSaved,
          onSavingChanged: (saving) => setState(() => _saving = saving),
        ),
      };
      final reduced = MediaQuery.disableAnimationsOf(context);
      return PopScope(
        canPop: _step == _Step.consent && !_saving,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && !_saving) _back();
        },
        child: PageStorage(
          bucket: _storage,
          child: AnimatedSwitcher(
            duration: reduced
                ? Duration.zero
                : const Duration(milliseconds: 240),
            reverseDuration: Duration.zero,
            layoutBuilder: (current, _) => current ?? const SizedBox.shrink(),
            transitionBuilder: (child, animation) {
              if (reduced || child.key == const ValueKey(_Step.profile)) {
                return child;
              }
              final movement = animation.drive(
                CurveTween(curve: Curves.easeOutCubic),
              );
              return FadeTransition(
                opacity: movement,
                child: SlideTransition(
                  position: movement.drive(
                    Tween(
                      begin: Offset(_forward ? .055 : -.055, 0),
                      end: Offset.zero,
                    ),
                  ),
                  child: child,
                ),
              );
            },
            child: KeyedSubtree(key: ValueKey(_step), child: page),
          ),
        ),
      );
    },
  );

  Widget _consent(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final count = _overview.set.photos.length;
    final subjects = _comparison && _selected.isNotEmpty
        ? openComparisonSubjects(_overview.profiles, _selectedIds, widget.stage)
        : const <OpenSubject>[];
    final cancel = FilledButton.tonal(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 48),
        backgroundColor: colors.surfaceContainer,
        foregroundColor: colors.onSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      ),
      onPressed: _back,
      child: const Text('취소', textAlign: TextAlign.center),
    );
    final send = FilledButton(
      key: const Key('open-transmission-confirm'),
      style: openPreparationButtonStyle(),
      onPressed: _canSend ? _confirm : null,
      child: Text(
        _comparison ? '동의하고 대조 시작' : '사진 $count장 보내고 분석',
        textAlign: TextAlign.center,
      ),
    );
    return OpenPreparationLayout(
      title: '사진 전송 확인',
      tripName: widget.tripName,
      stage: widget.stage,
      onBack: _back,
      scrollKey: const PageStorageKey('open-consent-scroll'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _comparison ? '기존 준비물과 대조' : '사진에서 준비물 찾기',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _comparison
                ? '선택한 준비물이 사진에서 보이는지 확인해요.'
                : '사진에서 발견한 준비물을 후보로 보여줘요.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          DecoratedBox(
            decoration: BoxDecoration(
              color: colors.surfaceContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  _SummaryRow(
                    icon: Icons.photo_library_outlined,
                    label: '전송할 사진',
                    value: '$count장',
                  ),
                  if (_comparison)
                    _SummaryRow(
                      icon: Icons.checklist,
                      label: '대조할 준비물',
                      value: '${subjects.length}개',
                    ),
                  _SummaryRow(
                    icon: Icons.cloud_outlined,
                    label: '전송 서비스',
                    value: 'Google AI',
                  ),
                ],
              ),
            ),
          ),
          if (_comparison) ...[
            if (subjects.isNotEmpty)
              _ComparisonPreview(
                key: const Key('open-target-names'),
                subjects: subjects,
                items: widget.items,
                qualifiers: _qualifiers,
              )
            else
              Padding(
                padding: const EdgeInsets.only(top: 8, left: 2, right: 2),
                child: Text(
                  _eligible.isEmpty
                      ? '대조 대상 변경에서 연필을 눌러 대조 이름을 확인해 주세요.'
                      : '대조할 준비물을 최대 20개까지 골라주세요.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ListTile(
              key: const Key('open-target-details'),
              contentPadding: const EdgeInsets.symmetric(horizontal: 2),
              minTileHeight: 48,
              leading: const Icon(Icons.tune_outlined, size: 19),
              title: const Text('대조 대상 변경'),
              trailing: const Icon(Icons.chevron_right, size: 20),
              enabled: _valid && widget.items.isNotEmpty,
              onTap: _valid && widget.items.isNotEmpty ? _changeTargets : null,
            ),
          ],
          SizedBox(height: _comparison ? 16 : 20),
          Column(
            key: const Key('open-target-consent-notice'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 18,
            children: [
              _Notice(
                icon: Icons.cloud_upload_outlined,
                title: 'Google AI에 전송하는 정보',
                text: _comparison
                    ? '사진, 분석 지시, 선택한 준비물의 대조 이름·외형 힌트·요청용 번호를 보내요. 수량과 메모는 전송하지 않아요.'
                    : '사진과 분석 지시를 보내요. 기존 준비물 목록은 전송하지 않아요.',
              ),
              const _Notice(
                icon: Icons.privacy_tip_outlined,
                title: '전송 전 확인',
                text: '사진에 여권, 카드, 얼굴 등 개인정보가 없는지 확인해주세요.',
              ),
              const _Notice(
                icon: Icons.fact_check_outlined,
                title: '직접 점검',
                text: 'AI 판정은 참고용이에요. 수량·소유 여부·실제 수납은 직접 확인해주세요.',
              ),
              const _Notice(
                icon: Icons.info_outline,
                title: '중단 및 사용량',
                text: '전송 후 기다리기를 중단해도 서버 처리는 계속될 수 있어요. 서비스 이용 조건이 적용되며 사용량이 발생할 수 있어요.',
              ),
            ],
          ),
          if (!_valid) const Text('사진 또는 점검 상태가 바뀌었어요. 목록에서 다시 시작해주세요.'),
          if (count == 0) const Text('전송할 사진이 없어요. 사진을 먼저 등록해주세요.'),
          if (!widget.coordinator.configured)
            const Text(
              'Firebase AI 연결 설정 후 분석할 수 있어요. 직접 점검과 기록 저장은 계속 사용할 수 있어요.',
            ),
        ],
      ),
      actions: LayoutBuilder(
        builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
          if (constraints.maxWidth < 200 * scale) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [send, const SizedBox(height: 6), cancel],
            );
          }
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: cancel),
                const SizedBox(width: 8),
                Expanded(flex: 3, child: send),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _targets(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final profiles = _profiles;
    final eligible = _eligible;
    final first = eligible.take(openMaximumSubjects).toSet();
    final all =
        first.isNotEmpty &&
        first.length == _draft.length &&
        _draft.containsAll(first);
    final atLimit = _draft.length >= openMaximumSubjects;
    final ambiguous = indistinguishableOpenItemIds(profiles.values.toList());
    return OpenPreparationLayout(
      title: '대조 대상 선택',
      tripName: widget.tripName,
      stage: widget.stage,
      onBack: _back,
      scrollKey: const PageStorageKey('open-target-scroll'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('사진에서 확인할 준비물을 골라주세요. 이 선택은 직접 점검 상태에 영향을 주지 않아요.'),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: CheckboxListTile(
                  key: const Key('open-select-all'),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  tristate: true,
                  value: all
                      ? true
                      : _draft.isEmpty
                      ? false
                      : null,
                  title: Text(
                    eligible.length > openMaximumSubjects
                        ? '앞 20개 선택'
                        : '전체 선택',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Semantics(
                    liveRegion: true,
                    child: Text(
                      '${_draft.length}개 선택 · 최대 $openMaximumSubjects개',
                      key: const Key('open-target-summary'),
                    ),
                  ),
                  onChanged: _valid && first.isNotEmpty
                      ? (_) => setState(() => _draft = all ? {} : {...first})
                      : null,
                ),
              ),
              TextButton(
                onPressed: _valid && _draft.isNotEmpty
                    ? () => setState(_draft.clear)
                    : null,
                child: const Text('전체 해제'),
              ),
            ],
          ),
          if (eligible.length > openMaximumSubjects)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: Text('앞 20개 선택은 대조 이름이 확인된 준비물을 목록 순서대로 고릅니다.'),
            ),
          if (atLimit) const Text('다른 준비물을 추가하려면 선택한 항목을 먼저 해제해주세요.'),
          const Divider(height: 18),
          for (final item in widget.items)
            Row(
              children: [
                Expanded(
                  child: CheckboxListTile(
                    key: Key('open-target-${item.id}'),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    title: Text([item.name, ?_qualifiers[item.id]].join(' · ')),
                    secondary: Text(
                      '${item.quantity}개',
                      style: theme.textTheme.bodySmall,
                    ),
                    subtitle: _targetSubtitle(
                      item,
                      profiles[item.id],
                      ambiguous,
                    ),
                    value: _draft.contains(item.id),
                    onChanged:
                        _valid &&
                            profiles.containsKey(item.id) &&
                            (!atLimit || _draft.contains(item.id))
                        ? (checked) => setState(() {
                            if (checked == true) {
                              if (_draft.length < openMaximumSubjects) {
                                _draft.add(item.id);
                              }
                            } else {
                              _draft.remove(item.id);
                            }
                          })
                        : null,
                  ),
                ),
                IconButton(
                  key: Key('open-edit-profile-${item.id}'),
                  tooltip:
                      '${[item.name, ?_qualifiers[item.id]].join(' · ')} 대조 정보 수정',
                  onPressed: _valid ? () => _edit(item) : null,
                  icon: const Icon(Icons.edit_outlined, size: 20),
                ),
              ],
            ),
          const Divider(height: 18),
          Text(
            '연필을 눌러 대조 이름이나 외형 힌트를 수정할 수 있어요.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          if (!_valid) const Text('사진 또는 점검 상태가 바뀌었어요. 다시 시작해주세요.'),
        ],
      ),
      actions: FilledButton(
        key: const Key('open-apply-targets'),
        style: openPreparationButtonStyle(),
        onPressed: _valid && _draft.isNotEmpty ? _applyTargets : null,
        child: Text('선택한 ${_draft.length}개 적용'),
      ),
    );
  }

  Widget? _targetSubtitle(
    PackingItem item,
    OpenProfile? profile,
    Set<int> ambiguous,
  ) {
    if (profile == null) return const Text('대조 이름 확인 후 선택할 수 있어요.');
    final lines = [
      if (profile.comparisonName != item.name)
        '대조 이름 · ${profile.comparisonName}',
      if (profile.hint.isNotEmpty) '힌트 · ${profile.hint}',
      if (ambiguous.contains(item.id)) '동명 물품을 구별하기 어려워 불확실로 안내해요.',
    ];
    return lines.isEmpty ? null : Text(lines.join('\n'));
  }
}

class _ComparisonPreview extends StatelessWidget {
  const _ComparisonPreview({
    super.key,
    required this.subjects,
    required this.items,
    required this.qualifiers,
  });

  final List<OpenSubject> subjects;
  final List<PackingItem> items;
  final Map<int, String> qualifiers;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final names = subjects
        .take(3)
        .map(
          (subject) => [
            subject.comparisonName,
            if (subject.hint.isNotEmpty) subject.hint,
          ].join(' · '),
        )
        .join(', ');
    final byId = {for (final item in items) item.id: item};
    return ExpansionTile(
      key: const PageStorageKey('open-target-preview'),
      tilePadding: const EdgeInsets.symmetric(horizontal: 2),
      minTileHeight: 48,
      shape: const Border(),
      collapsedShape: const Border(),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      expansionAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
      title: Text(
        '보낼 이름과 외형 힌트 ${subjects.length}개',
        style: theme.textTheme.titleSmall,
      ),
      subtitle: Text(
        subjects.length > 3 ? '$names 외 ${subjects.length - 3}개' : names,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: muted,
      ),
      children: [
        for (final subject in subjects)
          Builder(
            builder: (context) {
              final item = byId[subject.itemId]!;
              final qualifier = qualifiers[item.id];
              return Padding(
                key: Key('open-preview-${item.id}'),
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      subject.comparisonName,
                      style: theme.textTheme.titleSmall,
                    ),
                    Text(
                      subject.hint.isEmpty
                          ? '외형 힌트 없음'
                          : '외형 힌트 · ${subject.hint}',
                      style: muted,
                    ),
                    if (item.name != subject.comparisonName ||
                        qualifier != null)
                      Text(
                        '내 목록 · ${[item.name, ?qualifier].join(' · ')} (전송 안 함)',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.icon,
    required this.label,
    required this.value,
  });
  final IconData icon;
  final String label, value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          Icon(
            icon,
            size: 19,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(label)),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth * .5),
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700, fontSize: 15),
            ),
          ),
        ],
      ),
    ),
  );
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.title, required this.text});
  final IconData icon;
  final String title, text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(icon, size: 19, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontSize: 15,
                  height: 20 / 15,
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 29),
          child: Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: .82),
            ),
          ),
        ),
      ],
    );
  }
}
