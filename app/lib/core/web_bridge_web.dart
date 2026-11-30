import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:web/web.dart' as web;

/// Данные старой HTML-версии сайта (ключи sr_* в localStorage) — чтобы
/// при переходе на новую версию не вводить заново имя, номер, фото и код семьи
Map<String, String> legacyProfile() {
  final out = <String, String>{};
  try {
    for (final k in [
      'id',
      'name',
      'phone',
      'avatar',
      'avatarTs',
      'code',
      'sharing',
      'theme',
      'radius',
      'allPairs',
    ]) {
      final v = web.window.localStorage.getItem('sr_$k');
      if (v != null) out[k] = v;
    }
  } catch (_) {}
  return out;
}

/// Код семьи из ссылки-приглашения: …/#ABCD-EFGH-JKLM
String linkHash() {
  try {
    return web.window.location.hash;
  } catch (_) {
    return '';
  }
}

/// Адрес страницы без кода — для ссылок-приглашений
String pageUrl() {
  try {
    return web.window.location.origin + web.window.location.pathname;
  } catch (_) {
    return '';
  }
}

/// Показать код семьи в адресной строке (как в HTML-версии: можно скопировать ссылку)
void setLinkCode(String prettyCode) {
  try {
    web.window.history.replaceState(
      null,
      '',
      prettyCode.isEmpty ? pageUrl() : '${pageUrl()}#$prettyCode',
    );
  } catch (_) {}
}

/// Адреса без «#/»: решётка в адресе — только для кода семьи
void configureUrls() => usePathUrlStrategy();
