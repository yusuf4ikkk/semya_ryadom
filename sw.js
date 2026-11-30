// =============================================================================
// sw.js — «уборщик» после старой HTML-версии сайта.
// Старая версия ставила в браузеры свой service worker по этому адресу и кэшировала файлы.
// Браузер сам скачает этот новый sw.js, и он: удалит старый кэш, снимет себя
// и перезагрузит открытые вкладки — уже на новое приложение.
// =============================================================================

self.addEventListener('install', () => self.skipWaiting());

self.addEventListener('activate', (event) => {
  event.waitUntil((async () => {
    try {
      for (const key of await caches.keys()) await caches.delete(key);
    } catch (e) {}
    try {
      await self.registration.unregister();
    } catch (e) {}
    try {
      const clients = await self.clients.matchAll({ type: 'window' });
      clients.forEach((c) => { if (c.url && 'navigate' in c) c.navigate(c.url); });
    } catch (e) {}
  })());
});
