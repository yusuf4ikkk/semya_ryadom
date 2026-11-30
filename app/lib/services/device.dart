// =============================================================================
// device.dart — возможности телефона: геолокация, батарея, фото, уведомления,
// вибрация, экран без гашения, внешние ссылки
// =============================================================================

import 'dart:async';
import 'dart:convert';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/config.dart';
import '../core/util.dart';

/* ---------- Геолокация ---------- */

/// Разрешение на геолокацию. Возвращает текст ошибки или null, если всё хорошо.
Future<String?> ensureLocation() async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    return 'Включите геолокацию (GPS) в настройках телефона.';
  }
  var p = await Geolocator.checkPermission();
  if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
  if (p == LocationPermission.deniedForever) {
    return 'Доступ к геолокации запрещён навсегда. Разрешите его в настройках телефона: Приложения → $appName → Разрешения.';
  }
  if (p == LocationPermission.denied) {
    return 'Без доступа к геолокации семья не увидит, где вы.';
  }
  return null;
}

/// Слежение за позицией. На Android — с постоянным уведомлением:
/// тогда передача не прерывается, даже если свернуть приложение.
Stream<Position> positionStream() {
  final LocationSettings s =
      defaultTargetPlatform == TargetPlatform.android && !kIsWeb
      ? AndroidSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 10,
          foregroundNotificationConfig: const ForegroundNotificationConfig(
            notificationTitle: '$appName — геолокация передаётся',
            notificationText:
                'Семья видит, где вы. Выключить можно в приложении.',
            enableWakeLock: true,
            setOngoing: true,
          ),
        )
      : const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 10,
        );
  return Geolocator.getPositionStream(locationSettings: s);
}

/// Разово определить место
Future<Pos?> positionOnce() async {
  if (await ensureLocation() != null) return null;
  try {
    final p = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 20),
      ),
    );
    return (lat: p.latitude, lng: p.longitude);
  } catch (_) {
    return null;
  }
}

/* ---------- Батарея ---------- */

final _battery = Battery();

/// Следить за зарядом: вызывает cb(уровень, заряжается)
Future<void> watchBattery(void Function(int level, bool charging) cb) async {
  try {
    var level = await _battery.batteryLevel;
    var charging = (await _battery.batteryState) == BatteryState.charging;
    cb(level, charging);
    _battery.onBatteryStateChanged.listen((s) async {
      charging = s == BatteryState.charging || s == BatteryState.full;
      level = await _battery.batteryLevel;
      cb(level, charging);
    });
    Timer.periodic(const Duration(minutes: 2), (_) async {
      final l = await _battery.batteryLevel;
      if ((l - level).abs() >= 5) {
        level = l;
        cb(level, charging);
      }
    });
  } catch (_) {}
}

/* ---------- Фото для аватарки ---------- */

/// Выбрать фото из галереи и сжать в квадрат 160×160 JPEG (data URL, как на сайте)
Future<String?> pickAvatar() async {
  final f = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    maxWidth: 1200,
    maxHeight: 1200,
  );
  if (f == null) return null;
  final src = img.decodeImage(await f.readAsBytes());
  if (src == null) throw const FormatException('bad image');
  final square = img.copyResizeCropSquare(src, size: 160);
  for (final q in [82, 70, 55]) {
    final data =
        'data:image/jpeg;base64,${base64Encode(img.encodeJpg(square, quality: q))}';
    if (data.length <= avaMax) return data;
  }
  throw const FormatException('too big');
}

/// Байты картинки из data URL (для показа)
Uint8List? avatarBytes(String dataUrl) {
  if (dataUrl.isEmpty || !avaRe.hasMatch(dataUrl)) return null;
  try {
    return base64Decode(dataUrl.substring(dataUrl.indexOf(',') + 1));
  } catch (_) {
    return null;
  }
}

/* ---------- Уведомления и вибрация ---------- */

final _notes = FlutterLocalNotificationsPlugin();
bool _notesReady = false;

Future<void> initNotifications({bool askPermission = true}) async {
  try {
    await _notes.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        web: WebInitializationSettings(),
      ),
    );
    _notesReady = true;
    // В браузере разрешение спрашиваем только по нажатию кнопки (иначе браузер откажет сам)
    if (!kIsWeb && askPermission) await askNotifications();
  } catch (_) {}
}

/// Попросить разрешение на уведомления. true — разрешено.
Future<bool> askNotifications() async {
  try {
    if (kIsWeb) {
      return await _notes
              .resolvePlatformSpecificImplementation<
                WebFlutterLocalNotificationsPlugin
              >()
              ?.requestNotificationsPermission() ??
          false;
    }
    return await _notes
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.requestNotificationsPermission() ??
        false;
  } catch (_) {
    return false;
  }
}

/// Уведомление + вибрация
Future<void> notify(String title, String body, {bool urgent = false}) async {
  try {
    await HapticFeedback.heavyImpact();
  } catch (_) {}
  if (!_notesReady) return;
  try {
    await _notes.show(
      id: (title + body).hashCode & 0x7fffffff,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          urgent ? 'sos' : 'family',
          urgent ? 'SOS' : 'Семья',
          channelDescription: urgent
              ? 'Тревога от родных'
              : 'Сообщения и «рядом»',
          importance: urgent ? Importance.max : Importance.high,
          priority: urgent ? Priority.max : Priority.high,
        ),
        web: const WebNotificationDetails(),
      ),
    );
  } catch (_) {}
}

/* ---------- Экран без гашения и ссылки ---------- */

Future<void> keepAwake(bool on) async {
  try {
    await (on
        ? WakelockPlus.enable()
        : WakelockPlus.disable()); // await — чтобы поймать и асинхронную ошибку
  } catch (_) {}
}

Future<bool> openExternal(String url) async {
  try {
    return await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {
    return false;
  }
}
