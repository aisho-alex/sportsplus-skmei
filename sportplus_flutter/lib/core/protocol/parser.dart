/// Инкрементальный парсер входящего потока Sports+.
///
/// Диспетчеризация повторяет `m1/d.java:a(byte[], String)` и парсеры
/// `m1/c.java` (см. `packets.dart`). Парсер безопасен к произвольной
/// нарезке BLE-уведомлений: байты накапливаются, кадры нарезаются по 16.
library;

import 'frame.dart';
import 'packets.dart';

/// Opcode с подтверждёнными подтверждениями настроек (`m1/d.java`:
/// case 1, 2, 11, 15, 55).
const Set<int> _ackOpcodes = {0x01, 0x02, 0x0B, 0x0F, 0x37};

bool _isZeroPayload(List<int> frame) {
  for (var index = 1; index < kChecksumIndex; index++) {
    if (frame[index] != 0) return false;
  }
  return true;
}

/// Разбирает поток байт в [IncomingPacket].
class ProtocolParser {
  final List<int> _buffer = [];

  /// Сколько байт накоплено в ожидании полного кадра.
  int get pendingBytes => _buffer.length;

  /// Сбрасывает буфер (например, при переподключении).
  void reset() => _buffer.clear();

  /// Разбирает один готовый кадр. Кадр неверной длины или с неверной
  /// checksum возвращается как [InvalidPacket].
  IncomingPacket parseFrame(List<int> frame) {
    if (frame.length != kFrameLength) {
      return InvalidPacket(List.of(frame), 'length != $kFrameLength');
    }
    if (!hasValidChecksum(frame)) {
      return InvalidPacket(List.of(frame), 'checksum');
    }
    final opcode = frame[0] & 0xFF;
    if (_ackOpcodes.contains(opcode)) {
      return AckPacket(opcode);
    }
    switch (opcode) {
      case 0x07:
        // Сводка спорта: обрабатываются только части 0 и 1 (`m1/c.java:332,358`).
        final part = frame[1] & 0xFF;
        if (part == 0 || part == 1) {
          return SumSportPartPacket(
              partIndex: part, dayIndex: frame[2] & 0xFF, frame: List.of(frame));
        }
      case 0x09:
        return RealtimePacket(
          steps: readUint24BE(frame, 1),
          heartRate: frame[6] & 0xFF,
          calorie: readUint24BE(frame, 7),
          distance: readUint24BE(frame, 10),
          sportTime: readUint16BE(frame, 13),
        );
      case 0x13:
        return BatteryPacket(
          frame[1] & 0xFF,
          isRequestEcho: _isZeroPayload(frame),
        );
      case 0x24:
        return AlarmPacket(
          id: frame[1] & 0xFF,
          hour: bcdDecode(frame[3]),
          minute: bcdDecode(frame[4]),
          weekMask: ((frame[2] & 1) << 7) |
              ((frame[5] & 1) << 6) |
              ((frame[11] & 1) << 5) |
              ((frame[10] & 1) << 4) |
              ((frame[9] & 1) << 3) |
              ((frame[8] & 1) << 2) |
              ((frame[7] & 1) << 1) |
              (frame[6] & 1),
        );
      case 0x26 || 0x33 || 0x52:
        return ParamsPacket(
            opcode, [for (var i = 1; i <= 5; i++) frame[i] & 0xFF]);
      case 0x41:
        return DeviceTimePacket(DateTime(
          2000 + bcdDecode(frame[1]),
          bcdDecode(frame[2]),
          bcdDecode(frame[3]),
          bcdDecode(frame[4]),
          bcdDecode(frame[5]),
          bcdDecode(frame[6]),
        ));
      case 0x42:
        return UserProfilePacket(
          sex: frame[1] > 127 ? frame[1] - 256 : frame[1],
          age: frame[2] & 0xFF,
          heightCm: frame[3] & 0xFF,
          weightKg: frame[4] & 0xFF,
        );
      case 0x43:
        // b[1] == 0xF0 — есть данные, иначе «нет данных за день»
        // (`m1/c.java:57`).
        return frame[1] == 0xF0
            ? DetailSportPacket.data(frame)
            : const DetailSportPacket.noData();
      case 0x50:
        return frame[1] == 0xF0
            ? DetailHeartPacket.data(frame)
            : const DetailHeartPacket.noData();
      case 0x56:
        return _parseHeartHistory(frame);
      case 0x62:
        return DeviceConfigPacket(
          deviceType: frame[1] > 127 ? frame[1] - 256 : frame[1],
          messagePush: frame[2] == 1,
          sportUi: frame[3] & 0xFF,
          sleepUi: frame[4] & 0xFF,
          heartRateUi: frame[5] & 0xFF,
          outsitRemind: frame[6] & 0x01 != 0,
          brightSwitch: frame[6] & 0x02 != 0,
          messageExtension: frame[6] & 0x04 != 0,
          findDevice: frame[6] & 0x08 != 0,
          isRequestEcho: _isZeroPayload(frame),
        );
    }
    return UnknownPacket(opcode, List.of(frame));
  }

  /// Скармливает порцию байт произвольной длины; возвращает все полностью
  /// принятые пакеты. Неполный хвост остаётся в буфере.
  List<IncomingPacket> feed(List<int> chunk) {
    _buffer.addAll(chunk);
    final packets = <IncomingPacket>[];
    while (_buffer.length >= kFrameLength) {
      final frame = _buffer.sublist(0, kFrameLength);
      _buffer.removeRange(0, kFrameLength);
      packets.add(parseFrame(frame));
    }
    return packets;
  }

  /// Opcode 0x56: до двух записей на кадр (`m1/d.java:1225–1293`).
  /// Запись валидна, если все её байты даты и пульс ненулевые.
  HeartHistoryPacket _parseHeartHistory(List<int> frame) {
    final records = <HeartHistoryRecord>[];
    if (frame[2] != 0 && frame[3] != 0 && frame[4] != 0 && frame[7] != 0) {
      records.add(HeartHistoryRecord(
        year: 2000 + bcdDecode(frame[2]),
        month: bcdDecode(frame[3]),
        day: bcdDecode(frame[4]),
        hour: bcdDecode(frame[5]),
        minute: bcdDecode(frame[6]),
        heartRate: frame[7] & 0xFF,
      ));
    }
    if (frame[8] != 0 && frame[9] != 0 && frame[10] != 0 && frame[13] != 0) {
      records.add(HeartHistoryRecord(
        year: 2000 + bcdDecode(frame[8]),
        month: bcdDecode(frame[9]),
        day: bcdDecode(frame[10]),
        hour: bcdDecode(frame[11]),
        minute: bcdDecode(frame[12]),
        heartRate: frame[13] & 0xFF,
      ));
    }
    return HeartHistoryPacket(
        sequence: frame[1] & 0xFF, records: records, frame: List.of(frame));
  }
}
