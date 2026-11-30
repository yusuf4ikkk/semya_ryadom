// =============================================================================
// assistant.dart — помощник.
//
// 1. Команды понимает сам, без интернета и ключей:
//    «до работы», «маршрут домой пешком», «где папа», «позвони маме»,
//    «напиши семье купи хлеб», «напиши папе …», «кто дома», «у кого садится батарея».
// 2. На остальные вопросы отвечает Claude — если в «Профиле» указан свой ключ API
//    (хранится только в телефоне). Запрос — прямым HTTP: у Dart нет официального SDK.
// =============================================================================

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'models.dart';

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
  return x.isNotEmpty && y.isNotEmpty && (x.startsWith(y) || y.startsWith(x));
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

const assistantHelp =
    'Я понимаю команды:\n'
    '• «до работы», «маршрут домой пешком», «как доехать до школы»\n'
    '• «где папа», «кто дома»\n'
    '• «позвони маме»\n'
    '• «напиши семье купи хлеб», «напиши папе я выезжаю»\n'
    '• «у кого садится батарея»\n'
    'На любые другие вопросы отвечу с помощью Claude — для этого добавьте свой ключ в «Профиле».';
