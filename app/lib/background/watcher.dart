// =============================================================================
// watcher.dart — «сторож» семьи для фоновой службы Android.
// Работает, даже когда приложение закрыто: держит связь с семьёй, присылает
// уведомления (сообщения, SOS, места, «рядом», батарея) и — если включена
// передача — отправляет семье моё местоположение.
// Без экрана и без Android-зависимостей: всё нужное передаётся снаружи,
// поэтому «сторожа» можно проверить тестом на компьютере.
// =============================================================================

import 'dart:async';

import 'package:mqtt5_client/mqtt5_client.dart';
import 'package:typed_data/typed_data.dart' as typed;

import '../core/alerts.dart';
import '../core/config.dart';
import '../core/crypto.dart';
import '../core/models.dart';
import '../core/mqtt_factory.dart';
import '../core/util.dart';

/// Мои данные для публикации (берутся из хранилища — их меняет окно приложения)
typedef MyInfo = ({
  String id,
  String name,
  String phone,
  int radius,
  bool allPairs,
});

class FamilyWatcher {
  FamilyWatcher({
    required this.info,
    required this.code,
    required this.onAlert,
    this.onStatus,
  });

  /// Свежие данные о себе (имя, номер, настройки) — перечитываются при каждой отправке
  final MyInfo Function() info;
  final String code;

  /// Показать уведомление
  final void Function(String title, String body, bool urgent) onAlert;

  /// Обновить текст постоянного уведомления службы
  final void Function(String text)? onStatus;

  FamilyCrypto? _fc;
  final _clients = <MqttClient>[];
  final _listening = <MqttClient>{};
  final members = <String, Member>{};
  final places = <String, Place>{};
  final _placeDeleted = <String, int>{};
  final _engine = AlertEngine();
  final _seenChat = <String>{};
  int _startedAt = 0;
  bool _stopped = false;

  /// Окно приложения сейчас показывает чат — уведомления о сообщениях не нужны
  bool chatVisible = false;

  // Моя позиция и батарея (если передаю)
  bool sharing = false;
  Pos? pos;
  int? acc, bat;
  bool chg = false;
  int _lastPubAt = 0;

  String get base => _fc!.topic;
  int get online => _clients.where(_connected).length;

  Future<void> start() async {
    _startedAt = now();
    _fc = await FamilyCrypto.fromCode(code);
    for (final b in brokers) {
      final c = makeMqttClient(
        'wss://${b.host}${b.path}',
        b.port,
        'srbg_${info().id}_${rid(6).toLowerCase()}',
      );
      c.logging(on: false);
      c.keepAlivePeriod = 30;
      c.autoReconnect = true;
      c.onConnected = () => _onConnected(c, first: true);
      c.onAutoReconnected = () => _onConnected(c, first: false);
      c.onDisconnected = _status;
      _clients.add(c);
      unawaited(_dial(c));
    }
  }

  Future<void> stop() async {
    _stopped = true;
    for (final c in _clients) {
      _close(c);
    }
    _clients.clear();
  }

  Future<void> _dial(MqttClient c) async {
    while (!_stopped && _clients.contains(c)) {
      try {
        await c.connect();
        if (_connected(c)) return;
      } catch (_) {}
      // после неудачной попытки — просто закрыть соединение (автопереподключение остаётся)
      try {
        c.disconnect();
      } catch (_) {}
      await Future.delayed(const Duration(seconds: 10));
    }
  }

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
      for (final t in ['$base/m/+', '$base/c/+/+', '$base/p/+']) {
        c.subscribe(t, MqttQos.atLeastOnce);
      }
    }
    if (sharing) announce();
    _status();
  }

  void _pub(String topic, String payload, int expiry) {
    for (final c in _clients.where(_connected)) {
      try {
        final msg = MqttPublishMessage()
            .toTopic(topic)
            .withQos(MqttQos.atLeastOnce)
            .withMessageExpiryInterval(expiry)
            .publishData(typed.Uint8Buffer()..addAll(payload.codeUnits));
        msg.header!.retain = true;
        c.publishUserMessage(msg);
      } catch (_) {}
    }
  }

  /// Отправить семье моё состояние (имя, номер, батарея и — если передаю — место)
  Future<void> announce() async {
    final fc = _fc;
    if (fc == null) return;
    final me = info();
    _lastPubAt = now();
    final s = Member(
      id: me.id,
      name: me.name,
      phone: me.phone,
      ts: now(),
      sharing: sharing,
      lat: sharing ? pos?.lat : null,
      lng: sharing ? pos?.lng : null,
      acc: sharing ? acc : null,
      bat: bat,
      chg: chg,
    );
    members[me.id] = s;
    _pub('$base/m/${me.id}', await fc.seal(s.toJson()), 86400);
  }

  /// Новая позиция GPS: отправляем, если сдвинулись на 15 м или прошло 15 с
  void onPosition(double lat, double lng, int accuracy) {
    final p = (lat: lat, lng: lng);
    final moved = pos == null || dist(pos!, p) >= 15;
    pos = p;
    acc = accuracy;
    if (sharing && (moved || now() - _lastPubAt > 15000)) announce();
  }

  /// Пульс: раз в минуту, даже стоя на месте
  void heartbeat() {
    if (sharing && pos != null) announce();
    _alerts(); // заодно: «нет свежих данных» у других, места
  }

  void setSharing(bool on) {
    sharing = on;
    if (!on) pos = null;
    announce();
    _status();
  }

  /// Выйти из семьи: зашифрованная отметка «вышел»
  Future<void> leave() async {
    final fc = _fc;
    if (fc == null) return;
    final me = info();
    _pub(
      '$base/m/${me.id}',
      await fc.seal({
        'id': me.id,
        'name': me.name,
        'ts': now(),
        'sharing': false,
        'left': true,
      }),
      86400,
    );
    await Future.delayed(const Duration(milliseconds: 700));
  }

  /* ---------- Входящие ---------- */

  Future<void> _onMessage(String topic, String payload) async {
    final fc = _fc;
    if (fc == null || payload.isEmpty || !topic.startsWith('$base/')) {
      return; // пустым не доверяем
    }
    final parts = topic.substring(base.length + 1).split('/');
    final me = info();

    if (parts.length == 3 && parts[0] == 'c') {
      // Сообщение чата: уведомляем о свежих сообщениях от родных (один раз)
      final msgId = parts[2];
      if (_seenChat.contains(msgId) || payload.length > 12000) return;
      final m = await fc.unseal(payload);
      if (m == null || m['id'] != msgId || m['from'] != parts[1]) return;
      final msg = m['type'] == 'del' ? null : ChatMsg.parse(m);
      if (msg == null) return;
      _seenChat.add(msgId);
      if (msg.from == me.id ||
          now() - msg.ts > 10 * 60 * 1000 ||
          msg.ts < _startedAt - 60000) {
        return;
      }
      if (msg.type == 'sos') {
        onAlert(
          'SOS: ${msg.name}',
          'Нужна помощь! Откройте приложение, чтобы увидеть, где он.',
          true,
        );
      } else if (!chatVisible) {
        onAlert(
          msg.name,
          msg.type == 'loc' ? 'Отправил(а) местоположение' : msg.text,
          false,
        );
      }
      return;
    }

    if (parts.length != 2) return;
    final kind = parts[0], id = parts[1];

    if (kind == 'm') {
      final m = await fc.unseal(payload);
      if (m == null || m['id'] != id || m['ts'] is! num || id == me.id) return;
      final old = members[id];
      if (old != null && old.ts > (m['ts'] as num)) return;
      if (m['left'] == true) {
        members.remove(id);
      } else {
        final mem = Member.parse(m, id);
        if (mem == null) return;
        members[id] = mem;
      }
      _alerts();
      _status();
    } else if (kind == 'p') {
      final m = await fc.unseal(payload);
      if (m == null || m['id'] != id || m['ts'] is! num) return;
      final ts = (m['ts'] as num).toInt();
      if (m['del'] == true) {
        if ((places[id]?.ts ?? 0) <= ts) places.remove(id);
        _placeDeleted[id] = ts;
      } else {
        final p = Place.parse(m);
        if (p == null ||
            p.id != id ||
            (_placeDeleted[id] ?? -1) >= p.ts ||
            (places[id]?.ts ?? -1) > p.ts) {
          return;
        }
        places[id] = p;
      }
      _alerts();
    }
  }

  void _alerts() {
    final me = info();
    for (final a in _engine.update(
      members: members.values,
      places: places.values,
      myId: me.id,
      radius: me.radius,
      allPairs: me.allPairs,
    )) {
      onAlert(a.title, a.body, a.urgent);
    }
  }

  void _status() {
    final others = members.keys.where((k) => k != info().id).length;
    onStatus?.call(
      online == 0
          ? 'Подключаемся к семье…'
          : sharing
          ? 'Передаёте геолокацию · в семье: ${others + 1}'
          : 'На связи с семьёй · уведомления включены',
    );
  }
}
