import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartisan_notes_neo/bridge/private_settings.dart';
import 'package:smartisan_notes_neo/bridge/chat_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('对话加密、跨实例重开、顺序写入、密钥丢失不覆盖原记录', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final settings = <String, String>{};
    final vault = PrivateSettings(
      (id) async => settings[id],
      (id, value) async => settings[id] = value,
    );
    final chats = ChatStorage(vault);
    expect(await chats.read('chat.1'), isNull);
    await Future.wait([
      chats.write('chat.1', '上次记录'),
      chats.write('chat.1', '最新记录'),
      chats.write('chat.2', '另一段'),
    ]);
    expect(settings.values.join(), isNot(contains('记录')));
    final other = ChatStorage(vault);
    expect(await other.read('chat.1'), '最新记录');
    expect(await other.read('chat.2'), '另一段');
    final stored = settings['chat.1'];
    FlutterSecureStorage.setMockInitialValues({});
    await expectLater(other.read('chat.1'), throwsStateError);
    await expectLater(other.write('chat.1', '内容'), throwsStateError);
    expect(settings['chat.1'], stored);
  });
}
