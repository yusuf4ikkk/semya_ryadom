// =============================================================================
// social_logic.dart — группы, игры, маршруты до мест и помощник.
//
//   <base>/gr/<id> — группа (ключом семьи): название, участники и для каждого —
//                    «конверт» с ключом группы, запечатанный ключом личного чата
//   <base>/gm/<id> — игра (ключом семьи): кто играет и все ходы
// =============================================================================

part of 'app_state.dart';

extension SocialLogic on AppState {
  /* =================================================================== */
  /*                                Группы                                */
  /* =================================================================== */

  /// Открытый ключ участника (свой — из keyring)
  String? pkOf(String id) => id == myId ? keys?.publicKey : members[id]?.pk;

  /// Кого можно добавить в группу или позвать в личный чат (у них новая версия)
  List<Member> get reachable => [
    for (final m in members.values)
      if (m.id != myId && Keyring.validPk(m.pk)) m,
  ];

  /// Завернуть ключ группы для участника (ключом нашего личного чата)
  Future<({String by, String k})?> _wrap(
    String groupId,
    List<int> gk,
    String member,
  ) async {
    final box = await keys?.dm(member, pkOf(member));
    if (box == null) return null;
    return (by: myId, k: await box.seal({'g': groupId, 'k': base64Encode(gk)}));
  }

  /// Создать группу из выбранных участников. Возвращает id переписки.
  Future<String?> createGroup(String name, List<String> memberIds) async {
    if (_fc == null || keys == null || name.trim().isEmpty) return null;
    final id = rid(10), gk = KeyBox.randomKey();
    final ids = {myId, ...memberIds}.toList();
    final wrapped = <String, ({String by, String k})>{};
    for (final m in ids) {
      final w = await _wrap(id, gk, m);
      if (w != null) wrapped[m] = w;
    }
    final g = Group(
      id: id,
      name: name.trim(),
      owner: myId,
      members: [
        for (final m in ids)
          if (wrapped.containsKey(m)) m,
      ],
      ts: now(),
      keys: wrapped,
    );
    groups[id] = g;
    _groupKeys[id] = KeyBox.fromBytes(gk);
    await _publishGroup(g);
    _changed();
    return g.conv;
  }

  /// Добавить участников в группу (может любой участник группы — у него есть ключ)
  Future<void> addToGroup(String groupId, List<String> memberIds) async {
    final g = groups[groupId], gk = _groupKeyBytes[groupId];
    if (g == null || gk == null) return;
    final keysMap = Map.of(g.keys);
    final mem = [...g.members];
    for (final m in memberIds) {
      if (mem.contains(m)) continue;
      final w = await _wrap(groupId, gk, m);
      if (w == null) continue;
      keysMap[m] = w;
      mem.add(m);
    }
    final ng = Group(
      id: g.id,
      name: g.name,
      owner: g.owner,
      members: mem,
      ts: now(),
      keys: keysMap,
    );
    groups[groupId] = ng;
    await _publishGroup(ng);
    _changed();
  }

  /// Выйти из группы
  Future<void> leaveGroup(String groupId) async {
    final g = groups[groupId];
    if (g == null) return;
    final ng = Group(
      id: g.id,
      name: g.name,
      owner: g.owner,
      members: [
        for (final m in g.members)
          if (m != myId) m,
      ],
      ts: now(),
      keys: Map.of(g.keys)..remove(myId),
    );
    groups[groupId] = ng;
    if (openConv == g.conv) openConv = null;
    await _publishGroup(ng);
    _changed();
  }

  Future<void> _publishGroup(Group g) async {
    final payload = await _fc!.seal(g.toJson());
    for (final c in _clients) {
      _pub(c, '$base/gr/${g.id}', payload, 365 * 86400);
    }
  }

  // Байты ключей групп (чтобы заворачивать новым участникам)
  static final _keyBytes = Expando<Map<String, List<int>>>();
  Map<String, List<int>> get _groupKeyBytes => _keyBytes[this] ??= {};

  Future<void> _onGroup(String id, String payload, String b) async {
    final m = await _fc?.unseal(payload);
    if (base != b || m == null || m['id'] != id) return;
    final g = Group.parse(m);
    if (g == null || (groups[id]?.ts ?? -1) > g.ts) return;
    groups[id] = g;
    // Мой «конверт» — достать ключ группы
    final mine = g.keys[myId];
    if (g.members.contains(myId) &&
        mine != null &&
        !_groupKeys.containsKey(id)) {
      final box = await keys?.dm(mine.by, pkOf(mine.by));
      final k = box == null ? null : await box.unseal(mine.k);
      if (k != null && k['g'] == id && k['k'] is String) {
        final bytes = base64Decode(k['k'] as String);
        if (bytes.length == 32) {
          _groupKeys[id] = KeyBox.fromBytes(bytes);
          _groupKeyBytes[id] = bytes;
          _retryUndecoded();
        }
      }
    }
    _dirty();
  }

  /* =================================================================== */
  /*                                 Игры                                 */
  /* =================================================================== */

  /// Позвать сыграть: игра + приглашение в переписку
  Future<void> newGame(String kind, String opponent, String conv) async {
    if (_fc == null) return;
    final g = Game(
      id: rid(10),
      kind: kind,
      x: myId,
      o: opponent,
      moves: [],
      ts: now(),
      conv: conv,
    );
    games[g.id] = g;
    await _publishGame(g);
    await sendChat(
      conv,
      'game',
      '${gameName(kind)}: давай сыграем!',
      game: g.id,
    );
  }

  /// Сделать ход (если мой ход и он допустим)
  Future<void> move(String gameId, int m) async {
    final g = games[gameId];
    if (g == null || g.turn != myId || !g.canMove(m)) return;
    final ng = Game(
      id: g.id,
      kind: g.kind,
      x: g.x,
      o: g.o,
      moves: [...g.moves, m],
      ts: now(),
      conv: g.conv,
    );
    games[gameId] = ng;
    _changed();
    await _publishGame(ng);
  }

  /// Сыграть ещё раз (ходит первым тот, кто проиграл / второй игрок)
  Future<void> rematch(String gameId) async {
    final g = games[gameId];
    if (g == null) return;
    final other = g.x == myId ? g.o : g.x;
    await newGame(g.kind, other, g.conv);
  }

  Future<void> _publishGame(Game g) async {
    final payload = await _fc!.seal(g.toJson());
    for (final c in _clients) {
      _pub(c, '$base/gm/${g.id}', payload, 30 * 86400);
    }
  }

  Future<void> _onGame(String id, String payload, String b) async {
    final m = await _fc?.unseal(payload);
    if (base != b || m == null || m['id'] != id) return;
    final g = Game.parse(m);
    if (g == null || !g.valid) return;
    final old = games[id];
    // Принимаем только продолжение партии (ходы не переписываются задним числом)
    if (old != null) {
      if (g.moves.length <= old.moves.length) return;
      for (var i = 0; i < old.moves.length; i++) {
        if (g.moves[i] != old.moves[i]) return;
      }
    }
    games[id] = g;
    final mine = g.x == myId || g.o == myId;
    if (mine &&
        old != null &&
        g.turn == myId &&
        !bgActive &&
        (!foreground || tab != 1)) {
      final other = members[g.x == myId ? g.o : g.x]?.name ?? 'Соперник';
      notify('Ваш ход: ${gameName(g.kind)}', '$other сделал(а) ход');
    }
    _dirty();
  }

  /// Мои игры (новые сверху)
  List<Game> get myGames =>
      games.values.where((g) => g.x == myId || g.o == myId).toList()
        ..sort((a, b) => b.ts.compareTo(a.ts));

  /* =================================================================== */
  /*                         Маршрут до места                             */
  /* =================================================================== */

  /// Построить маршрут до сохранённого места («до работы»). mode: foot | car | null — по расстоянию
  Future<void> routeToPlace(Place p, [String? mode]) async {
    final from = myPos ?? await _posOnce();
    if (from == null) {
      toast('Не удалось определить, где вы. Разрешите доступ к геолокации.');
      return;
    }
    final to = (lat: p.lat, lng: p.lng);
    final m = mode ?? (dist(from, to) > 2500 ? 'car' : 'foot');
    selected = null;
    _clearRoute();
    final r = route = RouteState(id: 'p:${p.id}', mode: m, place: p);
    setTab(0);
    await _drawRoute(r, from, to, fit: true);
  }

  /* =================================================================== */
  /*                               Помощник                              */
  /* =================================================================== */

  Future<void> setAiKey(String k) async {
    aiKey = k.trim();
    await Store.set('aikey', aiKey.isEmpty ? null : aiKey);
    _changed();
  }

  void _say(String text, [String? action]) {
    assistantLog.add((user: false, text: text, action: action));
    _changed();
  }

  /// Вопрос или команда помощнику
  Future<void> ask(String text) async {
    final t = text.trim();
    if (t.isEmpty || assistantBusy) return;
    assistantLog.add((user: true, text: t, action: null));
    _changed();

    final intent = parseIntent(
      t,
      places: places.values,
      members: members.values,
      myId: myId,
    );
    switch (intent) {
      case RouteIntent(:final place, :final mode):
        _say(
          'Строю маршрут до «${place.name}»${mode == 'foot'
              ? ' пешком'
              : mode == 'car'
              ? ' на машине'
              : ''}…',
          'map',
        );
        await routeToPlace(place, mode);
        final info = route?.info;
        if (info != null) _say(info, 'map');
        return;
      case WhereIntent(:final member):
        final last = lastKnown[member.id];
        if (last == null) {
          _say('${member.name} сейчас не делится местоположением.');
        } else {
          final place = member.active ? placeOf(member) : null;
          final speed = speedKmh(member.id);
          final what = place != null
              ? 'в «${place.name}»'
              : (speed != null ? 'в пути, ${speed.round()} км/ч' : '');
          _say(
            '${member.name} ${what.isEmpty ? '' : '$what, '}${addrText(member.id)}'
                '${member.active ? '' : ' (последнее известное место, ${ago(last.ts)})'}.',
            'member:${member.id}',
          );
        }
        return;
      case CallIntent(:final member):
        if (member.phone.isEmpty) {
          _say('У ${member.name} не указан номер.');
        } else {
          _say('Звоню: ${member.name}, ${fmtPhone(member.phone)}');
          await openExternal('tel:+${member.phone}');
        }
        return;
      case WriteIntent(:final member, :final text):
        if (member == null) {
          await sendChat('F', 'text', text);
          _say('Отправил в чат семьи: «$text»', 'chat:F');
        } else {
          final conv = Keyring.dmConv(myId, member.id);
          if (canWrite(conv)) {
            await sendChat(conv, 'text', text);
            _say('Отправил ${member.name} лично: «$text»', 'chat:$conv');
          } else {
            await sendChat('F', 'text', '${member.name}, $text');
            _say('Отправил в чат семьи: «${member.name}, $text»', 'chat:F');
          }
        }
        return;
      case WhoAtIntent(:final place):
        final here = [
          for (final m in members.values)
            if (m.active && AlertEngine.placeOf(m, [place]) != null)
              m.id == myId ? 'вы' : m.name,
        ];
        _say(
          here.isEmpty
              ? 'В «${place.name}» сейчас никого нет (из тех, кто делится местом).'
              : 'В «${place.name}»: ${here.join(', ')}.',
        );
        return;
      case BatteryIntent():
        final low = [
          for (final m in members.values)
            if (m.bat != null && m.id != myId)
              '${m.name} — ${m.bat}%${m.chg ? ' (заряжается)' : ''}',
        ];
        _say(
          low.isEmpty
              ? 'Пока нет данных о заряде родных.'
              : 'Заряд телефонов:\n${low.join('\n')}',
        );
        return;
      case HelpIntent():
        _say(assistantHelp);
        return;
      case TimeIntent():
        _say(timeAnswer(DateTime.now()));
        return;
      case DateIntent():
        _say(dateAnswer(DateTime.now()));
        return;
      case CalcIntent(:final result):
        _say(calcAnswer(result));
        return;
      case GreetIntent():
        _say(
          '${greeting(DateTime.now())} Чем помочь? Например: «где папа», «до работы», «какая погода».',
        );
        return;
      case ThanksIntent():
        _say('Пожалуйста! Обращайтесь 🙂');
        return;
      case JokeIntent():
        _say(joke(now() ~/ 1000));
        return;
      case WeatherIntent():
        assistantBusy = true;
        _changed();
        final mine = myPos;
        final report = await weatherText(
          mine ?? defaultCenter,
          where: mine != null ? 'у вас' : 'в Бишкеке',
        );
        assistantBusy = false;
        _say(report ?? 'Не удалось узнать погоду — проверьте интернет.');
        return;
      case WhereAmIIntent():
        assistantBusy = true;
        _changed();
        final pos = myPos ?? await _posOnce();
        final address = pos == null ? null : await addressOf(pos);
        assistantBusy = false;
        _say(
          pos == null
              ? 'Не получилось определить, где вы: включите геолокацию и разрешите её приложению.'
              : 'Вы здесь: ${address ?? '${pos.lat.toStringAsFixed(5)}, ${pos.lng.toStringAsFixed(5)}'}.',
          'map',
        );
        return;
      case WhoOnlineIntent():
        final online = [
          for (final m in members.values)
            if (m.active) m.id == myId ? 'вы' : m.name,
        ];
        _say(
          online.isEmpty
              ? 'Сейчас никто не делится местоположением.'
              : 'Делятся местом сейчас: ${online.join(', ')}.',
          online.isEmpty ? null : 'map',
        );
        return;
      case DistanceIntent(:final member):
        final seen = lastKnown[member.id];
        final me = myPos ?? lastKnown[myId]?.p;
        if (seen == null) {
          _say('${member.name} сейчас не делится местоположением.');
        } else if (me == null) {
          _say(
            'Чтобы посчитать расстояние, включите свою геолокацию. ${member.name} — ${addrText(member.id)}.',
            'member:${member.id}',
          );
        } else {
          final d = dist(me, seen.p);
          _say(
            d < 60
                ? '${member.name} совсем рядом с вами.'
                : '${member.name} — в ${fmtDist(d)} от вас (по прямой)'
                      '${member.active ? '' : ', последнее известное место ${ago(seen.ts)}'}.',
            'member:${member.id}',
          );
        }
        return;
      case ShareIntent(:final on):
        if (on == sharing) {
          _say(
            on
                ? 'Геолокация уже передаётся — семья видит, где вы.'
                : 'Геолокация и так не передаётся.',
          );
          return;
        }
        if (on) {
          await startSharing();
          _say(
            sharing
                ? 'Включил передачу геолокации — семья видит, где вы.'
                : 'Не получилось включить: разрешите приложению геолокацию.',
          );
        } else {
          await stopSharing();
          _say('Выключил передачу геолокации.');
        }
        return;
      case null:
        break;
    }

    // Не команда — вопрос для ИИ: свой ключ Claude, если указан, иначе бесплатный ИИ без ключа
    assistantBusy = true;
    _changed();
    final history = [
      for (final m in assistantLog.skip(
        assistantLog.length > 12 ? assistantLog.length - 12 : 0,
      ))
        (user: m.user, text: m.text),
    ];
    var res = aiKey.isEmpty
        ? await askFreeAi(history)
        : await askClaude(
            apiKey: aiKey,
            system: _assistantContext(),
            history: history,
          );
    // Claude не ответил (ключ, лимиты, связь) — пробуем бесплатный ИИ
    if (res.text == null && aiKey.isNotEmpty) {
      final free = await askFreeAi(history);
      if (free.text != null) res = free;
    }
    assistantBusy = false;
    _say(res.text ?? res.error ?? 'Не получилось ответить');
  }

  /// Что помощник знает о семье (отправляется в Claude вместе с вопросом)
  String _assistantContext() {
    final who = [
      for (final m in members.values)
        '- ${m.id == myId ? '${m.name} (это пользователь)' : m.name}: '
            '${m.active ? (placeOf(m) != null ? 'в «${placeOf(m)!.name}»' : (addrText(m.id) ?? 'место известно')) : 'не делится местом'}'
            '${m.bat != null ? ', батарея ${m.bat}%' : ''}',
    ].join('\n');
    final pl = places.values.map((p) => p.name).join(', ');
    return 'Ты — дружелюбный семейный помощник в приложении «$appName». Отвечай по-русски, коротко и по делу, '
        'без разметки Markdown. Сейчас ${hhmm(now())}.\n'
        'Члены семьи:\n$who\n'
        'Сохранённые места: ${pl.isEmpty ? 'нет' : pl}.\n'
        'Маршруты, звонки и сообщения приложение выполняет само по командам вроде «до работы», '
        '«позвони маме», «напиши семье …» — если пользователь просит такое, подскажи эту команду.';
  }
}
