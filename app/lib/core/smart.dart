// =============================================================================
// smart.dart — то, что помощник умеет сам, без интернета и без ключей:
// калькулятор, время и дата, погода по коду, шутки, приветствия.
// Чистый Dart — проверяется тестами (test/smart_test.dart).
// =============================================================================

import 'dart:math' as math;

/* ---------- Калькулятор ---------- */

/// Посчитать пример: «сколько будет 2+2*3», «15% от 200», «100 разделить на 4».
/// null — в тексте нет примера.
({String expr, double value})? calc(String text) {
  var t = text.toLowerCase().replaceAll('ё', 'е').trim();
  t = t.replaceAll(RegExp(r'[?!.\s]+$'), '');

  // Проценты: «15% от 200», «15 процентов от 200»
  final pct = RegExp(
    r'(\d+(?:[.,]\d+)?)\s*(?:%|процент\S*)\s+от\s+(\d+(?:[.,]\d+)?)',
  ).firstMatch(t);
  if (pct != null) {
    final a = double.parse(pct.group(1)!.replaceAll(',', '.'));
    final b = double.parse(pct.group(2)!.replaceAll(',', '.'));
    return (
      expr: '${pct.group(1)}% от ${pct.group(2)}',
      value: a * b / 100,
    );
  }

  // Слова-подсказки «это пример»
  final trigger = RegExp(
    r'^(сколько\s+будет|сколько|посчитай|подсчитай|вычисли|реши|чему\s+равно)\s+',
  ).firstMatch(t);
  if (trigger != null) t = t.substring(trigger.end);
  t = t.replaceAll(RegExp(r'\s*=\s*$'), '');

  // Слова и значки → знаки
  t = t
      .replaceAll(RegExp(r'\s*(умножить|умножь)\s+на\s*'), '*')
      .replaceAll(RegExp(r'\s*(разделить|раздели|поделить|подели|делить)\s+на\s*'), '/')
      .replaceAll(RegExp(r'\s*в\s+степени\s*'), '^')
      .replaceAll(RegExp(r'\s*плюс\s*'), '+')
      .replaceAll(RegExp(r'\s*минус\s*'), '-')
      .replaceAll(RegExp(r'(?<=\d)\s*[хx×·]\s*(?=[\d(])'), '*')
      .replaceAll('÷', '/')
      .replaceAll('−', '-');
  if (trigger != null) t = t.replaceAll(RegExp(r'(?<=\d)\s*:\s*(?=\d)'), '/');
  t = t.replaceAll(RegExp(r'(?<=\d),(?=\d)'), '.'); // 1,5 → 1.5

  if (!RegExp(r'^[\d\s.+\-*/^()]+$').hasMatch(t)) return null;
  // Нужен хотя бы один знак между двумя числами (иначе это номер телефона или просто число)
  if (!RegExp(r'[\d)]\s*[+\-*/^]\s*[\d(\-]').hasMatch(t)) return null;
  final v = _Calc(t.replaceAll(' ', '')).run();
  if (v == null) return null;
  return (expr: t.replaceAll(' ', ''), value: v);
}

/// Разбор примера: + − × ÷ ^ и скобки (по правилам: сначала скобки и степени)
class _Calc {
  _Calc(this.s);
  final String s;
  int i = 0;

  double? run() {
    try {
      final v = _expr();
      if (i != s.length || v.isNaN) return null;
      return v;
    } catch (_) {
      return null;
    }
  }

  double _expr() {
    var v = _term();
    while (i < s.length && (s[i] == '+' || s[i] == '-')) {
      final op = s[i++];
      final r = _term();
      v = op == '+' ? v + r : v - r;
    }
    return v;
  }

  double _term() {
    var v = _power();
    while (i < s.length && (s[i] == '*' || s[i] == '/')) {
      final op = s[i++];
      final r = _power();
      v = op == '*' ? v * r : v / r;
    }
    return v;
  }

  double _power() {
    final b = _unary();
    if (i < s.length && s[i] == '^') {
      i++;
      return math.pow(b, _power()).toDouble();
    }
    return b;
  }

  double _unary() {
    if (i < s.length && s[i] == '-') {
      i++;
      return -_unary();
    }
    if (i < s.length && s[i] == '+') {
      i++;
      return _unary();
    }
    return _primary();
  }

  double _primary() {
    if (i < s.length && s[i] == '(') {
      i++;
      final v = _expr();
      if (i >= s.length || s[i] != ')') throw const FormatException();
      i++;
      return v;
    }
    final m = RegExp(r'\d+(\.\d+)?').matchAsPrefix(s, i);
    if (m == null) throw const FormatException();
    i = m.end;
    return double.parse(m.group(0)!);
  }
}

/// Число по-русски: 2,5 · 1 000 000 · без лишних нулей
String fmtNum(double v) {
  if (v.isInfinite) return 'бесконечность';
  final r = (v * 1e6).round() / 1e6;
  if (r == r.roundToDouble() && r.abs() < 1e15) {
    final s = r.round().abs().toString();
    final b = StringBuffer(r < 0 ? '−' : '');
    for (var k = 0; k < s.length; k++) {
      if (k > 0 && (s.length - k) % 3 == 0) b.write(' ');
      b.write(s[k]);
    }
    return b.toString();
  }
  var s = r.toStringAsFixed(6).replaceAll(RegExp(r'0+$'), '');
  if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  return s.replaceAll('.', ',').replaceAll('-', '−');
}

String calcAnswer(({String expr, double value}) c) {
  if (c.value.isInfinite) return 'На ноль делить нельзя.';
  final e = c.expr.replaceAll('*', '×').replaceAll('/', '÷').replaceAll('.', ',');
  return '$e = ${fmtNum(c.value)}';
}

/* ---------- Время и дата ---------- */

const _months = [
  'января', 'февраля', 'марта', 'апреля', 'мая', 'июня',
  'июля', 'августа', 'сентября', 'октября', 'ноября', 'декабря',
];
const _weekdays = [
  'понедельник', 'вторник', 'среда', 'четверг', 'пятница', 'суббота', 'воскресенье',
];

String timeAnswer(DateTime d) =>
    'Сейчас ${d.hour}:${d.minute.toString().padLeft(2, '0')}.';

String dateAnswer(DateTime d) =>
    'Сегодня ${_weekdays[d.weekday - 1]}, ${d.day} ${_months[d.month - 1]} ${d.year} года.';

/// Приветствие по времени суток
String greeting(DateTime d) => switch (d.hour) {
  >= 5 && < 12 => 'Доброе утро!',
  >= 12 && < 18 => 'Добрый день!',
  >= 18 && < 23 => 'Добрый вечер!',
  _ => 'Доброй ночи!',
};

/* ---------- Погода (коды WMO от Open-Meteo) ---------- */

String weatherWord(int code) => switch (code) {
  0 => 'ясно',
  1 => 'преимущественно ясно',
  2 => 'переменная облачность',
  3 => 'пасмурно',
  45 || 48 => 'туман',
  51 || 53 || 55 => 'морось',
  56 || 57 => 'ледяная морось',
  61 => 'небольшой дождь',
  63 => 'дождь',
  65 => 'сильный дождь',
  66 || 67 => 'ледяной дождь',
  71 => 'небольшой снег',
  73 => 'снег',
  75 => 'сильный снег',
  77 => 'снежная крупа',
  80 || 81 => 'ливень',
  82 => 'сильный ливень',
  85 || 86 => 'снегопад',
  95 => 'гроза',
  96 || 99 => 'гроза с градом',
  _ => 'без осадков',
};

/// Температура со знаком: «+5°», «−3°», «0°»
String temp(num t) {
  final r = t.round();
  return r > 0 ? '+$r°' : (r < 0 ? '−${-r}°' : '0°');
}

/// Совет по погоде: зонт, шапка
String weatherTip(int code, num now, num? rainChance) {
  if (const [61, 63, 65, 66, 67, 80, 81, 82, 95, 96, 99].contains(code) ||
      (rainChance ?? 0) >= 60) {
    return 'Возьмите зонт.';
  }
  if (now <= -5) return 'Холодно — одевайтесь теплее, не забудьте шапку.';
  if (now >= 30) return 'Жарко — возьмите воду и головной убор.';
  return '';
}

/* ---------- Шутки и вежливость ---------- */

const jokes = [
  'Семейный чат — единственное место, где «Я дома» читают быстрее, чем новости.',
  'Папа включил геолокацию и спросил: «А теперь вы видите, что я уже почти приехал?»',
  'Бабушка освоила голосовой ввод и теперь диктует телефону рецепт пирожков — телефон уже проголодался.',
  'Мама спросила помощника «Где мои очки?». Помощник ответил: «Проверьте на голове».',
  '— Ты где? — Подъезжаю. — Но ты же ещё в кровати! — Геолокация, перестань меня сдавать.',
  'Наш семейный чат: 3 сообщения по делу, 47 стикеров и одно «купи хлеба».',
  'Сын написал «скоро буду». Карта показала: «скоро» — это через три остановки и одну игру в телефоне.',
  'Если батарея 1% — это не телефон садится, это намёк позвонить маме прямо сейчас.',
];

String joke(int seed) => jokes[seed.abs() % jokes.length];

/// Ответы бесплатного ИИ — без рекламы и без Markdown (чат показывает простой текст)
String cleanAiText(String raw) {
  var t = raw.replaceAll('\r', '');
  // Рекламные приписки бесплатного сервиса
  final ad = RegExp(
    r'\n+\s*(-{3,}|\*{3,}|_{3,})?\s*\n*[^\n]*(pollinations|sponsor|🌸 ad|support our mission)',
    caseSensitive: false,
  ).firstMatch(t);
  if (ad != null) t = t.substring(0, ad.start);
  t = t
      .split('\n')
      .where((l) => !l.toLowerCase().contains('pollinations'))
      .join('\n');
  t = t
      .replaceAllMapped(RegExp(r'\*\*(.+?)\*\*'), (m) => m[1]!)
      .replaceAllMapped(RegExp(r'__(.+?)__'), (m) => m[1]!)
      .replaceAllMapped(RegExp(r'`([^`]+)`'), (m) => m[1]!)
      .replaceAll(RegExp(r'^#{1,6}\s*', multiLine: true), '')
      .replaceAll(RegExp(r'^\s*[-*]\s+', multiLine: true), '• ')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n');
  return t.trim();
}
