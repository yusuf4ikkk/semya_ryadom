/* ==========================================================================
   tabs.js — разделы приложения и нижняя панель-островок
   Разделы: Карта · Чат · Семья · Профиль. Последний открытый запоминается.
   ========================================================================== */


const TABS = ['map', 'chat', 'family', 'me'];
const TAB_TITLES = { map: 'Карта семьи', chat: 'Чат семьи', family: 'Семья', me: 'Профиль и настройки' };

function showTab(name) {
  if (!TABS.includes(name)) name = 'map';
  const changed = tab !== name;
  tab = name;
  store.set('tab', name);

  for (const t of TABS) $('view-' + t).hidden = t !== name;
  document.querySelectorAll('#tabbar [data-tab]').forEach(b => {
    const on = b.dataset.tab === name;
    b.classList.toggle('on', on);
    if (on) b.setAttribute('aria-current', 'page'); else b.removeAttribute('aria-current');
  });
  $('tabbar').style.setProperty('--i', TABS.indexOf(name));   // «капля» переезжает под вкладку
  $('subTitle').textContent = TAB_TITLES[name];

  if (name === 'map' && map) setTimeout(() => map.invalidateSize(), 40);   // карта была скрыта — пересчитать размер
  if (name === 'chat') { if (changed) chatOpenedAt = Date.now(); renderChat(true); }
  else if (changed) scrollTo({ top: 0 });
  if (name === 'family' || name === 'map') render();   // эти разделы рисуются, только когда видны
}

// Нажатие на вкладку
$('tabbar').onclick = e => {
  const b = e.target.closest('[data-tab]');
  if (b) showTab(b.dataset.tab);
};
