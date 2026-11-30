// ignore_for_file: avoid_print
// Живая проверка переписок, групп, игр и «прочитано» через настоящие MQTT-серверы.
// «Мама» — приложение (AppState). «Папа» — второй телефон: его фоновый «сторож»
// со своими ключами + прямые отправки (как если бы писал из своего приложения).
// Запуск: FAMILY=<код> flutter test test/live_social_test.dart
@Tags(['live'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mqtt5_client/mqtt5_client.dart';
import 'package:orunbekovy/background/watcher.dart';
import 'package:orunbekovy/core/config.dart';
import 'package:orunbekovy/core/crypto.dart';
import 'package:orunbekovy/core/games.dart';
import 'package:orunbekovy/core/keyring.dart';
import 'package:orunbekovy/core/models.dart';
import 'package:orunbekovy/core/mqtt_factory.dart';
import 'package:orunbekovy/core/store.dart';
import 'package:orunbekovy/core/util.dart';
import 'package:orunbekovy/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:typed_data/typed_data.dart' as typed;

void main() {
  final family = Platform.environment['FAMILY'];

  test('личные чаты, группы, игры, «прочитано»', () async {
    SharedPreferences.setMockInitialValues({});
    await Store.init();

    // --- «Мама»: приложение
    final s = AppState();
    await s.init();
    await s.saveMe('Мама', '996700000001');
    await s.enter(family!);

    // --- «Папа»: свои ключи, «сторож» и прямой канал отправки
    const papa = 'PAPATEST1';
    final kPapa = await Keyring.fromSeed(papa, Keyring.newSeed());
    final alerts = <String>[];
    final w = FamilyWatcher(
      keys: kPapa,
      info: () => (id: papa, name: 'Папа', phone: '996700000002', radius: 200, allPairs: false),
      code: family,
      onAlert: (t, b, u) {
        print('LIVE у Папы уведомление: $t — $b');
        alerts.add('$t|$b');
      },
    );
    await w.start();
    final fc = await FamilyCrypto.fromCode(family);
    final raw = makeMqttClient('wss://${brokers[0].host}${brokers[0].path}', brokers[0].port, 'srtest_${rid(6).toLowerCase()}');
    raw.logging(on: false);
    await raw.connect();
    void pub(String topic, String payload) {
      final msg = MqttPublishMessage()
          .toTopic(topic)
          .withQos(MqttQos.atLeastOnce)
          .withMessageExpiryInterval(3600)
          .publishData(typed.Uint8Buffer()..addAll(payload.codeUnits));
      msg.header!.retain = true;
      raw.publishUserMessage(msg);
    }

    Future<bool> until(bool Function() ok, String what, {int sec = 60}) async {
      for (var i = 0; i < sec * 2 && !ok(); i++) {
        await Future.delayed(const Duration(milliseconds: 500));
      }
      print('LIVE ${ok() ? 'есть' : 'НЕТ'}: $what');
      return ok();
    }

    await until(() => s.onlineCount > 0 && w.online > 0, 'все подключены');
    await w.announce(); // Папа публикует своё состояние с открытым ключом
    expect(await until(() => s.members[papa]?.pk != null, 'Мама видит ключ Папы'), isTrue);
    final dm = Keyring.dmConv(s.myId, papa);
    expect(s.canWrite(dm), isTrue);

    // 1. Личное сообщение Мама → Папа (расшифровывает только Папа)
    await s.sendChat(dm, 'text', 'Лично: купи хлеба');
    expect(await until(() => alerts.any((a) => a.startsWith('Мама (лично)|Лично: купи хлеба')), 'Папа получил личное'), isTrue);

    // Третий член семьи с кодом семьи — не читает личное
    final stranger = await Keyring.fromSeed('THIRD0001', Keyring.newSeed());
    final strangerBox = await stranger.dm(papa, kPapa.publicKey);
    final myDmMsg = s.messagesOf(dm).last;
    final sealedForPapa = await (await kPapa.dm(s.myId, s.keys!.publicKey))!.seal(myDmMsg.toJson());
    expect(await strangerBox!.unseal(sealedForPapa), isNull);
    expect(await fc.unseal(sealedForPapa), isNull); // и ключом семьи — тоже нет
    print('LIVE есть: третий (и ключ семьи) не читают личное');

    // 2. Личное сообщение Папа → Мама
    final papaBox = (await kPapa.dm(s.myId, s.keys!.publicKey))!;
    final reply = {'id': rid(12), 'from': papa, 'name': 'Папа', 'ts': now(), 'type': 'text', 'text': 'Хорошо, куплю', 're': myDmMsg.id};
    pub('${fc.topic}/d/$dm/${reply['id']}', await papaBox.seal(reply));
    expect(await until(() => s.messagesOf(dm).any((m) => m.text == 'Хорошо, куплю' && m.re == myDmMsg.id), 'Мама получила ответ Папы (с цитатой)'), isTrue);
    expect(s.unreadIn(dm), 1);

    // 3. Две синие галочки: Папа дочитал
    pub('${fc.topic}/r/$papa', await fc.seal({'id': papa, 'ts': now(), 'reads': {dm: now()}}));
    expect(await until(() => s.isRead(myDmMsg), 'две синие галочки у Мамы'), isTrue);

    // 4. Реакция Папы на сообщение Мамы
    final react = {'id': rid(12), 'from': papa, 'name': 'Папа', 'ts': now(), 'type': 'react', 'text': 'love', 're': myDmMsg.id};
    pub('${fc.topic}/d/$dm/${react['id']}', await papaBox.seal(react));
    expect(await until(() => s.reactionsOf(dm, myDmMsg.id)['love']?.contains(papa) ?? false, 'реакция «сердце» от Папы'), isTrue);

    // 5. Группа: Мама создаёт, Папа получает ключ и уведомление
    final gconv = await s.createGroup('Родители', [papa]);
    expect(gconv, isNotNull);
    await until(() => w.groups.containsKey(gconv!.substring(1)), 'Папа знает группу');
    await Future.delayed(const Duration(seconds: 2));
    await s.sendChat(gconv!, 'text', 'Собрание в 19:00');
    expect(await until(() => alerts.any((a) => a.startsWith('Мама · Родители|Собрание в 19:00')), 'Папа получил сообщение группы'), isTrue);

    // 6. Игра: Мама зовёт, Папа ходит, у Мамы — «ваш ход»
    await s.newGame('ttt', papa, dm);
    final game = s.myGames.first;
    await s.move(game.id, 4); // Мама — в центр
    await Future.delayed(const Duration(seconds: 2));
    final moved = Game(id: game.id, kind: 'ttt', x: s.myId, o: papa, moves: [4, 0], ts: now(), conv: dm);
    pub('${fc.topic}/gm/${game.id}', await fc.seal(moved.toJson()));
    expect(await until(() => s.games[game.id]?.moves.length == 2 && s.games[game.id]!.turn == s.myId, 'ход Папы дошёл, ход Мамы'), isTrue);
    // Подделка: «переписать» партию задним числом — не принимается
    final forged = Game(id: game.id, kind: 'ttt', x: s.myId, o: papa, moves: [0, 4, 8], ts: now(), conv: dm);
    pub('${fc.topic}/gm/${game.id}', await fc.seal(forged.toJson()));
    await Future.delayed(const Duration(seconds: 3));
    expect(s.games[game.id]!.moves, [4, 0]);
    print('LIVE есть: подменить ходы задним числом нельзя');

    // 7. Помощник: «до работы» (место сохранено) — маршрут
    await s.addPlace('Работа', (lat: 42.8650, lng: 74.6000), 150);
    s.lastPos = (lat: 42.8746, lng: 74.6122); // «я» здесь
    await s.ask('до работы');
    print('LIVE помощник: ${s.assistantLog.map((m) => '${m.user ? 'я' : 'помощник'}: ${m.text}').join(' | ')}');
    expect(s.route?.place?.name, 'Работа');
    expect(s.route?.info, anyOf(contains('Пешком'), contains('На машине'), contains('по прямой')));

    await w.stop();
    raw.disconnect();
    await s.leave();
  }, timeout: const Timeout(Duration(minutes: 6)), skip: family == null ? 'нужен FAMILY=<код>' : false);
}
