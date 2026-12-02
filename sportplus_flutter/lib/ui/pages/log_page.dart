import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/models/ble_log_entry.dart';
import '../widgets/log_list.dart';
import '../widgets/section_card.dart';

enum _LogFilter { all, commands, watch, system }

class LogPage extends StatefulWidget {
  const LogPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<LogPage> createState() => _LogPageState();
}

class _LogPageState extends State<LogPage> {
  _LogFilter _filter = _LogFilter.all;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final entries = widget.controller.log.where((entry) {
      return switch (_filter) {
        _LogFilter.all => true,
        _LogFilter.commands => entry.direction == LogDirection.appToWatch,
        _LogFilter.watch => entry.direction == LogDirection.watchToApp,
        _LogFilter.system => entry.direction == LogDirection.system,
      };
    }).toList();

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1080),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'Журнал BLE',
                subtitle: 'Обмен командами и событиями в реальном времени',
                trailing: OutlinedButton.icon(
                  onPressed: widget.controller.log.isEmpty
                      ? null
                      : widget.controller.clearLog,
                  icon: const Icon(Icons.delete_sweep_outlined),
                  label: const Text('Очистить'),
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilterChip(
                    label: const Text('Все'),
                    selected: _filter == _LogFilter.all,
                    onSelected: (_) => _select(_LogFilter.all),
                  ),
                  FilterChip(
                    label: const Text('Команды'),
                    selected: _filter == _LogFilter.commands,
                    onSelected: (_) => _select(_LogFilter.commands),
                  ),
                  FilterChip(
                    label: const Text('Часы'),
                    selected: _filter == _LogFilter.watch,
                    onSelected: (_) => _select(_LogFilter.watch),
                  ),
                  FilterChip(
                    label: const Text('Система'),
                    selected: _filter == _LogFilter.system,
                    onSelected: (_) => _select(_LogFilter.system),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Записей: ${entries.length}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: LogList(
                        entries: entries,
                        emptyMessage: _filter == _LogFilter.all
                            ? 'Журнал пока пуст'
                            : 'В этой категории нет записей',
                        emptyHint:
                            'Запустите поиск и подключите часы — '
                            'здесь появится каждый шаг обмена.',
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(
                    Icons.science_outlined,
                    size: 16,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      widget.controller.isMockTransport
                          ? 'Записи создаёт mock-транспорт. Байты и UUID '
                                'появятся после подключения подтверждённого '
                                'протокола.'
                          : 'Журнал показывает команды и события, которыми '
                                'приложение обменивается с часами.',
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
      ),
    );
  }

  void _select(_LogFilter filter) {
    setState(() => _filter = filter);
  }
}
