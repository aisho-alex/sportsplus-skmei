import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/formatting.dart';
import '../../core/models/watch_alarm.dart';
import '../widgets/alarm_editor_dialog.dart';
import '../widgets/section_card.dart';

class AlarmsPage extends StatelessWidget {
  const AlarmsPage({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final alarms = controller.alarms;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1080),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Будильники',
                subtitle: 'Расписание будильников на часах',
                trailing: FilledButton.icon(
                  onPressed: controller.isConnected
                      ? () => _addAlarm(context)
                      : null,
                  icon: const Icon(Icons.add_alarm),
                  label: const Text('Добавить'),
                ),
              ),
              const SizedBox(height: 20),
              if (!controller.isConnected)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: _HintBanner(
                    icon: Icons.bluetooth_disabled,
                    text:
                        'Подключите часы, чтобы добавлять и менять '
                        'будильники. Сейчас команды недоступны.',
                  ),
                ),
              if (alarms.isEmpty)
                SectionCard(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Column(
                      children: [
                        Icon(
                          Icons.alarm_off,
                          size: 40,
                          color: theme.colorScheme.outline,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Будильников пока нет',
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Добавьте будильник — он появится в списке и '
                          'будет отправлен на часы.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                SectionCard(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      for (var index = 0; index < alarms.length; index++) ...[
                        if (index > 0) const Divider(),
                        _AlarmRow(
                          alarm: alarms[index],
                          enabled: controller.isConnected,
                          onToggle: (value) =>
                              _toggle(context, alarms[index], value),
                          onEdit: () => _editAlarm(context, alarms[index]),
                          onDisable: () => _disable(context, alarms[index]),
                        ),
                      ],
                    ],
                  ),
                ),
              if (controller.isMockTransport) ...[
                const SizedBox(height: 16),
                _HintBanner(
                  icon: Icons.science_outlined,
                  text:
                      'Демо-режим: команды будильников принимает '
                      'mock-транспорт, реальные часы не изменяются.',
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _addAlarm(BuildContext context) async {
    final alarm = await showDialog<WatchAlarm>(
      context: context,
      builder: (_) => const AlarmEditorDialog(),
    );
    if (alarm == null || !context.mounted) return;
    final sent = await controller.saveAlarm(alarm);
    if (!context.mounted || !sent) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Будильник ${formatHourMinute(alarm.hour, alarm.minute)} добавлен',
        ),
      ),
    );
  }

  Future<void> _editAlarm(BuildContext context, WatchAlarm alarm) async {
    final updated = await showDialog<WatchAlarm>(
      context: context,
      builder: (_) => AlarmEditorDialog(alarm: alarm),
    );
    if (updated == null || !context.mounted) return;
    final sent = await controller.saveAlarm(updated);
    if (!context.mounted || !sent) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Будильник ${formatHourMinute(updated.hour, updated.minute)} '
          'обновлён',
        ),
      ),
    );
  }

  Future<void> _toggle(
    BuildContext context,
    WatchAlarm alarm,
    bool enabled,
  ) async {
    await controller.setAlarmEnabled(alarm, enabled);
  }

  Future<void> _disable(BuildContext context, WatchAlarm alarm) async {
    final sent = await controller.disableAlarm(alarm);
    if (!context.mounted || !sent) return;
    // Протокол не удаляет слоты — честно называем действие отключением.
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Будильник отключён — время и дни сохранены'),
      ),
    );
  }
}

class _AlarmRow extends StatelessWidget {
  const _AlarmRow({
    required this.alarm,
    required this.enabled,
    required this.onToggle,
    required this.onEdit,
    required this.onDisable,
  });

  final WatchAlarm alarm;
  final bool enabled;
  final ValueChanged<bool> onToggle;
  final VoidCallback onEdit;
  final VoidCallback onDisable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final timeColor = alarm.enabled ? scheme.onSurface : scheme.outline;
    return InkWell(
      onTap: enabled ? onEdit : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            SizedBox(
              width: 72,
              child: Text(
                formatHourMinute(alarm.hour, alarm.minute),
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: timeColor,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    alarm.isOneTime
                        ? 'Один раз: ${_formatOneTimeDate(alarm.oneTimeAt!)}'
                        : formatWeekdays(alarm.weekdays),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: alarm.enabled
                          ? scheme.onSurface
                          : scheme.onSurfaceVariant,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    alarm.enabled ? 'Включён' : 'Выключен',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Switch(value: alarm.enabled, onChanged: enabled ? onToggle : null),
            IconButton(
              tooltip: 'Изменить',
              onPressed: enabled ? onEdit : null,
              icon: const Icon(Icons.edit_outlined),
            ),
            IconButton(
              tooltip: 'Отключить',
              onPressed: enabled && alarm.enabled ? onDisable : null,
              icon: const Icon(Icons.alarm_off_outlined),
            ),
          ],
        ),
      ),
    );
  }
}

String _formatOneTimeDate(DateTime value) =>
    '${twoDigits(value.day)}.${twoDigits(value.month)}.${value.year}';

class _HintBanner extends StatelessWidget {
  const _HintBanner({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}
