/* ==========================================================================
   route.js — маршрут до члена семьи (пешком или на машине)
   Маршрут строит открытый сервис routing.openstreetmap.de и рисует на карте.
   Если сервис недоступен — показываем направление по прямой.
   ========================================================================== */


// Убрать маршрут с карты
function clearRoute() {
  routeSeq++;               // ответы на старые запросы будут проигнорированы
  route = null;
  routeBusy = false;
  if (routeLayer && map) map.removeLayer(routeLayer);
  routeLayer = null;
}

// Построить маршрут до выбранного участника. mode: 'foot' | 'car'
async function buildRoute(mode) {
  const id = selected;
  const target = id && lastKnown[id];
  if (!target || id === me.id) return;

  clearRoute();
  const seq = routeSeq;
  route = { id, mode, info: 'Определяем ваше местоположение…' };
  renderDetail();

  // Откуда: моя позиция (если не передаю — определим разово)
  let from = myPos();
  if (!from) {
    try {
      from = await getPosOnce();
    } catch (e) {
      if (seq !== routeSeq) return;
      route = null;
      renderDetail();
      toast(e && e.code === 1
        ? 'Чтобы построить маршрут, разрешите доступ к геолокации для этого сайта.'
        : 'Не удалось определить ваше местоположение. Попробуйте ещё раз на улице или откройте маршрут в Яндекс/Google Картах.');
      return;
    }
  }
  if (seq !== routeSeq) return;   // пока ждали GPS, маршрут отменили

  await drawRoute(from, lastKnown[id] || target, true);
}

// Запросить маршрут у сервиса и нарисовать его. fit — подогнать карту под маршрут
async function drawRoute(from, to, fit) {
  if (!route) return;
  const seq = routeSeq, r = route;
  const profile = r.mode === 'car' ? 'routed-car' : 'routed-foot';

  routeBusy = true;
  if (!r.coords) r.info = 'Строим маршрут…';
  renderDetail();

  let latlngs = null, info;
  try {
    const ctl = new AbortController();
    const timer = setTimeout(() => ctl.abort(), 15000);
    const url = `${ROUTE_URL}/${profile}/route/v1/driving/`
      + `${from.lng.toFixed(6)},${from.lat.toFixed(6)};${to.lng.toFixed(6)},${to.lat.toFixed(6)}`
      + `?overview=full&geometries=geojson`;
    const res = await fetch(url, { signal: ctl.signal });
    clearTimeout(timer);
    if (!res.ok) throw new Error(res.status);

    const j = await res.json();
    const best = j && j.routes && j.routes[0];
    if (!best || !best.geometry || !Array.isArray(best.geometry.coordinates) || best.geometry.coordinates.length < 2) {
      throw new Error('noroute');
    }
    latlngs = best.geometry.coordinates.map(c => [c[1], c[0]]);   // [lng,lat] → [lat,lng]
    info = (r.mode === 'car' ? '🚗 На машине: ' : '🚶 Пешком: ') + fmt(best.distance) + ' · ' + fmtDur(best.duration);
  } catch (e) {
    latlngs = null;
    info = 'Не удалось построить маршрут по дорогам — показано направление по прямой ('
      + fmt(dist(from, to)) + '). Откройте маршрут в Яндекс или Google Картах.';
  }

  if (seq !== routeSeq || route !== r) return;   // маршрут успели сменить или убрать
  routeBusy = false;

  // Рисуем линию: по дорогам — сплошная, по прямой — серый пунктир
  if (routeLayer) map.removeLayer(routeLayer);
  const routeColor = getComputedStyle(document.documentElement).getPropertyValue('--route').trim() || '#3d5afe';
  routeLayer = latlngs
    ? L.polyline(latlngs, { color: routeColor, weight: 6, opacity: 0.85 })
    : L.polyline([[from.lat, from.lng], [to.lat, to.lng]], { color: '#888', weight: 4, dashArray: '8 8' });
  routeLayer.addTo(map);

  Object.assign(r, {
    from: { lat: from.lat, lng: from.lng },
    to: { lat: to.lat, lng: to.lng },
    at: Date.now(),
    info,
    coords: !!latlngs,
  });
  if (fit) map.fitBounds(routeLayer.getBounds().pad(0.25), { maxZoom: 17 });
  renderDetail();
}

// Если кто-то из двоих сдвинулся больше чем на 100 м — перестроить маршрут (не чаще раза в 30 с)
function refreshRoute() {
  if (!route || routeBusy || !route.at || Date.now() - route.at < 30000) return;
  const to = lastKnown[route.id], from = myPos();
  if (to && from && (dist(to, route.to) > 100 || dist(from, route.from) > 100)) {
    drawRoute(from, to, false);
  }
}


/* ---------- Кнопки маршрута ---------- */

$('rFoot').onclick = () => buildRoute('foot');
$('rCar').onclick = () => buildRoute('car');
$('rClear').onclick = () => { clearRoute(); renderDetail(); };
