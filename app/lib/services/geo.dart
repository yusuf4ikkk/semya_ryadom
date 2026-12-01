// =============================================================================
// geo.dart — адрес по координатам и маршрут (открытые сервисы OpenStreetMap)
// =============================================================================

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../core/config.dart';
import '../core/util.dart';

final _headers = kIsWeb ? <String, String>{} : {'User-Agent': userAgent};

/// Адрес одной точки (для «где я» у помощника)
Future<String?> addressOf(Pos p) async {
  try {
    final r = await http
        .get(
          Uri.parse(
            '$geoUrl?format=jsonv2&lat=${p.lat.toStringAsFixed(6)}&lon=${p.lng.toStringAsFixed(6)}'
            '&zoom=18&addressdetails=1&accept-language=ru',
          ),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 12));
    if (r.statusCode == 200) {
      return Geocoder.format(jsonDecode(utf8.decode(r.bodyBytes)));
    }
  } catch (_) {}
  return null;
}

/// Адреса: не чаще 1 запроса в секунду (правило Nominatim), с кэшем
class Geocoder {
  final _cache = <String, String>{};
  final _queue = <({String id, Pos p})>[];
  bool _busy = false;

  /// Готовые адреса: id участника → (где, текст)
  final addr = <String, ({Pos p, String? text, int at, bool failed})>{};
  final _pending = <String>{};

  void Function()? onChange;

  void clear() {
    addr.clear();
    _queue.clear();
    _pending.clear();
  }

  /// Попросить адрес (если сдвинулся больше 40 м или адреса ещё нет)
  void want(String id, Pos p) {
    final a = addr[id];
    if (_pending.contains(id)) return;
    if (a != null) {
      if (a.text != null && dist(a.p, p) < 40) return;
      if (now() - a.at < (a.text != null ? 30000 : 60000)) return;
    }
    final i = _queue.indexWhere((q) => q.id == id);
    if (i >= 0) {
      _queue[i] = (id: id, p: p);
      return;
    }
    _queue.add((id: id, p: p));
    _pump();
  }

  Future<void> _pump() async {
    if (_busy || _queue.isEmpty) return;
    _busy = true;
    final q = _queue.removeAt(0);
    final key = '${q.p.lat.toStringAsFixed(4)},${q.p.lng.toStringAsFixed(4)}';
    var text = _cache[key];
    var net = false;
    if (text == null) {
      net = true;
      _pending.add(q.id);
      try {
        final r = await http
            .get(
              Uri.parse(
                '$geoUrl?format=jsonv2&lat=${q.p.lat.toStringAsFixed(6)}&lon=${q.p.lng.toStringAsFixed(6)}'
                '&zoom=18&addressdetails=1&accept-language=ru',
              ),
              headers: _headers,
            )
            .timeout(const Duration(seconds: 12));
        if (r.statusCode == 200) {
          text = format(jsonDecode(utf8.decode(r.bodyBytes)));
        }
        if (text != null) {
          _cache[key] = text;
          if (_cache.length > 300) _cache.remove(_cache.keys.first);
        }
      } catch (_) {}
      _pending.remove(q.id);
    }
    final old = addr[q.id];
    addr[q.id] = text != null
        ? (p: q.p, text: text, at: now(), failed: false)
        : (
            p: old?.p ?? q.p,
            text: old?.text,
            at: now(),
            failed: old?.text == null,
          );
    onChange?.call();
    Timer(Duration(milliseconds: net ? 1100 : 0), () {
      _busy = false;
      _pump();
    });
  }

  /// Короткий адрес: «Московская улица, 158, Бишкек»
  static String? format(dynamic j) {
    if (j is! Map) return null;
    final a = (j['address'] is Map) ? j['address'] as Map : const {};
    String? s(String k) => a[k] is String ? a[k] as String : null;
    final street =
        s('road') ??
        s('pedestrian') ??
        s('footway') ??
        s('street') ??
        s('residential') ??
        s('path') ??
        s('square') ??
        s('neighbourhood') ??
        s('quarter') ??
        s('suburb');
    final place =
        s('city') ??
        s('town') ??
        s('village') ??
        s('hamlet') ??
        s('municipality') ??
        s('county');
    final out = <String>[];
    final b = s('building');
    final poi =
        s('amenity') ?? s('shop') ?? (b != null && b != 'yes' ? b : null);
    if (poi != null) out.add(poi);
    if (street != null) {
      out.add(
        street + (s('house_number') != null ? ', ${s('house_number')}' : ''),
      );
    }
    if (place != null && !out.contains(place)) out.add(place);
    var res = out.isNotEmpty
        ? out.join(', ')
        : (j['display_name'] is String ? j['display_name'] as String : '');
    if (res.length > 160) res = res.substring(0, 160);
    return res.isEmpty ? null : res;
  }
}

/// Найти адрес: «Чуй 114, Бишкек» → до 6 вариантов (название, точка)
Future<List<({String name, Pos p})>> searchAddress(
  String q, {
  Pos? near,
}) async {
  if (q.trim().length < 3) return const [];
  try {
    final box = near == null
        ? ''
        : '&viewbox=${near.lng - .5},${near.lat + .5},${near.lng + .5},${near.lat - .5}';
    final r = await http
        .get(
          Uri.parse(
            'https://nominatim.openstreetmap.org/search?format=jsonv2&limit=6&accept-language=ru&addressdetails=1'
            '&q=${Uri.encodeQueryComponent(q.trim())}$box',
          ),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) return const [];
    final list = jsonDecode(utf8.decode(r.bodyBytes));
    if (list is! List) return const [];
    return [
      for (final j in list)
        if (j is Map &&
            double.tryParse('${j['lat']}') != null &&
            double.tryParse('${j['lon']}') != null)
          (
            name: Geocoder.format(j) ?? (j['display_name'] as String? ?? ''),
            p: (
              lat: double.parse('${j['lat']}'),
              lng: double.parse('${j['lon']}'),
            ),
          ),
    ];
  } catch (_) {
    return const [];
  }
}

/// Результат маршрута
class RouteResult {
  RouteResult(this.points, this.meters, this.seconds);
  final List<LatLng> points;
  final double meters, seconds;
}

/// Маршрут пешком ('foot') или на машине ('car'). null — сервис недоступен.
Future<RouteResult?> fetchRoute(Pos from, Pos to, String mode) async {
  final profile = mode == 'car' ? 'routed-car' : 'routed-foot';
  try {
    final r = await http
        .get(
          Uri.parse(
            '$routeUrl/$profile/route/v1/driving/'
            '${from.lng.toStringAsFixed(6)},${from.lat.toStringAsFixed(6)};${to.lng.toStringAsFixed(6)},${to.lat.toStringAsFixed(6)}'
            '?overview=full&geometries=geojson',
          ),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) return null;
    final j = jsonDecode(r.body);
    final best =
        (j is Map && j['routes'] is List && (j['routes'] as List).isNotEmpty)
        ? j['routes'][0]
        : null;
    final coords = best?['geometry']?['coordinates'];
    if (coords is! List || coords.length < 2) return null;
    final pts = [
      for (final c in coords)
        if (c is List && c.length >= 2)
          LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
    ];
    return RouteResult(
      pts,
      (best['distance'] as num).toDouble(),
      (best['duration'] as num).toDouble(),
    );
  } catch (_) {
    return null;
  }
}
