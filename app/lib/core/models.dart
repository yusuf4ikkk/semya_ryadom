// =============================================================================
// models.dart — участник семьи и сообщение чата.
// Формат JSON совпадает с сайтом — всё, что пришло из сети, проверяем.
// =============================================================================

import 'config.dart';
import 'util.dart';

/// Состояние участника (топик `<base>/m/<id>`)
class Member {
  Member({
    required this.id,
    required this.name,
    this.phone = '',
    required this.ts,
    this.sharing = false,
    this.lat,
    this.lng,
    this.acc,
    this.bat,
    this.chg = false,
  });

  final String id;
  final String name;
  final String phone; // только цифры
  final int ts;
  final bool sharing;
  final double? lat, lng;
  final int? acc;
  final int? bat; // заряд 0–100
  final bool chg; // заряжается

  bool get hasPos => validPos(lat, lng);
  Pos? get pos => hasPos ? (lat: lat!, lng: lng!) : null;

  /// Делится местом и данные свежие
  bool get active => sharing && hasPos && now() - ts < stale.inMilliseconds;

  /// Из недоверенного JSON (null — если данные неправильные)
  static Member? parse(Map<String, dynamic> m, String id) {
    if (m['id'] != id || m['ts'] is! num) return null;
    final name = (m['name'] is String && (m['name'] as String).isNotEmpty) ? m['name'] as String : 'Без имени';
    final lat = (m['lat'] as num?)?.toDouble(), lng = (m['lng'] as num?)?.toDouble();
    final bat = m['bat'];
    return Member(
      id: id,
      name: name.length > 24 ? name.substring(0, 24) : name,
      phone: digits(m['phone'] is String ? m['phone'] as String : ''),
      ts: (m['ts'] as num).toInt(),
      sharing: m['sharing'] == true,
      lat: validPos(lat, lng) ? lat : null,
      lng: validPos(lat, lng) ? lng : null,
      acc: (m['acc'] as num?)?.round(),
      bat: bat is num && bat >= 0 && bat <= 100 ? bat.round() : null,
      chg: m['chg'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'phone': phone,
        'ts': ts,
        'sharing': sharing,
        if (hasPos) ...{'lat': lat, 'lng': lng, 'acc': acc},
        if (bat != null) ...{'bat': bat, 'chg': chg},
      };
}

/// Место семьи: «Дом», «Школа»… (топик `<base>/p/<id>`). Уведомления о приходе и уходе.
class Place {
  Place({required this.id, required this.name, required this.lat, required this.lng, required this.r, required this.by, required this.ts});

  final String id, name, by;
  final double lat, lng;
  final int r; // радиус, м
  final int ts;

  static final _idRe = RegExp(r'^[A-Z0-9]{6,24}$');

  /// Из недоверенного JSON (null — неправильные данные)
  static Place? parse(Map<String, dynamic> m) {
    final id = m['id'], name = m['name'], by = m['by'], ts = m['ts'], r = m['r'];
    final lat = (m['lat'] as num?)?.toDouble(), lng = (m['lng'] as num?)?.toDouble();
    if (id is! String || !_idRe.hasMatch(id) || by is! String || ts is! num || r is! num) return null;
    if (name is! String || name.trim().isEmpty || !validPos(lat, lng) || r < 50 || r > 5000) return null;
    final n = name.trim();
    return Place(id: id, name: n.length > 24 ? n.substring(0, 24) : n, lat: lat!, lng: lng!, r: r.round(), by: by, ts: ts.toInt());
  }

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'lat': lat, 'lng': lng, 'r': r, 'by': by, 'ts': ts};
}

/// Сообщение чата (топик `<base>/c/<автор>/<id>`). type: text | loc | sos
class ChatMsg {
  ChatMsg({
    required this.id,
    required this.from,
    required this.name,
    required this.ts,
    required this.type,
    required this.text,
    this.lat,
    this.lng,
    this.pending = false,
  });

  final String id, from, name, type, text;
  final int ts;
  final double? lat, lng;
  bool pending; // ещё не ушло на сервер

  bool get hasPos => validPos(lat, lng);

  static final _idRe = RegExp(r'^[A-Z0-9]{6,24}$');
  static final _fromRe = RegExp(r'^[A-Z0-9]{4,24}$');

  /// Из недоверенного JSON (null — если данные неправильные)
  static ChatMsg? parse(Map<String, dynamic> m) {
    final id = m['id'], from = m['from'], ts = m['ts'], type = m['type'], text = m['text'];
    if (id is! String || !_idRe.hasMatch(id)) return null;
    if (from is! String || !_fromRe.hasMatch(from)) return null;
    if (ts is! num || !ts.isFinite) return null;
    if (type is! String || !const ['text', 'loc', 'sos'].contains(type)) return null;
    if (text is! String || text.length > chatMax) return null;
    final lat = (m['lat'] as num?)?.toDouble(), lng = (m['lng'] as num?)?.toDouble();
    if (m['lat'] != null && !validPos(lat, lng)) return null;
    final name = m['name'] is String ? m['name'] as String : 'Без имени';
    return ChatMsg(
      id: id,
      from: from,
      name: name.length > 24 ? name.substring(0, 24) : name,
      ts: ts.toInt(),
      type: type,
      text: text,
      lat: validPos(lat, lng) ? lat : null,
      lng: validPos(lat, lng) ? lng : null,
      pending: m['pending'] == true,
    );
  }

  Map<String, dynamic> toJson({bool withPending = false}) => {
        'id': id,
        'from': from,
        'name': name,
        'ts': ts,
        'type': type,
        'text': text,
        if (hasPos) ...{'lat': lat, 'lng': lng},
        if (withPending && pending) 'pending': true,
      };
}
