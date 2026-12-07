import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import 'device_scan_sheet.dart';
import 'mock_badge.dart';

class ConnectionCard extends StatelessWidget {
  const ConnectionCard({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final connected = controller.isConnected;
    final connecting = controller.isConnecting;
    final scanning = controller.isScanning;
    final device = controller.connectedDevice;
    final lastDevice = controller.lastDevice;

    final status = switch (controller.linkState) {
      WatchLinkState.connected => 'Подключено',
      WatchLinkState.connecting => 'Подключение…',
      WatchLinkState.reconnecting => 'Переподключение…',
      WatchLinkState.scanning => 'Идёт поиск часов',
      WatchLinkState.disconnected => 'Часы не подключены',
    };

    final subtitle = switch (controller.linkState) {
      WatchLinkState.connected => device?.name ?? 'Устройство',
      WatchLinkState.connecting =>
        device == null
            ? 'Устанавливаем соединение'
            : 'Подключаем «${device.name}»',
      WatchLinkState.reconnecting =>
        lastDevice == null
            ? 'Восстанавливаем соединение'
            : 'Восстанавливаем связь с «${lastDevice.name}»',
      WatchLinkState.scanning => 'Ищем BLE-устройства рядом',
      WatchLinkState.disconnected =>
        lastDevice == null
            ? 'Найдите часы и подключитесь для обмена'
            : 'Последние часы: «${lastDevice.name}»',
    };

    final gradientColors = connected
        ? [
            scheme.primaryContainer.withValues(alpha: 0.75),
            scheme.surfaceContainerLow,
          ]
        : [scheme.surfaceContainerHighest, scheme.surfaceContainerLow];

    return AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: gradientColors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: connected
              ? scheme.primary.withValues(alpha: 0.35)
              : scheme.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: connected
                      ? scheme.primary
                      : scheme.surfaceContainerHighest,
                ),
                child: Icon(
                  connected
                      ? Icons.bluetooth_connected
                      : (scanning
                            ? Icons.bluetooth_searching
                            : Icons.bluetooth_disabled),
                  color: connected ? scheme.onPrimary : scheme.onSurfaceVariant,
                  size: 28,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            status,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (controller.isMockTransport) ...[
                          const SizedBox(width: 10),
                          MockBadge(label: connected ? 'MOCK' : 'ДЕМО'),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (connected && device?.rssi != null) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Icon(
                            Icons.signal_cellular_alt,
                            size: 16,
                            color: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '${device!.rssi} дБм'
                            '${controller.isMockTransport ? ' · демо-канал' : ''}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (scanning || connecting) ...[
            const SizedBox(height: 18),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: const LinearProgressIndicator(minHeight: 4),
            ),
          ],
          if (controller.batteryOptimizationRequired) ...[
            const SizedBox(height: 16),
            Text(
              'Android может приостанавливать связь в фоне. Разрешите '
              'приложению работать без ограничения батареи.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: controller.requestIgnoreBatteryOptimizations,
              icon: const Icon(Icons.battery_saver_outlined),
              label: const Text('Разрешить работу в фоне'),
            ),
          ],
          if (connected && controller.companionDeviceSupported) ...[
            const SizedBox(height: 16),
            if (controller.companionDeviceAssociated)
              Text(
                'Системное сопровождение часов включено',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              )
            else ...[
              Text(
                'Разрешите Android пробуждать связь, когда часы рядом. '
                'Обычное подключение работает и без этого разрешения.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: controller.associateCompanionDevice,
                icon: const Icon(Icons.devices_other),
                label: const Text('Улучшить фоновую связь'),
              ),
            ],
          ],
          const SizedBox(height: 18),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              if (connected)
                FilledButton.tonalIcon(
                  onPressed: controller.disconnect,
                  icon: const Icon(Icons.link_off),
                  label: const Text('Отключить'),
                )
              else if (connecting)
                OutlinedButton.icon(
                  onPressed: controller.disconnect,
                  icon: const Icon(Icons.close),
                  label: const Text('Отменить'),
                )
              else if (lastDevice != null && !scanning) ...[
                FilledButton.icon(
                  onPressed: () => controller.connect(lastDevice),
                  icon: const Icon(Icons.bluetooth),
                  label: const Text('Подключить снова'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _openDevicePicker(context),
                  icon: const Icon(Icons.bluetooth_searching),
                  label: const Text('Найти часы'),
                ),
              ] else
                FilledButton.icon(
                  onPressed: () => _openDevicePicker(context),
                  icon: const Icon(Icons.bluetooth_searching),
                  label: Text(scanning ? 'Идёт поиск…' : 'Найти часы'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  void _openDevicePicker(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => DeviceScanSheet(controller: controller),
    );
  }
}
