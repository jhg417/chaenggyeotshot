import 'package:flutter/material.dart';

import 'trip_create_form_widgets.dart';

class PackingSearchHeader extends StatelessWidget {
  const PackingSearchHeader({
    super.key,
    required this.tripName,
    required this.stage,
    required this.controller,
    required this.focus,
    required this.onChanged,
    required this.onClear,
    required this.onClose,
  });

  final String tripName;
  final String stage;
  final TextEditingController controller;
  final FocusNode focus;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: colors.primary,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              4,
              MediaQuery.viewPaddingOf(context).top + 4,
              16,
              8,
            ),
            child: Row(
              children: [
                IconButton(
                  key: const Key('packing-search-back'),
                  tooltip: '검색 닫기',
                  color: colors.onPrimary,
                  onPressed: onClose,
                  icon: const ExcludeSemantics(child: BackButtonIcon()),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          tripName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: colors.onPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '준비물 검색',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: colors.onPrimary.withValues(alpha: .86),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            stage,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: colors.onPrimary.withValues(alpha: .72),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: TripCreationField(
            label: '이름 또는 메모 검색',
            showLabel: false,
            focusedBorderSide: BorderSide(
              color: Color.lerp(colors.outlineVariant, colors.primary, .28)!,
            ),
            child: TextField(
              key: const Key('checklist-search'),
              controller: controller,
              focusNode: focus,
              textInputAction: TextInputAction.search,
              onChanged: onChanged,
              decoration: InputDecoration(
                hintText: '이름 또는 메모 검색',
                hintMaxLines: 1,
                prefixIcon: const Icon(Icons.search, size: 20),
                prefixIconColor: colors.onSurfaceVariant,
                suffixIconConstraints: const BoxConstraints(),
                suffixIcon: ValueListenableBuilder(
                  valueListenable: controller,
                  builder: (_, value, _) => value.text.isEmpty
                      ? const SizedBox.shrink()
                      : IconButton(
                          key: const Key('packing-search-clear'),
                          tooltip: '검색어 지우기',
                          color: colors.onSurfaceVariant,
                          icon: const Icon(Icons.close, size: 20),
                          onPressed: onClear,
                        ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class PackingSearchEmpty extends StatelessWidget {
  const PackingSearchEmpty({super.key, required this.hasQuery});

  final bool hasQuery;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: Column(
        children: [
          Icon(Icons.search_off, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(height: 8),
          Text('검색 결과가 없어요', style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(
            hasQuery
                ? '다른 준비물 이름이나 메모로 검색해 보세요.'
                : '위의 필터를 해제하면 더 많은 준비물을 볼 수 있어요.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
