/* ==========================================================================
   profile.js — мой профиль: фото (аватарка), имя, номер WhatsApp
   ========================================================================== */


/* ---------- Аватарки ---------- */

// Фото участника (data URL) или пустая строка
function avatarOf(id) {
  if (id === me.id) return myAvatar;
  return (avatars[id] && avatars[id].img) || '';
}

// Кружок-аватарка: фото, а если его нет — первая буква имени на цветном фоне
function avatarEl(m, big) {
  const av = document.createElement('span');
  av.className = 'av' + (big ? ' big' : '');
  av.style.background = colorOf(m.id);

  const src = avatarOf(m.id);
  if (src) {
    const img = document.createElement('img');
    img.src = src;
    img.alt = '';
    av.append(img);
  } else {
    av.textContent = ([...m.name][0] || '?').toUpperCase();   // [...] — целый символ, даже если это смайлик
  }
  return av;
}

// Сжать выбранное фото в квадрат 160×160 JPEG (несколько килобайт)
async function makeAvatar(file) {
  const url = URL.createObjectURL(file);
  try {
    const img = await new Promise((ok, fail) => {
      const i = new Image();
      i.onload = () => ok(i);
      i.onerror = fail;
      i.src = url;
    });

    const w = img.naturalWidth, h = img.naturalHeight, side = Math.min(w, h);
    if (!side) throw new Error('empty');

    const S = 160;
    const canvas = document.createElement('canvas');
    canvas.width = canvas.height = S;
    const ctx = canvas.getContext('2d');
    ctx.fillStyle = '#fff';                 // белый фон для прозрачных PNG
    ctx.fillRect(0, 0, S, S);
    ctx.drawImage(img, (w - side) / 2, (h - side) / 2, side, side, 0, 0, S, S);   // центр картинки

    // Пробуем всё более сильное сжатие, пока фото не влезет в лимит
    for (const quality of [0.82, 0.7, 0.55]) {
      const data = canvas.toDataURL('image/jpeg', quality);
      if (data.length <= AVA_MAX && AVA_RE.test(data)) return data;
    }
    throw new Error('too big');
  } finally {
    URL.revokeObjectURL(url);
  }
}

// Сохранить своё фото и отправить семье ('' — удалить)
function setMyAvatar(data) {
  myAvatar = data;
  avatarTs = Date.now();
  store.set('avatar', data || null);
  store.set('avatarTs', String(avatarTs));
  profileUI();
  publishAvatar();
  queueRender();
}


/* ---------- Номер и имя ---------- */

// Проверить номер. Возвращает цифры, '' (номер не указан) или null (номер неправильный)
function phoneOk(raw) {
  const d = digits(raw);
  if (String(raw).trim() && (d.length < 7 || d.length > 15)) {
    toast('Проверьте номер WhatsApp: нужен полный номер с кодом страны, например +996 555 123 456.');
    return null;
  }
  return d;
}

// Запомнить имя и номер
function saveMe(name, phone) {
  me.name = name;
  me.phone = phone;
  store.set('name', name);
  store.set('phone', phone);
}

// Показать профиль в карточке «Мой профиль»
function profileUI() {
  $('pAv').replaceChildren(avatarEl({ id: me.id, name: me.name }, true));
  $('photoDel').hidden = !myAvatar;
  // не перезаписываем поле, пока человек в нём печатает
  if (document.activeElement !== $('pName')) $('pName').value = me.name;
  if (document.activeElement !== $('pPhone')) $('pPhone').value = fmtPhone(me.phone);
}


/* ---------- Кнопки карточки «Мой профиль» ---------- */

$('photo').onchange = async e => {
  const file = e.target.files && e.target.files[0];
  e.target.value = '';          // чтобы можно было выбрать то же фото ещё раз
  if (!file) return;
  try {
    setMyAvatar(await makeAvatar(file));
  } catch (err) {
    toast('Не удалось открыть это фото. Попробуйте другое (JPG или PNG).');
  }
};

$('photoDel').onclick = () => setMyAvatar('');

$('pSave').onclick = () => {
  const name = $('pName').value.trim().slice(0, 24);
  if (!name) { $('pName').focus(); return; }
  const phone = phoneOk($('pPhone').value);
  if (phone === null) return;

  saveMe(name, phone);
  $('name').value = name;                       // и на экране входа тоже
  $('phone').value = fmtPhone(phone);

  $('pSave').textContent = 'Сохранено';
  setTimeout(() => { $('pSave').textContent = 'Сохранить'; }, 1800);

  announce();
  profileUI();
};
