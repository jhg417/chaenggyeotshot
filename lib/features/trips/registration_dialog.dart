import 'package:flutter/material.dart';

import '../../widgets/travel_stamp.dart';
import '../storage/storage_failure.dart';
import 'journey_style.dart';
import 'packing_item_category_field.dart';
import 'packing_quantity_stepper.dart';
import 'trip_create_form_widgets.dart';
import 'trip_models.dart';
import 'trip_plan_fields.dart';
import 'trip_repository.dart';

Future<void> showPackingItemForm(
  BuildContext context,
  RegistrationDialog Function(Key key) buildForm,
) async {
  final navigator = Navigator.of(context);
  final key = GlobalKey<_RegistrationDialogState>();
  final route = TripFormSheetRoute<bool>(
    builder: (_) => buildForm(key),
    capturedThemes: InheritedTheme.capture(
      from: context,
      to: navigator.context,
    ),
    backgroundColor: journeySheetColors(Theme.of(context).colorScheme).surface,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    canDismiss: () => key.currentState?._saving != true,
    isDismissible: false,
    fromCreateForm: false,
    reducedMotion: MediaQuery.disableAnimationsOf(context),
  );
  await navigator.push(route);
  await route.completed;
}

class RegistrationDialog extends StatefulWidget {
  const RegistrationDialog({
    super.key,
    required this.item,
    required this.onSave,
    this.editing = false,
    this.returnOnly = false,
    this.initialName = '',
    this.initialQuantity = 1,
    this.initialMemo = '',
    this.initialPlan,
    this.onSavePlan,
    this.initialCategory = PackingCategory.unclassified,
    this.onSaveItem,
    this.onCheckSavedList,
    this.onResumeStorage,
  });
  final bool item;
  final bool editing;
  final bool returnOnly;
  final String initialName;
  final int initialQuantity;
  final String initialMemo;
  final TripPlan? initialPlan;
  final Future<void> Function(String name, TripPlan plan)? onSavePlan;
  final PackingCategory initialCategory;
  final Future<void> Function(String, int, String, PackingCategory)? onSaveItem;
  final Future<void> Function(String name, int quantity, String memo) onSave;
  final Future<List<String>> Function()? onCheckSavedList;
  final Future<void> Function()? onResumeStorage;
  @override
  State<RegistrationDialog> createState() => _RegistrationDialogState();
}

class _RegistrationDialogState extends State<RegistrationDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _quantity = TextEditingController(text: '1');
  final _memo = TextEditingController();
  final _feedback = GlobalKey();
  final _listPreview = GlobalKey();
  TripPlan? _plan;
  late PackingCategory _category;
  bool _saving = false;
  String? _error;
  bool _unknownCreate = false;
  bool _listChecked = false;
  bool _duplicateAcknowledged = false;
  List<String>? _savedEntries;
  bool _storageFailed = false;

  int? get _parsedQuantity => int.tryParse(_quantity.text.trim());
  bool get _validQuantity => (_parsedQuantity ?? 0) >= 1;
  bool get _canRetry =>
      !_unknownCreate || (_listChecked && _duplicateAcknowledged);
  bool get _itemChanged =>
      _name.text.trim() != widget.initialName.trim() ||
      _parsedQuantity != widget.initialQuantity ||
      _memo.text.trim() != widget.initialMemo.trim() ||
      _category != widget.initialCategory;
  bool get _canSaveItem =>
      !_saving &&
      _canRetry &&
      _name.text.trim().isNotEmpty &&
      _validQuantity &&
      (!widget.editing || _itemChanged);
  @override
  void initState() {
    super.initState();
    _name.text = widget.initialName;
    _quantity.text = widget.initialQuantity.toString();
    _memo.text = widget.initialMemo;
    _plan = widget.initialPlan;
    _category = widget.initialCategory;
  }

  @override
  void dispose() {
    _name.dispose();
    _quantity.dispose();
    _memo.dispose();
    super.dispose();
  }

  Future<void> _checkList() async {
    if (_saving || widget.onCheckSavedList == null) return;
    setState(() => _saving = true);
    try {
      final entries = await widget.onCheckSavedList!();
      if (!mounted) return;
      setState(() {
        _savedEntries = entries;
        _listChecked = true;
        _error = null;
      });
      _revealItemSection(_listPreview);
    } catch (failure) {
      if (mounted) {
        setState(() => _error = StorageFailure.classify(failure).message);
        _revealItemSection(_feedback);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _save() async {
    if (_saving ||
        !_canRetry ||
        (widget.item && !_canSaveItem) ||
        !_form.currentState!.validate()) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (_storageFailed) await widget.onResumeStorage?.call();
      final name = _name.text.trim();
      final quantity = widget.item ? int.parse(_quantity.text.trim()) : 1;
      final memo = _memo.text.trim();
      final plan = _plan;
      if (plan != null && widget.onSavePlan != null) {
        await widget.onSavePlan!(name, plan);
      } else if (widget.onSaveItem != null) {
        await widget.onSaveItem!(name, quantity, memo, _category);
      } else {
        await widget.onSave(name, quantity, memo);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (failure) {
      if (mounted) {
        final storage = failure is RegistrationException
            ? null
            : StorageFailure.classify(failure, write: true);
        setState(() {
          _error = failure is RegistrationException
              ? failure.message
              : storage!.message;
          _storageFailed = storage != null;
          if (!widget.editing &&
              ((storage?.resultUncertain ?? false) ||
                  storage?.cause == StorageFailureCause.resultUnknown)) {
            _unknownCreate = true;
            _listChecked = false;
            _duplicateAcknowledged = false;
            _savedEntries = null;
          }
          _saving = false;
        });
        _revealItemSection(_feedback);
      }
    }
  }

  void _revealItemSection(GlobalKey key) {
    if (!widget.item) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (key.currentContext case final section?) {
        Scrollable.ensureVisible(
          section,
          alignment: key == _feedback ? .65 : 0,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: widget.item
        ? Theme.of(context).copyWith(
            colorScheme: journeySheetColors(Theme.of(context).colorScheme),
          )
        : travelFormTheme(context),
    child: Builder(builder: widget.item ? _buildItemSheet : _buildForm),
  );

  Widget _itemTitle(String text) => Text(
    text,
    style: Theme.of(context).textTheme.titleSmall
        ?.copyWith(color: journeyCardInk),
  );

  Widget _itemQuantity(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _itemTitle('수량'),
      const SizedBox(height: 6),
      PackingQuantityStepper(
        controller: _quantity,
        inputKey: const Key('item-quantity'),
        enabled: !_saving,
        onChanged: () => setState(() {}),
      ),
    ],
  );

  Widget _buildItemSheet(BuildContext context) {
    final theme = Theme.of(context);
    final paper = theme.colorScheme;
    final title = widget.editing ? '준비물 수정' : '준비물 추가';
    final neutralFocus = BorderSide(
      color: Color.lerp(paper.outlineVariant, paper.primary, .32)!,
    );
    return PopScope(
      canPop: !_saving,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
          minimum: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          title,
                          key: const Key('packing-item-form-title'),
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                    ),
                    IconButton(
                      key: const Key('packing-item-close'),
                      tooltip: '닫기',
                      onPressed: _saving
                          ? null
                          : () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close, size: 22),
                    ),
                  ],
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(top: 4, bottom: 8),
                    child: Form(
                      key: _form,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ..._savedListPreview(),
                          if (widget.returnOnly) ...[
                            Text(
                              '복귀 전용 · 출발 목록에는 추가되지 않아요.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: paper.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],
                          TripCreationField(
                            label: '준비물 이름',
                            isRequired: true,
                            focusedBorderSide: neutralFocus,
                            child: TextFormField(
                              key: const Key('item-name'),
                              controller: _name,
                              enabled: !_saving,
                              decoration: const InputDecoration(
                                hintText: '예: 충전 케이블',
                              ),
                              textInputAction: TextInputAction.next,
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                          const SizedBox(height: 14),
                          _itemQuantityAndCategory(context),
                          if (!_validQuantity)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Semantics(
                                liveRegion: true,
                                child: Text(
                                  '수량은 1 이상의 정수로 입력해주세요.',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: paper.error,
                                  ),
                                ),
                              ),
                            ),
                          const SizedBox(height: 14),
                          TripCreationField(
                            label: '메모 · 선택',
                            focusedBorderSide: neutralFocus,
                            child: TextFormField(
                              key: const Key('item-memo'),
                              controller: _memo,
                              enabled: !_saving,
                              decoration: const InputDecoration(
                                hintText: '기억할 내용이 있다면 입력하세요.',
                              ),
                              minLines: 2,
                              maxLines: 4,
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                          Column(
                            key: _feedback,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: _saveFeedback(),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                FilledButton(
                  key: const Key('packing-item-save'),
                  onPressed: _canSaveItem ? _save : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: paper.primary,
                    foregroundColor: paper.onPrimary,
                    disabledBackgroundColor: paper.surfaceContainer,
                    disabledForegroundColor: paper.onSurfaceVariant,
                    minimumSize: const Size.fromHeight(48),
                  ),
                  child: Text(
                    _saving
                        ? '저장 중…'
                        : _unknownCreate
                        ? '새로 등록'
                        : widget.editing
                        ? '변경사항 저장'
                        : '준비물 추가',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _itemQuantityAndCategory(BuildContext context) {
    final quantity = _itemQuantity(context);
    if (widget.onSaveItem == null) return quantity;
    final category = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(child: _itemTitle('카테고리')),
        const SizedBox(height: 6),
        PackingItemCategoryField(
          key: const Key('item-category'),
          value: _category,
          onChanged: _saving
              ? null
              : (category) => setState(() => _category = category),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked =
            constraints.maxWidth < 308 ||
            MediaQuery.textScalerOf(context).scale(14) >= 19.6;
        final width = stacked
            ? constraints.maxWidth
            : (constraints.maxWidth - 12) / 2;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            SizedBox(width: width, child: quantity),
            SizedBox(width: width, child: category),
          ],
        );
      },
    );
  }

  List<Widget> _savedListPreview() => [
    if (_savedEntries != null) ...[
      Text('현재 저장 목록 · 같은 이름도 별도 등록일 수 있어요.', key: _listPreview),
      if (_savedEntries!.isEmpty) const Text('조회한 목록에 항목이 없어요.'),
      for (final entry in _savedEntries!) Text('• $entry'),
      TextButton(
        onPressed: _saving
            ? null
            : () {
                setState(() => _savedEntries = null);
                _revealItemSection(_feedback);
              },
        child: const Text('입력으로 돌아가기'),
      ),
    ],
  ];

  List<Widget> _saveFeedback() => [
    if (_error != null)
      Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Semantics(
          liveRegion: true,
          child: Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      ),
    if (_unknownCreate) ...[
      const SizedBox(height: 12),
      const Text('저장됐을 수 있어요. 목록에서 확인한 뒤, 필요한 경우 새로 등록해주세요.'),
      TextButton(
        key: const Key('registration-check-list'),
        onPressed: _saving ? null : _checkList,
        child: const Text('목록 확인'),
      ),
      if (_listChecked)
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _duplicateAcknowledged,
          onChanged: _saving
              ? null
              : (value) => setState(() => _duplicateAcknowledged = value!),
          title: const Text('새 요청으로 등록하며 중복될 수 있음을 확인했어요'),
          controlAffinity: ListTileControlAffinity.leading,
        ),
    ],
  ];

  Widget _buildForm(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: TravelFormHeading(
        widget.editing ? (_plan == null ? '여행 이름 수정' : '여행 정보 수정') : '여행 만들기',
        TravelMotif.coast,
      ),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ..._savedListPreview(),
                TextFormField(
                  key: const Key('trip-name'),
                  controller: _name,
                  enabled: !_saving,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: '여행 이름'),
                  textInputAction: _plan != null
                      ? TextInputAction.next
                      : TextInputAction.done,
                  onFieldSubmitted: (_) {
                    if (_plan == null) _save();
                  },
                  validator: (value) =>
                      value!.trim().isEmpty ? '여행 이름을 입력해주세요.' : null,
                ),
                if (_plan case final plan?)
                  TripPlanFields(
                    plan: plan,
                    enabled: !_saving,
                    onChanged: (update) =>
                        setState(() => _plan = update(_plan!)),
                  ),
                ..._saveFeedback(),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: _saving || !_canRetry ? null : _save,
          child: Text(
            _saving
                ? '저장 중…'
                : _unknownCreate
                ? '새로 등록'
                : '저장',
          ),
        ),
      ],
    ),
  );
}
