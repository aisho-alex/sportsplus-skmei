import 'dart:async';

import 'package:flutter/services.dart';

import '../models/push_notification.dart';
import '../models/watch_device.dart';

abstract interface class WatchConnectionBackend {
  Stream<Map<String, Object?>> get events;

  Future<Map<String, Object?>> getState();
  Future<void> startScan();
  Future<void> stopScan();
  Future<void> connect(WatchDevice device);
  Future<void> disconnect();
  Future<void> writeFrame(List<int> frame);
  Future<void> sendNotification(PushNotification notification);
  Future<void> dispose();
}

class AndroidWatchConnectionBackend implements WatchConnectionBackend {
  AndroidWatchConnectionBackend({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  }) : _method = methodChannel ?? const MethodChannel(kChannelName),
       _eventChannel = eventChannel ?? const EventChannel(kEventsChannelName);

  static const String kChannelName = 'com.sportplus.sportplus/watch_connection';
  static const String kEventsChannelName =
      'com.sportplus.sportplus/watch_connection_events';

  final MethodChannel _method;
  final EventChannel _eventChannel;
  Stream<Map<String, Object?>>? _events;

  @override
  Stream<Map<String, Object?>> get events => _events ??= _eventChannel
      .receiveBroadcastStream()
      .map((event) => Map<String, Object?>.from(event as Map));

  @override
  Future<Map<String, Object?>> getState() async {
    final state = await _method.invokeMethod<Map<Object?, Object?>>('getState');
    return state == null
        ? const <String, Object?>{
            'type': 'connectionState',
            'state': 'disconnected',
          }
        : Map<String, Object?>.from(state);
  }

  @override
  Future<void> startScan() => _method.invokeMethod<void>('startScan');

  @override
  Future<void> stopScan() => _method.invokeMethod<void>('stopScan');

  @override
  Future<void> connect(WatchDevice device) => _method.invokeMethod<void>(
    'connect',
    <String, Object?>{'deviceId': device.id, 'deviceName': device.name},
  );

  @override
  Future<void> disconnect() => _method.invokeMethod<void>('disconnect');

  @override
  Future<void> writeFrame(List<int> frame) => _method.invokeMethod<void>(
    'writeFrame',
    <String, Object?>{'frame': Uint8List.fromList(frame)},
  );

  @override
  Future<void> sendNotification(PushNotification notification) =>
      _method.invokeMethod<void>('sendNotification', <String, Object?>{
        'appId': notification.appId,
        'title': notification.title,
        'body': notification.body,
      });

  @override
  Future<void> dispose() async {}
}
