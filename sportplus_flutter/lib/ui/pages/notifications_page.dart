import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/models/notification_settings.dart';
import '../../core/notifications/android_notification_bridge.dart';
import '../../core/protocol/push_messages.dart';
import '../widgets/section_card.dart';

const _notificationApps = <({int id, String name})>[
  (id: PushAppId.qq, name: 'QQ'),
  (id: PushAppId.weChat, name: 'WeChat'),
  (id: PushAppId.twitter, name: 'X / Twitter'),
  (id: PushAppId.facebook, name: 'Facebook / Messenger'),
  (id: PushAppId.whatsapp, name: 'WhatsApp'),
  (id: PushAppId.skype, name: 'Skype'),
  (id: PushAppId.email, name: 'Почта'),
  (id: PushAppId.tikTok, name: 'TikTok'),
  (id: PushAppId.instagram, name: 'Instagram'),
  (id: PushAppId.line, name: 'LINE'),
  (id: PushAppId.kakaoTalk, name: 'KakaoTalk'),
  (id: PushAppId.telegram, name: 'Telegram'),
  (id: PushAppId.viber, name: 'Viber'),
  (id: PushAppId.linkedIn, name: 'LinkedIn'),
];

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
    final hasOtherAppsSource = controller.hasNotificationSource;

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
                      value: _allAppsSelected(settings, 2, 15),
                      enabled: detailsEnabled,
                      onChanged: (value) => _setMessengers(value),
                    ),
                    const Divider(),
                    _ToggleTile(
                      icon: Icons.apps_outlined,
                      title: 'Прочие приложения',
                      subtitle: _otherAppsSubtitle(settings),
                      value: settings.isAppEnabled(PushAppId.other),
                      enabled: detailsEnabled,
                      onChanged: (value) =>
                          controller.setOtherAppsEnabled(value),
                    ),
                    if (hasOtherAppsSource) ...[
                      const Divider(),
                      _OtherAppsSection(
                        controller: controller,
                        enabled: detailsEnabled,
                      ),
                    ],
                    const Divider(),
                    ExpansionTile(
                      leading: const Icon(Icons.tune_outlined),
                      title: const Text('Выбор приложений'),
                      subtitle: Text(
                        'Выбрано: ${_notificationApps.where((app) => settings.isAppEnabled(app.id)).length} '
                        'из ${_notificationApps.length}. Telegram и прочие приложения '
                        'передаются через канал WeChat.',
                      ),
                      children: [
                        for (final app in _notificationApps)
                          SwitchListTile(
                            value: settings.isAppEnabled(app.id),
                            onChanged: detailsEnabled
                                ? (value) => controller
                                      .setNotificationAppEnabled(app.id, value)
                                : null,
                            title: Text(app.name),
                            contentPadding: const EdgeInsets.only(
                              left: 24,
                              right: 16,
                            ),
                          ),
                      ],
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

  bool _allAppsSelected(NotificationSettings settings, int first, int last) {
    for (var appId = first; appId <= last; appId++) {
      if (!settings.isAppEnabled(appId)) return false;
    }
    return true;
  }

  String _otherAppsSubtitle(NotificationSettings settings) {
    if (!settings.isAppEnabled(PushAppId.other)) {
      return 'MAX и приложения без своей категории; канал WeChat';
    }
    final packages = settings.enabledOtherPackages;
    if (packages == null) {
      return 'Все приложения без своей категории; канал WeChat';
    }
    if (packages.isEmpty) {
      return 'Ни одно приложение не выбрано — уведомления не передаются';
    }
    return 'Выбрано приложений: ${packages.length}; канал WeChat';
  }

  Future<void> _setMessengers(bool enabled) {
    final settings = controller.notificationSettings;
    final selected = <int>{
      for (var appId = 2; appId <= 16; appId++)
        if (settings.isAppEnabled(appId)) appId,
    };
    for (var appId = 2; appId <= 15; appId++) {
      enabled ? selected.add(appId) : selected.remove(appId);
    }
    return _apply(
      settings.copyWith(messengers: enabled, enabledAppIds: selected),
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
          'режиму push, полученному при подключении. Telegram и прочие '
          'приложения передаются через WeChat.',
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
              label: 'Telegram',
              appId: PushAppId.telegram,
              tooltip: 'Совместимость: Telegram appId 13 → WeChat appId 3',
              enabled: connected,
              onPressed: controller.sendTestNotification,
            ),
            _DiagnosticButton(
              label: 'Прочие (MAX)',
              appId: PushAppId.other,
              tooltip: 'Совместимость: прочие appId 16 → WeChat appId 3',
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
    this.tooltip,
    required this.enabled,
    required this.onPressed,
  });

  final String label;
  final int appId;
  final String? tooltip;
  final bool enabled;
  final Future<bool> Function(int appId) onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip ?? 'appId $appId',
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

/// Раскрываемый выбор приложений без собственной категории (appId 16).
///
/// Список запрашивается у Android-моста при первом раскрытии: в нём только
/// приложения с launcher-активностью. Ранее выбранные пакеты, которых там
/// нет, показываются отдельными строками, чтобы ограничение не терялось.
class _OtherAppsSection extends StatefulWidget {
  const _OtherAppsSection({required this.controller, required this.enabled});

  final AppController controller;
  final bool enabled;

  @override
  State<_OtherAppsSection> createState() => _OtherAppsSectionState();
}

class _OtherAppsSectionState extends State<_OtherAppsSection> {
  final TextEditingController _search = TextEditingController();
  List<NotificationAppInfo>? _apps;
  Object? _error;
  bool _loading = false;
  bool _expanded = false;
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  NotificationSettings get _settings => widget.controller.notificationSettings;

  Set<String>? get _selection => _settings.enabledOtherPackages;

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final apps = await widget.controller.listNotificationApps();
      if (!mounted) return;
      final other = apps.where((app) => app.appId == PushAppId.other).toList()
        ..sort(
          (a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()),
        );
      setState(() {
        _apps = other;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  void _retry() {
    setState(() {
      _apps = null;
      _error = null;
    });
    unawaited(_load());
  }

  bool _isSelected(String packageName) =>
      _selection?.contains(packageName) ?? true;

  /// Пакеты, выбранные ранее, но отсутствующие среди запускаемых приложений.
  List<String> get _extraPackages {
    final selection = _selection;
    final apps = _apps;
    if (selection == null || apps == null) return const <String>[];
    final known = <String>{for (final app in apps) app.packageName};
    return selection.where((package) => !known.contains(package)).toList()
      ..sort();
  }

  List<NotificationAppInfo> get _visibleApps {
    final apps = _apps ?? const <NotificationAppInfo>[];
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return apps;
    return apps
        .where(
          (app) =>
              app.label.toLowerCase().contains(query) ||
              app.packageName.toLowerCase().contains(query),
        )
        .toList();
  }

  List<String> get _visibleExtras {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return _extraPackages;
    return _extraPackages
        .where((package) => package.toLowerCase().contains(query))
        .toList();
  }

  Set<String> get _availablePackages => <String>{
    for (final app in _apps ?? const <NotificationAppInfo>[])
      if (app.appId == PushAppId.other) app.packageName,
    ...?_selection,
  };

  Future<void> _togglePackage(String packageName, bool enabled) async {
    await widget.controller.setOtherPackageEnabled(
      packageName,
      enabled,
      availablePackages: _availablePackages,
    );
  }

  String get _summary {
    final selection = _selection;
    if (selection == null) return 'Все прочие приложения';
    if (selection.isEmpty) return 'Ничего не выбрано';
    if (_apps == null) return 'Выбрано: ${selection.length}';
    return 'Выбрано: ${selection.length} из $_totalCount';
  }

  int get _totalCount => (_apps?.length ?? 0) + _extraPackages.length;

  @override
  Widget build(BuildContext context) {
    return ExpansionTile(
      key: const ValueKey('other-apps-expansion'),
      leading: const Icon(Icons.playlist_add_check_outlined),
      title: const Text('Список прочих приложений'),
      subtitle: Text(_summary),
      onExpansionChanged: (expanded) {
        setState(() => _expanded = expanded);
        if (expanded && _apps == null && !_loading) unawaited(_load());
      },
      children: [
        if (_expanded)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 16, 12),
            child: _buildBody(context),
          ),
      ],
    );
  }

  Widget _buildBody(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Row(
          children: [
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 12),
            Expanded(child: Text('Загрузка приложений…')),
          ],
        ),
      );
    }

    final error = _error;
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Не удалось загрузить список приложений: $error',
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _retry,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Повторить'),
            ),
          ],
        ),
      );
    }

    final apps = _visibleApps;
    final extras = _visibleExtras;
    final selection = _selection;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (selection == null)
          Text(
            'Выбраны все прочие приложения. Отключите ненужные, чтобы '
            'ограничить список.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          )
        else if (selection.isEmpty)
          Text(
            'Ни одно прочее приложение не выбрано — уведомления не '
            'передаются.',
            style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
          )
        else
          Text(
            'Выбрано: ${selection.length} из $_totalCount.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            TextButton.icon(
              onPressed: widget.enabled
                  ? () => widget.controller.setOtherPackagesSelection(null)
                  : null,
              icon: const Icon(Icons.done_all, size: 18),
              label: const Text('Все'),
            ),
            TextButton.icon(
              onPressed: widget.enabled
                  ? () => widget.controller.setOtherPackagesSelection(
                      const <String>{},
                    )
                  : null,
              icon: const Icon(Icons.remove_done, size: 18),
              label: const Text('Ничего'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        TextField(
          controller: _search,
          enabled: widget.enabled,
          decoration: InputDecoration(
            isDense: true,
            hintText: 'Поиск по названию или пакету',
            prefixIcon: const Icon(Icons.search, size: 18),
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Очистить поиск',
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () {
                      _search.clear();
                      setState(() => _query = '');
                    },
                  ),
            border: const OutlineInputBorder(),
          ),
          onChanged: (value) => setState(() => _query = value),
        ),
        if (apps.isEmpty && extras.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              _query.trim().isEmpty
                  ? 'Приложения не найдены.'
                  : 'Ничего не найдено по запросу «${_query.trim()}».',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          )
        else ...[
          const SizedBox(height: 4),
          for (final app in apps)
            SwitchListTile(
              value: _isSelected(app.packageName),
              onChanged: widget.enabled
                  ? (value) => _togglePackage(app.packageName, value)
                  : null,
              title: Text(app.label.isEmpty ? app.packageName : app.label),
              subtitle: app.label.isEmpty ? null : Text(app.packageName),
              contentPadding: const EdgeInsets.only(left: 8, right: 8),
              dense: true,
            ),
          for (final package in extras)
            SwitchListTile(
              value: true,
              onChanged: widget.enabled
                  ? (value) => _togglePackage(package, value)
                  : null,
              title: Text(package),
              subtitle: const Text(
                'Пакет не найден среди запускаемых приложений',
              ),
              contentPadding: const EdgeInsets.only(left: 8, right: 8),
              dense: true,
            ),
        ],
      ],
    );
  }
}
