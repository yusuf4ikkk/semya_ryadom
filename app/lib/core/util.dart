// =============================================================================
// util.dart — мелкие помощники: коды, номера, расстояния, время
// =============================================================================

import 'dart:math';

import 'config.dart';

final _rand = Random.secure();

/// Случайный id из безопасного алфавита
String rid([int n = 12]) =>
    List.generate(n, (_) => alph[_rand.nextInt(256) % 32]).join();

/// Код семьи: только заглавные латинские буквы и цифры
String norm(String? c) =>
    (c ?? '').toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

/// Код для показа: группы по 4 через дефис
String pretty(String c) =>
    RegExp(r'.{1,4}').allMatches(c).map((m) => m.group(0)).join('-');

/// Номер: только цифры, не больше 15
String digits(String? s) {
  final d = (s ?? '').replaceAll(RegExp(r'\D'), '');
  return d.length > 15 ? d.substring(0, 15) : d;
}

/// «996700111222» → «+996 700 111 222», «79001234567» → «+7 900 123-45-67»
String fmtPhone(String d) {
  if (d.isEmpty) return '';
  if (d.length == 11 && d[0] == '7') {
    return '+7 ${d.substring(1, 4)} ${d.substring(4, 7)}-${d.substring(7, 9)}-${d.substring(9)}';
  }
  if (d.length == 12) {
    return '+${d.substring(0, 3)} ${d.substring(3, 6)} ${d.substring(6, 9)} ${d.substring(9)}';
  }
  return '+$d';
}

/// Координаты
typedef Pos = ({double lat, double lng});

bool validPos(double? lat, double? lng) =>
    lat != null &&
    lng != null &&
    lat.isFinite &&
    lng.isFinite &&
    lat.abs() <= 90 &&
    lng.abs() <= 180;

/// Расстояние в метрах (формула гаверсинусов)
double dist(Pos a, Pos b) {
  const r = 6371000.0, d = pi / 180;
  final dLat = (b.lat - a.lat) * d, dLng = (b.lng - a.lng) * d;
  final h =
      pow(sin(dLat / 2), 2) +
      cos(a.lat * d) * cos(b.lat * d) * pow(sin(dLng / 2), 2);
  return 2 * r * asin(sqrt(h));
}

/// 850 → «850 м», 2300 → «2,3 км»
String fmtDist(double m) => m < 1000
    ? '${m.round()} м'
    : '${(m / 1000).toStringAsFixed(1).replaceAll('.', ',')} км';

/// 1860 с → «31 мин», 4000 → «1 ч 7 мин»
String fmtDur(num sec) {
  final m = max(1, (sec / 60).round());
  if (m < 60) return '$m мин';
  return '${m ~/ 60} ч${m % 60 > 0 ? ' ${m % 60} мин' : ''}';
}

int now() => DateTime.now().millisecondsSinceEpoch;

/// «только что», «5 мин назад», «3 ч назад», «2 дн назад»
String ago(int ts) {
  final s = max(0, (now() - ts) / 1000);
  if (s < 60) return 'только что';
  if (s < 3600) return '${(s / 60).round()} мин назад';
  if (s < 172800) return '${(s / 3600).round()} ч назад';
  return '${(s / 86400).round()} дн назад';
}

String two(int n) => n.toString().padLeft(2, '0');

/// «14:05»
String hhmm(int ts) {
  final d = DateTime.fromMillisecondsSinceEpoch(ts);
  return '${two(d.hour)}:${two(d.minute)}';
}

const _months = [
  'января',
  'февраля',
  'марта',
  'апреля',
  'мая',
  'июня',
  'июля',
  'августа',
  'сентября',
  'октября',
  'ноября',
  'декабря',
];

/// «Сегодня», «Вчера», «5 марта»
String dayLabel(int ts) {
  final d = DateTime.fromMillisecondsSinceEpoch(ts), t = DateTime.now();
  final diff = DateTime(
    t.year,
    t.month,
    t.day,
  ).difference(DateTime(d.year, d.month, d.day)).inDays;
  if (diff == 0) return 'Сегодня';
  if (diff == 1) return 'Вчера';
  return '${d.day} ${_months[d.month - 1]}${d.year == t.year ? '' : ' ${d.year}'}';
}

/// Номер цвета участника — всегда один и тот же для одного id (как на сайте)
int colorIdx(String id) =>
    id.codeUnits.fold(0, (a, c) => a + c) % avatarColors.length;

/// Первая буква имени — целым символом (даже если это смайлик)
String initial(String name) =>
    name.isEmpty ? '?' : String.fromCharCodes(name.runes.take(1)).toUpperCase();
