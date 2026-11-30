/* ==========================================================================
   chat.js — семейный чат и кнопка SOS
   Каждое сообщение — отдельный зашифрованный топик <base>/c/<автор>/<id>
   с флагом retain: сервер хранит его 7 дней и отдаёт всем, кто зайдёт позже.
   Удаление — зашифрованная «метка удаления» (type 'del') в тот же топик:
   удалить сообщение может только член семьи, а не любой, кто видит сервер.
   В телефоне хранятся последние 300 сообщений, чтобы чат открывался сразу.
   Типы сообщений: 'text' — текст, 'loc' — моё местоположение, 'sos' — тревога.
   ========================================================================== */


let chatDeleted = new Map();   // id удалённого сообщения → когда удалено (чтобы не «воскресало»)
let chatNodes = new Map();     // ключ → { el, sig } — готовые элементы ленты (перерисовываем только изменённые)
let chatQueued = false;        // перерисовка чата уже запланирована
let saveTimer = null;          // отложенная запись в хранилище
let mapPingTimer = null;       // таймер временной метки на карте
let chatOpenedAt = 0;          // когда открыли чат: анимируем только сообщения, пришедшие после
let chatSeen = new Map();      // id → последняя полученная посылка (отсекаем дубли со второго сервера)


/* ---------- Хранение в телефоне ---------- */

const chatKey = () => 'chat_' + base.slice(-16);
const tooOld = ts => Date.now() - ts > CHAT_TTL * 1000;

function loadChat() {
  chat = new Map();
  chatNodes = new Map();
  chatSeen = new Map();
  try {
    for (const m of JSON.parse(store.get(chatKey()) || '[]')) if (validMsg(m) && !tooOld(m.ts)) chat.set(m.id, m);
  } catch (e) {}
  try {
    chatDeleted = new Map(Object.entries(JSON.parse(store.get(chatKey() + '_del') || '{}')).filter(([, ts]) => !tooOld(ts)));
  } catch (e) { chatDeleted = new Map(); }

  // Первый вход в эту семью: старая переписка не считается непрочитанной
  const read = store.get(chatKey() + '_read');
  chatRead = read == null ? Date.now() : +read || 0;
  if (read == null) store.set(chatKey() + '_read', String(chatRead));
}

// Записать сразу (например, перед выходом)
function saveChatNow() {
  clearTimeout(saveTimer);
  saveTimer = null;
  if (!base) return;
  const all = [...chat.values()].filter(m => !tooOld(m.ts)).sort((a, b) => a.ts - b.ts);
  const keep = all.slice(-CHAT_KEEP);
  if (keep.length < chat.size) chat = new Map(keep.map(m => [m.id, m]));
  store.set(chatKey(), JSON.stringify(keep));
  store.set(chatKey() + '_del', JSON.stringify(Object.fromEntries(chatDeleted)));
}

// Записать с задержкой: при подключении приходят сотни сообщений — пишем один раз, а не сотни
function saveChat() {
  if (!saveTimer) saveTimer = setTimeout(saveChatNow, 400);
}

// Стереть переписку этой семьи из телефона (при выходе из семьи)
function forgetChat() {
  for (const k of ['', '_del', '_read']) store.set(chatKey() + k, null);
  chat = new Map();
  chatDeleted = new Map();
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

const topicOf = (from, id) => base + '/c/' + from + '/' + id;
const PUB = { qos: 1, retain: true, properties: { messageExpiryInterval: CHAT_TTL } };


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

// Отправить всё, что ещё не ушло (писали без связи), и повторить свои метки удаления
async function flushChat(targets = clients) {
  const live = targets.filter(c => c.connected);
  if (!live.length || !key) return;
  const familyBase = base;
  let changed = false;

  for (const m of [...chat.values()]) {
    if (!m.pending || m.from !== me.id) continue;
    const { pending, ...clean } = m;
    const payload = await seal(clean);
    if (familyBase !== base) return;
    for (const c of live) c.publish(topicOf(me.id, m.id), payload, PUB);
    delete m.pending;
    changed = true;
  }

  // Сервер мог быть недоступен, когда мы удаляли, — повторяем метки удаления своих сообщений
  for (const [id, ts] of chatDeleted) {
    if (!id.startsWith(me.id + ':')) continue;
    const msgId = id.slice(me.id.length + 1);
    const payload = await seal({ id: msgId, from: me.id, ts, type: 'del', text: '' });
    if (familyBase !== base) return;
    for (const c of live) c.publish(topicOf(me.id, msgId), payload, PUB);
  }

  if (changed) { saveChat(); queueChat(); }
}

// Удалить своё сообщение у всех
async function deleteMsg(id) {
  const m = chat.get(id);
  if (!m || m.from !== me.id) return;
  chat.delete(id);
  chatDeleted.set(me.id + ':' + id, Date.now());
  saveChatNow();
  renderChat();
  if (m.pending) return;   // не успело уйти — на сервере его и нет
  const payload = await seal({ id, from: me.id, ts: Date.now(), type: 'del', text: '' });
  for (const c of clients) if (c.connected) c.publish(topicOf(me.id, id), payload, PUB);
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

  // Пустое сообщение может прислать кто угодно, кто видит сервер, — не доверяем ему
  if (!payload || !payload.length || payload.length > 12000) return;

  const delKey = sender + ':' + msgId;
  if (chatDeleted.has(delKey)) return;                    // уже удалено — не «воскрешаем»

  // Та же самая посылка со второго сервера — не расшифровываем повторно.
  // (Сравниваем данные, а не id: метка удаления приходит с тем же id, что и сообщение.)
  const raw = dec.decode(payload);
  if (chatSeen.get(msgId) === raw) return;
  chatSeen.set(msgId, raw);

  const m = await unseal(raw);
  if (familyBase !== base || !m || m.id !== msgId || m.from !== sender) return;

  // Метка удаления (зашифрована кодом семьи — значит, от члена семьи)
  if (m.type === 'del' && typeof m.ts === 'number') {
    chatDeleted.set(delKey, m.ts);
    if (chat.delete(msgId)) queueChat();
    saveChat();
    return;
  }

  if (!validMsg(m) || tooOld(m.ts) || chat.has(msgId) || chatDeleted.has(delKey)) return;

  const msg = cleanMsg(m);
  chat.set(msgId, msg);
  saveChat();

  // Свежее сообщение от родных — уведомить
  if (msg.from !== me.id && Date.now() - msg.ts < 10 * 60 * 1000 && msg.ts > chatRead) onIncoming(msg);
  queueChat();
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

function unread() {
  let n = 0;
  for (const m of chat.values()) if (m.from !== me.id && m.ts > chatRead) n++;
  return n;
}

let lastBadge = -1;
function updateBadge() {
  const n = unread();
  if (n === lastBadge) return;           // ничего не изменилось — не трогаем страницу
  lastBadge = n;
  $('chatBadge').hidden = !n;
  $('chatBadge').textContent = n > 99 ? '99+' : n;
  try { if (navigator.setAppBadge) n ? navigator.setAppBadge(n) : navigator.clearAppBadge(); } catch (e) {}
}

function markRead() {
  if (tab !== 'chat' || document.hidden) return;
  let last = chatRead;
  for (const m of chat.values()) if (m.ts > last) last = m.ts;
  if (last > chatRead) {
    chatRead = last;
    store.set(chatKey() + '_read', String(chatRead));
  }
  updateBadge();
}


/* ---------- Показ ---------- */

// Перерисовать чат в ближайшем кадре (сотни сообщений при подключении — одна перерисовка)
function queueChat() {
  if (chatQueued) return;
  chatQueued = true;
  nextFrame(() => { chatQueued = false; renderChat(); });   // в фоне — сразу: счётчик на иконке обновится
}

// Лента сообщений. Элементы не пересоздаются, если сообщение не изменилось:
// нет мерцания, не повторяется анимация, быстро даже на 300 сообщениях.
function renderChat(forceScroll) {
  if (!code) return;
  updateBadge();
  if (tab !== 'chat') return;

  const box = $('msgs');
  const nearBottom = innerHeight + scrollY >= document.documentElement.scrollHeight - 160;
  const all = [...chat.values()].sort((a, b) => a.ts - b.ts);
  const wanted = [];
  const keys = new Set();

  const take = (k, sig, build) => {
    let n = chatNodes.get(k);
    if (!n || n.sig !== sig) {
      n = { el: build(), sig };
      chatNodes.set(k, n);
    }
    keys.add(k);
    wanted.push(n.el);
  };

  if (!all.length) {
    take('empty', '', () => el('div', 'empty', null, icon('chat'), el('b', '', 'Здесь пока тихо'),
      el('span', '', 'Напишите семье первое сообщение или нажмите быструю фразу ниже.')));
  }

  let lastDay = '';
  all.forEach((m, i) => {
    const day = dayLabel(m.ts);
    if (day !== lastDay) {
      take('d:' + day, day, () => el('div', 'sep', null, el('span', '', day)));
      lastDay = day;
    }
    const prev = all[i - 1], next = all[i + 1];
    const first = !prev || prev.from !== m.from || dayLabel(prev.ts) !== day;   // первое в серии
    const last = !next || next.from !== m.from || dayLabel(next.ts) !== day;     // последнее в серии
    const who = (members[m.from] && members[m.from].name) || m.name;
    const sig = [first, last, !!m.pending, who, avatarOf(m.from).length].join('|');
    take(m.id, sig, () => {
      const e = msgEl(m, first, last, who);
      if (m.ts > chatOpenedAt) e.classList.add('anim');   // анимируем только новые
      return e;
    });
  });

  // Сверяем ленту с нужным списком: вставляем новые, убираем лишние, остальное не трогаем
  let cur = box.firstChild;
  for (const e of wanted) {
    if (cur === e) { cur = cur.nextSibling; continue; }
    box.insertBefore(e, cur);
  }
  while (cur) { const nx = cur.nextSibling; cur.remove(); cur = nx; }
  for (const k of chatNodes.keys()) if (!keys.has(k)) chatNodes.delete(k);

  if (forceScroll || nearBottom) {
    requestAnimationFrame(() => scrollTo({ top: document.documentElement.scrollHeight, behavior: forceScroll ? 'auto' : 'smooth' }));
  }
  markRead();
}

// Одно сообщение
function msgEl(m, first, last, who) {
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
    const w = el('div', 'who', who);
    w.style.color = nameColor(m.from);
    bub.append(w);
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

// Показать место из сообщения на карте: временная пульсирующая метка на минуту
function showOnMap(m) {
  showTab('map');
  if (!map) return;
  if (tempMarker) map.removeLayer(tempMarker);
  clearTimeout(mapPingTimer);
  const dot = el('div', 'ping' + (m.type === 'sos' ? '' : ' loc'));
  tempMarker = L.marker([m.lat, m.lng], { icon: L.divIcon({ className: '', iconSize: [22, 22], iconAnchor: [11, 11], html: dot }), zIndexOffset: 2000 }).addTo(map);
  tempMarker.bindTooltip(el('span', '', (m.type === 'sos' ? 'SOS: ' : '') + m.name + ' · ' + hhmm(m.ts)), { permanent: true, direction: 'top', offset: [0, -12] });
  map.setView([m.lat, m.lng], 16);
  mapPingTimer = setTimeout(() => { if (tempMarker) { map.removeLayer(tempMarker); tempMarker = null; } }, 60000);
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


/* ---------- Удаление своего сообщения: долгое нажатие или правая кнопка мыши ---------- */

let press = null;   // { timer, x, y }

function askDelete(row) {
  const m = row && chat.get(row.dataset.id);
  if (!m || m.from !== me.id || !$('dialog').hidden) return;   // окно уже открыто — второй раз не показываем
  try { navigator.vibrate && navigator.vibrate(15); } catch (e) {}
  ask('Удалить это сообщение у всех?', 'Удалить', () => deleteMsg(m.id));
}
function cancelPress() { if (press) { clearTimeout(press.timer); press = null; } }

$('msgs').oncontextmenu = e => {
  const row = e.target.closest('.msg.mine');
  if (!row) return;
  e.preventDefault();
  cancelPress();
  askDelete(row);
};
$('msgs').addEventListener('pointerdown', e => {
  const row = e.target.closest('.msg.mine');
  if (!row || e.pointerType === 'mouse') return;
  cancelPress();
  press = { x: e.clientX, y: e.clientY, timer: setTimeout(() => { press = null; askDelete(row); }, 550) };
});
$('msgs').addEventListener('pointermove', e => {
  // Отменяем, только если палец заметно сдвинулся (прокрутка), а не от дрожания
  if (press && Math.hypot(e.clientX - press.x, e.clientY - press.y) > 12) cancelPress();
});
['pointerup', 'pointercancel'].forEach(ev => $('msgs').addEventListener(ev, cancelPress));
addEventListener('scroll', cancelPress, { passive: true });


/* ---------- Клавиатура на телефоне ---------- */

// Пока пишем — прячем нижнюю панель, а поле ввода держим прямо над клавиатурой
// (iPhone не сжимает страницу под клавиатуру, поэтому высоту клавиатуры считаем сами)
function keyboardUI() {
  const vv = window.visualViewport;
  const kb = vv ? Math.max(0, innerHeight - vv.height - vv.offsetTop) : 0;
  document.documentElement.style.setProperty('--kb', Math.round(kb) + 'px');
}
$('msgInput').addEventListener('focus', () => { document.body.classList.add('typing'); keyboardUI(); });
$('msgInput').addEventListener('blur', () => { document.body.classList.remove('typing'); keyboardUI(); });
if (window.visualViewport) {
  visualViewport.addEventListener('resize', keyboardUI);
  visualViewport.addEventListener('scroll', keyboardUI);
}
