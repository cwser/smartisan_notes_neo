import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartisan_notes_neo/bridge/rust_bridge.dart';
import 'package:smartisan_notes_neo/features/share_studio/share_menu.dart';
import 'package:smartisan_notes_neo/features/share_studio/share_sender.dart';
import 'package:smartisan_notes_neo/features/share_studio/share_studio_page.dart';
import 'package:smartisan_notes_neo/l10n/strings.dart';
import 'package:smartisan_notes_neo/models/models.dart';
import 'package:smartisan_notes_neo/state/app_controller.dart';

class _Core extends Fake implements RustCore {}

void main() {
  final image = '![](attachment://${'f' * 64})';
  test('分享文字保留项目状态和图注，去掉附件地址', () {
    expect(
      noteShareText('# **周末**\n- [x] 阅读\n${image.replaceFirst('[]', '[图注]')}'),
      '周末\n☑ 阅读\n图注',
    );
    expect(noteShareText(image), isEmpty);
  });

  Future<void> open(WidgetTester tester, {bool english = false}) async {
    final controller = AppController(core: _Core());
    addTearDown(controller.dispose);
    final note = NoteDetailModel.fromJson({'id': 'local', 'content': '# Title\n**Body**'});
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: [if (english) const NotesLanguage()],
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => showNoteShareMenu(ctx, controller, note),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets('菜单复制纯文字并提供文件导出', (tester) async {
    await open(tester);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
      call,
    ) async {
      if (call.method == 'Clipboard.setData') copied = call.arguments['text'] as String;
      return null;
    });
    await tester.tap(find.text('复制文字'));
    await tester.pumpAndSettle();
    expect(copied, 'Title\nBody');
    await tester.pump(const Duration(seconds: 3));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导出文件'));
    await tester.pumpAndSettle();
    expect(find.textContaining('.xlsx'), findsOneWidget);
    expect(find.textContaining('.docx'), findsOneWidget);
  });

  testWidgets('英文菜单及英文信纸落款', (tester) async {
    await open(tester, english: true);
    for (final label in ['Copy text', 'Share as text', 'Send email', 'Export file']) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.tap(find.text('Share as image'));
    await tester.pumpAndSettle();
    expect(find.byType(ShareStudioPage), findsOneWidget);
    final sender = tester.widget<Image>(
      find.descendant(of: find.byType(ShareSender), matching: find.byType(Image)),
    );
    expect(sender.semanticLabel, 'via Smartisan Notes');
    expect((sender.image as AssetImage).assetName, endsWith('_en.png'));
    expect(sender.height, lessThan(14));
    expect(tester.takeException(), isNull);
  });
}
