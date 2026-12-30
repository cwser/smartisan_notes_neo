import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// SQLite contains only a random reference. The address and its credential
/// move together, so a failed edit cannot send a saved key to a new host.
class PrivateSettings {
  PrivateSettings(this.readSetting, this.writeSetting);

  final Future<String?> Function(String) readSetting;
  final Future<void> Function(String, String) writeSetting;
  static const _vault = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.unlocked_this_device),
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );

  Future<dynamic> read(String key) async {
    final value = await readSetting(key);
    if (value == null) return null;
    if (value.startsWith('neo.$key.')) {
      final raw = await _vault.read(key: value);
      if (raw == null) throw StateError('无法读取设备凭据');
      return jsonDecode(raw);
    }
    final legacy = jsonDecode(value);
    await write(key, legacy);
    return legacy;
  }

  Future<void> write(String key, Object data) async {
    final previous = await readSetting(key);
    final random = Random.secure();
    final token = base64UrlEncode(List.generate(18, (_) => random.nextInt(256)));
    final reference = 'neo.$key.$token';
    final raw = jsonEncode(data);
    try {
      await _vault.write(key: reference, value: raw);
      if (await _vault.read(key: reference) != raw) throw StateError('凭据校验失败');
      await writeSetting(key, reference);
    } catch (_) {
      await _remove(reference);
      throw StateError('未保存配置，请检查系统凭据存储权限');
    }
    if (previous != null && previous.startsWith('neo.$key.')) {
      await _remove(previous);
    }
  }

  Future<void> _remove(String reference) async {
    try {
      await _vault.delete(key: reference);
    } catch (_) {
      // A revoked system permission must not roll back a committed setting.
    }
  }
}
