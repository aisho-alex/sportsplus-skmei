import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/models/notification_settings.dart';
import '../../core/protocol/push_messages.dart';
import '../widgets/section_card.dart';

class NotificationsPage extends StatelessWidget {
  const NotificationsPage({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final settings = controller.notificationSettings;
    final connected = controller.isConnected;
    final detailsEnabled = connected && settings.enabled;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHeader(
                title: 'Уведомления',
                subtitle: 'Какие события часы показывают и вибрируют',
              ),
              const SizedBox(height: 20),
              if (!connected)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest.withValues(
                        alpha: 0.55,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.bluetooth_disabled,
                          size: 18,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Подключите часы, чтобы менять настройки. '
                            'Сейчас переключатели недоступны.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              SectionCard(
                child: _NotificationAccessContent(controller: controller),
              ),
              const SizedBox(height: 16),
              SectionCard(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    SwitchListTile(
                      value: settings.enabled,
                      onChanged: connected
                          ? (value) => _apply(settings.copyWith(enabled: value))
                          : null,
                      secondary: Icon(
                        Icons.notifications_active_outlined,
                        color: settings.enabled
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                      ),
                      title: const Text('Уведомления на часах'),
                      subtitle: const Text('Показывать входящие события'),
                    ),
                    const Divider(),
                    _ToggleTile(
                      icon: Icons.call_outlined,
                      title: 'Входящие звонки',
                      subtitle:
                          'Требуются разрешения «Телефон» и «Контакты»: '
                          'имя контакта берётся из контактов',
                      value: settings.incomingCalls,
                      enabled:
                          detailsEnabled && controller.hasNotificationSource,
                      onChanged: (value) =>
                          controller.setIncomingCallsEnabled(value),
                    ),
                    const Divider(),
                    _ToggleTile(
                      icon: Icons.sms_outlined,
                      title: 'SMS',
                      subtitle:
                          'Требуются разрешения «SMS» и «Контакты»: '
                          'имя контакта берётся из контактов',
                      value: settings.sms,
                      enabled:
                          detailsEnabled && controller.hasNotificationSource,
                      onChanged: (value) => controller.setSmsEnabled(value),
                    ),
                    const Divider(),
                    _ToggleTile(
                      icon: Icons.chat_bubble_outline,
                      title: 'Мессенджеры',
                      subtitle: 'Уведомления из чатов',
                      value: settings.messengers,
                      enabled: detailsEnabled,
                      onChanged: (value) =>
                          _apply(settings.copyWith(messengers: value)),
                    ),
                    const Divider(),
                    _ToggleTile(
                      icon: Icons.apps_outlined,
                      title: 'Прочие приложения',
                      subtitle: 'MAX и приложения без своей категории на часах',
                      value: settings.otherApps,
                      enabled: detailsEnabled,
                      onChanged: (value) =>
                          _apply(settings.copyWith(otherApps: value)),
                    ),
                    const Divider(),
                    _ToggleTile(
                      icon: Icons.vibration,
                      title: 'Вибрация',
                      subtitle: 'Вибрировать при уведомлении',
                      value: settings.vibration,
                      enabled: detailsEnabled,
                      onChanged: (value) =>
                          _apply(settings.copyWith(vibration: value)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SectionCard(
                title: 'Диагностика',
                subtitle:
                    'Прямая отправка тестового уведомления с выбранным appId',
                child: _DiagnosticsContent(controller: controller),
              ),
              if (controller.isMockTransport) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest.withValues(
                      alpha: 0.55,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.science_outlined,
                        size: 18,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Демо-режим: настройки применяются к mock-устройству '
                          'и не передаются на реальные часы.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _apply(NotificationSettings settings) async {
    await controller.updateNotificationSettings(settings);
  }
}

/// Карточка доступа к системным уведомлениям Android.
///
/// Показывает статус Notification access и назначение foreground-сервиса,
/// который сохраняет доставку уведомлений после сворачивания приложения.
class _NotificationAccessContent extends StatelessWidget {
  const _NotificationAccessContent({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (!controller.hasNotificationSource) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.phone_android, size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Системные уведомления: источник доступен только на Android. '
              'На этой платформе уведомления на часы не передаются.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      );
    }

    final granted = controller.notificationAccessGranted;
    final statusText = switch (granted) {
      null => 'Проверяем доступ к уведомлениям…',
      true => 'Доступ к уведомлениям выдан',
      false => 'Доступ к уведомлениям не выдан',
    };
    final statusColor = switch (granted) {
      null => scheme.onSurfaceVariant,
      true => scheme.primary,
      false => scheme.error,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              granted == true
                  ? Icons.notifications_active_outlined
                  : Icons.notifications_off_outlined,
              size: 18,
              color: statusColor,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                statusText,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: statusColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Проверить снова',
              icon: const Icon(Icons.refresh, size: 18),
              onPressed: controller.refreshNotificationAccess,
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'При подключённых часах работает foreground-служба, поэтому '
          'уведомления продолжают приходить после сворачивания. При '
          'принудительной остановке приложения передача прекращается.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        if (granted != true) ...[
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            icon: const Icon(Icons.settings_outlined, size: 18),
            label: const Text('Открыть настройки доступа'),
            onPressed: () async {
              await controller.openNotificationAccessSettings();
              await controller.refreshNotificationAccess();
            },
          ),
        ],
      ],
    );
  }
}

/// Диагностические кнопки: отправляют уведомление с заданным appId напрямую
/// в транспорт, минуя NotificationListener и фильтры категорий.
class _DiagnosticsContent extends StatelessWidget {
  const _DiagnosticsContent({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final connected = controller.isConnected;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Отправка в обход NotificationListener и фильтров категорий — '
          'проверьте в журнале, на какой appId часы реагируют. Кадр 0x4D '
          '(appId — во втором байте) уходит всегда, текстовые кадры — по '
          'режиму push, полученному при подключении.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _DiagnosticButton(
              label: 'WeChat',
              appId: PushAppId.weChat,
              enabled: connected,
              onPressed: controller.sendTestNotification,
            ),
            _DiagnosticButton(
              label: 'SMS',
              appId: PushAppId.sms,
              enabled: connected,
              onPressed: controller.sendTestNotification,
            ),
            _DiagnosticButton(
              label: 'Звонок',
              appId: PushAppId.incomingCall,
              enabled: connected,
              onPressed: controller.sendTestNotification,
            ),
          ],
        ),
        if (!connected) ...[
          const SizedBox(height: 8),
          Text(
            'Доступно при подключённых часах.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

class _DiagnosticButton extends StatelessWidget {
  const _DiagnosticButton({
    required this.label,
    required this.appId,
    required this.enabled,
    required this.onPressed,
  });

  final String label;
  final int appId;
  final bool enabled;
  final Future<bool> Function(int appId) onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'appId $appId',
      child: OutlinedButton(
        onPressed: enabled ? () => onPressed(appId) : null,
        child: Text(label),
      ),
    );
  }
}

class _ToggleTile extends StatelessWidget {
  const _ToggleTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SwitchListTile(
      value: value,
      onChanged: enabled ? onChanged : null,
      secondary: Icon(
        icon,
        color: enabled ? scheme.onSurfaceVariant : scheme.outline,
      ),
      title: Text(title),
      subtitle: Text(subtitle),
    );
  }
}
