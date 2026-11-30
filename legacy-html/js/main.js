/* ==========================================================================
   main.js — вход в семью, кнопки и запуск приложения
   Подключается последним: к этому моменту все функции уже объявлены.
   ========================================================================== */


/* ---------- Вход в семью ---------- */

async function enter(familyCode) {
  code = familyCode;
  store.set('code', familyCode);
  key = await deriveKey(familyCode);
  base = await deriveTopic(familyCode);
  history.replaceState(null, '', location.pathname + '#' + pretty(familyCode));

  // Показать основной экран и нижнюю панель
  $('setup').hidden = true;
  $('app').hidden = false;
  $('tabbar').hidden = false;
  $('codeShow').textContent = pretty(familyCode);

  // Карта (создаётся один раз). Центр по умолчанию — Бишкек.
  if (!map) {
    map = L.map('map').setView(mapView.center, mapView.zoom);
    watchMapSize();
    L.tileLayer('https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png', { maxZoom: 19, crossOrigin: true, attribution: '© OpenStreetMap' }).addTo(map);
  }

  // Сбросить всё, что относилось к прошлой семье
  for (const id in markers) { map.removeLayer(markers[id]); delete markers[id]; }
  clearRoute();
  selected = null;
  fitted = false;
  nearState = {};
  members = {};
  avatars = {};
  lastKnown = {};
  addr = {};
  geoQ = [];
  loadChat();                          // история чата этой семьи из телефона

  profileUI();
  showTab(store.get('tab') || 'map');  // последний открытый раздел
  connect();
  if (store.get('sharing') === '1') startSharing();
  else { announce(); render(); }
}

// Проверить имя и номер на экране входа
function needName() {
  const name = $('name').value.trim().slice(0, 24);
  if (!name) { $('name').focus(); return false; }
  const phone = phoneOk($('phone').value);
  if (phone === null) return false;
  saveMe(name, phone);
  return true;
}

// Новый случайный код семьи из 12 символов
const newCode = () => rid(12);


/* ---------- Кнопки экрана входа ---------- */

$('name').value = me.name;
$('phone').value = fmtPhone(me.phone);

// Код из ссылки-приглашения (…#ABCD-EFGH-JKLM)
const fromLink = norm(decodeURIComponent(location.hash.slice(1)));
if (fromLink) $('code').value = pretty(fromLink);

$('create').onclick = () => {
  if (needName()) enter(newCode());
};

$('join').onclick = () => {
  const c = norm($('code').value);
  if (c.length < 8) { $('code').focus(); return; }
  if (needName()) enter(c);
};

$('code').onkeydown = e => { if (e.key === 'Enter') $('join').click(); };


/* ---------- Передача геолокации ---------- */

$('shareBtn').onclick = () => (watchId != null ? stopSharing() : startSharing());

// Вернулись в приложение — переподключиться и обновить позицию
document.addEventListener('visibilitychange', () => {
  if (document.visibilityState !== 'visible') return;
  if (watchId != null) keepAwake();
  if (code) {
    clients.forEach(c => { if (!c.connected) c.reconnect(); });
    if (lastPos) announce();
    markRead();                        // открыли приложение на чате — сообщения прочитаны
  }
});


/* ---------- Список и карточка участника ---------- */

$('search').oninput = () => render();

// Enter в поиске — открыть первого найденного
$('search').onkeydown = e => {
  if (e.key !== 'Enter') return;
  e.preventDefault();
  const li = $('list').querySelector('li[data-id]');
  if (li) openMember(li.dataset.id);
};

// Нажатие на участника в списке
$('list').onclick = e => {
  const li = e.target.closest('li[data-id]');
  if (li) openMember(li.dataset.id);
};
$('list').onkeydown = e => {
  if (e.key !== 'Enter' && e.key !== ' ') return;
  const li = e.target.closest('li[data-id]');
  if (li) { e.preventDefault(); openMember(li.dataset.id); }
};

$('dClose').onclick = closeMember;

// «Чат» в карточке участника — открыть чат семьи и обратиться по имени
$('dChat').onclick = () => {
  const m = members[selected];
  showTab('chat');
  if (m && !$('msgInput').value) $('msgInput').value = m.name + ', ';
  $('msgInput').focus();
  autosize();
};

// Обновлять «N мин назад» и проверять «рядом» каждые 20 секунд
setInterval(render, 20000);


/* ---------- Настройки ---------- */

$('radius').value = store.get('radius') || '200';
$('allPairs').checked = store.get('allPairs') === '1';

$('radius').onchange = () => {
  store.set('radius', $('radius').value);
  nearState = {};
  render();
};
$('allPairs').onchange = () => {
  store.set('allPairs', $('allPairs').checked ? '1' : '0');
  render();
};

function notifLabel() {
  if ('Notification' in window && Notification.permission === 'granted') $('notifBtn').lastChild.textContent = 'Включены';
}
notifLabel();

$('notifBtn').onclick = async () => {
  if (!('Notification' in window)) {
    toast('Этот браузер не поддерживает уведомления. На iPhone сначала добавьте сайт на экран «Домой» и откройте его оттуда.');
    return;
  }
  const p = await Notification.requestPermission();
  if (p !== 'granted') toast('Уведомления запрещены. Включите их в настройках браузера для этого сайта.');
  notifLabel();
};

$('testBtn').onclick = () => notify('Проверка', 'Так будет выглядеть уведомление', 'test');


/* ---------- Код семьи: пригласить и выйти ---------- */

$('copy').onclick = async () => {
  const url = location.origin + location.pathname + '#' + pretty(code);
  const text = 'Присоединяйся к нашей семье в приложении «' + APP_NAME + '»: ' + url;
  try {
    if (navigator.share) { await navigator.share({ title: APP_NAME, text, url }); return; }
  } catch (e) {
    if (e.name === 'AbortError') return;
  }
  try {
    await navigator.clipboard.writeText(url);
    $('copy').lastChild.textContent = 'Ссылка скопирована';
    setTimeout(() => { $('copy').lastChild.textContent = 'Пригласить родных'; }, 2000);
  } catch (e) {
    toast(url);
  }
};

$('leave').onclick = () => ask('Выйти из семьи? Передача остановится, а ваша запись и фото будут удалены.', 'Выйти', async () => {
  if (watchId != null) navigator.geolocation.clearWatch(watchId);
  watchId = null;
  clearInterval(hbTimer);
  await eraseMe();
  forgetChat();                        // переписка этой семьи больше не нужна в телефоне
  setTimeout(() => {
    clients.forEach(c => c.end());
    store.set('code', null);
    store.set('sharing', '0');
    location.href = location.pathname;
  }, 700);
});


// Esc — закрыть всплывающее окно или подсказку
addEventListener('keydown', e => {
  if (e.key !== 'Escape') return;
  if (!$('installSheet').hidden) $('installSheet').hidden = true;
  else if (!$('dialog').hidden) $('dialogNo').click();
});


/* ---------- Запуск ---------- */

// Заряд батареи — сообщать семье
watchBattery();

// Service worker — для системных уведомлений
if ('serviceWorker' in navigator) {
  // updateViaCache: 'none' — сам sw.js всегда берётся свежим, чтобы обновления не застревали
  navigator.serviceWorker.register('sw.js', { updateViaCache: 'none' }).then(r => { swReg = r; }).catch(() => {});
}

// Открыли другую ссылку-приглашение — перейти в ту семью
window.addEventListener('hashchange', () => {
  const c = norm(decodeURIComponent(location.hash.slice(1)));
  if (c && c !== code && me.name) enter(c);
});

// Автовход: по ссылке-приглашению или в сохранённую семью
const savedCode = store.get('code');
if (fromLink && me.name) enter(fromLink);
else if (!fromLink && savedCode && me.name) enter(savedCode);
