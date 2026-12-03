/// Чистый Dart codec протокола Sports+ для BLE-часов Skmei: 16-байтные
/// кадры, checksum, исходящие команды и инкрементальный разбор входящих.
/// GATT: service 0xFFF0, write 0xFFF6, notify 0xFFF7, CCCD 0x2902.
library;

export 'assemblers.dart';
export 'commands.dart';
export 'frame.dart';
export 'packets.dart';
export 'parser.dart';
export 'push_messages.dart';
