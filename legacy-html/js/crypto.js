/* ==========================================================================
   crypto.js — шифрование кодом семьи
   Ключ AES-256 выводится из кода семьи (PBKDF2). Сервер видит только
   зашифрованные данные; прочитать их может лишь тот, кто знает код.
   ========================================================================== */


// Получить ключ шифрования из кода семьи
async function deriveKey(familyCode) {
  const raw = await crypto.subtle.importKey('raw', enc.encode(familyCode), 'PBKDF2', false, ['deriveKey']);
  return crypto.subtle.deriveKey(
    { name: 'PBKDF2', salt: enc.encode('semya-ryadom/v1'), iterations: 150000, hash: 'SHA-256' },
    raw,
    { name: 'AES-GCM', length: 256 },
    false,
    ['encrypt', 'decrypt'],
  );
}

// Адрес канала семьи на сервере — тоже выводится из кода (сам код на сервер не попадает)
async function deriveTopic(familyCode) {
  const hash = await crypto.subtle.digest('SHA-256', enc.encode('topic|' + familyCode));
  return 'semyaryadom/v1/' + hex(hash).slice(0, 40);
}

// Зашифровать объект → строка base64 (12 байт IV + шифротекст)
async function seal(obj) {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const ct = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, key, enc.encode(JSON.stringify(obj))));
  const out = new Uint8Array(12 + ct.length);
  out.set(iv);
  out.set(ct, 12);
  return b64(out);
}

// Расшифровать строку → объект (или null, если данные чужие или повреждены)
async function unseal(s) {
  try {
    const u = unb64(s);
    const plain = await crypto.subtle.decrypt({ name: 'AES-GCM', iv: u.slice(0, 12) }, key, u.slice(12));
    return JSON.parse(dec.decode(plain));
  } catch (e) {
    return null;
  }
}
