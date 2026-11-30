/* ==========================================================================
   sw.js — service worker: быстрый запуск, работа без интернета, уведомления
   Как кэшируем:
   • свой код (HTML/JS/CSS/иконки) — сначала сеть, чтобы обновления приходили
     сразу; нет сети или она медленнее 4 с — берём из кэша;
   • библиотеки с версией в адресе (unpkg) и шрифты — сразу из кэша,
     в фоне обновляем;
   • плитки карты — из кэша (не больше 400 штук), иначе из сети.
   Адреса, координаты маршрута и связь с семьёй не кэшируются.
   ========================================================================== */

const VERSION = 'v3';
const APP = 'orunbekovy-app-' + VERSION;
const LIBS = 'orunbekovy-libs-v1';
const TILES = 'orunbekovy-tiles-v1';
const TILES_MAX = 400;

// Файлы приложения — скачиваем при установке
const SHELL = [
  './', 'index.html', 'manifest.json', 'icon.svg', 'css/style.css',
  'js/config.js', 'js/utils.js', 'js/theme.js', 'js/crypto.js', 'js/network.js', 'js/location.js',
  'js/profile.js', 'js/address.js', 'js/route.js', 'js/chat.js', 'js/ui.js', 'js/tabs.js',
  'js/install.js', 'js/main.js',
  'icons/icon-192.png', 'icons/favicon-32.png',
];


/* ---------- Установка и обновление ---------- */

self.addEventListener('install', e => {
  e.waitUntil(caches.open(APP).then(c => c.addAll(SHELL)).catch(() => {}).then(() => self.skipWaiting()));
});

self.addEventListener('activate', e => {
  e.waitUntil((async () => {
    // Удалить кэши старых версий
    const keep = [APP, LIBS, TILES];
    for (const k of await caches.keys()) if (!keep.includes(k)) await caches.delete(k);
    await self.clients.claim();
  })());
});


/* ---------- Запросы ---------- */

self.addEventListener('fetch', e => {
  const req = e.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);

  if (url.origin === location.origin) { e.respondWith(networkFirst(req)); return; }
  if (url.hostname === 'unpkg.com' || url.hostname.endsWith('fonts.googleapis.com') || url.hostname.endsWith('fonts.gstatic.com')) {
    e.respondWith(staleWhileRevalidate(req, LIBS)); return;
  }
  if (url.hostname.endsWith('tile.openstreetmap.org')) { e.respondWith(tile(req)); return; }
  // Всё остальное (адреса, маршруты) — напрямую в сеть
});

// Свой код: сеть (до 4 с), иначе кэш
async function networkFirst(req) {
  const cache = await caches.open(APP);
  try {
    const res = await Promise.race([
      fetch(req),
      new Promise((_, no) => setTimeout(() => no(new Error('slow')), 4000)),
    ]);
    if (res.status === 200) cache.put(req, res.clone()).catch(() => {});   // частичные ответы (206) не кэшируем
    return res;
  } catch (e) {
    const hit = await cache.match(req, { ignoreSearch: true }) || (req.mode === 'navigate' && await cache.match('index.html'));
    if (hit) return hit;
    return fetch(req);   // ждём сеть, если в кэше ничего нет
  }
}

// Библиотеки и шрифты: сразу из кэша, в фоне — свежая копия
async function staleWhileRevalidate(req, name) {
  const cache = await caches.open(name);
  const hit = await cache.match(req);
  const fresh = fetch(req)
    .then(res => { if (res.status === 200) cache.put(req, res.clone()).catch(() => {}); return res; })
    .catch(() => hit || Response.error());
  return hit || fresh;
}

// Плитки карты: кэш, иначе сеть; храним не больше TILES_MAX
async function tile(req) {
  const cache = await caches.open(TILES);
  const hit = await cache.match(req);
  if (hit) return hit;
  const res = await fetch(req);
  if (res.status === 200) {   // непрозрачные (no-cors) ответы не храним: браузер считает их по несколько МБ
    await cache.put(req, res.clone()).catch(() => {});
    const keys = await cache.keys();
    for (let i = 0; i < keys.length - TILES_MAX; i++) await cache.delete(keys[i]);   // самые старые — вон
  }
  return res;
}


/* ---------- Уведомления ---------- */

// Нажали на уведомление — открыть приложение
self.addEventListener('notificationclick', e => {
  e.notification.close();
  e.waitUntil(self.clients.matchAll({ type: 'window' }).then(cs => cs.length ? cs[0].focus() : self.clients.openWindow('./')));
});
