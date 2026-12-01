// =============================================================================
// power.dart — чтобы геолокация и уведомления работали всегда (Android):
// «Разрешить всегда» для геолокации, работа без ограничений батареи,
// автозапуск в оболочках Xiaomi/Huawei/OPPO/vivo, разрешение на уведомления.
// Окно приложения отвечает через канал «orunbekovy/power» (MainActivity.kt).
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';

const _ch = MethodChannel('orunbekovy/power');

bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Что мешает работать в фоне
typedef BgStatus = ({
  bool location, // геолокация «Разрешить всегда»
  bool battery, // без ограничений батареи
  bool notifications, // уведомления разрешены
});

Future<BgStatus> bgStatus() async => (
  location: await hasAlwaysLocation(),
  battery: await batteryUnrestricted(),
  notifications: await notificationsAllowed(),
);

/* ---------- Геолокация «всегда» ---------- */

Future<bool> hasAlwaysLocation() async {
  if (!_android) return true;
  try {
    return await Geolocator.checkPermission() == LocationPermission.always;
  } catch (_) {
    return false;
  }
}

/// Попросить «Разрешить всегда». Android 11+ открывает экран разрешения —
/// там нужно выбрать «Разрешить в любом режиме». Если система больше не спрашивает
/// (дважды отказали) — открываем настройки приложения.
Future<bool> askAlwaysLocation() async {
  if (!_android) return true;
  try {
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.always) return true;
    if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
    if (p == LocationPermission.deniedForever) {
      await Geolocator.openAppSettings();
      return false;
    }
    if (p == LocationPermission.whileInUse) {
      final t = DateTime.now();
      p = await Geolocator.requestPermission();
      if (p == LocationPermission.always) return true;
      // Ответ пришёл мгновенно — система ничего не показала: открываем настройки сами
      if (DateTime.now().difference(t).inMilliseconds < 500) {
        await Geolocator.openAppSettings();
      }
    }
  } catch (_) {
    await openAppSettings();
  }
  return false;
}

/* ---------- Батарея и автозапуск ---------- */

Future<bool> batteryUnrestricted() async {
  if (!_android) return true;
  try {
    return await _ch.invokeMethod<bool>('batteryUnrestricted') ?? true;
  } catch (_) {
    return true; // нет канала (например, в тестах) — не мешаем
  }
}

Future<void> askBatteryUnrestricted() async {
  if (!_android) return;
  try {
    await _ch.invokeMethod('askBatteryUnrestricted');
  } catch (_) {}
}

/// Экран автозапуска (Xiaomi, Huawei, OPPO, vivo…) или настройки приложения
Future<void> openAutostart() async {
  if (!_android) return;
  try {
    await _ch.invokeMethod('openAutostart');
  } catch (_) {}
}

Future<void> openAppSettings() async {
  if (!_android) return;
  try {
    await _ch.invokeMethod('openAppSettings');
  } catch (_) {}
}

/// Производитель телефона — чтобы подсказать про автозапуск там, где он нужен
Future<String> manufacturer() async {
  if (!_android) return '';
  try {
    return (await _ch.invokeMethod<String>('manufacturer') ?? '').toLowerCase();
  } catch (_) {
    return '';
  }
}

/// Оболочки, которые сами закрывают приложения в фоне, пока не включишь «Автозапуск»
bool needsAutostart(String maker) => const [
  'xiaomi',
  'redmi',
  'poco',
  'huawei',
  'honor',
  'oppo',
  'realme',
  'oneplus',
  'vivo',
  'iqoo',
  'asus',
  'meizu',
  'tecno',
  'infinix',
  'itel',
].any(maker.contains);

/* ---------- Уведомления ---------- */

Future<bool> notificationsAllowed() async {
  if (!_android) return true;
  try {
    return await FlutterLocalNotificationsPlugin()
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.areNotificationsEnabled() ??
        true;
  } catch (_) {
    return true;
  }
}
