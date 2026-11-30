// Тесты логики: проверка недоверенных данных, помощники, адреса, поиск
import 'package:flutter_test/flutter_test.dart';
import 'package:orunbekovy/core/models.dart';
import 'package:orunbekovy/core/util.dart';
import 'package:orunbekovy/services/geo.dart';

void main() {
  group('код семьи', () {
    test('нормализация и показ', () {
      expect(norm(' abcd-efgh jklm '), 'ABCDEFGHJKLM');
      expect(pretty('ABCDEFGHJKLM'), 'ABCD-EFGH-JKLM');
      expect(rid(12), matches(RegExp(r'^[A-Z2-9]{12}$')));
    });
  });

  group('номер WhatsApp', () {
    test('цифры и формат', () {
      expect(digits('+996 (700) 111-222'), '996700111222');
      expect(fmtPhone('996700111222'), '+996 700 111 222');
      expect(fmtPhone('79001234567'), '+7 900 123-45-67');
      expect(digits('1' * 30).length, 15);
    });
  });

  group('расстояния и время', () {
    test('расстояние и формат', () {
      final d = dist(
        (lat: 42.8746, lng: 74.6122),
        (lat: 42.8700, lng: 74.5900),
      );
      expect(d, inInclusiveRange(1800, 2000));
      expect(fmtDist(850), '850 м');
      expect(fmtDist(2300), '2,3 км');
      expect(fmtDur(1860), '31 мин');
      expect(fmtDur(4000), '1 ч 7 мин');
      expect(fmtDur(3600), '1 ч');
    });
    test('первая буква — целый символ', () {
      expect(initial('мама'), 'М');
      expect(initial('😀Папа'), '😀');
      expect(initial(''), '?');
    });
  });

  group('участник: недоверенные данные', () {
    test('нормальное состояние', () {
      final m = Member.parse({
        'id': 'PAPA00001',
        'name': 'Папа',
        'phone': '+996 700 111 222',
        'ts': 1,
        'sharing': true,
        'lat': 42.87,
        'lng': 74.59,
        'bat': 54,
      }, 'PAPA00001')!;
      expect(m.phone, '996700111222');
      expect(m.hasPos, isTrue);
      expect(m.bat, 54);
    });
    test('чужой id, мусор и неверные координаты', () {
      expect(Member.parse({'id': 'X', 'ts': 1}, 'PAPA00001'), isNull);
      expect(Member.parse({'id': 'PAPA00001'}, 'PAPA00001'), isNull);
      final m = Member.parse({
        'id': 'PAPA00001',
        'ts': 1,
        'lat': 999,
        'lng': 5,
        'bat': 900,
        'name': 'x' * 100,
      }, 'PAPA00001')!;
      expect(m.hasPos, isFalse);
      expect(m.bat, isNull);
      expect(m.name.length, 24);
    });
  });

  group('сообщение чата: недоверенные данные', () {
    Map<String, dynamic> ok() => {
      'id': 'MSGPAPA00001',
      'from': 'PAPA00001',
      'name': 'Папа',
      'ts': 1,
      'type': 'text',
      'text': 'Привет',
    };
    test('нормальное', () => expect(ChatMsg.parse(ok())?.text, 'Привет'));
    test('отклоняются: тип, длина, id, координаты', () {
      expect(ChatMsg.parse(ok()..['type'] = 'html'), isNull);
      expect(ChatMsg.parse(ok()..['text'] = 'x' * 2001), isNull);
      expect(ChatMsg.parse(ok()..['id'] = '<script>'), isNull);
      expect(
        ChatMsg.parse(
          ok()
            ..['lat'] = 200
            ..['lng'] = 1,
        ),
        isNull,
      );
    });
    test('туда и обратно в JSON', () {
      final m = ChatMsg.parse({
        ...ok(),
        'type': 'loc',
        'lat': 42.87,
        'lng': 74.59,
      })!;
      expect(ChatMsg.parse(m.toJson())!.lat, 42.87);
    });
  });

  group('адрес из ответа Nominatim', () {
    test('улица, дом, город', () {
      expect(
        Geocoder.format({
          'address': {
            'road': 'Московская улица',
            'house_number': '158',
            'city': 'Бишкек',
          },
        }),
        'Московская улица, 158, Бишкек',
      );
    });
    test('пустой ответ', () => expect(Geocoder.format({}), isNull));
  });
}
