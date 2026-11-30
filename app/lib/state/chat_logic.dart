// =============================================================================
// chat_logic.dart — переписки: «Семья», личные чаты и группы.
//
// Каналы (топики):
//   <base>/c/<автор>/<id>  — чат семьи (ключ семьи; как на сайте)
//   <base>/d/<чат>/<id>    — личный чат двоих (свой ключ, keyring.dart)
//   <base>/g/<группа>/<id> — группа (ключ группы)
//   <base>/r/<участник>    — «прочитано»: до какого времени он дочитал каждый чат
//   <base>/t/<чат>         — «печатает…» (не хранится на сервере)
// Удаление — зашифрованная метка (type 'del'), посторонний удалить не может.
// =============================================================================

part of 'app_state.dart';

extension ChatLogic on AppState {
  /* ---------- Хранение в телефоне ---------- */

  String get _chatKey => 'chat_$_famKey';
  bool _tooOld(int ts) => now() - ts > chatTtl * 1000;

  void _loadChat() {
    chat.clear();
    _chatDeleted.clear();
    _chatSeen.clear();
    _undecoded.clear();
    myReads.clear();
    reads.clear();
    groups.clear();
    _groupKeys.clear();
    typing.clear();
    try {
      for (final j in (jsonDecode(Store.get(_chatKey) ?? '[]') as List)) {
        final m = ChatMsg.parse(Map<String, dynamic>.from(j as Map));
        if (m != null && !_tooOld(m.ts)) chat['${m.conv}:${m.id}'] = m;
      }
    } catch (_) {}
    try {
      (jsonDecode(Store.get('${_chatKey}_del') ?? '{}') as Map).forEach((k, v) {
        if (v is num && !_tooOld(v.toInt())) {
          _chatDeleted[k as String] = v.toInt();
        }
      });
    } catch (_) {}
    try {
      (jsonDecode(Store.get('reads_$_famKey') ?? '{}') as Map).forEach((k, v) {
        if (v is num) myReads[k as String] = v.toInt();
      });
    } catch (_) {}
    // Переход со старой версии: «прочитано» чата семьи хранилось отдельно
    final oldRead = int.tryParse(Store.get('${_chatKey}_read') ?? '');
    if (oldRead != null) myReads.putIfAbsent('F', () => oldRead);
    // Первый вход в эту семью: старая переписка не считается непрочитанной
    _joinedAt = int.tryParse(Store.get('joined_$_famKey') ?? '') ?? 0;
    if (_joinedAt == 0) {
      _joinedAt = oldRead ?? now();
      Store.set('joined_$_famKey', '$_joinedAt');
    }
  }

  void _saveChat() {
    _saveTimer ??= Timer(const Duration(milliseconds: 400), _saveChatNow);
  }

  void _saveChatNow() {
    _saveTimer?.cancel();
    _saveTimer = null;
    if (base == null) return;
    // По каждой переписке — не больше последних chatKeep сообщений
    final byConv = <String, List<ChatMsg>>{};
    for (final m in chat.values) {
      if (!_tooOld(m.ts)) byConv.putIfAbsent(m.conv, () => []).add(m);
    }
    final keep = <ChatMsg>[];
    for (final list in byConv.values) {
      list.sort((a, b) => a.ts.compareTo(b.ts));
      keep.addAll(
        list.length > chatKeep ? list.sublist(list.length - chatKeep) : list,
      );
    }
    if (keep.length < chat.length) {
      chat
        ..clear()
        ..addEntries(keep.map((m) => MapEntry('${m.conv}:${m.id}', m)));
    }
    Store.set(
      _chatKey,
      jsonEncode([for (final m in keep) m.toJson(local: true)]),
    );
    Store.set('${_chatKey}_del', jsonEncode(_chatDeleted));
  }

  Future<void> _forgetChat() async {
    for (final k in ['', '_del', '_read']) {
      await Store.set('$_chatKey$k', null);
    }
    await Store.set('reads_$_famKey', null);
    chat.clear();
    _chatDeleted.clear();
  }

  /* ---------- Переписки ---------- */

  /// Собеседник в личном чате
  String? dmPeer(String conv) {
    if (!conv.startsWith('D')) return null;
    for (final id in members.keys) {
      if (id != myId && Keyring.dmConv(myId, id) == conv) return id;
    }
    return null;
  }

  /// Название переписки
  String convTitle(String conv) {
    if (conv == 'F') return 'Семья';
    if (conv.startsWith('G')) {
      return groups[conv.substring(1)]?.name ?? 'Группа';
    }
    final peer = dmPeer(conv);
    return peer == null ? 'Личный чат' : (members[peer]?.name ?? 'Личный чат');
  }

  /// Можно ли писать: личный чат — нужен открытый ключ собеседника, группа — её ключ
  bool canWrite(String conv) {
    if (conv == 'F') return true;
    if (conv.startsWith('G')) return _groupKeys.containsKey(conv.substring(1));
    final peer = dmPeer(conv);
    return peer != null && Keyring.validPk(members[peer]?.pk);
  }

  /// Шифр переписки
  Future<KeyBox?> _convBox(String conv) async {
    if (conv == 'F') return _fc;
    if (conv.startsWith('G')) return _groupKeys[conv.substring(1)];
    final peer = dmPeer(conv);
    if (peer == null) return null;
    return keys?.dm(peer, members[peer]?.pk);
  }

  String _topic(String conv, String from, String id) {
    if (conv == 'F') return '$base/c/$from/$id';
    if (conv.startsWith('G')) return '$base/g/${conv.substring(1)}/$id';
    return '$base/d/$conv/$id';
  }

  /// Сообщения переписки по времени (без реакций)
  List<ChatMsg> messagesOf(String conv) =>
      chat.values.where((m) => m.conv == conv && m.visible).toList()
        ..sort((a, b) => a.ts.compareTo(b.ts));

  /// Найти сообщение (для ответа)
  ChatMsg? msgById(String conv, String? id) =>
      id == null ? null : chat['$conv:$id'];

  /// Реакции на сообщение: вид → кто
  Map<String, List<String>> reactionsOf(String conv, String msgId) {
    final latest = <String, ChatMsg>{}; // кто → последняя его реакция
    for (final m in chat.values) {
      if (m.type == 'react' && m.conv == conv && m.re == msgId) {
        final prev = latest[m.from];
        if (prev == null || prev.ts < m.ts) latest[m.from] = m;
      }
    }
    final out = <String, List<String>>{};
    for (final m in latest.values) {
      if (m.text.isNotEmpty) out.putIfAbsent(m.text, () => []).add(m.from);
    }
    return out;
  }

  /// Список переписок для экрана «Чаты»: семья, группы, личные (последние сверху)
  List<({String conv, ChatMsg? last, int unread})> get conversations {
    final convs = <String>{'F'};
    for (final g in groups.values) {
      if (g.members.contains(myId)) convs.add(g.conv);
    }
    for (final m in chat.values) {
      if (m.conv.startsWith('D')) convs.add(m.conv);
    }
    final out = [
      for (final c in convs)
        (
          conv: c,
          last: () {
            final list = messagesOf(c);
            return list.isEmpty ? null : list.last;
          }(),
          unread: unreadIn(c),
        ),
    ];
    out.sort((a, b) {
      if (a.conv == 'F') return -1; // «Семья» всегда первая
      if (b.conv == 'F') return 1;
      return (b.last?.ts ?? 0).compareTo(a.last?.ts ?? 0);
    });
    return out;
  }

  /* ---------- Прочитано ---------- */

  int _readOf(String conv) => myReads[conv] ?? _joinedAt;

  int unreadIn(String conv) => chat.values
      .where(
        (m) =>
            m.conv == conv &&
            m.visible &&
            m.from != myId &&
            m.ts > _readOf(conv),
      )
      .length;

  /// Всего непрочитанных (счётчик на вкладке «Чат»)
  int get unread {
    var n = 0;
    for (final m in chat.values) {
      if (m.visible && m.from != myId && m.ts > _readOf(m.conv)) n++;
    }
    return n;
  }

  /// Открыть переписку (экран «Переписка»)
  void openChat(String conv) {
    openConv = conv;
    bgInvoke('chatVisible', {
      'conv': foreground ? conv : null,
    }); // служба не уведомляет об открытом чате
    markRead(conv);
    _changed();
  }

  void closeChat() {
    openConv = null;
    bgInvoke('chatVisible', {'conv': null});
    _changed();
  }

  void markRead(String conv) {
    if (!foreground) return;
    var last = _readOf(conv);
    for (final m in chat.values) {
      if (m.conv == conv && m.ts > last) last = m.ts;
    }
    if (last > (myReads[conv] ?? 0)) {
      myReads[conv] = last;
      Store.set('reads_$_famKey', jsonEncode(myReads));
      _readsTimer ??= Timer(const Duration(milliseconds: 1500), () {
        _readsTimer = null;
        _publishReads();
      });
    }
  }

  /// Отправить семье, до чего я дочитал (две синие галочки у отправителей)
  Future<void> _publishReads([List<MqttClient>? targets]) async {
    final fc = _fc;
    if (fc == null || myReads.isEmpty) return;
    final payload = await fc.seal({'id': myId, 'ts': now(), 'reads': myReads});
    for (final c in targets ?? _clients) {
      _pub(c, '$base/r/$myId', payload, 30 * 86400);
    }
  }

  Future<void> _onReads(String id, String payload, String b) async {
    if (id == myId) return;
    final m = await _fc?.unseal(payload);
    if (base != b || m == null || m['id'] != id || m['reads'] is! Map) return;
    final r = <String, int>{};
    (m['reads'] as Map).forEach((k, v) {
      if (k is String && k.length <= 40 && v is num) r[k] = v.toInt();
    });
    reads[id] = r;
    _dirty();
  }

  /// Моё сообщение прочитано (кем-то из собеседников)
  bool isRead(ChatMsg m) {
    for (final e in reads.entries) {
      if (e.key != myId && (e.value[m.conv] ?? 0) >= m.ts) return true;
    }
    return false;
  }

  /* ---------- «Печатает…» ---------- */

  /// Я печатаю — сообщить не чаще раза в 3 секунды (без хранения на сервере)
  Future<void> sendTyping(String conv) async {
    if (now() - _typingSentAt < 3000) return;
    _typingSentAt = now();
    final box = await _convBox(conv);
    if (box == null) return;
    final payload = await box.seal({'from': myId, 'ts': now(), 'conv': conv});
    final topic = '$base/t/$conv';
    for (final c in _clients.where(_connected)) {
      try {
        final msg = MqttPublishMessage()
            .toTopic(topic)
            .withQos(MqttQos.atMostOnce)
            .withMessageExpiryInterval(10)
            .publishData(typed.Uint8Buffer()..addAll(payload.codeUnits));
        c.publishUserMessage(msg);
      } catch (_) {}
    }
  }

  Future<void> _onTyping(String conv, String payload, String b) async {
    final box = await _convBox(conv);
    if (box == null) return;
    final m = await box.unseal(payload);
    if (base != b ||
        m == null ||
        m['from'] is! String ||
        m['from'] == myId ||
        m['conv'] != conv) {
      return;
    }
    typing.putIfAbsent(conv, () => {})[m['from'] as String] = now();
    _dirty();
    Timer(const Duration(seconds: 6), _dirty); // погасить «печатает…»
  }

  /// Кто сейчас печатает в переписке
  List<String> typingIn(String conv) => [
    for (final e in (typing[conv] ?? const <String, int>{}).entries)
      if (now() - e.value < 6000) members[e.key]?.name ?? '',
  ].where((n) => n.isNotEmpty).toList();

  /* ---------- Отправка ---------- */

  /// Отправить сообщение. type: text | loc | sos | react | game
  Future<void> sendChat(
    String conv,
    String type,
    String text, {
    Pos? pos,
    String? re,
    String? game,
  }) async {
    if (_fc == null) return;
    if (!canWrite(conv)) {
      toast(
        conv.startsWith('D')
            ? 'Собеседник ещё не обновил приложение — личный чат заработает, когда он откроет новую версию.'
            : 'Ключ группы ещё не получен — подождите немного.',
      );
      return;
    }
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
      re: re,
      game: game,
      conv: conv,
      pending: true, // часики, пока не ушло
    );
    chat['$conv:${m.id}'] = m;
    _saveChat();
    if (type != 'react') markRead(conv);
    _changed();
    await _flushChat();
  }

  /// Реакция на сообщение ('' — убрать)
  Future<void> react(ChatMsg target, String kind) {
    final mine = reactionsOf(
      target.conv,
      target.id,
    ).entries.where((e) => e.value.contains(myId)).map((e) => e.key);
    final same = mine.contains(kind);
    return sendChat(target.conv, 'react', same ? '' : kind, re: target.id);
  }

  // Отправить всё, что не ушло (писали без связи), и повторить свои метки удаления
  Future<void> _flushChat([List<MqttClient>? targets]) async {
    final b = base;
    if (_fc == null) return;
    final live = (targets ?? _clients).where(_connected).toList();
    if (live.isEmpty) return;
    var changed = false;
    for (final m in chat.values.toList()) {
      if (!m.pending || m.from != myId) continue;
      final box = await _convBox(m.conv);
      if (box == null) continue;
      final payload = await box.seal(m.toJson());
      if (base != b) return;
      for (final c in live) {
        _pub(c, _topic(m.conv, myId, m.id), payload, chatTtl);
      }
      m.pending = false;
      changed = true;
    }
    for (final e in _chatDeleted.entries.toList()) {
      final parts = e.key.split(':'); // чат:автор:id
      if (parts.length != 3 || parts[1] != myId) continue;
      final box = await _convBox(parts[0]);
      if (box == null) continue;
      final payload = await box.seal({
        'id': parts[2],
        'from': myId,
        'ts': e.value,
        'type': 'del',
        'text': '',
      });
      if (base != b) return;
      for (final c in live) {
        _pub(c, _topic(parts[0], myId, parts[2]), payload, chatTtl);
      }
    }
    if (changed) {
      _saveChat();
      _changed();
    }
  }

  /// Удалить своё сообщение у всех
  Future<void> deleteMsg(ChatMsg m) async {
    if (m.from != myId) return;
    chat.remove('${m.conv}:${m.id}');
    _chatDeleted['${m.conv}:$myId:${m.id}'] = now();
    _saveChatNow();
    _changed();
    if (m.pending) return;
    final box = await _convBox(m.conv);
    if (box == null) return;
    final payload = await box.seal({
      'id': m.id,
      'from': myId,
      'ts': now(),
      'type': 'del',
      'text': '',
    });
    for (final c in _clients) {
      _pub(c, _topic(m.conv, myId, m.id), payload, chatTtl);
    }
  }

  Future<void> sendLocation(String conv) async {
    final p = myPos ?? await _posOnce();
    if (p == null) {
      toast(
        'Не удалось определить ваше местоположение. Разрешите доступ к геолокации.',
      );
      return;
    }
    await sendChat(conv, 'loc', 'Моё местоположение', pos: p);
  }

  /// SOS: тревога всей семье с местоположением; включаем передачу, чтобы семья видела и дальше
  Future<void> sendSOS() async {
    final p = myPos ?? await _posOnce();
    await sendChat('F', 'sos', 'Нужна помощь!', pos: p);
    if (!sharing) await startSharing();
  }

  /* ---------- Приём ---------- */

  /// Сообщение пришло. conv — переписка; sender — автор из топика (только для чата семьи)
  Future<void> _onChatMsg(
    String conv,
    String sender,
    String msgId,
    String payload,
    String b,
  ) async {
    if (payload.isEmpty || payload.length > 12000) return; // пустым не доверяем
    if (conv.startsWith('D') && dmPeer(conv) == null) {
      // личный чат не со мной — или собеседник ещё неизвестен; ждём
      if (conv.contains(myId)) {
        _undecoded['$conv:$msgId'] = (
          conv: conv,
          sender: sender,
          id: msgId,
          payload: payload,
        );
      }
      return;
    }
    if (_chatSeen['$conv:$msgId'] == payload) {
      return; // та же посылка со второго сервера
    }

    final box = await _convBox(conv);
    if (box == null) {
      _undecoded['$conv:$msgId'] = (
        conv: conv,
        sender: sender,
        id: msgId,
        payload: payload,
      ); // ключа пока нет
      return;
    }
    final m = await box.unseal(payload);
    if (base != b || m == null || m['id'] != msgId) return;
    _chatSeen['$conv:$msgId'] = payload;
    final from = m['from'];
    if (from is! String) return;
    if (conv == 'F' && from != sender) return; // в чате семьи автор — из топика
    if (conv.startsWith('D') && from != myId && from != dmPeer(conv)) return;
    if (conv.startsWith('G') &&
        !(groups[conv.substring(1)]?.members.contains(from) ?? false)) {
      return;
    }

    final delKey = '$conv:$from:$msgId';
    if (m['type'] == 'del' && m['ts'] is num) {
      _chatDeleted[delKey] = (m['ts'] as num).toInt();
      chat.remove('$conv:$msgId');
      _saveChat();
      _dirty();
      return;
    }
    if (_chatDeleted.containsKey(delKey) || chat.containsKey('$conv:$msgId')) {
      return;
    }

    final msg = ChatMsg.parse(m);
    if (msg == null || _tooOld(msg.ts)) return;
    msg
      ..conv = conv
      ..pending = false;
    chat['$conv:$msgId'] = msg;
    _saveChat();
    typing[conv]?.remove(msg.from); // написал — уже не «печатает»

    // Свежее сообщение от родных — уведомить (на Android это делает фоновая служба)
    if (msg.from != myId &&
        msg.visible &&
        now() - msg.ts < 10 * 60 * 1000 &&
        msg.ts > _readOf(conv)) {
      if (msg.type == 'sos') {
        sos = msg;
        if (!bgActive) {
          notify(
            'SOS: ${msg.name}',
            'Нужна помощь! Откройте приложение, чтобы увидеть, где он.',
            urgent: true,
          );
        }
      } else if (!bgActive && (openConv != conv || !foreground)) {
        final where = conv == 'F'
            ? msg.name
            : (conv.startsWith('D')
                  ? '${msg.name} (лично)'
                  : '${msg.name} · ${convTitle(conv)}');
        notify(where, switch (msg.type) {
          'loc' => 'Отправил(а) местоположение',
          'game' => 'Приглашает сыграть',
          _ => msg.text,
        });
      }
    }
    if (openConv == conv) markRead(conv);
    _dirty();
  }

  /// Появился ключ (собеседника или группы) — расшифровать то, что ждало
  void _retryUndecoded() {
    if (_undecoded.isEmpty || base == null) return;
    final list = _undecoded.values.toList();
    _undecoded.clear();
    for (final u in list) {
      _onChatMsg(u.conv, u.sender, u.id, u.payload, base!);
    }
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
        _changed();
      }
    });
    _changed();
  }

  void dismissSos() {
    sos = null;
    _changed();
  }
}
