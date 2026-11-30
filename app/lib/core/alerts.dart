// =============================================================================
// alerts.dart — когда что сообщать. Чистая логика без экрана и сети:
// ею пользуются и само приложение, и фоновая служба Android.
//   • «рядом»: двое из семьи ближе радиуса;
//   • «места»: кто-то пришёл в «Дом» / ушёл из «Школы»;
//   • батарея: у кого-то садится телефон.
// Первое наблюдение — тихое: при запуске не сыплем уведомлениями о том, что и так есть.
// Повторно — только после заметной перемены (запас 25%), чтобы не «дребезжало» на границе.
// =============================================================================

import 'models.dart';
import 'util.dart';

typedef Alert = ({String title, String body, bool urgent});

class AlertEngine {
  final _near = <String, bool>{}; // «idA|idB» → рядом
  final _inside = <String, bool>{}; // «id|место» → внутри
  final _lowBat = <String, bool>{}; // id → батарея садится

  /// Пары, которые сейчас рядом (для плашки на карте)
  List<(Member, Member)> nearPairs = [];

  void reset() {
    _near.clear();
    _inside.clear();
    _lowBat.clear();
    nearPairs = [];
  }

  List<Alert> update({
    required Iterable<Member> members,
    required Iterable<Place> places,
    required String myId,
    required int radius,
    required bool allPairs,
  }) {
    final out = <Alert>[];
    final act = members.where((m) => m.active).toList();

    // --- Рядом ---
    final near = <(Member, Member)>[];
    for (var i = 0; i < act.length; i++) {
      for (var j = i + 1; j < act.length; j++) {
        final a = act[i], b = act[j];
        if (!allPairs && a.id != myId && b.id != myId) continue;
        final k = ([a.id, b.id]..sort()).join('|');
        final d = dist(a.pos!, b.pos!);
        final was = _near[k];
        if (d <= radius) {
          near.add((a, b));
          if (was == false) {
            final other = a.id == myId ? b : (b.id == myId ? a : null);
            out.add((
              title: other != null
                  ? '${other.name} рядом с вами'
                  : '${a.name} и ${b.name} рядом',
              body: 'Расстояние ${fmtDist(d)}',
              urgent: false,
            ));
          }
          _near[k] = true;
        } else if (d > radius * 1.25 || was == null) {
          _near[k] = false;
        }
      }
    }
    nearPairs = near;

    // --- Места ---
    for (final m in act) {
      if (m.id == myId) continue;
      for (final p in places) {
        final k = '${m.id}|${p.id}';
        final d = dist(m.pos!, (lat: p.lat, lng: p.lng));
        final was = _inside[k];
        final now = d <= p.r ? true : (d > p.r * 1.25 ? false : was);
        if (now == null) continue;
        if (was != null && now != was) {
          out.add((
            title: now
                ? '${m.name} — «${p.name}»'
                : '${m.name} ушёл(а) из «${p.name}»',
            body: now
                ? 'Пришёл(а) в «${p.name}»'
                : 'Сейчас в ${fmtDist(d)} от «${p.name}»',
            urgent: false,
          ));
        }
        _inside[k] = now;
      }
    }

    // --- Батарея ---
    for (final m in members) {
      if (m.id == myId || m.bat == null) continue;
      final low = m.bat! <= 15 && !m.chg;
      final ok = m.bat! >= 25 || m.chg;
      final was = _lowBat[m.id];
      if (low && was == false) {
        out.add((
          title: 'У ${m.name} садится батарея',
          body: 'Заряд ${m.bat}% — возможно, скоро пропадёт со связи',
          urgent: false,
        ));
      }
      if (low) {
        _lowBat[m.id] = true;
      } else if (ok || was == null) {
        _lowBat[m.id] = false;
      }
    }
    return out;
  }

  /// В каком месте сейчас участник (для подписи «сейчас: Дом»)
  static Place? placeOf(Member m, Iterable<Place> places) {
    if (!m.hasPos) return null;
    Place? best;
    var bestD = double.infinity;
    for (final p in places) {
      final d = dist(m.pos!, (lat: p.lat, lng: p.lng));
      if (d <= p.r && d < bestD) {
        best = p;
        bestD = d;
      }
    }
    return best;
  }
}

/// Точка пути
typedef TrailPt = ({double lat, double lng, int ts});

/// Скорость по двум последним точкам пути, м/с (null — стоит или данных мало)
double? speedOf(List<TrailPt> t) {
  if (t.length < 2) return null;
  final a = t[t.length - 2], b = t.last;
  final dt = (b.ts - a.ts) / 1000;
  if (dt <= 0 || dt > 180 || now() - b.ts > 180000) {
    return null; // старые данные — не в пути
  }
  final v = dist((lat: a.lat, lng: a.lng), (lat: b.lat, lng: b.lng)) / dt;
  return v >= 2 && v < 70
      ? v
      : null; // от 7 км/ч (не дрожание GPS) до 250 км/ч (не ошибка)
}

/// Сколько пройдено по пути, м
double trailLength(List<TrailPt> t) {
  var s = 0.0;
  for (var i = 1; i < t.length; i++) {
    s += dist(
      (lat: t[i - 1].lat, lng: t[i - 1].lng),
      (lat: t[i].lat, lng: t[i].lng),
    );
  }
  return s;
}

/// Добавить точку в путь: только если сдвинулись на 20 м или прошло 5 минут; только сегодняшние; не больше 400
List<TrailPt> addTrail(List<TrailPt> t, TrailPt p) {
  final d = DateTime.now();
  final midnight = DateTime(d.year, d.month, d.day).millisecondsSinceEpoch;
  final out = t.where((x) => x.ts >= midnight).toList();
  if (p.ts < midnight) return out;
  if (out.isNotEmpty) {
    final last = out.last;
    if (p.ts <= last.ts) return out;
    final moved = dist(
      (lat: last.lat, lng: last.lng),
      (lat: p.lat, lng: p.lng),
    );
    if (moved < 20 && p.ts - last.ts < 300000) return out;
  }
  out.add(p);
  return out.length > 400 ? out.sublist(out.length - 400) : out;
}
