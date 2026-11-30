// =============================================================================
// store.dart — хранилище в телефоне (настройки, профиль, история чата)
// =============================================================================

import 'package:shared_preferences/shared_preferences.dart';

class Store {
  static late SharedPreferences _p;

  static Future<void> init() async =>
      _p = await SharedPreferences.getInstance();

  /// Перечитать с диска (фоновая служба: окно приложения могло что-то поменять)
  static Future<void> reload() async {
    try {
      await _p.reload();
    } catch (_) {}
  }

  static String? get(String k) => _p.getString('sr_$k');

  static Future<void> set(String k, String? v) =>
      v == null ? _p.remove('sr_$k') : _p.setString('sr_$k', v);
}
