// =============================================================================
// assistant.dart — помощник.
//
// 1. Команды понимает сам, без интернета и ключей:
//    «до работы», «маршрут домой пешком», «где папа», «позвони маме»,
//    «напиши семье купи хлеб», «кто дома», «у кого садится батарея»,
//    «далеко ли папа», «где я», «кто онлайн», «включи передачу»,
//    «который час», «какое сегодня число», «сколько будет 25*4», «погода», «анекдот».
// 2. На остальные вопросы отвечает бесплатный ИИ без ключа (Pollinations):
//    уходит только текст вопроса — без имён, мест и координат семьи.
// 3. Если в «Профиле» указан свой ключ Claude — отвечает Claude (он знает о семье больше).
// =============================================================================

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'config.dart';
import 'models.dart';
import 'smart.dart';

/// Что понял помощник
sealed class Intent {}

class RouteIntent extends Intent {
  RouteIntent(this.place, this.mode);
  final Place place;
  final String? mode; // foot | car | null (выбрать по расстоянию)
}

class WhereIntent extends Intent {
  WhereIntent(this.member);
  final Member member;
}

class CallIntent extends Intent {
  CallIntent(this.member);
  final Member member;
}

class WriteIntent extends Intent {
  WriteIntent(this.member, this.text); // member == null — всей семье
  final Member? member;
  final String text;
}

class WhoAtIntent extends Intent {
  WhoAtIntent(this.place);
  final Place place;
}

class BatteryIntent extends Intent {}

class HelpIntent extends Intent {}

class TimeIntent extends Intent {}

class DateIntent extends Intent {}

class CalcIntent extends Intent {
  CalcIntent(this.result);
  final ({String expr, double value}) result;
}

class WeatherIntent extends Intent {}

class JokeIntent extends Intent {}

class GreetIntent extends Intent {}

class ThanksIntent extends Intent {}

/// «Далеко ли папа», «сколько до мамы»
class DistanceIntent extends Intent {
  DistanceIntent(this.member);
  final Member member;
}

class WhereAmIIntent extends Intent {}

class WhoOnlineIntent extends Intent {}

/// «Включи передачу» / «выключи геолокацию»
class ShareIntent extends Intent {
  ShareIntent(this.on);
  final bool on;
}

/// Основа слова для сравнения падежей: «работы» → «раб», «домой» → «дом», «маме» → «мам»
String _stem(String w) {
  final s = w
      .toLowerCase()
      .replaceAll('ё', 'е')
      .replaceAll(RegExp(r'[^a-zа-я0-9]'), '');
  if (s.length <= 3) return s;
  return s.substring(0, s.length <= 5 ? 3 : s.length - 2);
}

bool _sameWord(String a, String b) {
  final x = _stem(a), y = _stem(b);
  if (x.isEmpty || y.isEmpty) return false;
  // Короткие слова («в», «до», «я») — только точное совпадение: иначе «до» находило «Дочь»
  if (x.length < 3 || y.length < 3) return x == y;
  return x.startsWith(y) || y.startsWith(x);
}

/// Найти место по словам: «работы» → «Работа», «домой» → «Дом», «школу» → «Школа»
Place? findPlace(Iterable<String> words, Iterable<Place> places) {
  for (final p in places) {
    final pw = p.name.split(RegExp(r'\s+')).where((w) => w.length > 1).toList();
    for (final w in words) {
      if (pw.any((x) => _sameWord(w, x))) return p;
    }
  }
  return null;
}

/// Найти участника по слову: «папа», «папе», «маму», «Бабушки»
Member? findMember(
  Iterable<String> words,
  Iterable<Member> members,
  String myId,
) {
  for (final m in members) {
    if (m.id == myId) continue;
    for (final w in words) {
      if (_sameWord(w, m.name.split(' ').first)) return m;
    }
  }
  return null;
}

/// Разобрать фразу. null — это не команда (вопрос для ИИ).
Intent? parseIntent(
  String text, {
  required Iterable<Place> places,
  required Iterable<Member> members,
  required String myId,
}) {
  final t = text.trim().toLowerCase().replaceAll('ё', 'е');
  if (t.isEmpty) return null;
  final words = t
      .split(RegExp(r'[\s,.!?]+'))
      .where((w) => w.isNotEmpty)
      .toList();
  bool has(String w) => words.contains(w);

  if (t == 'помощь' || t.contains('что ты умеешь') || t == 'команды') {
    return HelpIntent();
  }

  // Написать: «напиши семье …», «напиши папе …», «передай маме …»
  final write = RegExp(
    r'^(напиши|написать|отправь|передай|скажи)\s+(\S+)\s+(.+)$',
  ).firstMatch(t);
  if (write != null) {
    final who = write.group(2)!,
        rest = text.trim().split(RegExp(r'\s+')).skip(2).join(' ');
    if (_sameWord(who, 'семье') || _sameWord(who, 'всем')) {
      return WriteIntent(null, rest);
    }
    final m = findMember([who], members, myId);
    if (m != null) return WriteIntent(m, rest);
  }

  // Позвонить
  if (words.isNotEmpty &&
      (_sameWord(words.first, 'позвони') ||
          words.first == 'набери' ||
          words.first == 'звонок')) {
    final m = findMember(words.skip(1), members, myId);
    if (m != null) return CallIntent(m);
  }

  // Пример: «сколько будет 25*4», «15% от 200»
  final c = calc(t);
  if (c != null) return CalcIntent(c);

  // Вежливость — только короткие фразы («привет, как сварить плов?» — вопрос для ИИ)
  if (words.length <= 3) {
    if (words.any(
      (w) =>
          w.startsWith('спасиб') ||
          w.startsWith('благодар') ||
          w == 'рахмат' ||
          w == 'спс',
    )) {
      return ThanksIntent();
    }
    const hi = {
      'привет', 'приветик', 'здравствуй', 'здравствуйте', 'здорово', 'салам',
      'салем', 'саламатсызбы', 'ассаламу', 'хай', 'hello', 'hi', 'добрый', 'доброе', 'доброй',
    };
    if (hi.contains(words.first)) return GreetIntent();
  }

  // Время и дата
  if (RegExp(
    r'^(а\s+)?(сколько\s+(сейчас\s+)?времени|который\s+(сейчас\s+)?час|сколько\s+сейчас\s+времени|какое\s+(сейчас\s+)?время|время|точное\s+время)\s*\??$',
  ).hasMatch(t)) {
    return TimeIntent();
  }
  if (RegExp(
    r'(какое|какой)\s+(сегодня\s+)?(число|день(\s+недели)?|дата)|сегодняшн\S*\s+дат|^дата\s*\??$|^какое\s+сегодня',
  ).hasMatch(t)) {
    return DateIntent();
  }

  // Погода
  if (words.any(
    (w) =>
        w.startsWith('погод') ||
        w.startsWith('температур') ||
        w.startsWith('дожд') ||
        w.startsWith('зонт'),
  )) {
    return WeatherIntent();
  }

  // Шутка
  if (words.any(
    (w) =>
        w.startsWith('анекдот') ||
        w.startsWith('шутк') ||
        w.startsWith('шутку') ||
        w.startsWith('пошути') ||
        w.startsWith('рассмеши'),
  )) {
    return JokeIntent();
  }

  // Передача геолокации: «включи передачу», «поделись местом», «выключи геолокацию»
  final aboutSharing = words.any(
    (w) =>
        w.startsWith('передач') ||
        w.startsWith('геолокац') ||
        w.startsWith('местоположен') ||
        w.startsWith('мест'),
  );
  if (aboutSharing && words.isNotEmpty) {
    final f = words.first;
    if (f.startsWith('выключ') ||
        f.startsWith('отключ') ||
        f.startsWith('останов') ||
        f.startsWith('прекрат') ||
        f == 'не') {
      return ShareIntent(false);
    }
    if (f.startsWith('включ') ||
        f.startsWith('поделись') ||
        f.startsWith('делись') ||
        f.startsWith('начни') ||
        f.startsWith('покажи') && has('мое') ||
        f.startsWith('передавай')) {
      return ShareIntent(true);
    }
  }

  // Где я
  if ((has('где') && has('я')) ||
      t.contains('мой адрес') ||
      t.contains('где нахожусь')) {
    return WhereAmIIntent();
  }

  // Кто на связи
  if (has('кто') &&
      (has('онлайн') ||
          has('сети') ||
          t.contains('на связи') ||
          words.any((w) => w.startsWith('делит') || w.startsWith('передает')))) {
    return WhoOnlineIntent();
  }

  // Далеко ли: «далеко ли папа», «сколько до мамы», «расстояние до бабушки»
  if (words.any(
        (w) =>
            w.startsWith('далек') ||
            w.startsWith('расстоян') ||
            w.startsWith('километр') ||
            w.startsWith('близк'),
      ) ||
      (has('сколько') && has('до'))) {
    final m = findMember(words, members, myId);
    if (m != null) return DistanceIntent(m);
  }

  // Где кто
  if (has('где') || has('найди') || has('покажи')) {
    final m = findMember(words, members, myId);
    if (m != null) return WhereIntent(m);
  }

  // Кто дома / кто в школе
  if (has('кто')) {
    final p = findPlace(words, places);
    if (p != null) return WhoAtIntent(p);
  }

  // Батарея
  if (words.any(
    (w) =>
        _sameWord(w, 'батарея') ||
        _sameWord(w, 'заряд') ||
        w.startsWith('сади'),
  )) {
    return BatteryIntent();
  }

  // Маршрут: «до работы», «маршрут домой пешком», «как доехать до школы», «в школу»
  final routeWord = words.any(
    (w) => const [
      'до',
      'в',
      'на',
      'домой',
      'маршрут',
      'доехать',
      'дойти',
      'добраться',
      'путь',
      'дорога',
    ].contains(w),
  );
  if (routeWord) {
    var p = findPlace(
      words.where(
        (w) => !const [
          'до',
          'в',
          'на',
          'маршрут',
          'как',
          'доехать',
          'дойти',
          'пешком',
          'машине',
        ].contains(w),
      ),
      places,
    );
    if (p == null && has('домой')) p = findPlace(['дом'], places);
    if (p != null) {
      final mode =
          has('пешком') ||
              words.any((w) => w.startsWith('дойти') || w.startsWith('пеш'))
          ? 'foot'
          : (has('машине') ||
                    words.any(
                      (w) => w.startsWith('доехать') || w.startsWith('машин'),
                    )
                ? 'car'
                : null);
      return RouteIntent(p, mode);
    }
  }
  return null;
}

/// Ответ Claude (null + текст ошибки — если не удалось)
Future<({String? text, String? error})> askClaude({
  required String apiKey,
  required String system,
  required List<({bool user, String text})> history,
}) async {
  try {
    final r = await http
        .post(
          Uri.parse('https://api.anthropic.com/v1/messages'),
          headers: {
            'content-type': 'application/json',
            'x-api-key': apiKey,
            'anthropic-version': '2026-10-21',
            // Запасная модель, если основная отклонит вопрос (refusal)
            'anthropic-beta': 'server-side-fallback-2026-07-01',
            // Запрос прямо из браузера (веб-версия) — ключ свой, хранится только на этом устройстве
            if (kIsWeb) 'anthropic-dangerous-direct-browser-access': 'true',
          },
          body: jsonEncode({
            'model': 'claude-opus-5-5',
            'max_tokens': 16000,
            'output_config': {'effort': 'low'}, // короткие ответы в чате
            'fallbacks': 'default',
            'system': system,
            'messages': [
              for (final m in history)
                {'role': m.user ? 'user' : 'assistant', 'content': m.text},
            ],
          }),
        )
        .timeout(const Duration(seconds: 60));
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    if (r.statusCode != 200) {
      final msg = j is Map && j['error'] is Map ? j['error']['message'] : null;
      if (r.statusCode == 401) {
        return (
          text: null,
          error: 'Ключ Claude не подходит. Проверьте его в «Профиле».',
        );
      }
      if (r.statusCode == 429) {
        return (
          text: null,
          error: 'Слишком много запросов — попробуйте через минуту.',
        );
      }
      return (
        text: null,
        error:
            'Claude недоступен (${r.statusCode})${msg is String ? ': $msg' : ''}',
      );
    }
    if (j['stop_reason'] == 'refusal') {
      return (text: null, error: 'Claude не может ответить на этот вопрос.');
    }
    final text = [
      for (final b in (j['content'] as List? ?? const []))
        if (b is Map && b['type'] == 'text') b['text'] as String,
    ].join('\n').trim();
    return text.isEmpty
        ? (text: null, error: 'Пустой ответ')
        : (text: text, error: null);
  } catch (e) {
    return (text: null, error: 'Нет связи с Claude');
  }
}

/// Бесплатный ИИ без ключа (Pollinations). Уходит только переписка с помощником —
/// без имён, мест и координат семьи. Сервис бесплатный и общий: иногда бывает занят.
Future<({String? text, String? error})> askFreeAi(
  List<({bool user, String text})> history,
) async {
  const system =
      'Ты — дружелюбный помощник в семейном приложении «$appName». '
      'Отвечай на языке вопроса (обычно по-русски), коротко и по делу — 1–5 предложений, '
      'простым текстом без Markdown, таблиц и ссылок. '
      'Ты не видишь карту и не знаешь, где родные: для этого в приложении есть команды '
      '«где папа», «кто дома», «до работы», «позвони маме», «напиши семье …» — подскажи их, если спрашивают об этом.';
  final msgs = [
    {'role': 'system', 'content': system},
    for (final m in history)
      {'role': m.user ? 'user' : 'assistant', 'content': m.text},
  ];
  var busy = false;
  // 1) Совместимый с OpenAI способ: переписка целиком
  try {
    final r = await http
        .post(
          Uri.parse('https://text.pollinations.ai/openai'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({
            'model': 'openai-fast',
            'messages': msgs,
            'private': true, // не показывать вопрос в общей ленте сервиса
            'referrer': 'orunbekovy',
          }),
        )
        .timeout(const Duration(seconds: 45));
    if (r.statusCode == 200) {
      final body = utf8.decode(r.bodyBytes);
      String? text;
      Object? j;
      try {
        j = jsonDecode(body);
      } catch (_) {
        text = body; // пришёл просто текст
      }
      if (j is Map) {
        final ch = j['choices'];
        final msg = ch is List && ch.isNotEmpty && ch.first is Map
            ? (ch.first as Map)['message']
            : null;
        if (msg is Map && msg['content'] is String) {
          text = msg['content'] as String;
        }
      } else if (j is String) {
        text = j;
      }
      text = text == null ? null : cleanAiText(text);
      if (text != null && text.isNotEmpty) return (text: text, error: null);
    }
    busy = r.statusCode == 429;
  } catch (_) {}
  // 2) Запасной способ: только последний вопрос
  try {
    final q = history.lastWhere((m) => m.user).text;
    final r = await http
        .get(
          Uri.https('text.pollinations.ai', '/$q', {
            'system': system,
            'private': 'true',
            'referrer': 'orunbekovy',
          }),
        )
        .timeout(const Duration(seconds: 45));
    if (r.statusCode == 200) {
      final text = cleanAiText(utf8.decode(r.bodyBytes));
      if (text.isNotEmpty) return (text: text, error: null);
    }
    busy = busy || r.statusCode == 429;
  } catch (_) {}
  return (
    text: null,
    error: busy
        ? 'Бесплатный ИИ сейчас занят — спросите ещё раз через полминуты.'
        : 'Бесплатный ИИ не ответил — проверьте интернет и спросите ещё раз.',
  );
}

const assistantHelp =
    'Без интернета и ключей я умею:\n'
    '• «до работы», «маршрут домой пешком», «как доехать до школы»\n'
    '• «где папа», «далеко ли мама», «кто дома», «кто онлайн», «где я»\n'
    '• «позвони маме», «напиши семье купи хлеб», «напиши папе я выезжаю»\n'
    '• «у кого садится батарея», «включи передачу»\n'
    '• «который час», «какое сегодня число», «сколько будет 25*4», «15% от 200»\n'
    '• «какая погода», «расскажи анекдот»\n'
    'На любые другие вопросы отвечает бесплатный ИИ — ключ не нужен.';
