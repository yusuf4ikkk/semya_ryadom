// =============================================================================
// service.dart — фоновая служба Android и «мост» к ней из окна приложения.
//
// Служба работает, даже если приложение закрыть: в шторке висит значок
// «Орунбековы — на связи», а «сторож» (watcher.dart) присылает уведомления
// и, если включено, передаёт семье геолокацию.
//
// Тип службы: «обмен сообщениями» всегда; «геолокация» — только когда
// включена передача (Android требует разрешения на геолокацию ДО запуска такого типа).
// =============================================================================

import 'dart:async';
import 'dart:ui';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';

import '../core/config.dart';
import '../core/keyring.dart';
import '../core/store.dart';
import '../services/device.dart';
import 'watcher.dart';

/// Фоновая служба есть только в Android-приложении
bool get bgSupported =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

const _channelId = 'service';
const _noteId = 4242;

/* ===================================================================== */
/*                     Мост: окно приложения → служба                     */
/* ===================================================================== */

final _svc = FlutterBackgroundService();
bool? _withLocation; // с каким типом служба запущена сейчас

/// Служба запущена: тогда состояние семье отправляет она, и уведомления — тоже она
bool bgActive = false;

/// Запустить (или перезапустить с другим типом) службу для текущей семьи.
/// Если служба уже работает с тем же типом (например, после перезагрузки телефона
/// или когда приложение открыли снова) — не трогаем её: связь не прерывается.
Future<void> bgStart({required bool location}) async {
  if (!bgSupported) return;
  try {
    // Без «Разрешить всегда» Android 14+ не даст службе с геолокацией запуститься
    // после перезагрузки — тогда она запустится, когда откроют приложение.
    final boot =
        !location ||
        await Geolocator.checkPermission() == LocationPermission.always;
    if (await _svc.isRunning()) {
      _withLocation ??= switch (Store.get('bgWith')) {
        '1' => true,
        '0' => false,
        _ => null,
      };
      if (_withLocation == location) {
        await _configure(location: location, boot: boot);
        bgActive = true;
        return;
      }
      _svc.invoke('stop');
      await Future.delayed(const Duration(milliseconds: 600));
    }
    await FlutterLocalNotificationsPlugin()
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(
          const AndroidNotificationChannel(
            _channelId,
            'Связь с семьёй',
            description: 'Постоянный значок: приложение на связи и присылает уведомления',
            importance: Importance.low,
          ),
        );
    await _configure(location: location, boot: boot);
    bgActive = await _svc.startService();
    _withLocation = location;
    await Store.set('bgWith', location ? '1' : '0');
  } catch (_) {}
}

/// Настройки службы (только сохраняются — работающую службу не перезапускают)
Future<void> _configure({required bool location, required bool boot}) =>
    _svc.configure(
      androidConfiguration: AndroidConfiguration(
        onStart: bgMain,
        autoStart: false,
        autoStartOnBoot: boot,
        isForegroundMode: true,
        notificationChannelId: _channelId,
        foregroundServiceNotificationId: _noteId,
        initialNotificationTitle: appName,
        initialNotificationContent: 'Подключаемся к семье…',
        foregroundServiceTypes: [
          AndroidForegroundType.remoteMessaging,
          if (location) AndroidForegroundType.location,
        ],
      ),
      iosConfiguration: IosConfiguration(autoStart: false),
    );

Future<void> bgStop() async {
  if (!bgSupported) return;
  try {
    if (await _svc.isRunning()) _svc.invoke('stop');
  } catch (_) {}
  _withLocation = null;
  bgActive = false;
  await Store.set('bgWith', null);
}

void bgInvoke(String method, [Map<String, dynamic>? arg]) {
  if (!bgSupported) return;
  try {
    _svc.invoke(method, arg);
  } catch (_) {}
}

Stream<Map<String, dynamic>?> bgOn(String method) {
  if (!bgSupported) return const Stream.empty();
  try {
    return _svc.on(method);
  } catch (_) {
    return const Stream.empty(); // служба недоступна (например, в тестах) — просто без событий
  }
}

/* ===================================================================== */
/*                     Служба (отдельный поток Dart)                      */
/* ===================================================================== */

@pragma('vm:entry-point')
Future<void> bgMain(ServiceInstance service) async {
  // Любая неожиданная ошибка не должна остановить службу — ловим всё
  await runZonedGuarded(
    () => _serviceMain(service),
    (e, st) => debugPrint('Служба: $e'),
  );
}

Future<void> _serviceMain(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();
  await Store.init();
  await initNotifications(askPermission: false);

  MyInfo info() {
    return (
      id: Store.get('id') ?? '',
      name: Store.get('name') ?? '',
      phone: Store.get('phone') ?? '',
      radius: int.tryParse(Store.get('radius') ?? '') ?? 200,
      allPairs: Store.get('allPairs') == '1',
    );
  }

  final code = Store.get('code');
  if (code == null || info().id.isEmpty) {
    await service.stopSelf();
    return;
  }

  void status(String text) {
    if (service is AndroidServiceInstance) {
      service.setForegroundNotificationInfo(title: appName, content: text);
    }
  }

  // Мои ключи для личных чатов и групп — то же «зерно», что у окна приложения
  final seed = Store.get('idkey');
  final keys = seed == null ? null : await Keyring.fromSeed(info().id, seed);

  final w = FamilyWatcher(
    keys: keys,
    info: info,
    code: code,
    onAlert: (t, b, urgent) => notify(t, b, urgent: urgent),
    onStatus: status,
  );
  await w.start();

  // Батарея
  final battery = Battery();
  Future<void> readBattery() async {
    try {
      final l = await battery.batteryLevel;
      final s = await battery.batteryState;
      final c = s == BatteryState.charging || s == BatteryState.full;
      if (l != w.bat || c != w.chg) {
        w.bat = l;
        w.chg = c;
        w.announce();
      }
    } catch (_) {}
  }

  // Геолокация (если включена передача)
  StreamSubscription<Position>? posSub;
  Future<void> setSharing(bool on) async {
    await posSub?.cancel();
    posSub = null;
    w.setSharing(on);
    if (!on) return;
    try {
      posSub =
          Geolocator.getPositionStream(
            locationSettings: AndroidSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 10,
              intervalDuration: const Duration(seconds: 10),
            ),
          ).listen((p) {
            w.onPosition(p.latitude, p.longitude, p.accuracy.round());
            service.invoke('pos', {
              'lat': p.latitude,
              'lng': p.longitude,
              'acc': p.accuracy.round(),
            }); // окну приложения
          }, onError: (_) {});
    } catch (_) {}
  }

  await readBattery();
  await setSharing(Store.get('sharing') == '1');

  // Пульс: раз в минуту — состояние, батарея, проверки
  final hb = Timer.periodic(heartbeat, (_) async {
    await Store.reload();
    await readBattery();
    w.heartbeat();
  });

  // Команды из окна приложения
  service.on('announce').listen((_) async {
    await Store.reload(); // имя или номер могли смениться
    w.announce();
  });
  service.on('sharing').listen((e) => setSharing(e?['on'] == true));
  service
      .on('chatVisible')
      .listen(
        (e) => w.openConv = e?['conv'] as String?,
      ); // открытая переписка — без уведомлений
  service.on('leave').listen((_) async {
    await w.leave();
    hb.cancel();
    await posSub?.cancel();
    await w.stop();
    await service.stopSelf();
  });
  service.on('stop').listen((_) async {
    hb.cancel();
    await posSub?.cancel();
    await w.stop();
    await service.stopSelf();
  });
}
