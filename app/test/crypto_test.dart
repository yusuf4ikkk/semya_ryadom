// Совместимость шифрования с сайтом: эталон получен кодом сайта (js/crypto.js) в Chrome.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orunbekovy/core/crypto.dart';

const code = 'ABCDEFGHJKLM';
const webTopic = "semyaryadom/v1/f564e4ca3ca816c9a11765ed553350ddc1208031";
const webPlain =
    "{\"id\":\"PAPA00001\",\"name\":\"Папа\",\"text\":\"Привет, семья! ✓\",\"ts\":1700000000000}";
const webFixedIv =
    "AQIDBAUGBwgJCgsMeNHC2F8tRwAIvSAfUOQWdPUdInUHfagV5T576Nn0No7k4s3hcWKoEP3QiqDttpshMhG78timjGPPWPZcd8pqyvsRSyZvGcxTqFpQW4sIVEMsUHoPuQ438Rz7PMZxCswShVSgtYl+/ntKNfyt5RI=";
const webRandom =
    "fCcfvHsocXkgktwIMVjG78+obr0dka/U8OP0FMbHPNgLC/LBaM0xwpG9I29XA+JDXnMh0HsxHSALERhJ+iEzU5ThjEvQid58CT+gtbJ6GugoNknU/g9Xs6+jIpvXjvpqkbhxs8e4txFjSCf5TggLUIOzPG3s8ID+gA0=";

void main() {
  late FamilyCrypto fc;
  setUpAll(() async => fc = await FamilyCrypto.fromCode(code));

  test('адрес канала совпадает с сайтом', () => expect(fc.topic, webTopic));

  test('Dart шифрует байт в байт как сайт (одинаковый IV)', () async {
    final mine = await fc.seal(
      jsonDecode(webPlain) as Map<String, dynamic>,
      iv: List.generate(12, (i) => i + 1),
    );
    expect(mine, webFixedIv);
  });

  test('Dart расшифровывает сообщение, зашифрованное сайтом', () async {
    final obj = await fc.unseal(webRandom);
    expect(jsonEncode(obj), webPlain);
  });

  test('свой круг: зашифровал → расшифровал', () async {
    final s = await fc.seal({'a': 'тест', 'n': 1});
    expect(await fc.unseal(s), {'a': 'тест', 'n': 1});
  });

  test('чужой код не расшифровывает', () async {
    final other = await FamilyCrypto.fromCode('ZZZZZZZZZZZZ');
    expect(await other.unseal(webRandom), isNull);
    expect(await fc.unseal('мусор'), isNull);
  });
}
