/// Push-уведомления телефон → часы (Sports+ 1.93.240823).
///
/// Воспроизводит три исходящих механизма оригинала:
/// - кадр-событие `0x4D` (`reverse/jadx-1.93.240823/sources/m1/e.java:55–62`,
///   метод `g(int)`);
/// - таблицу opcode текстовых кадров `0x70 + appId`
///   (`reverse/jadx-1.93.240823/sources/y1/b.java:68`, массив
///   `{112..127, -128}`, где `-128` — это байт `0x80`);
/// - сборку строки «title:body», усечение и фрагментацию
///   (`y1/b.java:206–264` метод `f(int, String, String)`,
///   `androidx/appcompat/widget/v0.java:77–90` метод `d()`,
///   `y1/a.java:52–110` — Runnable отправки).
///
/// Очередь сообщений, интервал 50 мс, ретраи и очистка при дисконнекте
/// (`y1/a.java`) — забота транспорта; здесь только чистая сборка кадров.
/// Подробное описание протокола: `reverse/protocol/notifications.md` §2,
/// `reverse/protocol/outgoing.md` §6.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'frame.dart';

/// Opcode кадра-события уведомления (`m1/e.java:57`).
const int kPushEventOpcode = 0x4D;

/// Базовый opcode текстовых кадров: `b[0] = 0x70 + appId`
/// (`y1/b.java:68`); appId 16 → `0x80`.
const int kPushTextOpcodeBase = 0x70;

/// Диапазон appId: 0 (входящий звонок) .. 16 («прочие»).
const int kPushMinAppId = 0;
const int kPushMaxAppId = 16;

/// Байт payload в одном кадре (`y1/a.java:83–93`).
const int kPushFragmentPayloadSize = 13;

/// Максимум кадров на сообщение (`v0.java:85–87`).
const int kPushMaxFrames = 20;

/// Маркер последнего кадра сообщения в `b[1]` (`y1/a.java:80,88`).
const int kPushLastFragmentMarker = 0x13;

/// Лимит title в байтах UTF-8 (`y1/b.java:225`).
const int kPushTitleMaxBytes = 48;

/// Лимит суммарной длины title + body в байтах UTF-8 (`y1/b.java:235`).
const int kPushMessageMaxBytes = 258;

/// Коды приложений-источников уведомлений (`NotificationService.java:33–66`,
/// таблица — `reverse/protocol/notifications.md` §3).
abstract final class PushAppId {
  static const int incomingCall = 0;
  static const int sms = 1;
  static const int qq = 2;
  static const int weChat = 3;
  static const int twitter = 4;
  static const int facebook = 5;
  static const int whatsapp = 6;
  static const int skype = 7;
  static const int email = 8;
  static const int tikTok = 9;
  static const int instagram = 10;
  static const int line = 11;
  static const int kakaoTalk = 12;
  static const int telegram = 13;
  static const int viber = 14;
  static const int linkedIn = 15;
  static const int other = 16;
}

/// Сборка исходящих push-кадров (запись в `fff6`, 16 байт, checksum —
/// см. `frame.dart`).
abstract final class PushMessages {
  /// Кадр-событие `0x4D` (`m1/e.java:55–62`): `b[1]` = appId, остальное 0.
  ///
  /// Шлётся перед текстом уведомления и отдельно для звонка/SMS.
  static Uint8List notifyEvent(int appId) {
    _checkAppId(appId);
    return buildFrame(kPushEventOpcode, [appId]);
  }

  /// Opcode текстовых кадров для [appId]: `0x70 + appId` (0x70..0x80).
  static int textOpcode(int appId) {
    _checkAppId(appId);
    return kPushTextOpcodeBase + appId;
  }

  /// Текстовые кадры уведомления (`y1/b.java:206–264` + `y1/a.java:77–99`).
  ///
  /// Строка `title:body` (без `:` и title, если title пуст) кодируется в
  /// UTF-8 и режется на кадры по [kPushFragmentPayloadSize] байт payload;
  /// максимум [kPushMaxFrames] кадров. Правила маркировки конца:
  /// - несколько кадров: последний несёт `b[1] = 0x13` вместо номера;
  /// - ровно один кадр: он уходит с `b[1] = 0`, затем следует пустой
  ///   терминатор `b[1] = 0x13` (`y1/a.java:60–69,79–81`);
  /// - сообщение, состоящее ровно из строки `-:-`, превращается в один
  ///   терминатор — побочный эффект сентинела очереди оригинала
  ///   (`y1/a.java:61,79–81`), воспроизведён для совместимости.
  ///
  /// [title] усекается до [kPushTitleMaxBytes] байт, [body] — до
  /// `258 − len(title)` байт, посимвольно (UTF-16 code unit), как в
  /// оригинале; символ на границе лимита не разрезается. Пустой [body]
  /// отбрасывает сообщение целиком (`y1/b.java:209–211`) — возвращается
  /// пустой список.
  static List<Uint8List> textFrames(
    int appId, {
    String title = '',
    required String body,
  }) {
    final opcode = textOpcode(appId);
    if (body.isEmpty) {
      return const [];
    }
    final truncatedTitle =
        title.isEmpty ? '' : _truncateUtf8(title, kPushTitleMaxBytes);
    final bodyBudget =
        kPushMessageMaxBytes - _javaUtf8Length(truncatedTitle);
    final truncatedBody = _truncateUtf8(body, bodyBudget);
    final text = truncatedTitle.isEmpty
        ? truncatedBody
        : '$truncatedTitle:$truncatedBody';

    if (text == '-:-') {
      return [_terminatorFrame(opcode)];
    }

    final bytes = utf8.encode(_replaceLoneSurrogates(text));
    var chunkCount =
        (bytes.length + kPushFragmentPayloadSize - 1) ~/
            kPushFragmentPayloadSize;
    if (chunkCount > kPushMaxFrames) {
      chunkCount = kPushMaxFrames; // v0.java:85–87
    }

    final frames = <Uint8List>[];
    for (var i = 0; i < chunkCount; i++) {
      final start = i * kPushFragmentPayloadSize;
      var end = start + kPushFragmentPayloadSize;
      if (end > bytes.length) {
        end = bytes.length;
      }
      final isLast = i == chunkCount - 1;
      final frameIndex = (chunkCount > 1 && isLast)
          ? kPushLastFragmentMarker
          : i;
      frames.add(buildFrame(opcode, [frameIndex, ...bytes.sublist(start, end)]));
    }
    if (chunkCount == 1) {
      frames.add(_terminatorFrame(opcode));
    }
    return frames;
  }

  /// Пустой терминатор `b[1] = 0x13` без payload (`y1/a.java:79–81`).
  static Uint8List _terminatorFrame(int opcode) =>
      buildFrame(opcode, [kPushLastFragmentMarker]);

  static void _checkAppId(int appId) {
    if (appId < kPushMinAppId || appId > kPushMaxAppId) {
      throw ArgumentError.value(
          appId, 'appId', 'должен быть $kPushMinAppId..$kPushMaxAppId');
    }
  }

  /// Длина строки в байтах по правилу оригинала — посимвольный подсчёт
  /// `String.valueOf(c).getBytes()` (`y1/b.java:221–232,241–249`).
  static int _javaUtf8Length(String s) {
    var length = 0;
    for (final unit in s.codeUnits) {
      length += _javaCodeUnitUtf8Length(unit);
    }
    return length;
  }

  /// Усечение по байтам UTF-8 с посимвольным подсчётом: перебираются
  /// UTF-16 code unit'ы, символ, превышающий лимит, отбрасывается вместе
  /// с хвостом (`y1/b.java:216–233,236–250`). Одиночный суррогат считается
  /// как 1 байт — на Android `getBytes()` кодирует его как `?`.
  static String _truncateUtf8(String s, int maxBytes) {
    final units = s.codeUnits;
    var length = 0;
    var kept = 0;
    for (var i = 0; i < units.length; i++) {
      length += _javaCodeUnitUtf8Length(units[i]);
      if (length > maxBytes) {
        break;
      }
      kept = i + 1;
    }
    return s.substring(0, kept);
  }

  /// Байтовая длина одной UTF-16 code unit в UTF-8 по правилам Java:
  /// суррогаты (0xD800–0xDFFF) кодируются как `?` — 1 байт.
  static int _javaCodeUnitUtf8Length(int codeUnit) {
    if (codeUnit >= 0xD800 && codeUnit <= 0xDFFF) {
      return 1;
    }
    if (codeUnit < 0x80) {
      return 1;
    }
    if (codeUnit < 0x800) {
      return 2;
    }
    return 3;
  }

  /// Заменяет одиночные суррогаты на `?`, как `String.getBytes()` на
  /// Android; валидные пары кодируются как обычно. Гарантирует, что
  /// `utf8.encode` не упадёт на «неправильном» Unicode.
  static String _replaceLoneSurrogates(String s) {
    final units = s.codeUnits;
    final out = StringBuffer();
    for (var i = 0; i < units.length; i++) {
      final unit = units[i];
      final isHigh = unit >= 0xD800 && unit <= 0xDBFF;
      final isLow = unit >= 0xDC00 && unit <= 0xDFFF;
      if (isHigh &&
          i + 1 < units.length &&
          units[i + 1] >= 0xDC00 &&
          units[i + 1] <= 0xDFFF) {
        out.writeCharCode(unit);
        out.writeCharCode(units[i + 1]);
        i++;
      } else if (isHigh || isLow) {
        out.writeCharCode(0x3F); // '?'
      } else {
        out.writeCharCode(unit);
      }
    }
    return out.toString();
  }
}
