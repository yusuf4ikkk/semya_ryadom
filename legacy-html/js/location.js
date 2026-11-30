/* ==========================================================================
   location.js — передача своей геолокации и заряда батареи семье
   ========================================================================== */


// Включить передачу: следим за GPS и отправляем позицию при движении
function startSharing() {
  if (!navigator.geolocation) { toast('Браузер не поддерживает геолокацию'); return; }
  if (watchId != null) navigator.geolocation.clearWatch(watchId);

  watchId = navigator.geolocation.watchPosition(
    p => {
      const pos = { lat: p.coords.latitude, lng: p.coords.longitude, acc: Math.round(p.coords.accuracy) };
      const moved = !lastPos || dist(lastPos, pos) >= 15;   // сдвинулись больше чем на 15 м
      lastPos = pos;
      if (moved || Date.now() - lastPubAt > 15000) announce();
    },
    e => {
      if (e.code === 1) {             // доступ запрещён — передача на самом деле не идёт
        stopSharing();
        toast('Доступ к геолокации запрещён. Разрешите его в настройках браузера для этого сайта и нажмите «Включить» ещё раз.');
      } else {
        $('shareNote').textContent = 'Не удаётся определить место — ищем сигнал GPS…';
      }
    },
    { enableHighAccuracy: true, maximumAge: 5000, timeout: 30000 },
  );

  // «Пульс»: раз в минуту, даже если стоим на месте
  clearInterval(hbTimer);
  hbTimer = setInterval(() => { if (lastPos) announce(); }, HEARTBEAT);

  store.set('sharing', '1');
  keepAwake();
  shareUI();
  announce();
}

// Выключить передачу
function stopSharing() {
  if (watchId != null) navigator.geolocation.clearWatch(watchId);
  watchId = null;
  lastPos = null;
  clearInterval(hbTimer);
  store.set('sharing', '0');
  if (wake) { wake.release().catch(() => {}); wake = null; }
  shareUI();
  announce();
}

// Обновить карточку «Вы передаёте геолокацию»
function shareUI() {
  const on = watchId != null;
  $('shareCard').classList.toggle('on', on);
  $('dot').classList.toggle('on', on);
  $('shareTitle').textContent = on ? 'Вы передаёте геолокацию' : 'Геолокация не передаётся';
  $('shareNote').textContent = on ? 'Семья видит, где вы. Держите приложение открытым.' : 'Нажмите, чтобы семья вас видела';
  $('shareBtn').textContent = on ? 'Выключить' : 'Включить';
  $('shareBtn').className = on ? 'stop' : 'pri';
}

// Не давать экрану гаснуть, пока идёт передача
async function keepAwake() {
  try {
    if ('wakeLock' in navigator && document.visibilityState === 'visible') {
      wake = await navigator.wakeLock.request('screen');
    }
  } catch (e) {}
}

// Моя позиция: из передачи или из недавнего разового определения
function myPos() {
  if (lastPos) return lastPos;
  if (oneShot && Date.now() - oneShot.ts < 120000) return oneShot;
  return null;
}

// Разово определить моё место (например, чтобы построить маршрут без передачи)
function getPosOnce() {
  return new Promise((resolve, reject) => {
    if (!navigator.geolocation) return reject(new Error('nogeo'));
    navigator.geolocation.getCurrentPosition(
      p => {
        oneShot = { lat: p.coords.latitude, lng: p.coords.longitude, ts: Date.now() };
        resolve(oneShot);
      },
      reject,
      { enableHighAccuracy: true, timeout: 20000, maximumAge: 30000 },
    );
  });
}


/* ---------- Заряд батареи ---------- */

// Следить за зарядом телефона и сообщать семье (работает в Chrome на Android и компьютере;
// iPhone заряд сайтам не сообщает — тогда просто не показываем)
async function watchBattery() {
  if (!navigator.getBattery) return;
  try {
    const b = await navigator.getBattery();
    const read = () => { battery = { level: Math.round(b.level * 100), charging: b.charging }; };
    read();
    b.addEventListener('levelchange', () => {
      const before = battery.level;
      read();
      if (Math.abs(battery.level - before) >= 5) announce();   // не чаще чем на каждые 5%
    });
    b.addEventListener('chargingchange', () => { read(); announce(); });
    announce();
  } catch (e) {}
}
