/// Чистый Dart codec протокола Sports+ (com.forler.j_style 1.93.240823)
/// для BLE-часов Skmei: 16-байтные кадры, checksum, исходящие команды
/// и инкрементальный разбор входящих.
///
/// GATT: service 0xFFF0, write 0xFFF6, notify 0xFFF7, CCCD 0x2902
/// (см. `reverse/ANALYSIS_INDEX.md`, §4).
library;

export 'assemblers.dart';
export 'commands.dart';
export 'frame.dart';
export 'packets.dart';
export 'parser.dart';
export 'push_messages.dart';
