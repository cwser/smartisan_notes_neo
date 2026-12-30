import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartisan_notes_neo/features/ai_assistant/model_picker.dart';
import 'package:smartisan_notes_neo/models/models.dart';

void main() {
  test('设置和聊天按地址、接口与模型共用推理档位', () {
    expect(
      availableReasoning(
        'https://api.siliconflow.cn/v1',
        'open_ai_compatible',
        'deepseek-ai/DeepSeek-V4-Flash',
      ),
      [AiReasoning.auto, AiReasoning.high, AiReasoning.max],
    );
    expect(
      availableReasoning('https://api.deepseek.com/v1', 'open_ai_compatible', 'example'),
      isNot(contains(AiReasoning.medium)),
    );
    expect(
      availableReasoning('https://tokenrhythm.studio/v1', 'open_ai_compatible', 'example'),
      isNot(contains(AiReasoning.max)),
    );
  });
  testWidgets('选择模型弹层最大宽 620，键盘弹出后保留输入、焦点和筛选', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(840, 480);
    addTearDown(tester.view.reset);
    String? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () async {
                selected = await showAiModelPicker(
                  ctx,
                  isDark: true,
                  models: ['Alpha', 'Alpha-2', 'Beta'],
                  currentModel: 'Alpha',
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(ListView)).width, 620);
    await tester.enterText(find.byType(TextField), 'ALP');
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.pumpAndSettle();
    expect(find.text('Beta'), findsNothing);
    final field = tester.widget<EditableText>(find.byType(EditableText));
    expect(field.controller.text, 'ALP');
    expect(field.focusNode.hasFocus, isTrue);
    expect(find.byIcon(Icons.check), findsOneWidget);
    await tester.tap(find.text('Alpha-2'));
    await tester.pumpAndSettle();
    expect(selected, 'Alpha-2');
    expect(tester.takeException(), isNull);
  });
}
