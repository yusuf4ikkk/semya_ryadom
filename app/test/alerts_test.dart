// Тесты логики уведомлений: места, «рядом», батарея, путь и скорость
import 'package:flutter_test/flutter_test.dart';
import 'package:orunbekovy/core/alerts.dart';
import 'package:orunbekovy/core/models.dart';
import 'package:orunbekovy/core/util.dart';

Member m(String id, double lat, double lng, {int? bat, bool chg = false}) =>
    Member(
      id: id,
      name: id,
      ts: now(),
      sharing: true,
      lat: lat,
      lng: lng,
      bat: bat,
      chg: chg,
    );

final home = Place(
  id: 'PLACEHOME1',
  name: 'Дом',
  lat: 42.8700,
  lng: 74.5900,
  r: 150,
  by: 'ME',
  ts: 1,
);

List<Alert> step(AlertEngine e, List<Member> ms) => e.update(
  members: ms,
  places: [home],
  myId: 'ME',
  radius: 200,
  allPairs: false,
);

void main() {
  test('место: первое наблюдение тихое, потом приход и уход', () {
    final e = AlertEngine();
    expect(step(e, [m('PAPA', 42.8800, 74.6100)]), isEmpty); // далеко — тихо
    final a = step(e, [m('PAPA', 42.8701, 74.5901)]); // пришёл
    expect(a.single.title, 'PAPA — «Дом»');
    expect(
      step(e, [m('PAPA', 42.8702, 74.5902)]),
      isEmpty,
    ); // всё ещё дома — без повторов
    // На границе (между радиусом и +25%) — не «дребезжит»
    expect(step(e, [m('PAPA', 42.8700 + 0.0015, 74.5900)]), isEmpty);
    final b = step(e, [m('PAPA', 42.8800, 74.6100)]); // ушёл
    expect(b.single.title, contains('ушёл(а) из «Дом»'));
  });

  test('место: уже был дома при запуске — без уведомления', () {
    final e = AlertEngine();
    expect(step(e, [m('PAPA', 42.8701, 74.5901)]), isEmpty);
  });

  test('рядом со мной: уведомление при сближении', () {
    final e = AlertEngine();
    expect(step(e, [m('ME', 42.9, 74.7), m('MAMA', 42.95, 74.75)]), isEmpty);
    final a = step(e, [m('ME', 42.9, 74.7), m('MAMA', 42.9005, 74.7005)]);
    expect(a.where((x) => x.title == 'MAMA рядом с вами'), hasLength(1));
    expect(e.nearPairs, hasLength(1));
  });

  test('батарея: один раз, пока не зарядится', () {
    final e = AlertEngine();
    expect(step(e, [m('BABU', 1, 1, bat: 50)]), isEmpty);
    expect(
      step(e, [m('BABU', 1, 1, bat: 12)]).single.title,
      'У BABU садится батарея',
    );
    expect(step(e, [m('BABU', 1, 1, bat: 10)]), isEmpty);
    expect(step(e, [m('BABU', 1, 1, bat: 10, chg: true)]), isEmpty);
    expect(
      step(e, [m('BABU', 1, 1, bat: 14)]).single.title,
      contains('садится'),
    );
  });

  test('путь: прореживание, длина, скорость', () {
    final t0 = now() - 60000;
    var t = <TrailPt>[];
    t = addTrail(t, (lat: 42.87, lng: 74.59, ts: t0));
    t = addTrail(t, (
      lat: 42.87001,
      lng: 74.59001,
      ts: t0 + 1000,
    )); // сдвиг 1 м — не добавляем
    expect(t, hasLength(1));
    t = addTrail(t, (
      lat: 42.871,
      lng: 74.59,
      ts: t0 + 10000,
    )); // ~111 м за 10 с = 40 км/ч
    expect(t, hasLength(2));
    expect(trailLength(t), inInclusiveRange(105, 118));
    expect(speedOf(t)! * 3.6, inInclusiveRange(38, 42));
  });

  test('место: проверка входящих данных', () {
    expect(
      Place.parse({
        'id': 'PLACEHOME1',
        'name': 'Дом',
        'lat': 42.87,
        'lng': 74.59,
        'r': 150,
        'by': 'X',
        'ts': 1,
      })?.name,
      'Дом',
    );
    expect(
      Place.parse({
        'id': 'PLACEHOME1',
        'name': '',
        'lat': 42.87,
        'lng': 74.59,
        'r': 150,
        'by': 'X',
        'ts': 1,
      }),
      isNull,
    );
    expect(
      Place.parse({
        'id': 'PLACEHOME1',
        'name': 'Дом',
        'lat': 42.87,
        'lng': 74.59,
        'r': 99999,
        'by': 'X',
        'ts': 1,
      }),
      isNull,
    );
  });
}
