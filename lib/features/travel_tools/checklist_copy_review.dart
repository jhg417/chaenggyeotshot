import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../storage/storage_failure.dart';
import '../trips/journey_style.dart';
import '../trips/trip_controller.dart';
import '../trips/trip_create_form_widgets.dart';
import '../trips/trip_models.dart';
import '../trips/trip_repository.dart';
import 'checklist_copy_link.dart';

Future<Trip?> showChecklistCopyReview(
  BuildContext context, {
  String? initialLink,
  required TripController controller,
  required bool Function() isCurrent,
}) async {
  if (!isCurrent() || !controller.active) return null;
  final navigator = Navigator.of(context);
  var saving = false;
  final route = TripFormSheetRoute<Trip>(
    isDismissible: false,
    fromCreateForm: false,
    reducedMotion: MediaQuery.disableAnimationsOf(context),
    backgroundColor: journeySheetColors(Theme.of(context).colorScheme).surface,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    capturedThemes: InheritedTheme.capture(
      from: context,
      to: navigator.context,
    ),
    canDismiss: () => !saving,
    builder: (_) => _CopyReview(
      initialLink: initialLink,
      controller: controller,
      isCurrent: isCurrent,
      onSavingChanged: (value) => saving = value,
    ),
  );
  final trip = await navigator.push(route);
  await route.completed;
  return trip;
}

class _CopyReview extends StatefulWidget {
  const _CopyReview({
    this.initialLink,
    required this.controller,
    required this.isCurrent,
    required this.onSavingChanged,
  });
  final String? initialLink;
  final TripController controller;
  final bool Function() isCurrent;
  final ValueChanged<bool> onSavingChanged;

  @override
  State<_CopyReview> createState() => _CopyReviewState();
}

class _CopyReviewState extends State<_CopyReview> {
  static const _invalid = '복사용 링크를 확인할 수 없어요. 받은 링크 전체를 붙여넣어 주세요.';
  final _input = TextEditingController();
  ChecklistCopyLink? _link;
  String? _error;
  bool _pasting = false;
  int _inputRevision = 0;
  bool _saving = false;
  Trip? _saved;
  bool get _active => mounted && widget.controller.active && widget.isCurrent();
  bool get _current => _active && ModalRoute.of(context)?.isCurrent == true;
  bool get _canPreview => _input.text.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (widget.initialLink case final raw?) {
      _input.text = raw;
      final checked = ChecklistCopyLink.inspect(raw.trim());
      _link = checked.link;
      _error = _linkError(checked.issue);
    }
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  String? _linkError(ChecklistCopyLinkIssue? issue) => switch (issue) {
    ChecklistCopyLinkIssue.malformed => _invalid,
    ChecklistCopyLinkIssue.unsupported => '준비물 복사용 링크를 입력해 주세요.',
    ChecklistCopyLinkIssue.empty => '이 링크에는 가져올 준비물이 없어요.',
    null => null,
  };

  void _inputChanged() => setState(() {
    _error = null;
    _inputRevision++;
  });

  void _preview() {
    if (!_current || _link != null || !_canPreview) return;
    final checked = ChecklistCopyLink.inspect(_input.text.trim());
    if (checked.link != null) FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _inputRevision++;
      _link = checked.link;
      _error = _linkError(checked.issue);
    });
  }

  void _returnToLink() {
    if (!_current || _saving || _saved != null) return;
    setState(() {
      _link = null;
      _error = null;
    });
  }

  void _close() {
    if (!_saving && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context);
    }
  }

  Future<void> _paste() async {
    if (!_current || _link != null || _pasting) return;
    final revision = _inputRevision;
    setState(() => _pasting = true);
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      if (!_current || _link != null || _inputRevision != revision) return;
      final raw = data?.text;
      if (raw == null || raw.trim().isEmpty) {
        setState(() => _error = '클립보드에 복사된 링크가 없어요.');
        return;
      }
      _input.value = TextEditingValue(
        text: raw,
        selection: TextSelection.collapsed(offset: raw.length),
      );
      _inputChanged();
    } on PlatformException {
      if (_current && _link == null && _inputRevision == revision) {
        setState(() => _error = '클립보드를 열 수 없어요. 링크를 직접 입력해 주세요.');
      }
    } finally {
      if (mounted) setState(() => _pasting = false);
    }
  }

  Future<void> _save() async {
    final link = _link;
    if (!_current || _saving || link == null) return;
    if (_saved case final trip?) {
      Navigator.pop(context, trip);
      return;
    }
    widget.onSavingChanged(true);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final trip = await widget.controller.createChecklistCopy(
        name: link.name,
        items: link.items,
        requestKey: link.requestKey,
      );
      if (!mounted || !_active) return;
      _saved = trip;
      if (ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, trip);
      }
    } catch (failure) {
      if (_active) {
        setState(
          () => _error = switch (failure) {
            RegistrationException() => failure.message,
            TripAccessException() => '여행을 열 수 없어요. 내 여행을 다시 확인해주세요.',
            _ => StorageFailure.classify(failure, write: true).message,
          },
        );
      }
    } finally {
      if (mounted) {
        widget.onSavingChanged(false);
        setState(() => _saving = false);
      }
    }
  }

  Widget _heading(String title, {bool reviewing = false}) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 8, 12, 4),
    child: Row(
      children: [
        if (reviewing)
          IconButton(
            tooltip: '링크 입력으로 돌아가기',
            onPressed: _saving || _saved != null ? null : _returnToLink,
            icon: const Icon(Icons.arrow_back, size: 21),
          ),
        Expanded(
          child: Semantics(
            header: true,
            child: Text(title, style: tripFormTitleStyle(context)),
          ),
        ),
        IconButton(
          tooltip: '공유 목록 가져오기 닫기',
          onPressed: _saving ? null : _close,
          icon: const Icon(Icons.close, size: 21),
        ),
      ],
    ),
  );

  Widget _errorMessage(ColorScheme paper, Duration duration) => AnimatedSize(
    duration: duration,
    alignment: Alignment.topCenter,
    curve: Curves.easeOutCubic,
    child: _error == null
        ? const SizedBox(width: double.infinity)
        : Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: paper.error),
              ),
            ),
          ),
  );

  Widget _primaryButton(
    ColorScheme paper,
    Duration duration, {
    required String label,
    required VoidCallback? onPressed,
  }) => TweenAnimationBuilder<Color?>(
    duration: duration,
    curve: Curves.easeOutCubic,
    tween: ColorTween(
      end: onPressed == null ? paper.secondaryContainer : paper.primary,
    ),
    builder: (_, fill, child) => SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          foregroundColor: paper.onPrimary,
          disabledForegroundColor: paper.onSurfaceVariant,
        ).copyWith(backgroundColor: WidgetStatePropertyAll(fill)),
        child: child,
      ),
    ),
    child: _saving
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(
                  value: duration == Duration.zero ? .65 : null,
                  strokeWidth: 2,
                  color: paper.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(child: Text(label)),
            ],
          )
        : Text(label, textAlign: TextAlign.center),
  );

  Widget _linkForm(ColorScheme paper, Duration duration) {
    final hasText = _input.text.isNotEmpty;
    return SingleChildScrollView(
      primary: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading('공유받은 목록 가져오기'),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '공유받은 링크를 붙여넣어 준비물을 확인하세요.',
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: journeyCardMutedInk),
                ),
                const SizedBox(height: 14),
                TripCreationField(
                  label: '공유 링크',
                  showLabel: false,
                  child: TextField(
                    key: const Key('checklist-copy-input'),
                    controller: _input,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.go,
                    autocorrect: false,
                    enableSuggestions: false,
                    onChanged: (_) => _inputChanged(),
                    onSubmitted: (_) => _preview(),
                    decoration: InputDecoration(
                      hintText: '공유 링크를 입력하세요',
                      hintMaxLines: 1,
                      prefixIcon: Icon(
                        Icons.link,
                        size: 22,
                        color: paper.onSurfaceVariant,
                      ),
                      suffixIcon: SizedBox.square(
                        dimension: 48,
                        child: AnimatedSwitcher(
                          duration: duration,
                          layoutBuilder: (current, outgoing) => Stack(
                            alignment: Alignment.center,
                            children: [
                              for (final child in outgoing)
                                ExcludeFocus(
                                  child: ExcludeSemantics(
                                    child: IgnorePointer(child: child),
                                  ),
                                ),
                              ?current,
                            ],
                          ),
                          child: IconButton(
                            key: ValueKey(hasText),
                            color: paper.onSurfaceVariant,
                            tooltip: hasText ? '입력 지우기' : '붙여넣기',
                            onPressed: hasText
                                ? () {
                                    _input.clear();
                                    _inputChanged();
                                  }
                                : _pasting
                                ? null
                                : _paste,
                            icon: Icon(
                              hasText
                                  ? Icons.close
                                  : Icons.content_paste_outlined,
                              size: 20,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                _errorMessage(paper, duration),
                const SizedBox(height: 16),
                _primaryButton(
                  paper,
                  duration,
                  label: '목록 미리보기',
                  onPressed: _canPreview ? _preview : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _previewList(
    ChecklistCopyLink link,
    ColorScheme paper,
    Duration duration,
    double maxHeight,
  ) {
    final theme = Theme.of(context);
    final caption = theme.textTheme.bodySmall?.copyWith(
      color: journeyCardMutedInk,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight * .48),
          child: SingleChildScrollView(
            primary: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _heading('공유 목록 미리보기', reviewing: true),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              link.name,
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: journeyCardInk,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text('준비물 ${link.items.length}개', style: caption),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '이름과 수량을 새 여행에 복사해요. 출발·복귀 체크는 모두 미완료로 시작해요.',
                        style: caption,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Divider(height: 1, color: paper.outlineVariant),
        Flexible(
          child: ListView.separated(
            key: const Key('checklist-copy-items'),
            primary: false,
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: link.items.length,
            separatorBuilder: (_, _) =>
                Divider(height: 1, color: paper.outlineVariant),
            itemBuilder: (_, index) {
              final item = link.items[index];
              return ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Text(
                          item.name,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: journeyCardInk,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '${item.quantity}개',
                          style: caption,
                          textAlign: TextAlign.end,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        Divider(height: 1, color: paper.outlineVariant),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight * .42),
          child: SingleChildScrollView(
            primary: false,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _errorMessage(paper, duration),
                const SizedBox(height: 10),
                _primaryButton(
                  paper,
                  duration,
                  label: _saving
                      ? '저장 중…'
                      : _saved == null
                      ? '내 여행에 저장'
                      : '저장한 여행 열기',
                  onPressed: _saving ? null : _save,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final link = _link;
    final media = MediaQuery.of(context);
    final duration = media.disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 180);
    final paper = journeySheetColors(Theme.of(context).colorScheme);
    final maxHeight = (media.size.height * .84 - 48).clamp(0.0, 720.0);
    return PopScope<Trip>(
      canPop: !_saving && link == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && link != null) _returnToLink();
      },
      child: Padding(
        padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: LayoutBuilder(
              builder: (_, bounds) => TripImportSheetMotion(
                reviewing: link != null,
                child: link == null
                    ? _linkForm(paper, duration)
                    : _previewList(link, paper, duration, bounds.maxHeight),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
