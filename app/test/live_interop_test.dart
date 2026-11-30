// ignore_for_file: avoid_print
// Живая проверка совместимости с сайтом через настоящие MQTT-серверы.
// Запуск: FAMILY=<код> flutter test test/live_interop_test.dart
// Одновременно сайт (в браузере) входит в ту же семью и пишет «Привет с сайта».
@Tags(['live'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orunbekovy/core/store.dart';
import 'package:orunbekovy/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final family = Platform.environment['FAMILY'];

  test(
    'приложение и сайт — одна семья',
    () async {
      SharedPreferences.setMockInitialValues({});
      await Store.init();
      final s = AppState();
      await s.init();
      await s.saveMe('Приложение', '996700000001');
      await s.enter(family!);

      // Ждём подключения
      for (var i = 0; i < 60 && s.onlineCount == 0; i++) {
        await Future.delayed(const Duration(milliseconds: 500));
      }
      print('LIVE подключено к серверам: ${s.onlineCount}');
      expect(s.onlineCount, greaterThan(0));

      await s.sendChat('F', 'text', 'Привет с Flutter');

      // Ждём сайт: участник «Сайт» и его сообщение (до 3 минут)
      String? site;
      for (var i = 0; i < 360; i++) {
        site = s.members.values
            .where((m) => m.name == 'Сайт')
            .map((m) => m.id)
            .firstOrNull;
        final got = s.chat.values.any((m) => m.text == 'Привет с сайта');
        if (site != null && got) break;
        await Future.delayed(const Duration(milliseconds: 500));
      }
      print(
        'LIVE участники: ${s.members.values.map((m) => '${m.name}(${m.phone})').join(', ')}',
      );
      print(
        'LIVE сообщения: ${s.messagesOf('F').map((m) => '${m.name}: ${m.text}${m.pending ? ' [не ушло]' : ''}').join(' | ')}',
      );
      expect(site, isNotNull, reason: 'сайт виден в приложении');
      expect(
        s.chat.values.any((m) => m.text == 'Привет с сайта' && m.from == site),
        isTrue,
        reason: 'сообщение сайта получено',
      );
      expect(
        s.chat.values.firstWhere((m) => m.text == 'Привет с Flutter').pending,
        isFalse,
        reason: 'своё сообщение ушло',
      );

      // Дать сайту время получить наше сообщение, затем выйти
      await Future.delayed(const Duration(seconds: 20));
      await s.leave();
    },
    timeout: const Timeout(Duration(minutes: 5)),
    skip: family == null ? 'нужен FAMILY=<код>' : false,
  );
}
