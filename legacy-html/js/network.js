/* ==========================================================================
   network.js — связь с семьёй через MQTT
   Каналы (топики) семьи:
     <base>/m/<id>        — состояние участника: имя, номер, координаты, заряд
     <base>/a/<id>        — фото участника (отдельно, чтобы не пересылать его каждую минуту)
     <base>/c/<id>/<msg>  — сообщения чата (каждое — отдельный топик, см. chat.js)
   Сообщения «retain»: сервер хранит последнее и сразу отдаёт его новым участникам.
   ========================================================================== */


/* ---------- Подключение ---------- */

function connect() {
  clients.forEach(c => c.end(true));
  clients = [];
  $('netState').hidden = false;

  for (const url of BROKERS) {
    const c = mqtt.connect(url, {
      protocolVersion: +store.get('proto') || 5,
      clean: true,
      keepalive: 30,
      reconnectPeriod: 5000,
      connectTimeout: 10000,
      clientId: 'sr_' + me.id + '_' + Math.random().toString(36).slice(2, 8),
    });

    c.on('connect', () => {
      c.subscribe([base + '/m/+', base + '/a/+', base + '/c/+/+'], { qos: 1 });
      netUI();
      announce();          // сообщить семье своё состояние
      publishAvatar([c]);  // и своё фото
      flushChat([c]);      // и сообщения, написанные без связи
    });
    c.on('message', (topic, payload) => onMessage(topic, payload));
    ['close', 'offline', 'error'].forEach(ev => c.on(ev, netUI));

    clients.push(c);
  }
}

// Значок «на связи / нет связи» в шапке
function netUI() {
  const n = clients.filter(c => c.connected).length;
  $('netDot').classList.toggle('on', n > 0);
  $('netText').textContent = $('netState').title = n ? 'на связи' : 'нет связи';
}


/* ---------- Входящие сообщения ---------- */

async function onMessage(topic, payload) {
  if (topic.startsWith(base + '/c/')) return onChat(topic, payload);   // сообщение чата

  const parts = topic.split('/');
  const id = parts.pop();
  const kind = parts.pop();          // 'm' — состояние, 'a' — фото
  const familyBase = base;           // запомним: вдруг пока расшифровываем, сменили семью

  if (kind === 'a') return onAvatar(id, payload, familyBase);

  // Пустое сообщение может прислать кто угодно, кто видит сервер, — не доверяем ему.
  // Выход из семьи — зашифрованная отметка { left: true }.
  if (!payload || !payload.length) return;

  const m = await unseal(dec.decode(payload));
  if (familyBase !== base || !m || m.id !== id || typeof m.ts !== 'number') return;
  if (id === me.id) return;                              // своё состояние знаем сами
  if (members[id] && members[id].ts > m.ts) return;      // пришло старое — пропускаем

  if (m.left === true) {                                 // участник вышел из семьи
    delete members[id];
    delete lastKnown[id];
    delete avatars[id];
    delete addr[id];
    if (selected === id) { selected = null; clearRoute(); }
    queueRender();
    return;
  }

  m.name = String(m.name || 'Без имени').slice(0, 24);
  m.phone = digits(m.phone);
  m.bat = Number.isFinite(m.bat) && m.bat >= 0 && m.bat <= 100 ? Math.round(m.bat) : null;
  m.chg = m.chg === true;

  setMember(m);
  queueRender();
}

async function onAvatar(id, payload, familyBase) {
  if (id === me.id) return;

  // Пустое сообщение — не доверяем (удаление фото — зашифрованное { img: '' })
  if (!payload || !payload.length || payload.length > AVA_MAX * 1.5) return;

  const a = await unseal(dec.decode(payload));
  if (familyBase !== base || !a || a.id !== id || typeof a.ts !== 'number') return;
  if (avatars[id] && avatars[id].ts > a.ts) return;      // у нас уже новее

  if (a.img === '') {
    delete avatars[id];
  } else if (typeof a.img === 'string' && a.img.length <= AVA_MAX && AVA_RE.test(a.img)) {
    avatars[id] = { img: a.img, ts: a.ts };
  } else {
    return;
  }
  queueRender();
}

// Сохранить состояние участника и запомнить его последнее место
function setMember(m) {
  members[m.id] = m;
  if (validPos(m)) lastKnown[m.id] = { lat: m.lat, lng: m.lng, ts: m.ts };
}


/* ---------- Исходящие сообщения ---------- */

// Отправить моё состояние всем серверам
async function publish(state) {
  setMember(state);
  queueRender();
  const payload = await seal(state);
  for (const c of clients) {
    if (c.connected) {
      c.publish(base + '/m/' + me.id, payload, { qos: 1, retain: true, properties: { messageExpiryInterval: 86400 } });
    }
  }
}

// Отправить моё фото (пустая строка — фото удалено)
async function publishAvatar(targets = clients) {
  if (!key) return;
  const payload = await seal({ id: me.id, img: myAvatar, ts: avatarTs });
  for (const c of targets) {
    if (c.connected) {
      c.publish(base + '/a/' + me.id, payload, { qos: 1, retain: true, properties: { messageExpiryInterval: 30 * 86400 } });
    }
  }
}

// Моё текущее состояние: имя, номер и (если передаю) координаты
function myState() {
  const s = { id: me.id, name: me.name, phone: me.phone, ts: Date.now(), sharing: watchId != null };
  if (s.sharing && lastPos) Object.assign(s, { lat: lastPos.lat, lng: lastPos.lng, acc: lastPos.acc });
  if (battery) Object.assign(s, { bat: battery.level, chg: battery.charging });   // заряд телефона
  return s;
}

// Сообщить семье своё состояние
function announce() {
  if (!key) return;
  lastPubAt = Date.now();
  publish(myState());
}

// Выйти из семьи: заменить свои записи на серверах зашифрованными отметками «вышел» и «без фото»
async function eraseMe() {
  const now = Date.now();
  const left = await seal({ id: me.id, name: me.name, ts: now, sharing: false, left: true });
  const noPhoto = await seal({ id: me.id, img: '', ts: now });
  for (const c of clients) {
    if (!c.connected) continue;
    c.publish(base + '/m/' + me.id, left, { qos: 1, retain: true, properties: { messageExpiryInterval: 86400 } });
    c.publish(base + '/a/' + me.id, noPhoto, { qos: 1, retain: true, properties: { messageExpiryInterval: 86400 } });
  }
}
