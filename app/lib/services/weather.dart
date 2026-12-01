// =============================================================================
// weather.dart — погода для помощника: Open-Meteo, бесплатно и без ключа
// =============================================================================

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/smart.dart';
import '../core/util.dart';

/// «Сейчас +5°, переменная облачность…» или null, если не удалось узнать
Future<String?> weatherText(Pos p, {required String where}) async {
  try {
    final r = await http
        .get(
          Uri.https('api.open-meteo.com', '/v1/forecast', {
            'latitude': p.lat.toStringAsFixed(3),
            'longitude': p.lng.toStringAsFixed(3),
            'current':
                'temperature_2m,apparent_temperature,weather_code,wind_speed_10m',
            'daily':
                'temperature_2m_max,temperature_2m_min,precipitation_probability_max',
            'forecast_days': '1',
            'wind_speed_unit': 'ms',
            'timezone': 'auto',
          }),
        )
        .timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) return null;
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    final c = j['current'] as Map, d = j['daily'] as Map;
    final now = c['temperature_2m'] as num;
    final feels = c['apparent_temperature'] as num?;
    final code = (c['weather_code'] as num).toInt();
    final wind = c['wind_speed_10m'] as num?;
    num? first(String k) => (d[k] as List?)?.firstOrNull as num?;
    final max = first('temperature_2m_max'), min = first('temperature_2m_min');
    final rain = first('precipitation_probability_max');
    final b = StringBuffer('Погода $where: сейчас ${temp(now)}, ${weatherWord(code)}');
    if (feels != null && (feels - now).abs() >= 2) {
      b.write(', ощущается как ${temp(feels)}');
    }
    if (wind != null) b.write(', ветер ${wind.round()} м/с');
    b.write('.');
    if (max != null && min != null) {
      b.write(' Сегодня от ${temp(min)} до ${temp(max)}');
      if (rain != null && rain > 0) b.write(', вероятность осадков ${rain.round()}%');
      b.write('.');
    }
    final tip = weatherTip(code, now, rain);
    if (tip.isNotEmpty) b.write(' $tip');
    return b.toString();
  } catch (_) {
    return null;
  }
}
