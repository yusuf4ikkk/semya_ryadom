/* ==========================================================================
   theme.js — светлая и тёмная тема
   Режимы: 'auto' (как в телефоне), 'light', 'dark'. Выбор хранится в браузере.
   Сама тема — атрибут <html data-theme="light|dark">; первый раз его ставит
   маленький скрипт в <head>, чтобы страница сразу открылась в нужной теме.
   ========================================================================== */


const darkQuery = matchMedia('(prefers-color-scheme: dark)');

// Сохранённый режим
function themeMode() {
  const m = store.get('theme');
  return m === 'light' || m === 'dark' ? m : 'auto';
}

// Какая тема получится при этом режиме
const resolveTheme = mode => (mode === 'dark' || (mode === 'auto' && darkQuery.matches) ? 'dark' : 'light');

// Применить тему: атрибут на <html>, цвет строки состояния телефона, кнопки, линия маршрута
function applyTheme() {
  const theme = resolveTheme(themeMode());
  document.documentElement.dataset.theme = theme;
  $('themeColor').content = theme === 'dark' ? '#0a1119' : '#eef3f9';

  for (const b of $('themeSeg').querySelectorAll('button')) {
    b.classList.toggle('on', b.dataset.mode === themeMode());
  }

  // Перекрасить уже нарисованный маршрут и маркеры под новую тему
  if (typeof routeLayer !== 'undefined' && routeLayer && routeLayer.setStyle && route && route.coords) {
    routeLayer.setStyle({ color: cssVar('--route') });
  }
  for (const id in markers) markers[id]._sig = null;
  if (typeof queueRender === 'function' && code) queueRender();
}

// Значение CSS-переменной текущей темы
const cssVar = name => getComputedStyle(document.documentElement).getPropertyValue(name).trim();

// Сменить режим с анимацией: новая тема расходится кругом от нажатой кнопки (как в Telegram)
function setThemeMode(mode, fromEl) {
  const before = document.documentElement.dataset.theme;
  const change = () => { store.set('theme', mode === 'auto' ? null : mode); applyTheme(); };

  const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches;
  if (!document.startViewTransition || reduce || resolveTheme(mode) === before) { change(); return; }

  const r = fromEl ? fromEl.getBoundingClientRect() : { left: innerWidth / 2, top: 0, width: 0, height: 0 };
  const x = r.left + r.width / 2, y = r.top + r.height / 2;
  const radius = Math.hypot(Math.max(x, innerWidth - x), Math.max(y, innerHeight - y));

  document.startViewTransition(change).ready.then(() => {
    document.documentElement.animate(
      { clipPath: [`circle(0px at ${x}px ${y}px)`, `circle(${radius}px at ${x}px ${y}px)`] },
      { duration: 550, easing: 'cubic-bezier(.4, 0, .2, 1)', pseudoElement: '::view-transition-new(root)' },
    );
  }).catch(() => {});
}


/* ---------- Кнопки ---------- */

// Солнце/луна в шапке: переключить на противоположную тему
$('themeBtn').onclick = e => {
  const next = document.documentElement.dataset.theme === 'dark' ? 'light' : 'dark';
  setThemeMode(next, e.currentTarget);
};

// «Авто / Светлая / Тёмная» в настройках
$('themeSeg').onclick = e => {
  const b = e.target.closest('button[data-mode]');
  if (b) setThemeMode(b.dataset.mode, b);
};

// В режиме «Авто» следуем за телефоном, если тема там поменялась
darkQuery.addEventListener('change', () => { if (themeMode() === 'auto') applyTheme(); });

applyTheme();
