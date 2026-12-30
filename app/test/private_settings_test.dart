import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartisan_notes_neo/bridge/private_settings.dart';
import 'package:smartisan_notes_neo/models/models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('系统凭据库写入并验证后，数据库才替换原来的配置', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final config = {'password': 'sample-password', 'enabled': true};
    final settings = {'sync_config': jsonEncode(config)};
    final vault = PrivateSettings((key) async => settings[key], (key, value) async {
      settings[key] = value;
    });
    expect(await vault.read('sync_config'), config);
    final reference = settings['sync_config']!;
    expect(reference, isNot(contains('sample-password')));
    expect(await vault.read('sync_config'), config);
    await vault.write('sync_config', {'enabled': false});
    expect(await const FlutterSecureStorage().read(key: reference), isNull);
    expect(await vault.read('sync_config'), {'enabled': false});
  });

  test('迁移写入失败时，原有配置仍可再次迁移', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final original = jsonEncode([
      {'api_key': 'sample'},
    ]);
    final vault = PrivateSettings((key) async => original, (key, value) async {
      throw StateError('disk full');
    });
    await expectLater(vault.read('ai_profiles'), throwsStateError);
    expect(await const FlutterSecureStorage().readAll(), isEmpty);
  });

  test('只有主机名完全匹配回环地址时才允许免密钥', () {
    bool local(String url) => AiProfileModel.fromJson({'base_url': url}).isLocal;
    expect(local('http://localhost:11434/v1'), isTrue);
    expect(local('http://[::1]:11434/v1'), isTrue);
    expect(local('https://localhost.example.org'), isFalse);
    expect(local('https://example.org/127.0.0.1'), isFalse);
  });
}
