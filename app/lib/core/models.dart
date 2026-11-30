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
    this.pk,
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
  final String? pk; // открытый ключ X25519 (для личных чатов и групп)

  bool get hasPos => validPos(lat, lng);
  Pos? get pos => hasPos ? (lat: lat!, lng: lng!) : null;

  /// Делится местом и данные свежие
  bool get active => sharing && hasPos && now() - ts < stale.inMilliseconds;

  /// Из недоверенного JSON (null — если данные неправильные)
  static Member? parse(Map<String, dynamic> m, String id) {
    if (m['id'] != id || m['ts'] is! num) return null;
    final name = (m['name'] is String && (m['name'] as String).isNotEmpty)
        ? m['name'] as String
        : 'Без имени';
    final lat = (m['lat'] as num?)?.toDouble(),
        lng = (m['lng'] as num?)?.toDouble();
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
      pk: m['pk'] is String && (m['pk'] as String).length == 44
          ? m['pk'] as String
          : null,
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
    if (pk != null) 'pk': pk,
  };
}

/// Место семьи: «Дом», «Школа»… (топик `<base>/p/<id>`). Уведомления о приходе и уходе.
class Place {
  Place({
    required this.id,
    required this.name,
    required this.lat,
    required this.lng,
    required this.r,
    required this.by,
    required this.ts,
  });

  final String id, name, by;
  final double lat, lng;
  final int r; // радиус, м
  final int ts;

  static final _idRe = RegExp(r'^[A-Z0-9]{6,24}$');

  /// Из недоверенного JSON (null — неправильные данные)
  static Place? parse(Map<String, dynamic> m) {
    final id = m['id'],
        name = m['name'],
        by = m['by'],
        ts = m['ts'],
        r = m['r'];
    final lat = (m['lat'] as num?)?.toDouble(),
        lng = (m['lng'] as num?)?.toDouble();
    if (id is! String ||
        !_idRe.hasMatch(id) ||
        by is! String ||
        ts is! num ||
        r is! num) {
      return null;
    }
    if (name is! String ||
        name.trim().isEmpty ||
        !validPos(lat, lng) ||
        r < 50 ||
        r > 5000) {
      return null;
    }
    final n = name.trim();
    return Place(
      id: id,
      name: n.length > 24 ? n.substring(0, 24) : n,
      lat: lat!,
      lng: lng!,
      r: r.round(),
      by: by,
      ts: ts.toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'lat': lat,
    'lng': lng,
    'r': r,
    'by': by,
    'ts': ts,
  };
}

/// Сообщение (топики `<base>/c/…` семья, `<base>/d/…` личный чат, `<base>/g/…` группа).
/// type: text | loc | sos | react (реакция на сообщение re) | game (приглашение в игру game)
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
    this.re,
    this.game,
    this.conv = 'F',
    this.pending = false,
  });

  final String id, from, name, type, text;
  final int ts;
  final double? lat, lng;
  final String? re; // ответ на сообщение / цель реакции
  final String? game; // id игры (приглашение)
  String conv; // чат: 'F' — семья, 'D…' — личный, 'G…' — группа (не передаётся — по топику)
  bool pending; // ещё не ушло на сервер

  bool get hasPos => validPos(lat, lng);

  /// Реакции не показываются отдельным пузырём
  bool get visible => type != 'react';

  static final _idRe = RegExp(r'^[A-Z0-9]{6,24}$');
  static final _fromRe = RegExp(r'^[A-Z0-9]{4,24}$');
  static const types = ['text', 'loc', 'sos', 'react', 'game'];

  /// Из недоверенного JSON (null — если данные неправильные)
  static ChatMsg? parse(Map<String, dynamic> m) {
    final id = m['id'],
        from = m['from'],
        ts = m['ts'],
        type = m['type'],
        text = m['text'];
    if (id is! String || !_idRe.hasMatch(id)) return null;
    if (from is! String || !_fromRe.hasMatch(from)) return null;
    if (ts is! num || !ts.isFinite) return null;
    if (type is! String || !types.contains(type)) return null;
    if (text is! String || text.length > chatMax) return null;
    final lat = (m['lat'] as num?)?.toDouble(),
        lng = (m['lng'] as num?)?.toDouble();
    if (m['lat'] != null && !validPos(lat, lng)) return null;
    final re = m['re'], game = m['game'];
    if (re != null && (re is! String || !_idRe.hasMatch(re))) return null;
    if (game != null && (game is! String || !_idRe.hasMatch(game))) return null;
    if (type == 'react' && re == null) return null;
    final name = m['name'] is String ? m['name'] as String : 'Без имени';
    final conv = m['conv'];
    return ChatMsg(
      id: id,
      from: from,
      name: name.length > 24 ? name.substring(0, 24) : name,
      ts: ts.toInt(),
      type: type,
      text: text,
      lat: validPos(lat, lng) ? lat : null,
      lng: validPos(lat, lng) ? lng : null,
      re: re as String?,
      game: game as String?,
      conv: conv is String && conv.isNotEmpty && conv.length <= 40 ? conv : 'F',
      pending: m['pending'] == true,
    );
  }

  /// JSON для отправки; local — ещё и поля, хранимые только в телефоне
  Map<String, dynamic> toJson({bool local = false}) => {
    'id': id,
    'from': from,
    'name': name,
    'ts': ts,
    'type': type,
    'text': text,
    if (hasPos) ...{'lat': lat, 'lng': lng},
    if (re != null) 're': re,
    if (game != null) 'game': game,
    if (local) 'conv': conv,
    if (local && pending) 'pending': true,
  };
}

/// Группа (топик `<base>/gr/<id>`, ключом семьи). Ключ переписки группы у каждого
/// участника свой «конверт», запечатанный ключом личного чата с тем, кто его добавил.
class Group {
  Group({
    required this.id,
    required this.name,
    required this.owner,
    required this.members,
    required this.ts,
    required this.keys,
  });

  final String id, name, owner;
  final List<String> members;
  final int ts;
  final Map<String, ({String by, String k})>
  keys; // участник → (кто завернул, конверт)

  String get conv => 'G$id';

  static final _idRe = RegExp(r'^[A-Z0-9]{4,24}$');

  static Group? parse(Map<String, dynamic> m) {
    final id = m['id'],
        name = m['name'],
        owner = m['owner'],
        ts = m['ts'],
        mem = m['members'],
        keys = m['keys'];
    if (id is! String || !_idRe.hasMatch(id) || owner is! String || ts is! num) {
      return null;
    }
    if (name is! String || name.trim().isEmpty || mem is! List || keys is! Map) {
      return null;
    }
    final members = <String>[
      for (final x in mem)
        if (x is String && _idRe.hasMatch(x)) x,
    ];
    final k = <String, ({String by, String k})>{};
    keys.forEach((who, v) {
      if (who is String &&
          v is Map &&
          v['by'] is String &&
          v['k'] is String &&
          (v['k'] as String).length < 400) {
        k[who] = (by: v['by'] as String, k: v['k'] as String);
      }
    });
    final n = name.trim();
    return Group(
      id: id,
      name: n.length > 32 ? n.substring(0, 32) : n,
      owner: owner,
      members: members.take(50).toList(),
      ts: ts.toInt(),
      keys: k,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'owner': owner,
    'members': members,
    'ts': ts,
    'keys': {
      for (final e in keys.entries) e.key: {'by': e.value.by, 'k': e.value.k},
    },
  };
}

/// Игра (топик `<base>/gm/<id>`): kind ttt — крестики-нолики, c4 — «4 в ряд».
/// x ходит первым, o — вторым; moves — номера клеток (ttt) или столбцов (c4).
class Game {
  Game({
    required this.id,
    required this.kind,
    required this.x,
    required this.o,
    required this.moves,
    required this.ts,
    this.conv = 'F',
  });

  final String id, kind, x, o;
  final List<int> moves;
  final int ts;
  final String conv; // где пригласили

  static final _idRe = RegExp(r'^[A-Z0-9]{6,24}$');

  static Game? parse(Map<String, dynamic> m) {
    final id = m['id'],
        kind = m['kind'],
        x = m['x'],
        o = m['o'],
        mv = m['moves'],
        ts = m['ts'];
    if (id is! String || !_idRe.hasMatch(id) || (kind != 'ttt' && kind != 'c4')) {
      return null;
    }
    if (x is! String ||
        o is! String ||
        x == o ||
        mv is! List ||
        ts is! num ||
        mv.length > 42) {
      return null;
    }
    final moves = <int>[];
    for (final v in mv) {
      if (v is! int) return null;
      moves.add(v);
    }
    final conv = m['conv'];
    return Game(
      id: id,
      kind: kind as String,
      x: x,
      o: o,
      moves: moves,
      ts: ts.toInt(),
      conv: conv is String && conv.isNotEmpty && conv.length <= 40 ? conv : 'F',
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind,
    'x': x,
    'o': o,
    'moves': moves,
    'ts': ts,
    'conv': conv,
  };
}
