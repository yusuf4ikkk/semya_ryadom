// =============================================================================
// app_state.dart — всё состояние приложения и логика (как js/*.js на сайте):
// связь с семьёй через MQTT, участники, фото, моя геолокация, «рядом»,
// чат с SOS, маршруты, выход из семьи. Интерфейс только читает отсюда.
// =============================================================================

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:mqtt5_client/mqtt5_client.dart';
import 'package:typed_data/typed_data.dart' as typed;

import '../background/service.dart';
import '../core/alerts.dart';
import '../core/config.dart';
import '../core/crypto.dart';
import '../core/models.dart';
import '../core/mqtt_factory.dart';
import '../core/store.dart';
import '../core/util.dart';
import '../core/web_bridge.dart';
import '../services/device.dart';
import '../services/geo.dart';

/// Команда карте: показать точку или подогнать под несколько точек
typedef MapCmd = ({Pos? center, double? zoom, List<LatLng>? fit});

/// Построенный маршрут
class RouteState {
  RouteState({required this.id, required this.mode});
  final String id, mode; // mode: foot | car
  String info = 'Определяем ваше местоположение…';
  List<LatLng>? points; // по дорогам
  bool straight = false; // сервис недоступен — линия по прямой
  Pos? from, to;
  int at = 0;
}

class AppState extends ChangeNotifier {
  /* ---------- Я ---------- */
  late String myId;
  String myName = '', myPhone = '', myAvatar = '';
  int avatarTs = 0;
  Uint8List? myAvatarBytes;

  /* ---------- Семья и связь ---------- */
  String? code;
  String?
  linkCode; // код из ссылки-приглашения (…#ABCD-EFGH-JKLM), пока не вошли
  FamilyCrypto? _fc;
  String? get base => _fc?.topic;
  final List<MqttClient> _clients = [];
  final Set<MqttClient> _listening = {};
  bool get inFamily => code != null && _fc != null;
  int get onlineCount => _clients.where(_connected).length;

  /* ---------- Участники ---------- */
  final members = <String, Member>{};
  final avatars = <String, ({String img, int ts, Uint8List? bytes})>{};
  final lastKnown = <String, ({Pos p, int ts})>{};
  final geo = Geocoder();

  /* ---------- Моя геолокация и батарея ---------- */
  StreamSubscription<Position>? _posSub;
  bool sharing = false;
  Pos? lastPos;
  int? lastAcc;
  int _lastPubAt = 0;
  Pos? _oneShot;
  int _oneShotAt = 0;
  Timer? _hb, _tick;
  int? batLevel;
  bool batCharging = false;

  /* ---------- «Рядом», места, путь за день ---------- */
  int radius = 200;
  bool allPairs = false;
  final alerts =
      AlertEngine(); // когда уведомлять (общая логика с фоновой службой)
  List<(Member, Member)> get nearPairs => alerts.nearPairs;
  final places = <String, Place>{}; // «Дом», «Школа»…
  final _placeDeleted = <String, int>{};
  final trails = <String, List<TrailPt>>{}; // путь каждого за сегодня
  String? trailFor; // чей путь показан на карте
  Timer? _trailTimer;

  /* ---------- Чат ---------- */
  final chat = <String, ChatMsg>{};
  final _chatDeleted = <String, int>{}; // «автор:id» → когда удалено
  final _chatSeen =
      <String, String>{}; // id → последняя посылка (дубли со второго сервера)
  int chatRead = 0;
  Timer? _saveTimer;
  ChatMsg? sos; // последняя тревога SOS от родных (красная плашка)
  ChatMsg? ping; // место из чата, показанное на карте

  /* ---------- Интерфейс ---------- */
  int tab = 0; // 0 карта · 1 чат · 2 семья · 3 профиль
  String? selected; // открытая карточка участника
  RouteState? route;
  int _routeSeq = 0;
  ThemeMode themeMode = ThemeMode.system;
  bool foreground = true; // приложение на экране

  final toasts = StreamController<String>.broadcast(); // сообщения пользователю
  final mapCmds = StreamController<MapCmd>.broadcast(); // команды карте
  Pos mapCenter = (lat: defaultCenter.lat, lng: defaultCenter.lng);
  double mapZoom = 12;
  bool fitted = false;

  /* =================================================================== */
  /*                               Запуск                                */
  /* =================================================================== */

  Future<void> init() async {
    // В браузере: один раз перенести данные старой HTML-версии сайта (имя, номер, фото, код семьи)
    if (kIsWeb && Store.get('id') == null) {
      for (final e in legacyProfile().entries) {
        await Store.set(e.key, e.value);
      }
    }

    myId = Store.get('id') ?? rid(9);
    await Store.set('id', myId);
    myName = Store.get('name') ?? '';
    myPhone = Store.get('phone') ?? '';
    myAvatar = Store.get('avatar') ?? '';
    if (!avaRe.hasMatch(myAvatar)) myAvatar = '';
    myAvatarBytes = avatarBytes(myAvatar);
    avatarTs = int.tryParse(Store.get('avatarTs') ?? '') ?? 0;
    radius = int.tryParse(Store.get('radius') ?? '') ?? 200;
    allPairs = Store.get('allPairs') == '1';
    themeMode = switch (Store.get('theme')) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    tab = (int.tryParse(Store.get('tab') ?? '') ?? 0).clamp(0, 3);

    geo.onChange = _dirty;
    bgOn('pos').listen(_onBgPos); // позиция от фоновой службы (Android)
    unawaited(initNotifications());
    unawaited(
      watchBattery((level, charging) {
        final changed = batLevel != level || batCharging != charging;
        batLevel = level;
        batCharging = charging;
        if (changed) announce();
      }),
    );

    // Раз в 20 секунд: «N мин назад», «рядом», перестроить маршрут, адреса
    _tick = Timer.periodic(const Duration(seconds: 20), (_) => _dirty());

    // Вход: по ссылке-приглашению или в сохранённую семью
    final link = norm(Uri.decodeComponent(linkHash().replaceFirst('#', '')));
    linkCode = link.length >= 8 ? link : null;
    final saved = Store.get('code');
    if (linkCode != null && myName.isNotEmpty) {
      await enter(linkCode!);
    } else if (saved != null && myName.isNotEmpty) {
      await enter(saved);
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _hb?.cancel();
    _posSub?.cancel();
    for (final c in _clients) {
      _close(c);
    }
    super.dispose();
  }

  // Перерисовка — не чаще раза за кадр (сотни сообщений при подключении — одна перерисовка)
  bool _dirtyQueued = false;
  void _dirty() {
    if (_dirtyQueued) return;
    _dirtyQueued = true;
    Timer(Duration.zero, () {
      _dirtyQueued = false;
      _runAlerts();
      _wantAddresses();
      _refreshRoute();
      notifyListeners();
    });
  }

  void toast(String t) => toasts.add(t);

  /* =================================================================== */
  /*                            Вход и выход                             */
  /* =================================================================== */

  /// Проверить номер: цифры, '' (не указан) или null (неправильный)
  String? checkPhone(String raw) {
    final d = digits(raw);
    if (raw.trim().isNotEmpty && (d.length < 7 || d.length > 15)) {
      toast(
        'Проверьте номер WhatsApp: нужен полный номер с кодом страны, например +996 555 123 456.',
      );
      return null;
    }
    return d;
  }

  Future<void> saveMe(String name, String phone) async {
    myName = name.length > 24 ? name.substring(0, 24) : name;
    myPhone = phone;
    await Store.set('name', myName);
    await Store.set('phone', myPhone);
    announce();
    _dirty();
  }

  Future<void> createFamily() => enter(rid(12));

  Future<void> enter(String familyCode) async {
    final c = norm(familyCode);
    if (c.length < 8) return;
    code = c;
    linkCode = null;
    await Store.set('code', c);
    setLinkCode(pretty(c)); // в браузере: код в адресной строке, как раньше
    _fc = await FamilyCrypto.fromCode(c);

    // Сбросить всё, что относилось к прошлой семье
    members.clear();
    avatars.clear();
    lastKnown.clear();
    geo.clear();
    alerts.reset();
    places.clear();
    _placeDeleted.clear();
    trails.clear();
    trailFor = null;
    selected = null;
    _clearRoute();
    fitted = false;
    sos = null;
    _loadChat();
    _loadPlacesAndTrails();

    _connect();
    // Android: фоновая служба — уведомления и передача места, даже когда приложение закрыто
    if (bgSupported) await bgStart(location: Store.get('sharing') == '1');
    if (Store.get('sharing') == '1') {
      await startSharing();
    } else {
      announce();
    }
    _dirty();
  }

  /// Выйти из семьи: на серверах — зашифрованные отметки «вышел» и «без фото», переписка стирается
  Future<void> leave() async {
    bgInvoke('leave'); // служба сама отправит «вышел» и остановится
    bgActive = false;
    await stopSharing(announceIt: false);
    if (_fc != null) {
      final t = now();
      final left = await _fc!.seal({
        'id': myId,
        'name': myName,
        'ts': t,
        'sharing': false,
        'left': true,
      });
      final noPhoto = await _fc!.seal({'id': myId, 'img': '', 'ts': t});
      for (final c in _clients.where(_connected)) {
        _pub(c, '$base/m/$myId', left, 86400);
        _pub(c, '$base/a/$myId', noPhoto, 86400);
      }
      await Future.delayed(const Duration(milliseconds: 700));
      await _forgetChat();
    }
    for (final c in _clients) {
      _close(c);
    }
    _clients.clear();
    _listening.clear();
    _fc = null;
    code = null;
    members.clear();
    chat.clear();
    selected = null;
    _clearRoute();
    await Store.set('code', null);
    await Store.set('sharing', '0');
    setLinkCode('');
    notifyListeners();
  }

  /* =================================================================== */
  /*                                Связь                                */
  /* =================================================================== */

  /// Отключиться окончательно: сначала выключаем автопереподключение, иначе библиотека
  /// попытается переподключиться к уже закрытому клиенту и бросит ошибку
  void _close(MqttClient c) {
    try {
      c.autoReconnect = false;
      c.disconnect();
    } catch (_) {}
  }

  bool _connected(MqttClient c) =>
      c.connectionStatus?.state == MqttConnectionState.connected;

  void _connect() {
    for (final c in _clients) {
      _close(c);
    }
    _clients.clear();
    _listening.clear();
    for (final b in brokers) {
      final c = makeMqttClient(
        'wss://${b.host}${b.path}',
        b.port,
        'sr_${myId}_${rid(6).toLowerCase()}',
      );
      c.logging(on: false);
      c.keepAlivePeriod = 30;
      c.autoReconnect = true;
      c.onConnected = () => _onConnected(c, first: true);
      c.onAutoReconnected = () => _onConnected(c, first: false);
      c.onDisconnected = _dirty;
      _clients.add(c);
      _dial(c, base);
    }
  }

  // Подключаться, пока не получится (сервер может быть недоступен)
  Future<void> _dial(MqttClient c, String? b) async {
    while (_clients.contains(c) && base == b) {
      try {
        await c.connect();
        if (_connected(c)) return;
      } catch (_) {}
      // после неудачной попытки — просто закрыть соединение (автопереподключение остаётся)
      try {
        c.disconnect();
      } catch (_) {}
      await Future.delayed(const Duration(seconds: 5));
    }
  }

  void _onConnected(MqttClient c, {required bool first}) {
    if (!_listening.contains(c) && c.updates != null) {
      _listening.add(c);
      c.updates!.listen((list) {
        for (final r in list) {
          final msg = r.payload;
          if (msg is! MqttPublishMessage) continue;
          final bytes = msg.payload.message;
          _onMessage(
            r.topic ?? '',
            bytes == null ? '' : String.fromCharCodes(bytes),
          );
        }
      });
    }
    if (first) {
      for (final t in ['$base/m/+', '$base/a/+', '$base/c/+/+', '$base/p/+']) {
        c.subscribe(t, MqttQos.atLeastOnce);
      }
    }
    announce(); // своё состояние
    _publishAvatar([c]); // своё фото
    _publishPlaces([c]); // места семьи (чтобы не пропали с сервера)
    _flushChat([c]); // сообщения, написанные без связи
    _dirty();
  }

  /// Опубликовать с флагом retain и сроком хранения (сек)
  void _pub(MqttClient c, String topic, String payload, int expiry) {
    if (!_connected(c)) return;
    try {
      final buf = typed.Uint8Buffer()..addAll(payload.codeUnits);
      final msg = MqttPublishMessage()
          .toTopic(topic)
          .withQos(MqttQos.atLeastOnce)
          .withMessageExpiryInterval(expiry)
          .publishData(buf);
      msg.header!.retain = true;
      c.publishUserMessage(msg);
    } catch (_) {}
  }

  /* ---------- Входящие ---------- */

  Future<void> _onMessage(String topic, String payload) async {
    final b = base, fc = _fc;
    if (b == null || fc == null || !topic.startsWith('$b/')) return;
    final parts = topic.substring(b.length + 1).split('/');
    if (parts.length == 3 && parts[0] == 'c') {
      return _onChat(parts[1], parts[2], payload);
    }
    if (parts.length != 2) return;
    final kind = parts[0], id = parts[1];

    // Пустое сообщение может прислать кто угодно, кто видит сервер, — не доверяем
    if (payload.isEmpty) return;
    if (kind == 'a') return _onAvatar(id, payload, b);
    if (kind == 'p') return _onPlace(id, payload, b);
    if (kind != 'm') return;

    final m = await fc.unseal(payload);
    if (base != b || m == null || m['id'] != id || m['ts'] is! num) return;
    if (id == myId) return; // своё состояние знаем сами
    final ts = (m['ts'] as num).toInt();
    final old = members[id];
    if (old != null && old.ts > ts) return; // пришло старое

    if (m['left'] == true) {
      // участник вышел из семьи
      members.remove(id);
      lastKnown.remove(id);
      avatars.remove(id);
      geo.addr.remove(id);
      if (selected == id) {
        selected = null;
        _clearRoute();
      }
      _dirty();
      return;
    }

    final mem = Member.parse(m, id);
    if (mem == null) return;
    members[id] = mem;
    if (mem.hasPos) lastKnown[id] = (p: mem.pos!, ts: mem.ts);
    _addTrail(mem);
    _dirty();
  }

  Future<void> _onAvatar(String id, String payload, String b) async {
    if (id == myId || payload.length > avaMax * 1.5) return;
    final a = await _fc?.unseal(payload);
    if (base != b || a == null || a['id'] != id || a['ts'] is! num) return;
    final ts = (a['ts'] as num).toInt();
    if ((avatars[id]?.ts ?? -1) > ts) return;
    final img = a['img'];
    if (img == '') {
      avatars.remove(id);
    } else if (img is String && img.length <= avaMax && avaRe.hasMatch(img)) {
      avatars[id] = (img: img, ts: ts, bytes: avatarBytes(img));
    } else {
      return;
    }
    _dirty();
  }

  /* ---------- Исходящие ---------- */

  Member _myState() => Member(
    id: myId,
    name: myName,
    phone: myPhone,
    ts: now(),
    sharing: sharing,
    lat: sharing ? lastPos?.lat : null,
    lng: sharing ? lastPos?.lng : null,
    acc: sharing ? lastAcc : null,
    bat: batLevel,
    chg: batCharging,
  );

  /// Сообщить семье своё состояние
  Future<void> announce() async {
    final fc = _fc;
    if (fc == null) return;
    _lastPubAt = now();
    final s = _myState();
    members[myId] = s;
    if (s.hasPos) lastKnown[myId] = (p: s.pos!, ts: s.ts);
    _addTrail(s);
    _dirty();
    if (bgActive) {
      bgInvoke(
        'announce',
      ); // на Android состояние семье отправляет фоновая служба
      return;
    }
    final payload = await fc.seal(s.toJson());
    for (final c in _clients) {
      _pub(c, '$base/m/$myId', payload, 86400);
    }
  }

  Future<void> _publishAvatar([List<MqttClient>? targets]) async {
    final fc = _fc;
    if (fc == null) return;
    final payload = await fc.seal({
      'id': myId,
      'img': myAvatar,
      'ts': avatarTs,
    });
    for (final c in targets ?? _clients) {
      _pub(c, '$base/a/$myId', payload, 30 * 86400);
    }
  }

  /* =================================================================== */
  /*                         Профиль и настройки                          */
  /* =================================================================== */

  Future<void> setAvatar(String data) async {
    myAvatar = data;
    myAvatarBytes = avatarBytes(data);
    avatarTs = now();
    await Store.set('avatar', data.isEmpty ? null : data);
    await Store.set('avatarTs', '$avatarTs');
    await _publishAvatar();
    _dirty();
  }

  Future<void> setTheme(ThemeMode m) async {
    themeMode = m;
    await Store.set('theme', switch (m) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      _ => null,
    });
    notifyListeners();
  }

  Future<void> setRadius(int r) async {
    radius = r;
    alerts.reset();
    await Store.set('radius', '$r');
    _dirty();
  }

  Future<void> setAllPairs(bool v) async {
    allPairs = v;
    await Store.set('allPairs', v ? '1' : '0');
    _dirty();
  }

  void setTab(int t) {
    if (t == tab) return;
    tab = t;
    Store.set('tab', '$t');
    bgInvoke('chatVisible', {'on': t == 1 && foreground});
    if (t == 1) markRead();
    notifyListeners();
  }

  /// Фото участника (байты) или null
  Uint8List? avatarOf(String id) =>
      id == myId ? myAvatarBytes : avatars[id]?.bytes;
  String avatarKey(String id) =>
      id == myId ? '$avatarTs' : '${avatars[id]?.ts}';

  /* =================================================================== */
  /*                          Моя геолокация                              */
  /* =================================================================== */

  Future<void> startSharing() async {
    final err = await ensureLocation();
    if (err != null) {
      toast(err);
      await stopSharing();
      return;
    }
    await Store.set('sharing', '1');
    if (bgSupported) {
      await bgStart(location: true); // перезапуск службы с типом «геолокация»
      if (bgActive) {
        sharing = true;
        bgInvoke('sharing', {'on': true});
        announce();
        return;
      }
    }
    await _posSub?.cancel();
    sharing = true;
    _posSub = positionStream().listen(
      (p) {
        final pos = (lat: p.latitude, lng: p.longitude);
        final moved = lastPos == null || dist(lastPos!, pos) >= 15;
        lastPos = pos;
        lastAcc = p.accuracy.round();
        if (moved || now() - _lastPubAt > 15000) announce();
      },
      onError: (e) {
        if (e is PermissionDeniedException) {
          stopSharing();
          toast(
            'Доступ к геолокации запрещён. Разрешите его в настройках телефона и включите передачу ещё раз.',
          );
        }
      },
    );
    _hb?.cancel();
    _hb = Timer.periodic(heartbeat, (_) {
      if (lastPos != null) announce();
    });
    await Store.set('sharing', '1');
    keepAwake(true);
    announce();
  }

  Future<void> stopSharing({bool announceIt = true}) async {
    bgInvoke('sharing', {'on': false});
    await _posSub?.cancel();
    _posSub = null;
    sharing = false;
    lastPos = null;
    _hb?.cancel();
    await Store.set('sharing', '0');
    keepAwake(false);
    if (announceIt) announce();
    _dirty();
  }

  /// Моя позиция: из передачи или недавнего разового определения
  Pos? get myPos =>
      lastPos ??
      (_oneShot != null && now() - _oneShotAt < 120000 ? _oneShot : null);

  Future<Pos?> _posOnce() async {
    final p = await positionOnce();
    if (p != null) {
      _oneShot = p;
      _oneShotAt = now();
    }
    return p;
  }

  /* =================================================================== */
  /*                         Адреса и «рядом»                             */
  /* =================================================================== */

  void _wantAddresses() {
    for (final e in lastKnown.entries) {
      if (members.containsKey(e.key)) geo.want(e.key, e.value.p);
    }
  }

  String? addrText(String id) {
    final p = lastKnown[id], a = geo.addr[id];
    if (p == null) return null;
    if (a?.text != null) return a!.text;
    if (a?.failed == true) {
      return 'не удалось определить (${p.p.lat.toStringAsFixed(5)}, ${p.p.lng.toStringAsFixed(5)})';
    }
    return 'определяется…';
  }

  // Уведомления «рядом», «места», «батарея». На Android их присылает фоновая служба —
  // тогда окно не дублирует; на сайте — присылает окно.
  void _runAlerts() {
    final list = alerts.update(
      members: members.values,
      places: places.values,
      myId: myId,
      radius: radius,
      allPairs: allPairs,
    );
    if (bgActive) return;
    for (final a in list) {
      notify(a.title, a.body, urgent: a.urgent);
    }
  }

  /* =================================================================== */
  /*                       Карточка и маршрут                             */
  /* =================================================================== */

  void openMember(String id) {
    if (!members.containsKey(id)) return;
    if (selected != id) _clearRoute();
    selected = id;
    setTab(0);
    final p = lastKnown[id];
    if (p != null) {
      mapCmds.add((center: p.p, zoom: mapZoom < 15 ? 15 : mapZoom, fit: null));
    }
    notifyListeners();
  }

  void closeMember() {
    selected = null;
    _clearRoute();
    notifyListeners();
  }

  void _clearRoute() {
    _routeSeq++;
    route = null;
  }

  void clearRoute() {
    _clearRoute();
    notifyListeners();
  }

  Future<void> buildRoute(String mode) async {
    final id = selected;
    final target = id == null ? null : lastKnown[id];
    if (id == null || target == null || id == myId) return;
    _clearRoute();
    final seq = _routeSeq;
    final r = route = RouteState(id: id, mode: mode);
    notifyListeners();

    final from = myPos ?? await _posOnce();
    if (seq != _routeSeq) return;
    if (from == null) {
      route = null;
      toast(
        'Не удалось определить ваше местоположение. Разрешите доступ к геолокации или откройте маршрут в Яндекс/Google Картах.',
      );
      notifyListeners();
      return;
    }
    await _drawRoute(r, from, lastKnown[id]?.p ?? target.p, fit: true);
  }

  Future<void> _drawRoute(
    RouteState r,
    Pos from,
    Pos to, {
    required bool fit,
  }) async {
    final seq = _routeSeq;
    if (r.points == null) r.info = 'Строим маршрут…';
    notifyListeners();
    final res = await fetchRoute(from, to, r.mode);
    if (seq != _routeSeq || route != r) {
      return; // маршрут успели сменить или убрать
    }
    if (res != null) {
      r.points = res.points;
      r.straight = false;
      r.info =
          '${r.mode == 'car' ? 'На машине' : 'Пешком'}: ${fmtDist(res.meters)} · ${fmtDur(res.seconds)}';
    } else {
      r.points = [LatLng(from.lat, from.lng), LatLng(to.lat, to.lng)];
      r.straight = true;
      r.info =
          'Не удалось построить маршрут по дорогам — показано направление по прямой (${fmtDist(dist(from, to))}). '
          'Откройте маршрут в Яндекс или Google Картах.';
    }
    r.from = from;
    r.to = to;
    r.at = now();
    if (fit) mapCmds.add((center: null, zoom: null, fit: r.points));
    notifyListeners();
  }

  // Кто-то из двоих сдвинулся больше чем на 100 м — перестроить (не чаще раза в 30 с)
  void _refreshRoute() {
    final r = route;
    if (r == null || r.at == 0 || now() - r.at < 30000) return;
    final to = lastKnown[r.id]?.p, from = myPos;
    if (to != null &&
        from != null &&
        (dist(to, r.to!) > 100 || dist(from, r.from!) > 100)) {
      r.at = now();
      _drawRoute(r, from, to, fit: false);
    }
  }

  /* =================================================================== */
  /*                                 Чат                                  */
  /* =================================================================== */

  String get _chatKey => 'chat_${base!.substring(base!.length - 16)}';
  bool _tooOld(int ts) => now() - ts > chatTtl * 1000;

  void _loadChat() {
    chat.clear();
    _chatDeleted.clear();
    _chatSeen.clear();
    try {
      for (final j in (jsonDecode(Store.get(_chatKey) ?? '[]') as List)) {
        final m = ChatMsg.parse(Map<String, dynamic>.from(j as Map));
        if (m != null && !_tooOld(m.ts)) chat[m.id] = m;
      }
    } catch (_) {}
    try {
      (jsonDecode(Store.get('${_chatKey}_del') ?? '{}') as Map).forEach((k, v) {
        if (v is num && !_tooOld(v.toInt())) {
          _chatDeleted[k as String] = v.toInt();
        }
      });
    } catch (_) {}
    // Первый вход в эту семью: старая переписка не считается непрочитанной
    final read = Store.get('${_chatKey}_read');
    chatRead = read == null ? now() : int.tryParse(read) ?? 0;
    if (read == null) Store.set('${_chatKey}_read', '$chatRead');
  }

  void _saveChat() {
    _saveTimer ??= Timer(const Duration(milliseconds: 400), _saveChatNow);
  }

  void _saveChatNow() {
    _saveTimer?.cancel();
    _saveTimer = null;
    if (base == null) return;
    final all = chat.values.where((m) => !_tooOld(m.ts)).toList()
      ..sort((a, b) => a.ts.compareTo(b.ts));
    final keep = all.length > chatKeep
        ? all.sublist(all.length - chatKeep)
        : all;
    if (keep.length < chat.length) {
      chat
        ..clear()
        ..addEntries(keep.map((m) => MapEntry(m.id, m)));
    }
    Store.set(
      _chatKey,
      jsonEncode([for (final m in keep) m.toJson(withPending: true)]),
    );
    Store.set('${_chatKey}_del', jsonEncode(_chatDeleted));
  }

  Future<void> _forgetChat() async {
    for (final k in ['', '_del', '_read']) {
      await Store.set('$_chatKey$k', null);
    }
    chat.clear();
    _chatDeleted.clear();
  }

  /// Сообщения по времени
  List<ChatMsg> get chatSorted =>
      chat.values.toList()..sort((a, b) => a.ts.compareTo(b.ts));

  int get unread =>
      chat.values.where((m) => m.from != myId && m.ts > chatRead).length;

  void markRead() {
    if (tab != 1 || !foreground) return;
    var last = chatRead;
    for (final m in chat.values) {
      if (m.ts > last) last = m.ts;
    }
    if (last > chatRead) {
      chatRead = last;
      Store.set('${_chatKey}_read', '$chatRead');
    }
  }

  String _topicOf(String from, String id) => '$base/c/$from/$id';

  /// Отправить сообщение. type: text | loc | sos
  Future<void> sendChat(String type, String text, [Pos? pos]) async {
    if (_fc == null) return;
    final t = text.trim();
    final m = ChatMsg(
      id: rid(12),
      from: myId,
      name: myName,
      ts: now(),
      type: type,
      text: t.length > chatMax ? t.substring(0, chatMax) : t,
      lat: pos?.lat,
      lng: pos?.lng,
      pending: true, // часики, пока не ушло
    );
    chat[m.id] = m;
    _saveChat();
    notifyListeners();
    await _flushChat();
  }

  // Отправить всё, что не ушло, и повторить свои метки удаления
  Future<void> _flushChat([List<MqttClient>? targets]) async {
    final fc = _fc, b = base;
    if (fc == null) return;
    final live = (targets ?? _clients).where(_connected).toList();
    if (live.isEmpty) return;
    var changed = false;
    for (final m in chat.values.toList()) {
      if (!m.pending || m.from != myId) continue;
      final payload = await fc.seal(m.toJson());
      if (base != b) return;
      for (final c in live) {
        _pub(c, _topicOf(myId, m.id), payload, chatTtl);
      }
      m.pending = false;
      changed = true;
    }
    for (final e in _chatDeleted.entries.toList()) {
      if (!e.key.startsWith('$myId:')) continue;
      final id = e.key.substring(myId.length + 1);
      final payload = await fc.seal({
        'id': id,
        'from': myId,
        'ts': e.value,
        'type': 'del',
        'text': '',
      });
      if (base != b) return;
      for (final c in live) {
        _pub(c, _topicOf(myId, id), payload, chatTtl);
      }
    }
    if (changed) {
      _saveChat();
      notifyListeners();
    }
  }

  /// Удалить своё сообщение у всех (зашифрованная метка удаления)
  Future<void> deleteMsg(String id) async {
    final m = chat[id];
    if (m == null || m.from != myId || _fc == null) return;
    chat.remove(id);
    _chatDeleted['$myId:$id'] = now();
    _saveChatNow();
    notifyListeners();
    if (m.pending) return;
    final payload = await _fc!.seal({
      'id': id,
      'from': myId,
      'ts': now(),
      'type': 'del',
      'text': '',
    });
    for (final c in _clients) {
      _pub(c, _topicOf(myId, id), payload, chatTtl);
    }
  }

  Future<void> sendLocation() async {
    final p = myPos ?? await _posOnce();
    if (p == null) {
      toast(
        'Не удалось определить ваше местоположение. Разрешите доступ к геолокации.',
      );
      return;
    }
    await sendChat('loc', 'Моё местоположение', p);
  }

  /// SOS: тревога всей семье с местоположением; включаем передачу, чтобы семья видела и дальше
  Future<void> sendSOS() async {
    final p = myPos ?? await _posOnce();
    await sendChat('sos', 'Нужна помощь!', p);
    if (!sharing) await startSharing();
    setTab(1);
  }

  Future<void> _onChat(String sender, String msgId, String payload) async {
    final fc = _fc, b = base;
    if (fc == null || payload.isEmpty || payload.length > 12000) {
      return; // пустым не доверяем
    }
    final delKey = '$sender:$msgId';
    if (_chatDeleted.containsKey(delKey)) return; // удалено — не «воскрешаем»
    if (_chatSeen[msgId] == payload) return; // та же посылка со второго сервера
    _chatSeen[msgId] = payload;

    final m = await fc.unseal(payload);
    if (base != b || m == null || m['id'] != msgId || m['from'] != sender) {
      return;
    }

    if (m['type'] == 'del' && m['ts'] is num) {
      // метка удаления (зашифрована кодом семьи — значит, от члена семьи)
      _chatDeleted[delKey] = (m['ts'] as num).toInt();
      chat.remove(msgId);
      _saveChat();
      _dirty();
      return;
    }

    final msg = ChatMsg.parse(m);
    if (msg == null ||
        _tooOld(msg.ts) ||
        chat.containsKey(msgId) ||
        _chatDeleted.containsKey(delKey)) {
      return;
    }
    msg.pending = false;
    chat[msgId] = msg;
    _saveChat();

    // Свежее сообщение от родных — уведомить
    if (msg.from != myId &&
        now() - msg.ts < 10 * 60 * 1000 &&
        msg.ts > chatRead) {
      if (msg.type == 'sos') {
        sos = msg;
        if (!bgActive) {
          notify(
            'SOS: ${msg.name}',
            'Нужна помощь! Откройте приложение, чтобы увидеть, где он.',
            urgent: true,
          );
        }
      } else if (!bgActive && (tab != 1 || !foreground)) {
        notify(
          msg.name,
          msg.type == 'loc' ? 'Отправил(а) местоположение' : msg.text,
        );
      }
    }
    markRead();
    _dirty();
  }

  /// Показать место из сообщения на карте (временная метка на минуту)
  void showOnMap(ChatMsg m) {
    if (!m.hasPos) return;
    ping = m;
    setTab(0);
    mapCmds.add((center: (lat: m.lat!, lng: m.lng!), zoom: 16, fit: null));
    Timer(const Duration(minutes: 1), () {
      if (ping == m) {
        ping = null;
        notifyListeners();
      }
    });
    notifyListeners();
  }

  void dismissSos() {
    sos = null;
    notifyListeners();
  }

  /* =================================================================== */
  /*                       Места, путь, служба                           */
  /* =================================================================== */

  String get _famKey => base!.substring(base!.length - 16);

  void _loadPlacesAndTrails() {
    try {
      for (final j
          in (jsonDecode(Store.get('places_$_famKey') ?? '[]') as List)) {
        final p = Place.parse(Map<String, dynamic>.from(j as Map));
        if (p != null) places[p.id] = p;
      }
    } catch (_) {}
    try {
      (jsonDecode(Store.get('trails_$_famKey') ?? '{}') as Map).forEach((
        id,
        list,
      ) {
        var t = <TrailPt>[];
        for (final x in list as List) {
          t = addTrail(t, (
            lat: (x[0] as num).toDouble(),
            lng: (x[1] as num).toDouble(),
            ts: (x[2] as num).toInt(),
          ));
        }
        if (t.isNotEmpty) trails[id as String] = t;
      });
    } catch (_) {}
  }

  void _savePlaces() => Store.set(
    'places_$_famKey',
    jsonEncode([for (final p in places.values) p.toJson()]),
  );

  // Путь за сегодня: точка — если сдвинулся; сохраняем раз в 10 секунд
  void _addTrail(Member m) {
    if (!m.hasPos || !m.sharing) return;
    final t = addTrail(trails[m.id] ?? const [], (
      lat: m.lat!,
      lng: m.lng!,
      ts: m.ts,
    ));
    trails[m.id] = t;
    _trailTimer ??= Timer(const Duration(seconds: 10), () {
      _trailTimer = null;
      if (base == null) return;
      Store.set(
        'trails_$_famKey',
        jsonEncode({
          for (final e in trails.entries)
            e.key: [
              for (final p in e.value) [p.lat, p.lng, p.ts],
            ],
        }),
      );
    });
  }

  /// Скорость участника, км/ч (null — стоит на месте или данных мало)
  double? speedKmh(String id) {
    final v = speedOf(trails[id] ?? const []);
    return v == null ? null : v * 3.6;
  }

  /// В каком месте сейчас участник
  Place? placeOf(Member m) => AlertEngine.placeOf(m, places.values);

  void toggleTrail(String id) {
    trailFor = trailFor == id ? null : id;
    final t = trails[id];
    if (trailFor != null && t != null && t.length >= 2) {
      mapCmds.add((
        center: null,
        zoom: null,
        fit: [for (final p in t) LatLng(p.lat, p.lng)],
      ));
    }
    notifyListeners();
  }

  Future<void> _onPlace(String id, String payload, String b) async {
    final m = await _fc?.unseal(payload);
    if (base != b || m == null || m['id'] != id || m['ts'] is! num) return;
    final ts = (m['ts'] as num).toInt();
    if (m['del'] == true) {
      if ((places[id]?.ts ?? 0) <= ts) places.remove(id);
      _placeDeleted[id] = ts;
    } else {
      final p = Place.parse(m);
      if (p == null ||
          p.id != id ||
          (_placeDeleted[id] ?? -1) >= p.ts ||
          (places[id]?.ts ?? -1) >= p.ts) {
        return;
      }
      places[id] = p;
    }
    _savePlaces();
    _dirty();
  }

  Future<void> _publishPlace(Place p, [List<MqttClient>? targets]) async {
    final payload = await _fc!.seal(p.toJson());
    for (final c in targets ?? _clients) {
      _pub(c, '$base/p/${p.id}', payload, 365 * 86400);
    }
  }

  Future<void> _publishPlaces([List<MqttClient>? targets]) async {
    if (_fc == null) return;
    for (final p in places.values.toList()) {
      await _publishPlace(p, targets);
    }
  }

  /// Добавить место: имя, точка, радиус (м)
  Future<void> addPlace(String name, Pos at, int r) async {
    if (_fc == null || name.trim().isEmpty) return;
    final p = Place(
      id: rid(12),
      name: name.trim(),
      lat: at.lat,
      lng: at.lng,
      r: r,
      by: myId,
      ts: now(),
    );
    places[p.id] = p;
    alerts.reset(); // новое место: текущее положение — без уведомлений
    _savePlaces();
    notifyListeners();
    await _publishPlace(p);
  }

  Future<void> removePlace(String id) async {
    if (_fc == null || !places.containsKey(id)) return;
    places.remove(id);
    final ts = now();
    _placeDeleted[id] = ts;
    _savePlaces();
    notifyListeners();
    final payload = await _fc!.seal({
      'id': id,
      'del': true,
      'ts': ts,
      'by': myId,
    });
    for (final c in _clients) {
      _pub(c, '$base/p/$id', payload, 30 * 86400);
    }
  }

  /// Позиция от фоновой службы (Android): для своей точки на карте, маршрутов, расстояний
  void _onBgPos(Map<String, dynamic>? e) {
    if (e == null || e['lat'] is! num || e['lng'] is! num) return;
    lastPos = (
      lat: (e['lat'] as num).toDouble(),
      lng: (e['lng'] as num).toDouble(),
    );
    lastAcc = (e['acc'] as num?)?.round();
    final s = _myState();
    members[myId] = s;
    if (s.hasPos) lastKnown[myId] = (p: s.pos!, ts: s.ts);
    _addTrail(s);
    _dirty();
  }

  /// Приложение на экране или свёрнуто
  void setForeground(bool v) {
    foreground = v;
    bgInvoke('chatVisible', {'on': v && tab == 1});
    if (v) markRead();
  }

  /// Ссылка-приглашение
  String inviteText() {
    final c = pretty(code ?? '');
    final site = kIsWeb
        ? pageUrl()
        : siteUrl; // в браузере — адрес этого же сайта
    final link = site.isNotEmpty ? '\nОткрыть: $site#$c' : '';
    return 'Присоединяйся к нашей семье в приложении «$appName».\nКод семьи: $c$link';
  }
}
