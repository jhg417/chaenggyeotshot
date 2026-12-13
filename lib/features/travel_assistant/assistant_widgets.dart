import 'package:flutter/material.dart';

import '../travel_tools/travel_weather_card.dart' show TravelWeatherBrief;
import '../travel_tools/weather_scene.dart';
import '../trips/journey_style.dart';

Duration assistantMotion(BuildContext context, int ms) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: ms);

class AssistantWeather extends StatelessWidget {
  const AssistantWeather({
    super.key,
    required this.brief,
    required this.weather,
    required this.forecast,
  });
  final TravelWeatherBrief? brief;
  final String weather;
  final bool forecast;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = journeySheetColors(theme.colorScheme);
    final data = brief;
    final type = theme.textTheme;
    return AnimatedSwitcher(
      duration: assistantMotion(context, 200),
      child: Container(
        key: ValueKey(weather),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: c.surfaceContainer,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            if (data?.code != null)
              WeatherForecastIcon(code: data!.code, size: 40)
            else
              Icon(Icons.cloud_outlined, size: 27, color: c.onSurfaceVariant),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (data != null) ...[
                    Text(
                      '${data.place} · ${forecast ? '선택한 예보' : '현재 날씨'}',
                      style: type.labelLarge?.copyWith(
                        color: c.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      data.conditions,
                      style: type.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.5,
                        color: c.onSurface,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      data.basis,
                      style: type.bodySmall?.copyWith(
                        color: c.onSurfaceVariant,
                      ),
                    ),
                  ] else ...[
                    Text(weather.split('\n').first, style: type.titleSmall),
                    if (forecast && weather.contains('\n'))
                      Text(weather.split('\n').last, style: type.bodyMedium),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AssistantWeatherLine extends StatelessWidget {
  const AssistantWeatherLine({
    super.key,
    required this.brief,
    required this.forecast,
  });

  final TravelWeatherBrief brief;
  final bool forecast;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = journeySheetColors(theme.colorScheme);
    final summary = '${brief.place} ${brief.conditions}';
    final basis = "${forecast ? '선택한 예보' : '현재 날씨'} · ${brief.basis}";
    return Tooltip(
      message: '$summary\n$basis',
      triggerMode: TooltipTriggerMode.tap,
      child: Container(
        key: const Key('assistant-weather-line'),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            if (brief.code case final code?)
              WeatherForecastIcon(code: code, size: 24)
            else
              Icon(Icons.cloud_outlined, size: 22, color: c.onSurfaceVariant),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                forecast ? '예보 · $summary' : summary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(color: c.onSurface),
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.schedule_rounded, size: 15, color: c.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

class AssistantSuggestionGroup extends StatelessWidget {
  const AssistantSuggestionGroup({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = journeySheetColors(Theme.of(context).colorScheme);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.outlineVariant),
      ),
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              Divider(height: 1, thickness: 1, color: c.outlineVariant),
            children[i],
          ],
        ],
      ),
    );
  }
}

class AssistantSuggestionRow extends StatelessWidget {
  const AssistantSuggestionRow({
    super.key,
    required this.name,
    required this.reason,
    required this.inList,
    required this.added,
    required this.busy,
    required this.onAdd,
    required this.failed,
  });
  final String name, reason;
  final bool busy, inList, added, failed;
  final VoidCallback? onAdd;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = journeySheetColors(theme.colorScheme);
    final done = inList || added;
    final label = busy
        ? '추가 중'
        : added
        ? '준비물에 추가됨'
        : inList
        ? '목록에 있음'
        : '추가';
    final type = theme.textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    Text(
                      name,
                      style: type.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: c.onSurface,
                      ),
                    ),
                    if (done)
                      TweenAnimationBuilder<double>(
                        duration: assistantMotion(context, 180),
                        tween: Tween(begin: 0, end: 1),
                        curve: Curves.easeOut,
                        builder: (_, opacity, child) =>
                            Opacity(opacity: opacity, child: child),
                        child: Text(
                          label,
                          style: type.labelSmall?.copyWith(
                            color: c.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
                if (reason.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    reason,
                    style: type.bodyMedium?.copyWith(
                      height: 1.45,
                      color: c.onSurfaceVariant,
                    ),
                  ),
                ],
                if (failed && !done)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      '추가하지 못했어요. 다시 눌러주세요.',
                      style: type.bodySmall?.copyWith(
                        color: c.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          IconButton(
            tooltip: '$name $label',
            onPressed: done || busy ? null : onAdd,
            style: IconButton.styleFrom(
              fixedSize: const Size.square(48),
              backgroundColor: c.surfaceContainer,
              disabledBackgroundColor: done || busy
                  ? c.surfaceContainer
                  : Colors.transparent,
              foregroundColor: c.primary,
              disabledForegroundColor: done ? c.primary : c.onSurfaceVariant,
            ),
            icon: AnimatedSwitcher(
              duration: assistantMotion(context, 180),
              child: busy
                  ? SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: c.primary,
                      ),
                    )
                  : Icon(
                      done ? Icons.check_rounded : Icons.add_rounded,
                      key: ValueKey(done),
                      size: 23,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class AssistantComposer extends StatelessWidget {
  const AssistantComposer({
    super.key,
    required this.question,
    required this.onTap,
    required this.readOnly,
    required this.onAsk,
  });
  final TextEditingController question;
  final VoidCallback onTap;
  final bool readOnly;
  final VoidCallback? onAsk;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = journeySheetColors(theme.colorScheme);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
      child: Container(
        decoration: BoxDecoration(
          color: c.surfaceContainer,
          borderRadius: BorderRadius.circular(26),
        ),
        padding: const EdgeInsets.fromLTRB(17, 3, 4, 3),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('travel-assistant-question'),
                controller: question,
                onTap: onTap,
                cursorColor: c.primary,
                readOnly: readOnly,
                minLines: 1,
                maxLines: 3,
                maxLength: 320,
                keyboardType: TextInputType.multiline,
                style: theme.textTheme.bodyLarge?.copyWith(color: c.onSurface),
                decoration:
                    InputDecoration.collapsed(
                      hintText: '여행 도우미에게 묻기',
                      hintStyle: theme.textTheme.bodyLarge?.copyWith(
                        color: c.onSurfaceVariant,
                      ),
                    ).copyWith(
                      counterText: '',
                      filled: false,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                    ),
              ),
            ),
            ValueListenableBuilder(
              valueListenable: question,
              builder: (_, value, child) {
                final valid =
                    onAsk != null &&
                    value.text.trim().isNotEmpty &&
                    value.text.trim().runes.length <= 320;
                return IconButton(
                  key: const Key('travel-assistant-ask'),
                  tooltip: '질문 보내기',
                  padding: EdgeInsets.zero,
                  onPressed: valid ? onAsk : null,
                  icon: AnimatedContainer(
                    duration: assistantMotion(context, 160),
                    curve: Curves.easeOut,
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: valid ? c.primary : c.outlineVariant,
                    ),
                    child: Icon(
                      Icons.arrow_upward_rounded,
                      size: 22,
                      color: valid ? c.onPrimary : c.onSurfaceVariant,
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
