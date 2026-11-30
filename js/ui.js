/* ==========================================================================
   ui.js — всё, что видно на экране:
   список участников с поиском, маркеры на карте, карточка участника,
   уведомления «рядом» и всплывающие окна.
   ========================================================================== */


/* ---------- Общие проверки ---------- */

// Участник сейчас делится местом и данные свежие
const isActive = m => m && m.sharing && validPos(m) && Date.now() - m.ts < STALE;

// Строка-статус: «обновлено 2 мин назад · точность ±10 м»
function statusText(m) {
  if (!m.sharing) return 'не делится местоположением';
  if (!isActive(m)) return 'нет свежих данных · ' + ago(m.ts);
  return 'обновлено ' + ago(m.ts) + (m.acc ? ' · точность ±' + m.acc + ' м' : '');
}


// Значок батареи: «54%», красный — если меньше 20%, зелёный — если заряжается
function batteryEl(m, long) {
  if (m.bat == null && !(m.id === me.id && battery)) return null;
  const level = m.id === me.id && battery ? battery.level : m.bat;
  const chg = m.id === me.id && battery ? battery.charging : m.chg;
  const b = el('span', 'bat' + (chg ? ' chg' : level < 20 ? ' low' : ''), null, icon(chg ? 'bolt' : 'battery'));
  b.append(document.createTextNode(level + '%' + (long && chg ? ' · заряжается' : '')));
  b.title = 'Заряд телефона';
  return b;
}


/* ---------- Поиск по имени или номеру WhatsApp ---------- */

function matches(m, q) {
  if (!q) return true;
  if (m.name.toLowerCase().includes(q.toLowerCase())) return true;

  const qd = digits(q);
  if (qd.length < 3 || !m.phone) return false;
  if (m.phone.includes(qd)) return true;

  // Местная запись номера: «0555…» (Кыргызстан) или «8 900…» (Россия) — ищем без первых 0/8
  const core = qd.replace(/^[08]+/, '');
  return core.length >= 6 && m.phone.includes(core);
}


/* ---------- Перерисовка ---------- */

// Выполнить в ближайшем кадре. Страховка: если кадр не пришёл за 100 мс (приложение свёрнуто,
// энергосбережение, системная шторка) — выполняем по таймеру, иначе уведомления и счётчик запаздывали бы.
function nextFrame(fn) {
  let done = false;
  const run = () => { if (!done) { done = true; fn(); } };
  if (!document.hidden) requestAnimationFrame(run);
  setTimeout(run, document.hidden ? 0 : 100);
}
function queueRender() {
  if (renderQueued) return;
  renderQueued = true;
  nextFrame(() => { renderQueued = false; render(); });
}

// Главная перерисовка: список, карта, «рядом», карточка, маршрут
function render() {
  if (!code) return;

  const R = +$('radius').value;
  const mine = members[me.id];
  const active = Object.values(members).filter(isActive);

  // Попросить адреса для всех, у кого известно место
  for (const id in lastKnown) if (members[id]) wantAddr(id, lastKnown[id]);

  // Рисуем только то, что видно: список — в «Семье», карточку — на «Карте»
  if (tab === 'family') renderList(mine, R);
  renderMarkers(active);

  if (active.length && !fitted && mapVisible()) {   // первый раз — показать всех на карте (только видимую!)
    fitted = true;
    map.fitBounds(L.latLngBounds(active.map(m => [m.lat, m.lng])).pad(0.4), { maxZoom: 16, animate: false });
  }

  checkNear(active, R);                // «рядом» проверяем всегда — ради уведомлений
  if (tab === 'map') renderDetail();
  if (tab === 'chat') queueChat();     // сменились имя или фото — обновятся только затронутые сообщения
  refreshRoute();
}


/* ---------- Список участников ---------- */

function renderList(mine, R) {
  const list = $('list');
  const q = $('search').value.trim();
  const meOn = isActive(mine);

  // Я — первый, остальные по алфавиту
  const all = Object.values(members).sort((a, b) =>
    a.id === me.id ? -1 : b.id === me.id ? 1 : a.name.localeCompare(b.name));
  const shown = all.filter(m => matches(m, q));

  list.innerHTML = '';
  if (all.length < 2 && !q) list.append(infoRow('Пока вы одни. Нажмите «Пригласить родных» и отправьте ссылку.'));
  if (q && !shown.length) list.append(infoRow('Никого не найдено. Проверьте имя или номер.'));

  for (const m of shown) {
    const li = document.createElement('li');
    li.dataset.id = m.id;
    li.tabIndex = 0;
    li.setAttribute('role', 'button');
    if (m.id === selected) li.classList.add('sel');

    // Имя, статус, номер, адрес
    const nm = document.createElement('div');
    nm.className = 'nm';
    nm.textContent = m.name + (m.id === me.id ? ' (вы)' : '');

    const status = el('small', isActive(m) ? 'on' : '', null,   // свежие данные — голубым, как «в сети»
      el('span', '', statusText(m) + (m.phone ? ' · ' + fmtPhone(m.phone) : '')));
    nm.append(status);

    const at = addrText(m.id);
    if (at) nm.append(el('small', 'ad', null, icon('pin'), el('span', '', at)));

    // Справа: расстояние до меня и заряд батареи
    const d = el('div', 'meta');
    if (isActive(m) && meOn && m.id !== me.id) {
      const x = dist(mine, m);
      d.append(el('span', '', fmt(x)));
      if (x <= R) li.classList.add('near');
    }
    const bat = batteryEl(m);
    if (bat) d.append(bat);

    // Аватарка с зелёной точкой «в сети», если участник сейчас делится местом
    const avw = document.createElement('span');
    avw.className = 'avw' + (isActive(m) ? ' live' : '');
    avw.append(avatarEl(m));

    li.append(avw, nm, d);
    list.append(li);
  }
}

// Строка-подсказка в списке (без участника)
function infoRow(text) {
  const li = document.createElement('li');
  li.textContent = text;
  return li;
}


/* ---------- Карта: размер и положение ----------
   Пока раздел «Карта» скрыт, у карты нулевой размер. Если в это время её двигать,
   Leaflet считает центр от левого верхнего угла — и при показе всё «уезжает» вправо-вниз.
   Поэтому: двигаем карту только видимую, а при показе пересчитываем размер
   и возвращаем её туда, где она стояла. */

const mapVisible = () => !!map && tab === 'map' && $('map').offsetWidth > 0;

// Запоминать, где стоит карта (только пока её видно)
function rememberView() {
  if (mapVisible()) mapView = { center: map.getCenter(), zoom: map.getZoom() };
}

// Раздел «Карта» показали
function mapShown() {
  if (!map) return;
  map.invalidateSize({ pan: false, animate: false });
  map.setView(mapView.center, mapView.zoom, { reset: true });   // reset — пересчитать и положение маркеров
}

// Размер карты поменялся (поворот экрана, клавиатура) — центр остаётся на месте
function watchMapSize() {
  map.on('moveend zoomend', rememberView);
  if (!window.ResizeObserver) return;
  new ResizeObserver(() => {
    if (!mapVisible()) return;
    map.invalidateSize({ pan: false, animate: false });
    map.setView(mapView.center, mapView.zoom, { animate: false });
  }).observe($('map'));
}


/* ---------- Маркеры на карте ---------- */

function renderMarkers(active) {
  // Убрать маркеры тех, кто перестал делиться
  for (const id in markers) {
    if (!active.find(m => m.id === id)) { map.removeLayer(markers[id]); delete markers[id]; }
  }

  for (const m of active) {
    if (!markers[m.id]) {
      const id = m.id;
      markers[id] = L.marker([m.lat, m.lng]).addTo(map);
      markers[id].on('click', () => openMember(id));
    }
    const mk = markers[m.id];
    mk.setLatLng([m.lat, m.lng]);

    // Иконку пересоздаём только если что-то поменялось (фото, имя, выбор)
    const src = avatarOf(m.id);
    const sig = m.name + '|' + (m.id === selected) + '|' + src;
    if (mk._sig !== sig) {
      mk._sig = sig;
      const el = avatarEl(m);
      const sel = m.id === selected;
      const size = sel ? 48 : 42;
      el.style.cssText += `;width:${size}px;height:${size}px;border:3px solid ${sel ? cssVar('--acc') : '#fff'};`
        + `box-shadow:0 4px 14px #0005${sel ? ',0 0 0 6px ' + cssVar('--soft2') : ''};font:600 16px Onest,sans-serif`;
      mk.setIcon(L.divIcon({ className: '', iconSize: [size, size], iconAnchor: [size / 2, size / 2], html: el }));
      mk.setZIndexOffset(sel ? 1000 : 0);   // выбранный — поверх остальных
      // Подсказку передаём элементом с textContent: строку Leaflet вставил бы как HTML (опасно)
      const tip = document.createElement('span');
      tip.textContent = m.name + (m.id === me.id ? ' (вы)' : '');
      mk.unbindTooltip().bindTooltip(tip);
    }
  }
}


/* ---------- Карточка участника ---------- */

// Открыть карточку участника и показать его на карте
function openMember(id) {
  if (!members[id]) return;
  showTab('map');                      // карточка участника — в разделе «Карта»
  if (selected !== id) clearRoute();
  selected = id;
  render();
  const p = lastKnown[id];
  if (p && map) map.setView([p.lat, p.lng], Math.max(map.getZoom(), 15));
  $('detail').scrollIntoView({ behavior: 'smooth', block: 'nearest' });
}

function closeMember() {
  selected = null;
  clearRoute();
  render();
}

function renderDetail() {
  const box = $('detail');
  if (!selected || !members[selected]) {     // никто не выбран или участник вышел
    box.hidden = true;
    if (selected) { selected = null; clearRoute(); }
    return;
  }

  const id = selected, m = members[id], p = lastKnown[id], self = id === me.id;
  box.hidden = false;

  // Фото (пересоздаём, только если сменились человек, имя или фото), имя, статус
  const avSig = id + '|' + m.name + '|' + avatarOf(id).length;
  if ($('dAv').dataset.sig !== avSig) { $('dAv').dataset.sig = avSig; $('dAv').replaceChildren(avatarEl(m, true)); }
  $('dName').textContent = m.name + (self ? ' (вы)' : '');
  $('dSeen').textContent = statusText(m);

  // WhatsApp
  const phone = $('dPhone');
  if (m.phone) {
    const a = document.createElement('a');
    a.href = 'https://wa.me/' + m.phone;
    a.target = '_blank';
    a.rel = 'noopener';
    a.textContent = fmtPhone(m.phone);
    phone.replaceChildren(a);
  } else {
    phone.textContent = self ? 'не указан — добавьте в «Мой профиль»' : 'не указан';
  }
  $('dWa').hidden = !m.phone || self;
  $('dWa').href = m.phone ? 'https://wa.me/' + m.phone : '#';
  $('dChat').hidden = self;

  // Заряд батареи
  const bat = batteryEl(m, true);
  $('dBatRow').hidden = !bat;
  if (bat) $('dBat').replaceChildren(bat);

  // Адрес
  $('dAddr').textContent = !p
    ? 'неизвестен — нет данных о местоположении'
    : addrText(id) + (isActive(m) ? '' : ' · последнее известное место, ' + ago(p.ts));

  // Расстояние по прямой
  const from = myPos();
  const showDist = p && from && !self;
  $('dDistRow').hidden = !showDist;
  if (showDist) $('dDist').textContent = fmt(dist(from, p)) + ' по прямой';

  // Маршрут — только к другому участнику с известным местом
  const canRoute = !!p && !self;
  $('routeBox').hidden = !canRoute;
  $('rFoot').hidden = $('rCar').hidden = !canRoute;
  $('acts').hidden = self;             // себе не пишем и маршрут не строим
  if (!canRoute) return;

  const mine = route && route.id === id;
  const car = mine && route.mode === 'car';
  const ll = p.lat.toFixed(6) + ',' + p.lng.toFixed(6);
  $('yaLink').href = `https://yandex.ru/maps/?rtext=~${ll}&rtt=${car ? 'auto' : 'pd'}`;
  $('gLink').href = `https://www.google.com/maps/dir/?api=1&destination=${ll}&travelmode=${car ? 'driving' : 'walking'}`;
  $('rFoot').classList.toggle('on', !!mine && route.mode === 'foot');
  $('rCar').classList.toggle('on', !!car);
  $('dRoute').hidden = !mine;
  $('dRoute').textContent = mine ? route.info || '' : '';
  $('rClear').hidden = !mine;
}


/* ---------- Уведомления «рядом» ---------- */

// Уведомляем при входе в радиус; повторно — только после удаления дальше радиуса +25%
function checkNear(active, R) {
  const allPairs = $('allPairs').checked;
  const nowNear = [];

  for (let i = 0; i < active.length; i++) {
    for (let j = i + 1; j < active.length; j++) {
      const a = active[i], b = active[j];
      if (!allPairs && a.id !== me.id && b.id !== me.id) continue;

      const k = [a.id, b.id].sort().join('|');
      const d = dist(a, b);
      if (d <= R) {
        nowNear.push([a, b]);
        if (nearState[k] !== 'near') {
          nearState[k] = 'near';
          const other = a.id === me.id ? b : b.id === me.id ? a : null;
          notify(other ? other.name + ' рядом с вами' : a.name + ' и ' + b.name + ' рядом', 'Расстояние ' + fmt(d), k);
        }
      } else if (d > R * 1.25) {
        nearState[k] = 'far';
      }
    }
  }

  const who = x => x.id === me.id ? 'вы' : x.name;
  $('banner').hidden = !nowNear.length;
  $('banner').textContent = nowNear.length
    ? 'Рядом (ближе ' + fmt(R) + '): ' + nowNear.map(([a, b]) => who(a) + ' и ' + who(b)).join('; ')
    : '';
}

// Вибрация, звук и системное уведомление
async function notify(title, body, tag) {
  try { if (navigator.vibrate) navigator.vibrate([250, 120, 250]); } catch (e) {}
  beep();
  if (!('Notification' in window) || Notification.permission !== 'granted') return;
  try {
    const reg = swReg || (navigator.serviceWorker && await navigator.serviceWorker.getRegistration());
    if (reg) {
      await reg.showNotification(title, { body, tag, icon: 'icons/icon-192.png', badge: 'icons/favicon-32.png', renotify: true, vibrate: [250, 120, 250] });
    } else {
      new Notification(title, { body, tag });
    }
  } catch (e) {}
}

// Короткий звуковой сигнал. Аудиоконтекст один на всё приложение:
// браузер разрешает лишь несколько, и новый на каждый сигнал быстро «съел» бы лимит — звук бы пропал.
let audioCtx = null;
function beep() {
  try {
    audioCtx = audioCtx || new (window.AudioContext || window.webkitAudioContext)();
    const ctx = audioCtx;
    if (ctx.state === 'suspended') ctx.resume();
    const osc = ctx.createOscillator(), gain = ctx.createGain();
    osc.frequency.value = 880;
    gain.gain.value = 0.15;
    osc.connect(gain).connect(ctx.destination);
    osc.start();
    osc.stop(ctx.currentTime + 0.3);
  } catch (e) {}
}


/* ---------- Всплывающие окна ---------- */

// Сообщение с кнопкой «Понятно»
function toast(text) {
  const d = $('dialog');
  $('dialogText').textContent = text;
  $('dialogNo').textContent = 'Понятно';
  $('dialogYes').hidden = true;
  d.hidden = false;
  $('dialogNo').onclick = () => { d.hidden = true; };
}

// Вопрос «Отмена / Да»
function ask(text, yesLabel, onYes) {
  const d = $('dialog');
  $('dialogText').textContent = text;
  $('dialogNo').textContent = 'Отмена';
  $('dialogYes').hidden = false;
  $('dialogYes').textContent = yesLabel;
  d.hidden = false;
  $('dialogNo').onclick = () => { d.hidden = true; };
  $('dialogYes').onclick = () => { d.hidden = true; onYes(); };
}
