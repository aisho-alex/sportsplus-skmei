import 'package:flutter/material.dart';

import '../core/app_controller.dart';
import 'app_scope.dart';
import 'pages/alarms_page.dart';
import 'pages/history_page.dart';
import 'pages/log_page.dart';
import 'pages/notifications_page.dart';
import 'pages/overview_page.dart';
import 'widgets/mock_badge.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  static const _tabs = [
    _Tab('Обзор', Icons.dashboard_outlined, Icons.dashboard),
    _Tab('История', Icons.query_stats_outlined, Icons.query_stats),
    _Tab('Будильники', Icons.alarm_outlined, Icons.alarm),
    _Tab('Уведомления', Icons.notifications_none, Icons.notifications),
    _Tab('Журнал', Icons.receipt_long_outlined, Icons.receipt_long),
  ];

  AppController? _controller;
  String? _shownError;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _controller?.refreshBatteryOptimization();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = AppScope.of(context);
    if (controller != _controller) {
      _controller?.removeListener(_handleControllerChanged);
      _controller = controller;
      controller.addListener(_handleControllerChanged);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.removeListener(_handleControllerChanged);
    super.dispose();
  }

  void _handleControllerChanged() {
    final error = _controller?.lastError;
    if (error == null) {
      _shownError = null;
      return;
    }
    if (error == _shownError) return;
    _shownError = error;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      if (messenger == null) return;
      final controller = _controller;
      final settingsAction = switch ((
        controller?.bluetoothSettingsRequired ?? false,
        controller?.notificationPermissionsSettingsRequired ?? false,
      )) {
        (true, _) => () {
          controller?.clearError();
          controller?.openBluetoothPermissionsSettings();
        },
        (_, true) => () {
          controller?.clearError();
          controller?.openNotificationPermissionsSettings();
        },
        _ => null,
      };
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(
          content: Text(error),
          action: settingsAction != null
              ? SnackBarAction(label: 'Настройки', onPressed: settingsAction)
              : SnackBarAction(
                  label: 'Закрыть',
                  onPressed: () => _controller?.clearError(),
                ),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final pages = [
      OverviewPage(
        controller: controller,
        onOpenAlarms: () => _select(2),
        onOpenLog: () => _select(4),
      ),
      HistoryPage(controller: controller),
      AlarmsPage(controller: controller),
      NotificationsPage(controller: controller),
      LogPage(controller: controller),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 840;
        final extended = constraints.maxWidth >= 1180;
        return Scaffold(
          appBar: _buildAppBar(context),
          body: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Theme.of(context).colorScheme.surface,
                  Theme.of(context).colorScheme.surfaceContainerLowest,
                ],
              ),
            ),
            child: SafeArea(
              top: false,
              child: wide
                  ? Row(
                      children: [
                        NavigationRail(
                          selectedIndex: _index,
                          onDestinationSelected: _select,
                          extended: extended,
                          minExtendedWidth: 210,
                          labelType: extended
                              ? null
                              : NavigationRailLabelType.all,
                          groupAlignment: -0.85,
                          destinations: [
                            for (final tab in _tabs)
                              NavigationRailDestination(
                                icon: Icon(tab.icon),
                                selectedIcon: Icon(tab.selectedIcon),
                                label: Text(tab.label),
                              ),
                          ],
                        ),
                        const VerticalDivider(width: 1),
                        Expanded(
                          child: IndexedStack(index: _index, children: pages),
                        ),
                      ],
                    )
                  : IndexedStack(index: _index, children: pages),
            ),
          ),
          bottomNavigationBar: wide
              ? null
              : NavigationBar(
                  selectedIndex: _index,
                  onDestinationSelected: _select,
                  destinations: [
                    for (final tab in _tabs)
                      NavigationDestination(
                        icon: Icon(tab.icon),
                        selectedIcon: Icon(tab.selectedIcon),
                        label: tab.label,
                      ),
                  ],
                ),
        );
      },
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final controller = AppScope.of(context);
    return AppBar(
      titleSpacing: 20,
      title: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: scheme.primary,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(Icons.watch, size: 22, color: scheme.onPrimary),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Sports+',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                  ),
                ),
                Text(
                  'замена приложения для часов Skmei',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        if (controller.isMockTransport) const MockBadge(),
        const SizedBox(width: 16),
      ],
    );
  }

  void _select(int index) {
    setState(() => _index = index);
  }
}

class _Tab {
  const _Tab(this.label, this.icon, this.selectedIcon);

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}
