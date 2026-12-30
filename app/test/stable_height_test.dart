import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartisan_notes_neo/bridge/rust_bridge.dart';
import 'package:smartisan_notes_neo/features/ai_assistant/ai_conversation.dart';
import 'package:smartisan_notes_neo/features/ai_assistant/chat_controls.dart';
import 'package:smartisan_notes_neo/features/ai_assistant/context_settings.dart';
import 'package:smartisan_notes_neo/features/settings/settings_page.dart';
import 'package:smartisan_notes_neo/models/models.dart';
import 'package:smartisan_notes_neo/state/app_controller.dart';
import 'package:smartisan_notes_neo/widgets/smartisan_dialogs.dart';

class _Core extends Fake implements RustCore {}

void main() {
  testWidgets('WebDAV 整组连续展开收起，快速反向切换时开关位置不变', (tester) async {
    final c = AppController(core: _Core());
    addTearDown(c.dispose);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: SettingsPage(controller: c)));
    await tester.tap(find.text('WebDAV 同步'));
    await tester.pumpAndSettle();
    final toggle = find.byType(SmartisanSwitch);
    final rect = tester.getRect(toggle);
    final form = find.byKey(const ValueKey('webdav_form'));
    final section = find.ancestor(of: form, matching: find.byType(Column)).first;
    double height() => tester.getSize(form).height;
    double sectionHeight() => tester.getSize(section).height;
    Future<void> flip() async {
      final before = height();
      final total = sectionHeight();
      await tester.tap(toggle);
      await tester.pump();
      expect(height(), closeTo(before, .01));
      expect(sectionHeight(), closeTo(total, .01));
      expect(tester.getRect(toggle), rect);
    }

    expect(height(), 0);
    await flip();
    final samples = [sectionHeight()];
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 15));
      samples.add(sectionHeight());
      expect(tester.getRect(toggle), rect);
    }
    final mid = height();
    expect(mid, greaterThan(0));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 15));
      samples.add(sectionHeight());
      expect(tester.getRect(toggle), rect);
    }
    final delta = samples.last - samples.first;
    for (var i = 1; i < samples.length; i++) {
      expect(samples[i] - samples[i - 1], inInclusiveRange(0, delta * .25));
    }
    await tester.pumpAndSettle();
    final expanded = height();
    expect(expanded, greaterThan(mid));
    expect(tester.getRect(toggle), rect);
    await flip();
    await tester.pump(const Duration(milliseconds: 120));
    final closing = height();
    expect(closing + mid, closeTo(expanded, .1));
    await flip();
    await tester.pump(const Duration(milliseconds: 100));
    expect(height(), greaterThan(closing));
    await flip();
    await tester.pumpAndSettle();
    expect(height(), 0);
    expect(find.byType(TextField), findsNothing);
    expect(tester.getRect(toggle), rect);
  });

  testWidgets('对话切换上下文轮次、自动压缩时标题不动，后续选项连续移动', (tester) async {
    final c = AppController(core: _Core());
    addTearDown(c.dispose);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final chat = AiConversation(AiProfileModel.fromJson({'context_rounds': 1}));
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showChatPanel<void>(
              context,
              c.paletteFor(context),
              ChatControls(
                controller: c,
                chat: chat,
                referenceLabel: null,
                onChanged: (p) => chat.profile = p,
              ),
              settings: true,
            ),
            child: const Text('设置'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    final title = find.text('对话设置');
    final rect = tester.getRect(title);
    double position() => tester.getTopLeft(find.text('对话信息')).dy;
    final start = position();
    await tester.tap(
      find.descendant(of: find.byType(ContextSettings), matching: find.byType(SmartisanSwitch)),
    );
    await tester.pumpAndSettle();
    expect(position(), start);
    await tester.tap(find.byTooltip('减少轮次'));
    await tester.pump();
    expect(position(), start);
    await tester.pump(const Duration(milliseconds: 120));
    final mid = position();
    expect(mid, lessThan(start));
    expect(tester.getRect(title), rect);
    await tester.pumpAndSettle();
    expect(position(), lessThan(mid));
    expect(find.text('自动压缩上下文'), findsNothing);
    await tester.tap(find.byTooltip('增加轮次'));
    await tester.pumpAndSettle();
    expect(position(), start);
    expect(tester.getRect(title), rect);
  });
}
