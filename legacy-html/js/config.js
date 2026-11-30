/* ==========================================================================
   config.js — настройки и общее состояние приложения
   Этот файл подключается первым: всё, что здесь объявлено, видно в остальных.
   ========================================================================== */


/* ---------- Короткие помощники для страницы и хранилища ---------- */

// Найти элемент на странице по id
const $ = id => document.getElementById(id);

// Хранилище браузера (localStorage). Все ключи начинаются с «sr_».
// Обёрнуто в try/catch: в приватном режиме хранилище может быть недоступно.
const store = {
  get(k) {
    try { return localStorage.getItem('sr_' + k); } catch (e) { return null; }
  },
  set(k, v) {
    try {
      if (v == null) localStorage.removeItem('sr_' + k);
      else localStorage.setItem('sr_' + k, v);
    } catch (e) {}
  },
};


/* ---------- Серверы и внешние сервисы ---------- */

// Два бесплатных публичных MQTT-сервера: пишем в оба, читаем из обоих —
// если один недоступен, работает второй. Список можно переопределить в хранилище.
let BROKERS = ['wss://broker.emqx.io:8084/mqtt', 'wss://broker.hivemq.com:8884/mqtt'];
try {
  const custom = JSON.parse(store.get('brokers'));
  if (Array.isArray(custom) && custom.length) BROKERS = custom;
} catch (e) {}

const GEO_URL   = 'https://nominatim.openstreetmap.org/reverse';  // адрес по координатам
const ROUTE_URL = 'https://routing.openstreetmap.de';             // построение маршрута


/* ---------- Константы ---------- */

const STALE     = 3 * 60 * 1000;   // позиция старше 3 минут считается устаревшей
const HEARTBEAT = 60 * 1000;       // даже стоя на месте, обновляем позицию раз в минуту

// Градиенты кружков-аватарок (если нет фото) — та же палитра, что у Telegram
const COLORS = [
  ['#ff885e', '#ff516a'],   // красный
  ['#ffcd6a', '#ffa85c'],   // оранжевый
  ['#82b1ff', '#665fff'],   // фиолетовый
  ['#a0de7e', '#54cb68'],   // зелёный
  ['#53edd6', '#28c9b7'],   // бирюзовый
  ['#72d5fd', '#2a9ef1'],   // голубой
  ['#e0a2f3', '#d669ed'],   // розовый
];

// Алфавит для кода семьи и id: без похожих символов (нет O/0, I/1)
const ALPH = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

// Фото принимаем только как картинку JPEG/PNG/WebP в виде data URL и не больше AVA_MAX символов
const AVA_RE  = /^data:image\/(jpeg|png|webp);base64,[A-Za-z0-9+/]+=*$/;
const AVA_MAX = 120000;

const enc = new TextEncoder();
const dec = new TextDecoder();


/* ---------- Я (этот телефон) ---------- */

const me = {
  id:    store.get('id'),
  name:  store.get('name')  || '',
  phone: store.get('phone') || '',   // только цифры, с кодом страны
};
if (!me.id) {
  me.id = [...crypto.getRandomValues(new Uint8Array(9))].map(b => ALPH[b % 32]).join('');
  store.set('id', me.id);
}

let myAvatar = store.get('avatar') || '';      // моё фото (data URL)
if (!AVA_RE.test(myAvatar)) myAvatar = '';
let avatarTs = +store.get('avatarTs') || 0;    // когда фото менялось — чтобы родные брали самое новое


/* ---------- Состояние приложения ---------- */

// Семья и связь
let code = null;        // код семьи, например «ABCD EFGH JKLM»
let key = null;         // ключ шифрования, выведенный из кода
let base = null;        // адрес канала семьи на MQTT-сервере
let clients = [];       // подключения к MQTT-серверам

// Участники
let members = {};       // id → последнее состояние участника (имя, номер, координаты…)
let avatars = {};       // id → { img, ts } — фото других участников
let lastKnown = {};     // id → { lat, lng, ts } — последнее известное место

// Моя геолокация
let watchId = null;     // слежение за GPS (null — передача выключена)
let hbTimer = null;     // таймер «пульса» раз в минуту
let lastPos = null;     // моя последняя позиция
let lastPubAt = 0;      // когда я последний раз отправлял состояние
let oneShot = null;     // разовое определение места (для маршрута без передачи)
let wake = null;        // блокировка гашения экрана

// Карта
let map = null;
let markers = {};       // id → маркер на карте
let fitted = false;     // карта уже подогнана под всех участников
let mapView = { center: [42.87, 74.6], zoom: 12 };   // где карта стояла, когда её было видно (центр — Бишкек)

// Уведомления «рядом»
let nearState = {};     // «idA|idB» → 'near' | 'far'
let swReg = null;       // service worker для системных уведомлений

// Адреса
let addr = {};          // id → { lat, lng, text, at, pending, failed }
let geoQ = [];          // очередь запросов адреса
let geoBusy = false;
const geoCache = new Map();   // «lat,lng» → адрес

// Карточка участника и маршрут
let selected = null;    // id открытого в карточке участника
let route = null;       // { id, mode, info, from, to, at, coords }
let routeLayer = null;  // линия маршрута на карте
let routeSeq = 0;       // номер запроса — чтобы старые ответы не перетёрли новый маршрут
let routeBusy = false;

// Перерисовка не чаще одного раза за кадр
let renderQueued = false;

// Чат
let chat = new Map();   // id сообщения → { id, from, name, ts, type, text, lat, lng, pending }
let chatRead = 0;       // время последнего прочитанного сообщения
let tempMarker = null;  // временная метка на карте (место из чата)

// Разделы и батарея
let tab = 'map';        // открытый раздел: map | chat | family | me
let battery = null;     // мой заряд: { level: 0–100, charging }


/* ---------- Название и чат ---------- */

const APP_NAME  = 'Орунбековы';
const CHAT_TTL  = 7 * 86400;   // сообщения хранятся на сервере 7 дней
const CHAT_KEEP = 300;         // в телефоне — не больше 300 последних
const CHAT_MAX  = 2000;        // длина сообщения, символов

// Быстрые фразы над полем ввода
const QUICK = ['Я дома', 'Выезжаю', 'Скоро буду', 'Всё хорошо', 'Перезвони мне', 'Где ты?'];
