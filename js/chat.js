/* ==========================================================================
   chat.js — семейный чат и кнопка SOS
   Каждое сообщение — отдельный зашифрованный топик <base>/c/<автор>/<id>
   с флагом retain: сервер хранит его 7 дней и отдаёт всем, кто зайдёт позже.
   Удаление — пустое сообщение в тот же топик.
   В телефоне хранятся последние 300 сообщений, чтобы чат открывался сразу.
   Типы сообщений: 'text' — текст, 'loc' — моё местоположение, 'sos' — тревога.
   ========================================================================== */


/* ---------- Хранение в телефоне ---------- */

const chatKey = () => 'chat_' + base.slice(-16);

function loadChat() {
  chat = new Map();
  try {
    for (const m of JSON.parse(store.get(chatKey()) || '[]')) if (validMsg(m)) chat.set(m.id, m);
  } catch (e) {}
  chatRead = +store.get(chatKey() + '_read') || 0;
}

function saveChat() {
  const all = [...chat.values()].sort((a, b) => a.ts - b.ts);
  const keep = all.slice(-CHAT_KEEP);
  if (keep.length < all.length) chat = new Map(keep.map(m => [m.id, m]));
  store.set(chatKey(), JSON.stringify(keep));
}

// Проверка сообщения: всё, что пришло из сети, — недоверенные данные
function validMsg(m) {
  return !!m
    && typeof m.id === 'string' && /^[A-Z0-9]{6,24}$/.test(m.id)
    && typeof m.from === 'string' && /^[A-Z0-9]{4,24}$/.test(m.from)
    && typeof m.ts === 'number' && Number.isFinite(m.ts)
    && ['text', 'loc', 'sos'].includes(m.type)
    && typeof m.text === 'string' && m.text.length <= CHAT_MAX
    && (m.lat == null || validPos(m));
}

// Оставить только известные поля
function cleanMsg(m) {
  const out = { id: m.id, from: m.from, name: String(m.name || 'Без имени').slice(0, 24), ts: m.ts, type: m.type, text: m.text };
  if (validPos(m)) { out.lat = m.lat; out.lng = m.lng; }
  return out;
}


/* ---------- Отправка ---------- */

// Отправить сообщение. type: 'text' | 'loc' | 'sos'; pos — координаты (для loc и sos)
async function sendChat(type, text, pos) {
  if (!key) return;
  const m = { id: rid(12), from: me.id, name: me.name, ts: Date.now(), type, text: String(text || '').slice(0, CHAT_MAX) };
  if (pos && validPos(pos)) { m.lat = +pos.lat.toFixed(6); m.lng = +pos.lng.toFixed(6); }

  m.pending = true;                  // часики, пока не ушло на сервер
  chat.set(m.id, m);
  saveChat();
  renderChat(true);
  await flushChat();
}

// Отправить всё, что ещё не ушло (например, писали без связи)
async function flushChat(targets = clients) {
  const live = targets.filter(c => c.connected);
  if (!live.length || !key) return;
  for (const m of chat.values()) {
    if (!m.pending || m.from !== me.id) continue;
    const { pending, ...clean } = m;
    const payload = await seal(clean);
    for (const c of live) {
      c.publish(base + '/c/' + me.id + '/' + m.id, payload, { qos: 1, retain: true, properties: { messageExpiryInterval: CHAT_TTL } });
    }
    delete m.pending;
  }
  saveChat();
  renderChat();
}

// Удалить своё сообщение у всех
function deleteMsg(id) {
  const m = chat.get(id);
  if (!m || m.from !== me.id) return;
  chat.delete(id);
  saveChat();
  for (const c of clients) if (c.connected) c.publish(base + '/c/' + me.id + '/' + id, '', { qos: 1, retain: true });
  renderChat();
}

// Отправить своё местоположение
async function sendLocation() {
  let pos = myPos();
  if (!pos) {
    try { pos = await getPosOnce(); } catch (e) {
      toast('Не удалось определить ваше местоположение. Разрешите доступ к геолокации для этого сайта.');
      return;
    }
  }
  sendChat('loc', 'Моё местоположение', pos);
}

// SOS: после подтверждения — тревога всей семье с местоположением
function askSOS() {
  ask('Отправить SOS всей семье? Родные получат тревогу и ваше местоположение.', 'Отправить SOS', async () => {
    let pos = myPos();
    if (!pos) { try { pos = await getPosOnce(); } catch (e) {} }
    await sendChat('sos', 'Нужна помощь!', pos);
    if (watchId == null) startSharing();     // чтобы семья видела, где вы, и дальше
    showTab('chat');
  });
}


/* ---------- Приём ---------- */

async function onChat(topic, payload) {
  const parts = topic.split('/');
  const msgId = parts.pop(), sender = parts.pop();
  const familyBase = base;

  if (!payload || !payload.length) {                // сообщение удалили
    if (chat.delete(msgId)) { saveChat(); renderChat(); }
    return;
  }
  if (payload.length > 12000 || chat.has(msgId)) return;   // слишком большое или уже есть (второй сервер)

  const m = await unseal(dec.decode(payload));
  if (familyBase !== base || !validMsg(m) || m.id !== msgId || m.from !== sender || chat.has(msgId)) return;

  const msg = cleanMsg(m);
  chat.set(msgId, msg);
  saveChat();

  // Свежее сообщение от родных — уведомить
  if (msg.from !== me.id && Date.now() - msg.ts < 10 * 60 * 1000) onIncoming(msg);
  renderChat();
}

function onIncoming(m) {
  if (m.type === 'sos') {
    notify('SOS: ' + m.name, 'Нужна помощь! Откройте приложение, чтобы увидеть, где он.', 'sos-' + m.id);
    sosBanner(m);
    return;
  }
  if (tab !== 'chat' || document.hidden) {
    notify(m.name, m.type === 'loc' ? 'Отправил(а) местоположение' : m.text, 'chat');
  }
}

// Красная плашка на карте: «SOS от …» — нажать, чтобы показать место
function sosBanner(m) {
  const b = $('sosBanner');
  b.hidden = false;
  b.replaceChildren(icon('sos'), el('span', '', 'SOS от ' + m.name + ' · ' + hhmm(m.ts) + (validPos(m) ? ' — нажмите, чтобы показать' : '')));
  b.onclick = () => { b.hidden = true; if (validPos(m)) showOnMap(m); else showTab('chat'); };
}


/* ---------- Непрочитанные ---------- */

const unread = () => [...chat.values()].filter(m => m.from !== me.id && m.ts > chatRead).length;

function updateBadge() {
  const n = unread();
  $('chatBadge').hidden = !n;
  $('chatBadge').textContent = n > 99 ? '99+' : n;
  try { if (navigator.setAppBadge) n ? navigator.setAppBadge(n) : navigator.clearAppBadge(); } catch (e) {}
}

function markRead() {
  if (tab !== 'chat' || document.hidden || !chat.size) return;
  const last = Math.max(...[...chat.values()].map(m => m.ts));
  if (last > chatRead) {
    chatRead = last;
    store.set(chatKey() + '_read', String(chatRead));
  }
  updateBadge();
}


/* ---------- Показ ---------- */

function renderChat(forceScroll) {
  if (!code) return;
  updateBadge();
  if (tab !== 'chat') return;

  const nearBottom = innerHeight + scrollY >= document.documentElement.scrollHeight - 160;
  const box = $('msgs');
  const all = [...chat.values()].sort((a, b) => a.ts - b.ts);
  box.replaceChildren();

  if (!all.length) {
    box.append(el('div', 'empty', null, icon('chat'), el('b', '', 'Здесь пока тихо'),
      el('span', '', 'Напишите семье первое сообщение или нажмите быструю фразу ниже.')));
  }

  let lastDay = '';
  all.forEach((m, i) => {
    const day = dayLabel(m.ts);
    if (day !== lastDay) { box.append(el('div', 'sep', null, el('span', '', day))); lastDay = day; }

    const prev = all[i - 1], next = all[i + 1];
    const first = !prev || prev.from !== m.from || dayLabel(prev.ts) !== day;   // первое в серии
    const last = !next || next.from !== m.from || dayLabel(next.ts) !== day;     // последнее в серии
    box.append(msgEl(m, first, last));
  });

  if (forceScroll || nearBottom) requestAnimationFrame(() => scrollTo({ top: document.documentElement.scrollHeight, behavior: forceScroll ? 'auto' : 'smooth' }));
  markRead();
}

// Одно сообщение
function msgEl(m, first, last) {
  const mine = m.from === me.id;
  const row = el('div', 'msg' + (mine ? ' mine' : '') + (m.type === 'sos' ? ' sos' : ''));
  row.dataset.id = m.id;

  // Аватарка — у последнего сообщения в серии (как в Telegram)
  if (!mine) {
    if (last) {
      const av = avatarEl(members[m.from] || { id: m.from, name: m.name });
      av.classList.add('sm');
      av.dataset.member = m.from;
      row.append(av);
    } else {
      row.append(el('span', 'spacer'));
    }
  }

  const bub = el('div', 'bub' + (last ? ' tail' : ''));
  if (!mine && first) {
    const who = el('div', 'who', (members[m.from] && members[m.from].name) || m.name);
    who.style.color = nameColor(m.from);
    bub.append(who);
  }

  // Время и галочка доставки — справа внизу
  const tm = el('span', 'tm', hhmm(m.ts));
  if (mine) tm.append(icon(m.pending ? 'clock' : 'check'));

  if (m.type === 'text') {
    bub.append(tm, el('div', 'tx', m.text));
  } else {
    const sos = m.type === 'sos';
    const where = validPos(m) ? (sos ? 'Место отправлено' : fmtCoords(m)) : 'Место неизвестно';
    bub.append(el('div', 'lc', null,
      el('span', 'ico', null, icon(sos ? 'sos' : 'pin')),
      el('div', '', null, el('b', '', sos ? 'SOS — нужна помощь!' : 'Местоположение'), el('small', '', where))));
    if (validPos(m)) {
      const btn = el('button', 'mini', null, icon('map'), document.createTextNode('На карте'));
      btn.dataset.act = 'map';
      bub.append(btn);
    }
    bub.append(tm);
  }

  row.append(bub);
  return row;
}

const fmtCoords = p => p.lat.toFixed(5) + ', ' + p.lng.toFixed(5);

// Показать место из сообщения на карте: временная пульсирующая метка
function showOnMap(m) {
  showTab('map');
  if (!map) return;
  if (tempMarker) map.removeLayer(tempMarker);
  const dot = el('div', 'ping' + (m.type === 'sos' ? '' : ' loc'));
  tempMarker = L.marker([m.lat, m.lng], { icon: L.divIcon({ className: '', iconSize: [22, 22], iconAnchor: [11, 11], html: dot }), zIndexOffset: 2000 }).addTo(map);
  const tip = el('span', '', (m.type === 'sos' ? 'SOS: ' : '') + m.name + ' · ' + hhmm(m.ts));
  tempMarker.bindTooltip(tip, { permanent: true, direction: 'top', offset: [0, -12] });
  map.setView([m.lat, m.lng], 16);
  setTimeout(() => { if (tempMarker) { map.removeLayer(tempMarker); tempMarker = null; } }, 60000);
}


/* ---------- Поле ввода и кнопки ---------- */

// Быстрые фразы
for (const q of QUICK) {
  const b = el('button', '', q);
  b.onclick = () => sendChat('text', q);
  $('quick').append(b);
}

function sendInput() {
  const t = $('msgInput').value.trim();
  if (!t) { $('msgInput').focus(); return; }
  sendChat('text', t);
  $('msgInput').value = '';
  autosize();
  $('msgInput').focus();
}

// Поле растёт вместе с текстом (до 120 px)
function autosize() {
  const t = $('msgInput');
  t.style.height = 'auto';
  t.style.height = Math.min(t.scrollHeight + 4, 120) + 'px';
}

$('sendBtn').onclick = sendInput;
$('msgInput').oninput = autosize;
$('msgInput').onkeydown = e => {          // Enter — отправить, Shift+Enter — новая строка
  if (e.key === 'Enter' && !e.shiftKey && !e.isComposing) { e.preventDefault(); sendInput(); }
};
$('locBtn').onclick = sendLocation;
$('sosBtn').onclick = askSOS;
$('sosMap').onclick = askSOS;

// Нажатия внутри ленты: «На карте», аватарка → карточка участника
$('msgs').onclick = e => {
  const act = e.target.closest('[data-act]');
  if (act) {
    const m = chat.get(act.closest('.msg').dataset.id);
    if (m && act.dataset.act === 'map') showOnMap(m);
    return;
  }
  const av = e.target.closest('[data-member]');
  if (av && members[av.dataset.member]) openMember(av.dataset.member);
};

// Удалить своё сообщение: долгое нажатие или правая кнопка мыши
function askDelete(row) {
  const m = row && chat.get(row.dataset.id);
  if (!m || m.from !== me.id) return;
  ask('Удалить это сообщение у всех?', 'Удалить', () => deleteMsg(m.id));
}
$('msgs').oncontextmenu = e => {
  const row = e.target.closest('.msg.mine');
  if (row) { e.preventDefault(); askDelete(row); }
};
let pressTimer = null;
$('msgs').addEventListener('pointerdown', e => {
  const row = e.target.closest('.msg.mine');
  if (!row || e.pointerType === 'mouse') return;
  pressTimer = setTimeout(() => askDelete(row), 600);
});
['pointerup', 'pointercancel', 'pointermove'].forEach(ev =>
  $('msgs').addEventListener(ev, () => clearTimeout(pressTimer)));
