import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/formatting.dart';
import '../../core/models/activity_day.dart';

class ActivityBarChart extends StatefulWidget {
  const ActivityBarChart({
    super.key,
    required this.days,
    required this.valueOf,
    required this.color,
    required this.unit,
    required this.semanticLabel,
  });

  final List<ActivityDay> days;
  final int Function(ActivityDay day) valueOf;
  final Color color;
  final String unit;
  final String semanticLabel;

  @override
  State<ActivityBarChart> createState() => _ActivityBarChartState();
}

class _ActivityBarChartState extends State<ActivityBarChart> {
  static const _leftInset = 46.0;
  static const _rightInset = 6.0;

  int? _selectedIndex;

  @override
  void didUpdateWidget(covariant ActivityBarChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    final selected = _selectedIndex;
    if (selected != null && selected >= widget.days.length) {
      _selectedIndex = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selectedIndex = _selectedIndex ?? widget.days.length - 1;
    final selectedDay = widget.days[selectedIndex];
    final selectedValue = widget.valueOf(selectedDay);
    final description = widget.days
        .map(
          (day) =>
              '${_shortDate(day.date)}: ${widget.valueOf(day)} ${widget.unit}',
        )
        .join(', ');

    return Semantics(
      label: '${widget.semanticLabel}. $description',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${formatInteger(selectedValue)} ${widget.unit}',
            style: theme.textTheme.titleLarge?.copyWith(
              color: widget.color,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${weekdayShortNames[selectedDay.date.weekday - 1]}, '
            '${_fullDate(selectedDay.date)}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 190,
            child: LayoutBuilder(
              builder: (context, constraints) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (details) =>
                    _select(details.localPosition, constraints.maxWidth),
                onHorizontalDragUpdate: (details) =>
                    _select(details.localPosition, constraints.maxWidth),
                child: CustomPaint(
                  size: Size(constraints.maxWidth, 190),
                  painter: _ActivityBarChartPainter(
                    days: widget.days,
                    valueOf: widget.valueOf,
                    color: widget.color,
                    selectedIndex: selectedIndex,
                    gridColor: theme.colorScheme.outlineVariant,
                    labelStyle:
                        theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ) ??
                        const TextStyle(fontSize: 10),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _select(Offset position, double width) {
    final plotWidth = math.max(0.0, width - _leftInset - _rightInset);
    if (plotWidth == 0 || widget.days.isEmpty) return;
    final slotWidth = plotWidth / widget.days.length;
    final index = ((position.dx - _leftInset) / slotWidth).floor().clamp(
      0,
      widget.days.length - 1,
    );
    setState(() => _selectedIndex = index);
  }

  static String _shortDate(DateTime date) =>
      '${twoDigits(date.day)}.${twoDigits(date.month)}';

  static String _fullDate(DateTime date) => '${_shortDate(date)}.${date.year}';
}

class _ActivityBarChartPainter extends CustomPainter {
  const _ActivityBarChartPainter({
    required this.days,
    required this.valueOf,
    required this.color,
    required this.selectedIndex,
    required this.gridColor,
    required this.labelStyle,
  });

  final List<ActivityDay> days;
  final int Function(ActivityDay day) valueOf;
  final Color color;
  final int selectedIndex;
  final Color gridColor;
  final TextStyle labelStyle;

  static const _leftInset = _ActivityBarChartState._leftInset;
  static const _rightInset = _ActivityBarChartState._rightInset;
  static const _topInset = 8.0;
  static const _bottomInset = 28.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (days.isEmpty || size.width <= _leftInset + _rightInset) return;
    final values = days.map(valueOf).toList();
    final maximum = values.reduce(math.max);
    final axisMaximum = _niceMaximum(maximum);
    final plotWidth = size.width - _leftInset - _rightInset;
    final plotHeight = size.height - _topInset - _bottomInset;
    final baseline = _topInset + plotHeight;
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;

    for (var line = 0; line <= 4; line++) {
      final y = _topInset + plotHeight * line / 4;
      canvas.drawLine(
        Offset(_leftInset, y),
        Offset(size.width - _rightInset, y),
        gridPaint,
      );
      final value = (axisMaximum * (4 - line) / 4).round();
      _paintText(
        canvas,
        formatInteger(value),
        Offset(0, y - (labelStyle.fontSize ?? 10) / 2 - 1),
        maxWidth: _leftInset - 7,
        align: TextAlign.right,
      );
    }

    final slotWidth = plotWidth / days.length;
    final barWidth = math.min(26.0, slotWidth * 0.62);
    for (var index = 0; index < days.length; index++) {
      final centerX = _leftInset + slotWidth * (index + 0.5);
      if (index == selectedIndex) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(
              centerX - slotWidth / 2 + 1,
              _topInset,
              centerX + slotWidth / 2 - 1,
              baseline,
            ),
            const Radius.circular(6),
          ),
          Paint()..color = color.withValues(alpha: 0.08),
        );
      }
      final value = values[index];
      if (value > 0) {
        final barHeight = plotHeight * value / axisMaximum;
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTRB(
              centerX - barWidth / 2,
              baseline - barHeight,
              centerX + barWidth / 2,
              baseline,
            ),
            topLeft: const Radius.circular(4),
            topRight: const Radius.circular(4),
          ),
          Paint()
            ..color = color.withValues(
              alpha: index == selectedIndex ? 1 : 0.76,
            ),
        );
      }
      if (days.length <= 7 || index.isEven) {
        _paintText(
          canvas,
          _ActivityBarChartState._shortDate(days[index].date),
          Offset(centerX - slotWidth / 2, baseline + 9),
          maxWidth: slotWidth + 12,
        );
      }
    }
  }

  void _paintText(
    Canvas canvas,
    String text,
    Offset offset, {
    required double maxWidth,
    TextAlign align = TextAlign.center,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: labelStyle),
      textDirection: TextDirection.ltr,
      textAlign: align,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth);
    painter.paint(canvas, offset);
  }

  static double _niceMaximum(int value) {
    if (value <= 0) return 1;
    final magnitude = math
        .pow(10, (math.log(value) / math.ln10).floor())
        .toDouble();
    final normalized = value / magnitude;
    final multiplier = normalized <= 1
        ? 1
        : normalized <= 2
        ? 2
        : normalized <= 5
        ? 5
        : 10;
    return multiplier * magnitude;
  }

  @override
  bool shouldRepaint(covariant _ActivityBarChartPainter oldDelegate) =>
      oldDelegate.days != days ||
      oldDelegate.selectedIndex != selectedIndex ||
      oldDelegate.color != color ||
      oldDelegate.gridColor != gridColor ||
      oldDelegate.labelStyle != labelStyle;
}
