import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../widgets/review_page_layout.dart';
import '../open_items/open_preparation_layout.dart'
    show openPreparationButtonStyle;
import '../trips/journey_style.dart';
import 'travel_assistant_gateway.dart';

/// Optional details for the draft. Closing this page never sends a question.
class AssistantSendOptions extends StatefulWidget {
  const AssistantSendOptions({
    super.key,
    required this.tripName,
    required this.question,
    required this.fields,
    required this.itemCount,
    required this.items,
    required this.historyCount,
    required this.includeItems,
    required this.preview,
  });

  final String tripName, question;
  final List<(String, String)> fields;
  final int itemCount, historyCount;
  final bool includeItems;
  final List<String> items;
  final TravelAssistantInput? Function(bool) preview;

  @override
  State<AssistantSendOptions> createState() => _AssistantSendOptionsState();
}

class _AssistantSendOptionsState extends State<AssistantSendOptions> {
  late bool _include = widget.includeItems;
  late TravelAssistantInput? _input = widget.preview(_include);

  void _close([bool? value]) {
    if (ModalRoute.isCurrentOf(context) == true) Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = journeySheetColors(theme.colorScheme);
    final type = theme.textTheme.apply(
      bodyColor: c.onSurface,
      displayColor: c.onSurface,
    );
    final title = type.titleMedium?.copyWith(fontWeight: FontWeight.w700);
    final input = _input;
    final history = input?.history ?? const <TravelAssistantHistoryEntry>[];
    final items = widget.items;
    final done = FilledButton(
      key: const Key('assistant-options-done'),
      onPressed: () => _close(_include),
      style: openPreparationButtonStyle().copyWith(
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        ),
      ),
      child: Text(items.isEmpty ? '닫기' : '적용', textAlign: TextAlign.center),
    );
    return Theme(
      data: theme.copyWith(colorScheme: c, textTheme: type),
      child: Scaffold(
        backgroundColor: c.surface,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          centerTitle: false,
          leading: BackButton(onPressed: () => _close(), color: c.onPrimary),
          titleSpacing: 4,
          toolbarHeight: MediaQuery.textScalerOf(context).scale(42) + 22,
          backgroundColor: c.primary,
          foregroundColor: c.onPrimary,
          scrolledUnderElevation: 0,
          systemOverlayStyle: SystemUiOverlayStyle.light,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('전송 정보', style: title?.copyWith(color: c.onPrimary)),
              if (widget.tripName.isNotEmpty)
                Text(
                  widget.tripName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.bodySmall?.copyWith(color: Colors.white70),
                ),
            ],
          ),
        ),
        body: SafeArea(
          top: false,
          child: ReviewPageLayout(
            header: const SizedBox.shrink(),
            scrollKey: const Key('assistant-options-details'),
            body: Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.question.isNotEmpty) ...[
                    Text(
                      '보낼 질문',
                      style: type.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: c.surfaceContainer,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        widget.question,
                        style: type.bodyLarge?.copyWith(height: 1.48),
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],
                  Text('함께 전송하는 정보', style: title),
                  for (final (label, value) in [
                    ('전송 서비스', 'Google AI'),
                    ...widget.fields,
                  ])
                    Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: LayoutBuilder(
                        builder: (context, box) {
                          final caption = Text(
                            label,
                            style: type.bodyMedium?.copyWith(
                              color: c.onSurfaceVariant,
                            ),
                          );
                          final content = Text(
                            value,
                            style: type.bodyMedium?.copyWith(height: 1.5),
                          );
                          final labelWidth = MediaQuery.textScalerOf(context)
                              .scale(82);
                          if (value.contains('\n') ||
                              box.maxWidth < labelWidth * 3.5) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                caption,
                                const SizedBox(height: 4),
                                content,
                              ],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(width: labelWidth, child: caption),
                              Expanded(child: content),
                            ],
                          );
                        },
                      ),
                    ),
                  if (items.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      activeColor: c.primary,
                      checkColor: c.onPrimary,
                      value: _include,
                      title: Text('준비물 이름도 보내기', style: type.titleSmall),
                      subtitle: Text(
                        [
                          if (_include)
                            '이번 질문에만 ${items.length}개 포함'
                          else
                            '선택 사항 · 준비물 이름 ${items.length}개 미포함',
                          if (widget.itemCount > items.length)
                            '목록에서 앞 20개를 보낼 수 있어요.',
                        ].join('\n'),
                        style: type.bodySmall?.copyWith(
                          color: c.onSurfaceVariant,
                        ),
                      ),
                      onChanged: (v) => setState(() {
                        _include = v == true;
                        _input = widget.preview(_include);
                      }),
                    ),
                    if (_include)
                      for (final name in items)
                        Text('• $name', style: type.bodyMedium),
                  ],
                  if (history.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    Text('함께 전송할 이전 대화 ${history.length}개', style: title),
                    for (final turn in history) ...[
                      const SizedBox(height: 12),
                      Text('나 · ${turn.question}', style: type.titleSmall),
                      const SizedBox(height: 4),
                      Text(
                        '도우미 · ${turn.advice.answer}',
                        style: type.bodyMedium,
                      ),
                      for (final tip in turn.advice.suggestions)
                        Text(
                          '${tip.name} · ${tip.reason}',
                          style: type.bodyMedium?.copyWith(
                            color: c.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ],
                  if (input != null && history.length < widget.historyCount)
                    Text(
                      '전송 크기 제한으로 이전 문답 ${widget.historyCount - history.length}개는 제외돼요.',
                    ),
                  if (widget.question.isEmpty && widget.historyCount > 0)
                    const Text('질문을 입력하면 함께 보낼 최근 대화를 볼 수 있어요.'),
                  if (widget.question.isNotEmpty && input == null)
                    const Text('보낼 내용이 너무 길어요. 준비물 포함을 해제하거나 질문을 줄여주세요.'),
                ],
              ),
            ),
            actions: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: SizedBox(width: double.infinity, child: done),
            ),
          ),
        ),
      ),
    );
  }
}
