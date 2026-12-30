import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartisan_notes_neo/bridge/rust_bridge.dart';
import 'package:smartisan_notes_neo/features/settings/settings_page.dart';
import 'package:smartisan_notes_neo/models/models.dart';
import 'package:smartisan_notes_neo/state/app_controller.dart';

class _AiBackend extends Fake implements RustCore {
  final saved = <AiProfileModel>[];
  AiProfileModel? fetched;
  @override
  Future<Map<String, int?>> listAiModels(AiProfileModel profile) async {
    fetched = profile;
    return {'qwen-demo': 128000, 'custom-123': null};
  }

  @override
  Future<void> saveAiProfiles(List<AiProfileModel> profiles, String activeId) async {
    saved.add(profiles.firstWhere((p) => p.id == activeId));
  }
}

void main() {
  testWidgets('硅基流动与基元律动的地址隔离，模型可检索选择，推理和上下文配置持久化', (tester) async {
    final backend = _AiBackend();
    final controller = AppController(core: backend);
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(home: SettingsPage(controller: controller)));
    await tester.ensureVisible(find.text('AI 写作接口配置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AI 写作接口配置'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.tap(find.text('硅基流动'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(fields.first).controller!.text,
      'https://api.siliconflow.cn/v1',
    );
    await tester.enterText(fields.at(1), 'key-a');
    await tester.tap(find.text('基元律动'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(fields.at(1)).controller!.text, isEmpty);
    await tester.enterText(fields.at(1), 'key-b');
    await tester.tap(find.text('拉取模型'));
    await tester.pumpAndSettle();
    expect(backend.fetched?.baseUrl, 'https://tokenrhythm.studio/v1');
    expect(backend.fetched?.apiKey, 'key-b');
    await tester.enterText(find.byType(TextField).last, 'QWEN');
    await tester.pumpAndSettle();
    expect(find.text('custom-123'), findsNothing);
    await tester.tap(find.text('qwen-demo'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -320));
    await tester.pumpAndSettle();
    await tester.tap(find.text('中'));
    await tester.tap(find.text('上下文长度'));
    await tester.pumpAndSettle();
    expect(find.text('300K'), findsNothing);
    await tester.tap(find.text('按轮次'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('增加轮次'));
    await tester.tap(find.byTooltip('增加轮次'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存配置'));
    await tester.pumpAndSettle();
    final restored = AiProfileModel.fromJson(backend.saved.single.toJson());
    expect(restored.chatModel, 'qwen-demo');
    expect(restored.reasoning, AiReasoning.medium);
    expect(restored.contextRounds, 7);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('更换 AI 接口不沿用密钥，拒绝明文外网，本机 Ollama 能免密钥保存', (tester) async {
    final backend = _AiBackend();
    final controller = AppController(core: backend)
      ..aiProfiles = [
        AiProfileModel.fromJson({'api_key': 'old-secret'}),
      ];
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(home: SettingsPage(controller: controller)));
    await tester.ensureVisible(find.text('AI 写作接口配置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AI 写作接口配置'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    expect(tester.widget<TextField>(fields.at(1)).controller!.text, 'old-secret');
    await tester.tap(find.text('自定义兼容接口'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(fields.at(1)).controller!.text, isEmpty);
    await tester.enterText(fields.first, 'http://localhost.example.org/v1');
    await tester.enterText(fields.at(2), 'test');
    await tester.tap(find.text('保存配置'));
    await tester.pumpAndSettle();
    expect(backend.saved, isEmpty);
    await tester.tap(find.text('本地 Ollama'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存配置'));
    await tester.pumpAndSettle();
    expect(backend.saved.single.apiKey, isEmpty);
    expect(backend.saved.single.isLocal, isTrue);
    expect(controller.hasAiConfigured, isTrue);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });
}
