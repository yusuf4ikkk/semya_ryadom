// ignore_for_file: avoid_print
// Живая проверка «сторожа» фоновой службы через настоящие MQTT-серверы.
// Запуск: FAMILY=<код> flutter test test/live_background_test.dart
// Одновременно сайт (в браузере) входит в ту же семью и пишет «Привет с сайта».
@Tags(['live'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orunbekovy/background/watcher.dart';
import 'package:orunbekovy/core/store.dart';
import 'package:orunbekovy/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final family = Platform.environment['FAMILY'];

  test(
    'сторож: уведомления, места, передача места',
    () async {
      SharedPreferences.setMockInitialValues({});
      await Store.init();

      // Окно приложения (участник «Приложение»)
      final s = AppState();
      await s.init();
      await s.saveMe('Приложение', '996700000001');
      await s.enter(family!);

      // «Сторож» фоновой службы другого участника («Служба»)
      final alerts = <String>[];
      final w = FamilyWatcher(
        info: () => (
          id: 'BGTEST001',
          name: 'Служба',
          phone: '996700000003',
          radius: 200,
          allPairs: true,
        ),
        code: family,
        onAlert: (t, b, u) {
          print('LIVE уведомление: $t — $b${u ? ' [срочно]' : ''}');
          alerts.add(t);
        },
      );
      await w.start();

      Future<void> until(
        bool Function() ok,
        String what, {
        int sec = 60,
      }) async {
        for (var i = 0; i < sec * 2 && !ok(); i++) {
          await Future.delayed(const Duration(milliseconds: 500));
        }
        print('LIVE ${ok() ? 'есть' : 'НЕТ'}: $what');
      }

      await until(() => s.onlineCount > 0 && w.online > 0, 'оба подключены');

      // Место «Дом» из приложения доходит до сторожа
      await s.addPlace('Дом', (lat: 42.8700, lng: 74.5900), 150);
      await until(
        () => w.places.values.any((p) => p.name == 'Дом'),
        'сторож знает место «Дом»',
      );
      expect(w.places.values.any((p) => p.name == 'Дом'), isTrue);

      // Сообщение из приложения → уведомление у сторожа
      await s.sendChat('F', 'text', 'Проверка службы');
      await until(
        () => alerts.contains('Приложение'),
        'уведомление о сообщении приложения',
      );
      expect(alerts, contains('Приложение'));

      // Сторож передаёт место: стоит дома, потом едет
      w.setSharing(true);
      w.onPosition(42.8701, 74.5901, 8);
      await until(
        () => s.members['BGTEST001']?.active == true,
        'приложение видит «Службу» на карте',
      );
      expect(s.placeOf(s.members['BGTEST001']!)?.name, 'Дом');
      print(
        'LIVE «Служба» сейчас: ${s.placeOf(s.members['BGTEST001']!)?.name}',
      );

      await Future.delayed(const Duration(seconds: 2));
      w.onPosition(42.8720, 74.5930, 8); // ~320 м — ушёл из дома
      await until(
        () => (s.trails['BGTEST001']?.length ?? 0) >= 2,
        'путь «Службы» в приложении',
      );
      print('LIVE путь: ${s.trails['BGTEST001']?.length} точки');

      // Сообщение от сайта → уведомление у сторожа (ждём сайт до 3 минут)
      await until(
        () => alerts.contains('Сайт'),
        'уведомление о сообщении сайта',
        sec: 180,
      );
      expect(alerts, contains('Сайт'));

      await Future.delayed(
        const Duration(seconds: 15),
      ); // дать сайту увидеть нас
      await w.leave();
      await w.stop();
      await s.leave();
    },
    timeout: const Timeout(Duration(minutes: 6)),
    skip: family == null ? 'нужен FAMILY=<код>' : false,
  );
}
