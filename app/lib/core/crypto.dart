// =============================================================================
// crypto.dart — шифрование.
//
// Общий ключ семьи — байт в байт как на сайте (js/crypto.js):
//   ключ:   PBKDF2-HMAC-SHA256(код, соль 'semya-ryadom/v1', 150 000 итераций) → AES-256
//   канал:  'semyaryadom/v1/' + первые 40 hex-символов SHA-256('topic|' + код)
//   данные: base64( IV(12 байт) + шифротекст + тег GCM(16 байт) ) от JSON
//
// Личные чаты и группы — свои ключи (keyring.dart): их не прочитает
// даже член семьи, знающий код семьи.
// =============================================================================

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Шифр AES-256-GCM с одним ключом: seal — зашифровать объект, unseal — расшифровать
class KeyBox {
  KeyBox(this._key);

  final SecretKey _key;

  static final _aes = AesGcm.with256bits();
  static final _rand = Random.secure();

  /// Шифр из 32 байт ключа
  factory KeyBox.fromBytes(List<int> key) => KeyBox(SecretKey(key));

  /// Зашифровать объект → строка base64. iv — только для тестов.
  Future<String> seal(Map<String, dynamic> obj, {List<int>? iv}) async {
    final nonce = iv ?? List<int>.generate(12, (_) => _rand.nextInt(256));
    final box = await _aes.encrypt(
      utf8.encode(jsonEncode(obj)),
      secretKey: _key,
      nonce: nonce,
    );
    final out = Uint8List(12 + box.cipherText.length + 16)
      ..setAll(0, nonce)
      ..setAll(12, box.cipherText)
      ..setAll(12 + box.cipherText.length, box.mac.bytes);
    return base64Encode(out);
  }

  /// Расшифровать строку → объект (или null, если данные чужие или повреждены)
  Future<Map<String, dynamic>?> unseal(String s) async {
    try {
      final u = base64Decode(s.trim());
      if (u.length < 12 + 16) return null;
      final box = SecretBox(
        u.sublist(12, u.length - 16),
        nonce: u.sublist(0, 12),
        mac: Mac(u.sublist(u.length - 16)),
      );
      final plain = await _aes.decrypt(box, secretKey: _key);
      final obj = jsonDecode(utf8.decode(plain));
      return obj is Map<String, dynamic> ? obj : null;
    } catch (_) {
      return null;
    }
  }

  /// 32 случайных байта (ключ группы)
  static List<int> randomKey() =>
      List<int>.generate(32, (_) => _rand.nextInt(256));
}

/// Общий ключ семьи и адрес канала (как на сайте)
class FamilyCrypto extends KeyBox {
  FamilyCrypto._(super.key, this.topic);

  /// Адрес канала семьи на MQTT-сервере
  final String topic;

  /// Получить ключ и адрес канала из кода семьи
  static Future<FamilyCrypto> fromCode(String code) async {
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: 150000,
      bits: 256,
    );
    final key = await pbkdf2.deriveKeyFromPassword(
      password: code,
      nonce: utf8.encode('semya-ryadom/v1'),
    );
    final hash = await Sha256().hash(utf8.encode('topic|$code'));
    final hex = hash.bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    return FamilyCrypto._(key, 'semyaryadom/v1/${hex.substring(0, 40)}');
  }
}
