import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:cryptography/cryptography.dart';

import 'private_settings.dart';

/// A per-install key is kept in the platform vault. Only sealed conversations
/// are stored in the local SQLite settings, outside the WebDAV manifest.
class ChatStorage {
  ChatStorage(this.vault);
  final PrivateSettings vault;
  static const _keyName = 'chat_archive_key_v1';
  Future<void> _pending = Future.value();

  Future<T> _ordered<T>(Future<T> Function() operation) {
    final result = _pending.then((_) => operation());
    _pending = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<List<int>> _key({required bool create}) async {
    final saved = await vault.read(_keyName);
    if (saved != null) return base64Decode(saved as String);
    if (!create) throw StateError('无法读取设备凭据');
    final key = await (await AesGcm.with256bits().newSecretKey()).extractBytes();
    await vault.write(_keyName, base64Encode(key));
    return key;
  }

  Future<String?> read(String id) => _ordered(() async {
    final sealed = await vault.readSetting(id);
    if (sealed == null) return null;
    final key = await _key(create: false);
    return _open(sealed, key, id);
  });

  Future<void> write(String id, String data) => _ordered(() async {
    final key = await _key(create: true);
    await vault.writeSetting(id, await _seal(data, key, id));
  });

  static Future<String> _seal(String data, List<int> key, String id) => Isolate.run(() async {
    final box = await AesGcm.with256bits().encrypt(
      utf8.encode(data),
      secretKey: SecretKey(key),
      aad: utf8.encode(id),
    );
    return base64Encode(box.concatenation());
  });

  static Future<String> _open(String sealed, List<int> key, String id) => Isolate.run(() async {
    final box = SecretBox.fromConcatenation(base64Decode(sealed), nonceLength: 12, macLength: 16);
    return utf8.decode(
      await AesGcm.with256bits().decrypt(box, secretKey: SecretKey(key), aad: utf8.encode(id)),
    );
  });
}
