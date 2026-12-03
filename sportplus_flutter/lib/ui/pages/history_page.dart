import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/formatting.dart';
import '../../core/models/activity_day.dart';
import '../widgets/activity_bar_chart.dart';
import '../widgets/section_card.dart';

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  int _range = 7;

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final history = controller.activityHistory;
    final days = history.length > _range
        ? history.sublist(history.length - _range)
        : history;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1080),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'История активности',
                subtitle: 'Шаги и калории, сохранённые в часах',
                trailing: FilledButton.tonalIcon(
                  onPressed:
                      controller.isConnected &&
                          !controller.isActivityHistoryLoading
                      ? _refresh
                      : null,
                  icon: controller.isActivityHistoryLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh),
                  label: Text(
                    controller.isActivityHistoryLoading
                        ? 'Загрузка…'
                        : 'Обновить',
                  ),
                ),
              ),
              const SizedBox(height: 20),
              if (!controller.isConnected && history.isNotEmpty)
                const _SavedHistoryNotice(),
              if (history.isEmpty)
                _EmptyHistory(controller: controller)
              else ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(value: 7, label: Text('7 дней')),
                      ButtonSegment(value: 15, label: Text('15 дней')),
                    ],
                    selected: {_range},
                    onSelectionChanged: (selection) =>
                        setState(() => _range = selection.first),
                  ),
                ),
                const SizedBox(height: 16),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final stepsChart = _ActivityChartCard(
                      title: 'Шаги',
                      icon: Icons.directions_walk,
                      color: Theme.of(context).colorScheme.primary,
                      days: days,
                      valueOf: (day) => day.steps,
                      unit: 'шагов',
                    );
                    final caloriesChart = _ActivityChartCard(
                      title: 'Калории',
                      icon: Icons.local_fire_department,
                      color: const Color(0xFFD97706),
                      days: days,
                      valueOf: (day) => day.calories,
                      unit: 'ккал',
                    );
                    if (constraints.maxWidth >= 800) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: stepsChart),
                          const SizedBox(width: 16),
                          Expanded(child: caloriesChart),
                        ],
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        stepsChart,
                        const SizedBox(height: 16),
                        caloriesChart,
                      ],
                    );
                  },
                ),
                const SizedBox(height: 16),
                _DailyHistory(days: days),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _refresh() async {
    final updated = await widget.controller.requestActivityHistory();
    if (!mounted || !updated) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('История активности обновлена')),
    );
  }
}

class _ActivityChartCard extends StatelessWidget {
  const _ActivityChartCard({
    required this.title,
    required this.icon,
    required this.color,
    required this.days,
    required this.valueOf,
    required this.unit,
  });

  final String title;
  final IconData icon;
  final Color color;
  final List<ActivityDay> days;
  final int Function(ActivityDay day) valueOf;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final total = days.fold<int>(0, (sum, day) => sum + valueOf(day));
    final average = days.isEmpty ? 0 : (total / days.length).round();
    return SectionCard(
      title: title,
      subtitle:
          'Всего ${formatInteger(total)} $unit · в среднем ${formatInteger(average)}',
      child: Column(
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Нажмите на столбец, чтобы увидеть день',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ActivityBarChart(
            key: Key('$title-chart'),
            days: days,
            valueOf: valueOf,
            color: color,
            unit: unit,
            semanticLabel: 'График: $title',
          ),
        ],
      ),
    );
  }
}

class _DailyHistory extends StatelessWidget {
  const _DailyHistory({required this.days});

  final List<ActivityDay> days;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reversed = days.reversed.toList();
    return SectionCard(
      title: 'По дням',
      subtitle: 'Точные значения за выбранный период',
      child: Column(
        children: [
          for (var index = 0; index < reversed.length; index++) ...[
            if (index > 0) const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${twoDigits(reversed[index].date.day)}.'
                          '${twoDigits(reversed[index].date.month)}.'
                          '${reversed[index].date.year}',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          weekdayShortNames[reversed[index].date.weekday - 1],
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: _DayValue(
                      value: reversed[index].steps,
                      unit: 'шагов',
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: _DayValue(
                      value: reversed[index].calories,
                      unit: 'ккал',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DayValue extends StatelessWidget {
  const _DayValue({required this.value, required this.unit});

  final int value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          formatInteger(value),
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        Text(
          unit,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _EmptyHistory extends StatelessWidget {
  const _EmptyHistory({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SectionCard(
      child: SizedBox(
        height: 280,
        child: Center(
          child: controller.isActivityHistoryLoading
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.query_stats,
                      size: 48,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'История пока не загружена',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      controller.isConnected
                          ? 'Нажмите «Обновить», чтобы прочитать 15 дней с часов.'
                          : 'Подключите часы и нажмите «Обновить».',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _SavedHistoryNotice extends StatelessWidget {
  const _SavedHistoryNotice();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Padding(
          padding: EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(Icons.history, size: 20),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Показана сохранённая история. Подключите часы, чтобы обновить её.',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
