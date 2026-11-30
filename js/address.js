/* ==========================================================================
   address.js — адрес по координатам (сервис Nominatim от OpenStreetMap)
   Правила сервиса: не чаще 1 запроса в секунду, поэтому запросы идут
   по очереди, а готовые адреса кэшируются.
   ========================================================================== */


// Из ответа Nominatim собрать короткий адрес: «Московская улица, 158, Бишкек»
function fmtAddr(j) {
  const a = (j && j.address) || {};
  const street = a.road || a.pedestrian || a.footway || a.street || a.residential || a.path
              || a.square || a.neighbourhood || a.quarter || a.suburb;
  const place = a.city || a.town || a.village || a.hamlet || a.municipality || a.county;

  const out = [];
  if (a.amenity || a.shop || (a.building && a.building !== 'yes')) out.push(a.amenity || a.shop || a.building);
  if (street) out.push(street + (a.house_number ? ', ' + a.house_number : ''));
  if (place && !out.includes(place)) out.push(place);

  const s = out.join(', ') || (j && j.display_name) || '';
  return String(s).slice(0, 160) || null;
}

// Попросить адрес для участника (если он заметно сдвинулся или адреса ещё нет)
function wantAddr(id, p) {
  const a = addr[id], now = Date.now();
  if (a) {
    if (a.pending) return;
    if (a.text && dist(a, p) < 40) return;              // место почти не изменилось
    if (now - a.at < (a.text ? 30000 : 60000)) return;  // не дёргаем сервис слишком часто
  }
  const queued = geoQ.find(q => q.id === id);
  if (queued) { queued.p = { lat: p.lat, lng: p.lng }; return; }   // обновим уже стоящий в очереди

  geoQ.push({ id, p: { lat: p.lat, lng: p.lng } });
  pumpGeo();
}

// Обработать следующий запрос из очереди
async function pumpGeo() {
  if (geoBusy || !geoQ.length) return;
  geoBusy = true;

  const { id, p } = geoQ.shift();
  const familyBase = base;
  const cacheKey = p.lat.toFixed(4) + ',' + p.lng.toFixed(4);   // ~10 м
  let text = geoCache.get(cacheKey);
  let fromNet = false;

  if (text === undefined) {
    fromNet = true;
    addr[id] = Object.assign(addr[id] || {}, { pending: true });
    try {
      const ctl = new AbortController();
      const timer = setTimeout(() => ctl.abort(), 12000);
      const url = `${GEO_URL}?format=jsonv2&lat=${p.lat.toFixed(6)}&lon=${p.lng.toFixed(6)}&zoom=18&addressdetails=1&accept-language=ru`;
      const r = await fetch(url, { signal: ctl.signal });
      clearTimeout(timer);
      if (!r.ok) throw new Error(r.status);
      text = fmtAddr(await r.json());
      if (text) {
        geoCache.set(cacheKey, text);
        if (geoCache.size > 300) geoCache.delete(geoCache.keys().next().value);   // старое — вон
      }
    } catch (e) {
      text = null;
    }
  }

  if (familyBase === base) {
    const old = addr[id] || {};
    addr[id] = text
      ? { lat: p.lat, lng: p.lng, text, at: Date.now() }
      : { lat: old.lat, lng: old.lng, text: old.text || null, at: Date.now(), failed: !old.text };
    queueRender();
  }

  // Следующий запрос — через секунду (если этот ходил в сеть)
  setTimeout(() => { geoBusy = false; pumpGeo(); }, fromNet ? 1100 : 0);
}

// Текст адреса для показа
function addrText(id) {
  const p = lastKnown[id], a = addr[id];
  if (!p) return null;
  if (a && a.text) return a.text;
  if (a && a.failed) return 'не удалось определить (' + p.lat.toFixed(5) + ', ' + p.lng.toFixed(5) + ')';
  return 'определяется…';
}
