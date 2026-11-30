// =============================================================================
// keyring.dart — ключи для личных чатов и групп.
//
// У каждого телефона своя пара ключей X25519 (секретная часть не покидает
// телефон, открытая публикуется в состоянии участника — поле «pk»).
// Ключ личного чата двоих = HKDF( X25519(мой секрет, его открытый) ) — одинаковый
// у обоих и неизвестный никому третьему, даже члену семьи с кодом семьи.
// Ключ группы — 32 случайных байта; каждому участнику он передаётся
// «завёрнутым» в ключ личного чата с тем, кто его добавил.
// =============================================================================

import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import 'crypto.dart';

class Keyring {
  Keyring._(this.myId, this._kp, this.publicKey);

  final String myId;
  final SimpleKeyPair _kp;

  /// Мой открытый ключ (base64) — его публикуем семье
  final String publicKey;

  final _dm = <String, KeyBox>{}; // «id|pk» → шифр личного чата

  static final _x = X25519();

  /// Загрузить пару ключей по «зерну» (32 байта, base64). Новое зерно — Keyring.newSeed().
  static Future<Keyring> fromSeed(String myId, String seedB64) async {
    final kp = await _x.newKeyPairFromSeed(base64Decode(seedB64));
    final pub = await kp.extractPublicKey();
    return Keyring._(myId, kp, base64Encode(pub.bytes));
  }

  static String newSeed() => base64Encode(KeyBox.randomKey());

  /// Открытый ключ похож на настоящий (32 байта в base64)
  static bool validPk(Object? pk) {
    if (pk is! String || pk.length != 44) return false;
    try {
      return base64Decode(pk).length == 32;
    } catch (_) {
      return false;
    }
  }

  /// Шифр личного чата с участником other (нужен его открытый ключ)
  Future<KeyBox?> dm(String other, String? otherPk) async {
    if (!validPk(otherPk)) return null;
    final cacheKey = '$other|$otherPk';
    final hit = _dm[cacheKey];
    if (hit != null) return hit;
    try {
      final shared = await _x.sharedSecretKey(
        keyPair: _kp,
        remotePublicKey: SimplePublicKey(
          base64Decode(otherPk!),
          type: KeyPairType.x25519,
        ),
      );
      final ids = ([myId, other]..sort()).join('|');
      final key = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
        secretKey: shared,
        nonce: utf8.encode('semya-ryadom/dm'),
        info: utf8.encode(ids),
      );
      return _dm[cacheKey] = KeyBox.fromBytes(await key.extractBytes());
    } catch (_) {
      return null;
    }
  }

  /// Id личного чата двоих — одинаковый у обоих
  static String dmConv(String a, String b) => 'D${([a, b]..sort()).join()}';
}
