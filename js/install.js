/* ==========================================================================
   install.js — кнопка «Скачать приложение»
   Видна только когда сайт открыт в браузере (не установленное приложение).
   • Android и компьютер (Chrome, Edge): системное окно установки в одно нажатие.
   • iPhone и iPad: окна установки у Safari нет — показываем подсказку с шагами.
   ========================================================================== */


let installEvt = null;   // событие браузера «можно установить» (Chrome/Edge)

// Открыто как установленное приложение?
const isStandalone = () => matchMedia('(display-mode: standalone)').matches || navigator.standalone === true;
const isIOS = () => /iphone|ipad|ipod/i.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
const isIOSSafari = () => isIOS() && !/crios|fxios|edgios|yabrowser|opios/i.test(navigator.userAgent);

// Показать / спрятать все кнопки «Скачать»
function installUI() {
  const show = !isStandalone();
  document.querySelectorAll('.install').forEach(b => { b.hidden = !show; });
}

// Нажали «Скачать»
async function installApp() {
  if (installEvt) {
    installEvt.prompt();
    try { await installEvt.userChoice; } catch (e) {}
    installEvt = null;
    return;
  }
  showInstallHelp();
}

// Подсказка, если браузер не умеет ставить сам
function showInstallHelp() {
  const steps = $('installSteps');
  steps.replaceChildren();
  const step = (ic, text) => steps.append(el('li', '', null, el('span', 'ico', null, icon(ic)), el('span', '', text)));

  if (isIOS() && !isIOSSafari()) {
    $('installTitle').textContent = 'Откройте сайт в Safari';
    step('external', 'На iPhone установить приложение можно только из Safari. Скопируйте адрес сайта и откройте его в Safari.');
  } else if (isIOS()) {
    $('installTitle').textContent = 'Установка на iPhone';
    step('share', 'Нажмите кнопку «Поделиться» внизу экрана');
    step('add', 'Пролистайте вниз и выберите «На экран "Домой"»');
    step('check', 'Нажмите «Добавить» — иконка «Орунбековы» появится на экране');
  } else {
    $('installTitle').textContent = 'Установка приложения';
    step('menu', 'Откройте меню браузера (⋮ справа вверху)');
    step('download', 'Выберите «Установить приложение» или «Добавить на главный экран»');
    step('check', 'Подтвердите — иконка «Орунбековы» появится на экране');
  }
  $('installSheet').hidden = false;
}


/* ---------- События ---------- */

addEventListener('beforeinstallprompt', e => {   // Chrome/Edge: установка в одно нажатие
  e.preventDefault();
  installEvt = e;
  installUI();
});

addEventListener('appinstalled', () => {
  installEvt = null;
  installUI();
  toast('Готово! Приложение «Орунбековы» установлено — ищите иконку на экране.');
});

matchMedia('(display-mode: standalone)').addEventListener('change', installUI);

document.addEventListener('click', e => { if (e.target.closest('.install')) installApp(); });
$('installClose').onclick = () => { $('installSheet').hidden = true; };

installUI();
