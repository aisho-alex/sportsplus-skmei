import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/formatting.dart';
import '../../core/models/watch_data.dart';

class MetricsGrid extends StatelessWidget {
  const MetricsGrid({super.key, required this.data});

  final WatchData? data;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 760 ? 4 : 2;
        const spacing = 12.0;
        // При старте/повороте вьюпорт может отдать нулевую ширину:
        // без нижней границы itemWidth становился отрицательным и
        // ронял layout (BoxConstraints(w=-6.0)).
        final itemWidth = math.max(
          0.0,
          (constraints.maxWidth - spacing * (columns - 1)) / columns,
        );
        final metrics = [
          _Metric(
            label: 'Шаги',
            value: data == null ? '—' : formatInteger(data!.steps),
            unit: 'шагов',
            icon: Icons.directions_walk,
            color: Theme.of(context).colorScheme.primary,
          ),
          _Metric(
            label: 'Калории',
            value: data == null ? '—' : formatInteger(data!.calories),
            unit: 'ккал',
            icon: Icons.local_fire_department,
            color: const Color(0xFFD97706),
          ),
          _Metric(
            label: 'Дистанция',
            value: data == null ? '—' : formatDistanceKm(data!.distanceMeters),
            unit: 'км',
            icon: Icons.route,
            color: Theme.of(context).colorScheme.tertiary,
          ),
          _Metric(
            label: 'Пульс',
            value: data == null ? '—' : '${data!.heartRate}',
            unit: 'уд/мин',
            icon: Icons.favorite,
            color: Theme.of(context).colorScheme.error,
          ),
        ];

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final metric in metrics)
              SizedBox(
                width: itemWidth,
                child: _MetricCard(metric: metric),
              ),
          ],
        );
      },
    );
  }
}

class _Metric {
  const _Metric({
    required this.label,
    required this.value,
    required this.unit,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final String unit;
  final IconData icon;
  final Color color;
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.metric});

  final _Metric metric;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: metric.color.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(metric.icon, size: 20, color: metric.color),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    metric.label,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 5,
              runSpacing: 2,
              children: [
                Text(
                  metric.value,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    metric.unit,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
