/// Базовый 16-байтный кадр протокола Sports+ (com.forler.j_style 1.93.240823).
///
/// Источники:
/// - сборка и checksum: `reverse/jadx-1.93.240823/sources/m1/e.java`
///   (метод `u()`, строки 235–241);
/// - проверка при приёме: `reverse/jadx-1.93.240823/sources/m1/d.java:118–145`.
library;

import 'dart:typed_data';

/// Все кадры протокола ровно 16 байт (`m1/d.java:118`).
const int kFrameLength = 16;

/// Индекс байта контрольной суммы.
const int kChecksumIndex = 15;

/// Контрольная сумма: сумма байт 0..14 по модулю 256 (`m1/e.java:235–241`).
///
/// В оригинале суммируется весь массив, но в момент вызова `bArr[15] == 0`,
/// поэтому суммирование первых 15 байт эквивалентно.
int frameChecksum(List<int> bytes) {
  var sum = 0;
  final limit = bytes.length < kChecksumIndex ? bytes.length : kChecksumIndex;
  for (var i = 0; i < limit; i++) {
    sum = (sum + bytes[i]) & 0xFF;
  }
  return sum;
}

/// Проверка контрольной суммы принятого кадра (`m1/d.java:126–142`).
bool hasValidChecksum(List<int> frame) =>
    frame.length == kFrameLength && frameChecksum(frame) == frame[kChecksumIndex];

/// Собирает 16-байтный кадр: `opcode` в байте 0, [payload] с байта 1,
/// checksum в байте 15. Незаполненные байты — нули.
Uint8List buildFrame(int opcode, [List<int> payload = const []]) {
  if (opcode < 0 || opcode > 0xFF) {
    throw ArgumentError.value(opcode, 'opcode', 'должен быть 0..255');
  }
  if (payload.length > kChecksumIndex - 1) {
    throw ArgumentError.value(
        payload.length, 'payload', 'не больше ${kChecksumIndex - 1} байт');
  }
  final frame = Uint8List(kFrameLength);
  frame[0] = opcode;
  for (var i = 0; i < payload.length; i++) {
    final b = payload[i];
    if (b < 0 || b > 0xFF) {
      throw ArgumentError.value(b, 'payload[$i]', 'должен быть 0..255');
    }
    frame[1 + i] = b;
  }
  frame[kChecksumIndex] = frameChecksum(frame);
  return frame;
}

/// Hex-дамп в формате оригинального логгера (`a2/a.java:652`, `"%02X "`).
String frameToHex(List<int> frame) =>
    frame.map((b) => '${(b & 0xFF).toRadixString(16).padLeft(2, '0').toUpperCase()} ')
        .join();

/// BCD-кодирование десятичного числа 0..99 в байт.
///
/// Оригинал кодирует число двузначной десятичной строкой (`a2.a.o0`,
/// `a2/a.java:1427`) и парсит её как hex (`a2.a.J`, `a2/a.java:340`),
/// что эквивалентно BCD.
int bcdEncode(int value) {
  if (value < 0 || value > 99) {
    throw ArgumentError.value(value, 'value', 'должен быть 0..99');
  }
  return ((value ~/ 10) << 4) | (value % 10);
}

/// Обратное BCD-декодирование (как `Integer.valueOf(hexString)` в `m1/c.java`).
int bcdDecode(int byte) => ((byte & 0xFF) >> 4) * 10 + (byte & 0x0F);

/// 24-битное беззнаковое big-endian чтение (`a2.a.t0`, `a2/a.java:1551`).
int readUint24BE(List<int> b, int offset) =>
    ((b[offset] & 0xFF) << 16) | ((b[offset + 1] & 0xFF) << 8) | (b[offset + 2] & 0xFF);

/// 16-битное беззнаковое big-endian чтение.
int readUint16BE(List<int> b, int offset) =>
    ((b[offset] & 0xFF) << 8) | (b[offset + 1] & 0xFF);

/// 16-битное беззнаковое little-endian чтение.
int readUint16LE(List<int> b, int offset) =>
    (b[offset] & 0xFF) | ((b[offset + 1] & 0xFF) << 8);
