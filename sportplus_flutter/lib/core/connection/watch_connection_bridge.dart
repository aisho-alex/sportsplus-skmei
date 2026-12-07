import 'package:flutter/services.dart';

import '../models/watch_device.dart';

abstract interface class WatchConnectionBridge {
  Future<bool> isIgnoringBatteryOptimizations();
  Future<void> requestIgnoreBatteryOptimizations();
  Future<bool> isCompanionDeviceSupported();
  Future<bool> isCompanionDeviceAssociated();
  Future<bool> associateCompanionDevice(WatchDevice device);
}

class AndroidWatchConnectionBridge implements WatchConnectionBridge {
  AndroidWatchConnectionBridge({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(kChannelName);

  static const String kChannelName = 'com.sportplus.sportplus/watch_connection';

  final MethodChannel _channel;

  @override
  Future<bool> isIgnoringBatteryOptimizations() async =>
      await _channel.invokeMethod<bool>('isIgnoringBatteryOptimizations') ??
      true;

  @override
  Future<void> requestIgnoreBatteryOptimizations() =>
      _channel.invokeMethod<void>('requestIgnoreBatteryOptimizations');

  @override
  Future<bool> isCompanionDeviceSupported() async =>
      await _channel.invokeMethod<bool>('isCompanionDeviceSupported') ?? false;

  @override
  Future<bool> isCompanionDeviceAssociated() async =>
      await _channel.invokeMethod<bool>('isCompanionDeviceAssociated') ?? false;

  @override
  Future<bool> associateCompanionDevice(WatchDevice device) async =>
      await _channel.invokeMethod<bool>(
        'associateCompanionDevice',
        <String, Object?>{'deviceId': device.id, 'deviceName': device.name},
      ) ??
      false;
}
