part of 'travel_weather_card.dart';

class _HourlyTimeline extends StatefulWidget {
  const _HourlyTimeline({
    super.key,
    required this.hours,
    required this.now,
    required this.showRain,
    required this.selectedIndex,
    required this.onSelect,
  });

  final List<TravelForecastHour> hours;
  final DateTime now;
  final bool showRain;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  State<_HourlyTimeline> createState() => _HourlyTimelineState();
}

class _HourlyTimelineState extends State<_HourlyTimeline> {
  final _scroll = ScrollController();
  bool _dragging = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _select(int index, double width) {
    _dragging = false;
    widget.onSelect(index);
    final position = _scroll.position;
    final offset = (width * (index + .5) - position.viewportDimension / 2)
        .clamp(position.minScrollExtent, position.maxScrollExtent);
    if (MediaQuery.disableAnimationsOf(context)) {
      position.jumpTo(offset);
    } else {
      unawaited(
        position.animateTo(
          offset,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final minimum = MediaQuery.textScalerOf(context).scale(62);
        final ideal = math.max(minimum, constraints.maxWidth / 6);
        final slotWidth = math.max(
          constraints.maxWidth / widget.hours.length,
          math.min(constraints.maxWidth, ideal),
        );
        return NotificationListener<ScrollNotification>(
          onNotification: (event) {
            if (event.depth != 0) return false;
            if (event is ScrollStartNotification && event.dragDetails != null) {
              _dragging = true;
            }
            if (event is ScrollEndNotification && _dragging) {
              _dragging = false;
              final center =
                  event.metrics.pixels + event.metrics.viewportDimension / 2;
              widget.onSelect(
                (center / slotWidth).floor().clamp(0, widget.hours.length - 1),
              );
            }
            return false;
          },
          child: SingleChildScrollView(
            key: const Key('weather-hour-scroll'),
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    for (final (index, hour) in widget.hours.indexed)
                      _hourCell(context, hour, index, slotWidth),
                  ],
                ),
                ExcludeSemantics(
                  child: AnimatedSwitcher(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 150),
                    child: CustomPaint(
                      key: ValueKey(widget.showRain),
                      size: Size(slotWidth * widget.hours.length, 28),
                      painter: _HourlyGraph(
                        hours: widget.hours,
                        selectedIndex: widget.selectedIndex,
                        rain: widget.showRain,
                        color: colors.primary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _hourCell(
    BuildContext context,
    TravelForecastHour hour,
    int index,
    double width,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final selected = index == widget.selectedIndex;
    final current =
        DateUtils.isSameDay(hour.time, widget.now) &&
        hour.time.hour == widget.now.hour;
    final detail =
        '${hour.time.hour}시 · ${weatherCondition(hour.code)} · '
        '${_temperature(hour.temperature)} · 강수확률 ${_chance(hour.precipitationChance)}';
    void select() => _select(index, width);

    return Semantics(
      button: true,
      selected: selected,
      label: current ? '지금 · $detail' : detail,
      child: Tooltip(
        message: detail,
        excludeFromSemantics: true,
        child: SizedBox(
          width: width,
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: select,
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
                child: Column(
                  children: [
                    Text(
                      current ? '지금' : '${hour.time.hour}시',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: selected || current
                            ? colors.primary
                            : colors.onSurfaceVariant,
                        fontWeight: selected || current
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    WeatherForecastIcon(code: hour.code, size: 26),
                    const SizedBox(height: 3),
                    Text(
                      widget.showRain
                          ? _chance(hour.precipitationChance)
                          : _temperature(hour.temperature),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: selected ? colors.primary : colors.onSurface,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HourlyGraph extends CustomPainter {
  const _HourlyGraph({
    required this.hours,
    required this.selectedIndex,
    required this.rain,
    required this.color,
  });

  final List<TravelForecastHour> hours;
  final int selectedIndex;
  final bool rain;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final slot = size.width / hours.length;
    final paint = Paint()..color = color;
    if (rain) {
      for (final (i, hour) in hours.indexed) {
        final chance = hour.precipitationChance;
        if (chance == null || chance == 0) continue;
        final height = math.max(1.5, (size.height - 4) * chance / 100);
        paint.color = color.withValues(alpha: i == selectedIndex ? 1 : .58);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              slot * (i + .5) - 4,
              size.height - 2 - height,
              8,
              height,
            ),
            const Radius.circular(3),
          ),
          paint,
        );
      }
      return;
    }

    final readings = hours.map((hour) => hour.temperature).nonNulls;
    if (readings.isEmpty) return;
    final min = readings.reduce(math.min);
    final extent = readings.reduce(math.max) - min;
    final path = Path();
    final points = <(int, Offset)>[];
    for (final (i, hour) in hours.indexed) {
      final temp = hour.temperature;
      if (temp == null) continue;
      final height = extent == 0 ? .5 : (temp - min) / extent;
      final next = Offset(
        slot * (i + .5),
        size.height - 4 - height * (size.height - 8),
      );
      if (points.isNotEmpty &&
          points.last.$1 == i - 1 &&
          hour.time.difference(hours[i - 1].time) == const Duration(hours: 1)) {
        final previous = points.last.$2;
        final middle = (previous.dx + next.dx) / 2;
        path.cubicTo(middle, previous.dy, middle, next.dy, next.dx, next.dy);
      } else {
        path.moveTo(next.dx, next.dy);
      }
      points.add((i, next));
    }
    canvas.drawPath(
      path,
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = color.withValues(alpha: .76),
    );
    paint.style = PaintingStyle.fill;
    for (final (index, point) in points) {
      final selected = index == selectedIndex;
      paint.color = color.withValues(alpha: selected ? 1 : .76);
      canvas.drawCircle(point, selected ? 3.4 : 1.8, paint);
    }
  }

  @override
  bool shouldRepaint(_HourlyGraph oldDelegate) =>
      hours != oldDelegate.hours ||
      selectedIndex != oldDelegate.selectedIndex ||
      rain != oldDelegate.rain ||
      color != oldDelegate.color;
}
