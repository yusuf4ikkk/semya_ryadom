// Тесты: калькулятор, время и дата, новые команды помощника, очистка ответов ИИ
import 'package:flutter_test/flutter_test.dart';
import 'package:orunbekovy/core/assistant.dart';
import 'package:orunbekovy/core/models.dart';
import 'package:orunbekovy/core/smart.dart';

final places = [
  Place(id: 'PLACEHOME01', name: 'Дом', lat: 1, lng: 1, r: 150, by: 'X', ts: 1),
  Place(id: 'PLACEWORK01', name: 'Работа', lat: 2, lng: 2, r: 150, by: 'X', ts: 1),
];
final members = [
  Member(id: 'ME0000001', name: 'Я', ts: 1),
  Member(id: 'PAPA00001', name: 'Папа', ts: 1),
  Member(id: 'MAMA00001', name: 'Мама', ts: 1),
  Member(id: 'DOCH00001', name: 'Дочь', ts: 1),
];
Intent? parse(String t) =>
    parseIntent(t, places: places, members: members, myId: 'ME0000001');

void main() {
  group('калькулятор', () {
    double? v(String t) => calc(t)?.value;
    test('действия и порядок', () {
      expect(v('сколько будет 2+2*3'), 8);
      expect(v('(2+2)*3'), 12);
      expect(v('2^10'), 1024);
      expect(v('10 - 4 / 2'), 8);
      expect(v('-3+5'), 2);
    });
    test('слова и проценты', () {
      expect(v('сколько будет 7 умножить на 6'), 42);
      expect(v('100 разделить на 8'), 12.5);
      expect(v('5 плюс 3 минус 1'), 7);
      expect(v('15% от 200'), 30);
      expect(v('посчитай 1,5 х 4'), 6);
      expect(v('сколько будет 10:4'), 2.5);
    });
    test('не пример', () {
      expect(calc('+996700111222'), isNull);
      expect(calc('купи 2 хлеба'), isNull);
      expect(calc('42'), isNull);
      expect(calc('где папа'), isNull);
    });
    test('ответ', () {
      expect(calcAnswer(calc('1/0')!), 'На ноль делить нельзя.');
      expect(fmtNum(1234567), '1 234 567');
      expect(fmtNum(2.5), '2,5');
      expect(fmtNum(0.1 + 0.2), '0,3');
    });
  });

  test('время и дата', () {
    final d = DateTime(2026, 12, 1, 9, 5);
    expect(timeAnswer(d), 'Сейчас 9:05.');
    expect(dateAnswer(d), 'Сегодня вторник, 1 декабря 2026 года.');
    expect(temp(-3.4), '−3°');
    expect(temp(5), '+5°');
  });

  group('новые команды', () {
    test('время, дата, погода, шутка, пример', () {
      expect(parse('Который час?'), isA<TimeIntent>());
      expect(parse('сколько времени'), isA<TimeIntent>());
      expect(parse('какое сегодня число'), isA<DateIntent>());
      expect(parse('Какая погода?'), isA<WeatherIntent>());
      expect(parse('нужен ли зонт'), isA<WeatherIntent>());
      expect(parse('пошути'), isA<JokeIntent>());
      expect((parse('сколько будет 25*4') as CalcIntent).result.value, 100);
    });
    test('вежливость — только короткие фразы', () {
      expect(parse('Привет'), isA<GreetIntent>());
      expect(parse('спасибо большое'), isA<ThanksIntent>());
      expect(parse('привет, как сварить плов?'), isNull);
    });
    test('семья', () {
      expect(parse('где я'), isA<WhereAmIIntent>());
      expect(parse('кто онлайн'), isA<WhoOnlineIntent>());
      expect((parse('далеко ли папа') as DistanceIntent).member.name, 'Папа');
      expect((parse('сколько до мамы') as DistanceIntent).member.name, 'Мама');
      expect((parse('сколько до работы') as RouteIntent).place.name, 'Работа');
      expect((parse('где папа') as WhereIntent).member.name, 'Папа');
      // «до» — не «Дочь»
      expect(parse('до работы'), isA<RouteIntent>());
    });
    test('передача геолокации', () {
      expect((parse('включи передачу') as ShareIntent).on, isTrue);
      expect((parse('поделись местоположением') as ShareIntent).on, isTrue);
      expect((parse('выключи геолокацию') as ShareIntent).on, isFalse);
    });
  });

  test('ответ ИИ без рекламы и Markdown', () {
    const raw =
        '## Плов\n**Рис** нужно промыть.\n- морковь\n- лук\n\n---\n'
        '🌸 Ad 🌸\nPowered by Pollinations.AI free text APIs.';
    expect(cleanAiText(raw), 'Плов\nРис нужно промыть.\n• морковь\n• лук');
  });
}
