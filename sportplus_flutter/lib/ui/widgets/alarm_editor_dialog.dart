import 'package:flutter/material.dart';

import '../../core/formatting.dart';
import '../../core/models/watch_alarm.dart';

class AlarmEditorDialog extends StatefulWidget {
  const AlarmEditorDialog({super.key, this.alarm});

  /// Редактируемый будильник; `null` — создание нового. При редактировании
  /// время, дни, id и состояние включения предзаполняются из него.
  final WatchAlarm? alarm;

  @override
  State<AlarmEditorDialog> createState() => _AlarmEditorDialogState();
}

class _AlarmEditorDialogState extends State<AlarmEditorDialog> {
  late TimeOfDay _time;
  late final Set<int> _weekdays;
  late bool _enabled;
  late bool _oneTime;
  late DateTime _date;
  String? _weekdaysError;
  String? _dateError;

  @override
  void initState() {
    super.initState();
    final alarm = widget.alarm;
    _time = alarm == null
        ? TimeOfDay.now()
        : TimeOfDay(hour: alarm.hour, minute: alarm.minute);
    _weekdays = alarm == null
        ? {1, 2, 3, 4, 5, 6, 7}
        : Set<int>.of(alarm.weekdays);
    _enabled = alarm?.enabled ?? true;
    _oneTime = alarm?.isOneTime ?? false;
    final now = DateTime.now();
    final alarmDate = alarm?.oneTimeAt;
    _date = DateTime(
      alarmDate?.year ?? now.year,
      alarmDate?.month ?? now.month,
      alarmDate?.day ?? now.day,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(
        widget.alarm == null ? 'Новый будильник' : 'Редактирование будильника',
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _pickTime,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.5,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(Icons.schedule, color: theme.colorScheme.primary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _time.format(context),
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    Text(
                      'Изменить',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(
                  value: true,
                  icon: Icon(Icons.alarm),
                  label: Text('Один раз'),
                ),
                ButtonSegment(
                  value: false,
                  icon: Icon(Icons.repeat),
                  label: Text('Повторять'),
                ),
              ],
              selected: {_oneTime},
              onSelectionChanged: (selection) {
                setState(() {
                  _oneTime = selection.single;
                  _weekdaysError = null;
                  _dateError = null;
                });
              },
            ),
            const SizedBox(height: 16),
            if (_oneTime) ...[
              OutlinedButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text(
                  'Дата: ${twoDigits(_date.day)}.${twoDigits(_date.month)}.'
                  '${_date.year}',
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Сработает в выбранную дату. Телефон отключит его после '
                'срабатывания, а при разрыве связи — при следующем подключении.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (_dateError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _dateError!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ],
            ] else ...[
              Text(
                'Дни недели',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (var day = 1; day <= 7; day++)
                    FilterChip(
                      label: Text(weekdayShortNames[day - 1]),
                      selected: _weekdays.contains(day),
                      onSelected: (selected) {
                        setState(() {
                          if (selected) {
                            _weekdays.add(day);
                          } else {
                            _weekdays.remove(day);
                          }
                          _weekdaysError = null;
                        });
                      },
                    ),
                ],
              ),
              if (_weekdaysError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _weekdaysError!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Text(
                'Выбранные дни: ${formatWeekdays(_weekdays)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Будильник включён'),
              value: _enabled,
              onChanged: (value) => setState(() => _enabled = value),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton(onPressed: _save, child: const Text('Сохранить')),
      ],
    );
  }

  Future<void> _pickTime() async {
    final selected = await showTimePicker(
      context: context,
      initialTime: _time,
      helpText: 'Время будильника',
      cancelText: 'Отмена',
      confirmText: 'Готово',
    );
    if (selected != null && mounted) {
      setState(() {
        _time = selected;
        _dateError = null;
      });
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final selected = await showDatePicker(
      context: context,
      initialDate: _date.isBefore(today) ? today : _date,
      firstDate: today,
      lastDate: today.add(const Duration(days: 3650)),
      helpText: 'Дата будильника',
      cancelText: 'Отмена',
      confirmText: 'Готово',
    );
    if (selected != null && mounted) {
      setState(() {
        _date = selected;
        _dateError = null;
      });
    }
  }

  void _save() {
    // Дни обязательны только для включённого повторяющегося будильника:
    // отключённый слот может не иметь дней (прошивка хранит пустую маску).
    if (_enabled && !_oneTime && _weekdays.isEmpty) {
      setState(() => _weekdaysError = 'Выберите хотя бы один день');
      return;
    }
    final oneTimeAt = _oneTime
        ? DateTime(_date.year, _date.month, _date.day, _time.hour, _time.minute)
        : null;
    if (_enabled && oneTimeAt != null && !oneTimeAt.isAfter(DateTime.now())) {
      setState(() => _dateError = 'Выберите время в будущем');
      return;
    }
    Navigator.of(context).pop(
      WatchAlarm(
        id:
            widget.alarm?.id ??
            'alarm-${DateTime.now().microsecondsSinceEpoch}',
        hour: _time.hour,
        minute: _time.minute,
        enabled: _enabled,
        weekdays: oneTimeAt == null
            ? Set<int>.of(_weekdays)
            : {oneTimeAt.weekday},
        oneTimeAt: oneTimeAt,
      ),
    );
  }
}
