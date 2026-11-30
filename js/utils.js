/* ==========================================================================
   utils.js — мелкие помощники: преобразование строк, расстояния, форматирование
   ========================================================================== */


/* ---------- Строки и коды ---------- */

// Номер цвета участника — всегда один и тот же для одного id
const colorIdx = id => [...id].reduce((sum, ch) => sum + ch.charCodeAt(0), 0) % COLORS.length;

// Градиент кружка-аватарки участника
function colorOf(id) {
  const [top, bottom] = COLORS[colorIdx(id)];
  return `linear-gradient(180deg, ${top}, ${bottom})`;
}

// Цвет имени участника в чате
const nameColor = id => COLORS[colorIdx(id)][1];

// Случайный id из безопасного алфавита
const rid = (n = 12) => [...crypto.getRandomValues(new Uint8Array(n))].map(b => ALPH[b % 32]).join('');

// SVG-иконка из набора в index.html: icon('pin') → <svg class="ic"><use href="#i-pin"/></svg>
function icon(name, cls = 'ic') {
  const NS = 'http://www.w3.org/2000/svg';
  const svg = document.createElementNS(NS, 'svg');
  svg.setAttribute('class', cls);
  const use = document.createElementNS(NS, 'use');
  use.setAttribute('href', '#i-' + name);
  svg.append(use);
  return svg;
}

// Создать элемент: el('div', 'класс', 'текст', дочерние…)
function el(tag, cls, text, ...children) {
  const e = document.createElement(tag);
  if (cls) e.className = cls;
  if (text != null) e.textContent = text;
  e.append(...children);
  return e;
}

// Код семьи: только заглавные буквы и цифры
const norm = c => String(c || '').toUpperCase().replace(/[^A-Z0-9]/g, '');

// Код семьи для показа: группы по 4 символа через дефис
const pretty = c => c.match(/.{1,4}/g).join('-');

// Номер телефона: только цифры, не больше 15 (международный стандарт)
const digits = s => String(s || '').replace(/\D/g, '').slice(0, 15);

// Номер для показа: «996700111222» → «+996 700 111 222», «79001234567» → «+7 900 123-45-67»
function fmtPhone(d) {
  if (!d) return '';
  if (d.length === 11 && d[0] === '7') return `+7 ${d.slice(1, 4)} ${d.slice(4, 7)}-${d.slice(7, 9)}-${d.slice(9)}`;
  if (d.length === 12) return `+${d.slice(0, 3)} ${d.slice(3, 6)} ${d.slice(6, 9)} ${d.slice(9)}`;
  return '+' + d;
}

// Байты → шестнадцатеричная строка
const hex = buf => [...new Uint8Array(buf)].map(x => x.toString(16).padStart(2, '0')).join('');

// Байты → base64 (частями, чтобы не упереться в лимит аргументов на больших фото)
function b64(bytes) {
  let s = '';
  for (let i = 0; i < bytes.length; i += 0x8000) {
    s += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  }
  return btoa(s);
}

// base64 → байты
const unb64 = s => Uint8Array.from(atob(s), c => c.charCodeAt(0));


/* ---------- Координаты ---------- */

// Расстояние между двумя точками в метрах (формула гаверсинусов)
function dist(a, b) {
  const R = 6371000, r = Math.PI / 180;
  const dLat = (b.lat - a.lat) * r;
  const dLng = (b.lng - a.lng) * r;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(a.lat * r) * Math.cos(b.lat * r) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.asin(Math.sqrt(h));
}

// Есть ли у объекта правильные координаты
const validPos = p => p
  && Number.isFinite(p.lat) && Number.isFinite(p.lng)
  && Math.abs(p.lat) <= 90 && Math.abs(p.lng) <= 180;


/* ---------- Форматирование для людей ---------- */

// 850 → «850 м», 2300 → «2,3 км»
const fmt = m => m < 1000
  ? Math.round(m) + ' м'
  : (m / 1000).toFixed(1).replace('.', ',') + ' км';

// 1860 секунд → «31 мин», 4000 → «1 ч 7 мин»
function fmtDur(sec) {
  const m = Math.max(1, Math.round(sec / 60));
  if (m < 60) return m + ' мин';
  return Math.floor(m / 60) + ' ч' + (m % 60 ? ' ' + (m % 60) + ' мин' : '');
}

// Время сообщения: «14:05»
const hhmm = ts => new Date(ts).toLocaleTimeString('ru-RU', { hour: '2-digit', minute: '2-digit' });

// День сообщения: «Сегодня», «Вчера», «5 марта»
function dayLabel(ts) {
  const d = new Date(ts), today = new Date();
  const start = x => new Date(x.getFullYear(), x.getMonth(), x.getDate()).getTime();
  const diff = Math.round((start(today) - start(d)) / 86400000);
  if (diff === 0) return 'Сегодня';
  if (diff === 1) return 'Вчера';
  return d.toLocaleDateString('ru-RU', { day: 'numeric', month: 'long', year: d.getFullYear() === today.getFullYear() ? undefined : 'numeric' });
}

// Время → «только что», «5 мин назад», «3 ч назад», «2 дн назад»
function ago(ts) {
  const s = Math.max(0, (Date.now() - ts) / 1000);
  if (s < 60) return 'только что';
  if (s < 3600) return Math.round(s / 60) + ' мин назад';
  if (s < 172800) return Math.round(s / 3600) + ' ч назад';
  return Math.round(s / 86400) + ' дн назад';
}
