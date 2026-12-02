import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/formatting.dart';
import '../../core/models/watch_alarm.dart';
import '../widgets/connection_card.dart';
import '../widgets/log_list.dart';
import '../widgets/metrics_grid.dart';
import '../widgets/section_card.dart';

class OverviewPage extends StatelessWidget {
  const OverviewPage({
    super.key,
    required this.controller,
    required this.onOpenAlarms,
    required this.onOpenLog,
  });

  final AppController controller;
  final VoidCallback onOpenAlarms;
  final VoidCallback onOpenLog;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final data = controller.data;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1080),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Обзор',
                subtitle: 'Активность и состояние часов Skmei',
                trailing: OutlinedButton.icon(
                  onPressed: controller.isConnected
                      ? controller.requestWatchStatus
                      : null,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Запросить данные'),
                ),
              ),
              const SizedBox(height: 20),
              ConnectionCard(controller: controller),
              const SizedBox(height: 24),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Text(
                      'Активность за сегодня',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    data == null
                        ? 'Нет данных'
                        : 'Обновлено в ${formatClock(data.recordedAt)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              MetricsGrid(data: data),
              const SizedBox(height: 20),
              LayoutBuilder(
                builder: (context, constraints) {
                  final timeCard = _TimeSyncCard(controller: controller);
                  final alarmsCard = _AlarmsSummaryCard(
                    controller: controller,
                    onOpen: onOpenAlarms,
                  );
                  if (constraints.maxWidth >= 800) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: timeCard),
                        const SizedBox(width: 16),
                        Expanded(child: alarmsCard),
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      timeCard,
                      const SizedBox(height: 16),
                      alarmsCard,
                    ],
                  );
                },
              ),
              const SizedBox(height: 16),
              SectionCard(
                title: 'Последние события',
                subtitle: controller.isMockTransport
                    ? 'Журнал BLE · mock-транспорт'
                    : 'Журнал BLE',
                trailing: TextButton(
                  onPressed: onOpenLog,
                  child: const Text('Весь журнал'),
                ),
                child: LogList(
                  entries: controller.log.take(4).toList(),
                  emptyMessage: 'Событий пока нет',
                  emptyHint: 'Запустите поиск часов, чтобы увидеть обмен.',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TimeSyncCard extends StatelessWidget {
  const _TimeSyncCard({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sync = controller.lastTimeSync;
    return SectionCard(
      title: 'Время',
      subtitle: 'Синхронизация часов с ПК',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.schedule, color: theme.colorScheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sync == null
                          ? 'Ещё не синхронизировано'
                          : formatDateTime(sync),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Текущее время ПК отправляется на часы',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: controller.isConnected ? () => _sync(context) : null,
              icon: const Icon(Icons.sync),
              label: const Text('Синхронизировать время'),
            ),
          ),
          if (!controller.isConnected) ...[
            const SizedBox(height: 8),
            Text(
              'Подключите часы, чтобы отправить время.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _sync(BuildContext context) async {
    final sent = await controller.syncTime();
    if (!context.mounted || !sent) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Команда синхронизации отправлена')),
    );
  }
}

class _AlarmsSummaryCard extends StatelessWidget {
  const _AlarmsSummaryCard({required this.controller, required this.onOpen});

  final AppController controller;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final alarms = controller.alarms;
    final active = <WatchAlarm>[
      for (final alarm in alarms)
        if (alarm.enabled) alarm,
    ];
    final next = active.isEmpty ? null : active.first;
    final activeLabel = next == null
        ? 'Нет активных будильников'
        : formatHourMinute(next.hour, next.minute);
    final detail = next == null
        ? 'Добавьте будильник на часах'
        : '${formatWeekdays(next.weekdays)} · '
              '${active.length == 1 ? '1 активный' : '${active.length} активных'}';

    return SectionCard(
      title: 'Будильники',
      subtitle: 'Расписание на часах',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.alarm, color: theme.colorScheme.tertiary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      activeLabel,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: onOpen,
              icon: const Icon(Icons.tune),
              label: const Text('Настроить будильники'),
            ),
          ),
        ],
      ),
    );
  }
}
