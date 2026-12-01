// Тесты: правила игр, разбор команд помощника, ключи личных чатов
import 'package:flutter_test/flutter_test.dart';
import 'package:orunbekovy/core/assistant.dart';
import 'package:orunbekovy/core/games.dart';
import 'package:orunbekovy/core/keyring.dart';
import 'package:orunbekovy/core/models.dart';

Game g(String kind, List<int> moves) => Game(
  id: 'GAME000001',
  kind: kind,
  x: 'AAAA',
  o: 'BBBB',
  moves: moves,
  ts: 1,
);

final places = [
  Place(id: 'PLACEHOME01', name: 'Дом', lat: 1, lng: 1, r: 150, by: 'X', ts: 1),
  Place(
    id: 'PLACEWORK01',
    name: 'Работа',
    lat: 2,
    lng: 2,
    r: 150,
    by: 'X',
    ts: 1,
  ),
  Place(
    id: 'PLACESCHOOL',
    name: 'Школа',
    lat: 3,
    lng: 3,
    r: 150,
    by: 'X',
    ts: 1,
  ),
];
final members = [
  Member(id: 'ME0000001', name: 'Я', ts: 1),
  Member(id: 'PAPA00001', name: 'Папа', ts: 1, phone: '996700111222'),
  Member(id: 'MAMA00001', name: 'Мама', ts: 1),
  Member(id: 'BABU00001', name: 'Бабушка', ts: 1),
];
Intent? parse(String t) =>
    parseIntent(t, places: places, members: members, myId: 'ME0000001');

void main() {
  group('крестики-нолики', () {
    test('победа по диагонали и чей ход', () {
      expect(g('ttt', []).turn, 'AAAA');
      expect(g('ttt', [0]).turn, 'BBBB');
      final r = g('ttt', [0, 1, 4, 2, 8]).result;
      expect(r.over, isTrue);
      expect(r.winner, 'AAAA');
      expect(r.line, [0, 4, 8]);
    });
    test('ничья и запрет занятой клетки', () {
      final d = g('ttt', [0, 1, 2, 4, 3, 5, 7, 6, 8]);
      expect(d.result.over, isTrue);
      expect(d.result.winner, isNull);
      expect(g('ttt', [4]).canMove(4), isFalse);
      expect(g('ttt', [4, 4]).valid, isFalse);
    });
  });

  group('4 в ряд', () {
    test('вертикаль и горизонталь', () {
      expect(g('c4', [0, 1, 0, 1, 0, 1, 0]).result.winner, 'AAAA');
      expect(g('c4', [0, 0, 1, 1, 2, 2, 3]).result.winner, 'AAAA');
    });
    test('диагональ', () {
      // x: 0,1,2,3 по диагонали вверх-вправо
      expect(g('c4', [0, 1, 1, 2, 2, 3, 2, 3, 3, 6, 3]).result.winner, 'AAAA');
    });
    test('полный столбец', () {
      final full = g('c4', [0, 0, 0, 0, 0, 0]);
      expect(full.canMove(0), isFalse);
      expect(full.canMove(1), isTrue);
      expect(g('c4', [0, 0, 0, 0, 0, 0, 0]).valid, isFalse);
    });
  });

  group('помощник: команды', () {
    test('маршрут', () {
      expect((parse('до работы') as RouteIntent).place.name, 'Работа');
      expect((parse('маршрут домой пешком') as RouteIntent).mode, 'foot');
      expect(
        (parse('Как доехать до школы?') as RouteIntent).place.name,
        'Школа',
      );
      expect((parse('в школу') as RouteIntent).place.name, 'Школа');
    });
    test('где, позвонить, написать, кто, батарея', () {
      expect((parse('где папа') as WhereIntent).member.name, 'Папа');
      expect((parse('Позвони маме') as CallIntent).member.name, 'Мама');
      final w = parse('напиши семье купи хлеба') as WriteIntent;
      expect(w.member, isNull);
      expect(w.text, 'купи хлеба');
      expect(
        (parse('напиши бабушке я скоро буду') as WriteIntent).member?.name,
        'Бабушка',
      );
      expect((parse('кто дома') as WhoAtIntent).place.name, 'Дом');
      expect(parse('у кого садится батарея'), isA<BatteryIntent>());
    });
    test('обычный вопрос — не команда', () {
      expect(parse('какой рецепт плова?'), isNull);
      expect(parse('привет, как сварить плов?'), isNull);
      expect(parse('расскажи анекдот'), isA<JokeIntent>());
    });
  });

  test('ключ личного чата одинаковый у обоих и разный у третьего', () async {
    final a = await Keyring.fromSeed('AAAA', Keyring.newSeed());
    final b = await Keyring.fromSeed('BBBB', Keyring.newSeed());
    final c = await Keyring.fromSeed('CCCC', Keyring.newSeed());
    final ab = await a.dm('BBBB', b.publicKey),
        ba = await b.dm('AAAA', a.publicKey);
    final sealed = await ab!.seal({'t': 'секрет'});
    expect((await ba!.unseal(sealed))?['t'], 'секрет');
    final cb = await c.dm('BBBB', b.publicKey);
    expect(await cb!.unseal(sealed), isNull); // третий не читает
    expect(Keyring.dmConv('AAAA', 'BBBB'), Keyring.dmConv('BBBB', 'AAAA'));
  });
}
