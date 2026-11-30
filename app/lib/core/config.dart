// =============================================================================
// config.dart — настройки приложения. Значения совпадают с сайтом (js/config.js),
// чтобы приложение и сайт работали в одной семье.
// =============================================================================

import 'package:flutter/painting.dart';

const appName = 'Орунбековы';

/// Адрес сайта на Vercel — для ссылок-приглашений (например, 'https://orunbekovy.vercel.app/').
/// Пусто — в приглашении отправляется только код семьи.
const siteUrl = '';

/// Два бесплатных публичных MQTT-сервера (через WebSocket, как на сайте):
/// пишем в оба, читаем из обоих — если один недоступен, работает второй.
const brokers = [
  (host: 'broker.emqx.io', port: 8084, path: '/mqtt'),
  (host: 'broker.hivemq.com', port: 8884, path: '/mqtt'),
];

const geoUrl =
    'https://nominatim.openstreetmap.org/reverse'; // адрес по координатам
const routeUrl = 'https://routing.openstreetmap.de'; // построение маршрута
const tileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
// Спутник и гибрид — снимки Esri World Imagery + подписи мест и дороги поверх
const satUrl =
    'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}';
const roadsUrl =
    'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Transportation/MapServer/tile/{z}/{y}/{x}';
const labelsUrl =
    'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}';
const userAgent = 'Orunbekovy/1.0 (family locator app)'; // OpenStreetMap просит представляться

const stale = Duration(minutes: 3); // позиция старше — устаревшая
const heartbeat = Duration(minutes: 1); // «пульс», даже если стоим на месте

/// Алфавит для кода семьи и id: без похожих символов (нет O/0, I/1)
const alph = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

/// Фото: только JPEG/PNG/WebP data URL, не больше avaMax символов
const avaMax = 120000;
final avaRe = RegExp(r'^data:image/(jpeg|png|webp);base64,[A-Za-z0-9+/]+=*$');

/// Чат
const chatTtl = 7 * 86400; // секунд на сервере
const chatKeep = 300; // в телефоне
const chatMax = 2000; // символов в сообщении
const quickPhrases = [
  'Я дома',
  'Выезжаю',
  'Скоро буду',
  'Всё хорошо',
  'Перезвони мне',
  'Где ты?',
];

/// Градиенты аватарок — как у Telegram и на сайте
const avatarColors = [
  [Color(0xFFFF885E), Color(0xFFFF516A)],
  [Color(0xFFFFCD6A), Color(0xFFFFA85C)],
  [Color(0xFF82B1FF), Color(0xFF665FFF)],
  [Color(0xFFA0DE7E), Color(0xFF54CB68)],
  [Color(0xFF53EDD6), Color(0xFF28C9B7)],
  [Color(0xFF72D5FD), Color(0xFF2A9EF1)],
  [Color(0xFFE0A2F3), Color(0xFFD669ED)],
];

/// Центр карты по умолчанию — Бишкек
const defaultCenter = (lat: 42.87, lng: 74.6);
