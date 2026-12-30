import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:smartisan_notes_neo/bridge/rust_bridge.dart';
import 'package:smartisan_notes_neo/main.dart';
import 'package:smartisan_notes_neo/features/editor/markdown_preview.dart';
import 'package:smartisan_notes_neo/widgets/smartisan_dialogs.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('方向选择、自动压缩默认值、Markdown 实时预览与阅读回写', (tester) async {
    tester.binding.platformDispatcher.localesTestValue = const [Locale('zh')];
    addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);
    final dir = await Directory.systemTemp.createTemp('neo-markdown-');
    debugPrint('QA output: ${dir.path}');
    final key = GlobalKey();
    final core = RustCore.instance;
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: SmartisanNotesNeoApp(dataDirectory: dir.path),
      ),
    );
    Future<void> waitFor(Finder finder) async {
      for (var i = 0; i < 250 && finder.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 80));
      }
      expect(finder, findsWidgets);
      await tester.pumpAndSettle();
    }

    Future<void> capture(String name) async {
      await tester.pump(const Duration(milliseconds: 300));
      final boundary = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('${dir.path}/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    }

    await waitFor(find.text('全部便签'));

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder.first);
      await tester.pumpAndSettle();
      await tester.tap(finder.first);
      await tester.pumpAndSettle();
    }

    await tap(find.byTooltip('设置'));
    await waitFor(find.text('屏幕方向'));
    await tap(find.text('屏幕方向'));
    await capture('方向选择');
    await tap(find.text('锁定竖屏'));
    expect(await core.getSetting('screen_orientation'), 'portrait');
    await tap(find.text('屏幕方向'));
    await tap(find.text('跟随系统').last);
    expect(await core.getSetting('screen_orientation'), 'system');
    await tap(find.text('AI 写作接口配置'));
    await waitFor(find.text('自动压缩上下文'));
    await tester.ensureVisible(find.byType(SmartisanSwitch));
    expect(tester.widget<SmartisanSwitch>(find.byType(SmartisanSwitch)).value, isTrue);
    await capture('自动压缩');
    await tap(find.byTooltip('返回'));
    await tap(find.byTooltip('返回'));
    await tap(find.byTooltip('新建便签'));
    await waitFor(find.byTooltip('完成'));
    await tap(find.byTooltip('排版模式'));
    await tap(find.text('Markdown 模式'));
    await waitFor(find.byTooltip('实时预览'));
    const intro = '# 周末去看海\n\n带上**相机**和水，沿着海边慢慢走。\n\n> 最好在日落前一小时到达。';
    await tester.enterText(find.byType(TextField).first, intro);
    await tester.pumpAndSettle();
    await capture('输入高亮');
    await tap(find.byTooltip('实时预览'));
    const extended = '$intro\n\n- [x] 看潮汐表\n- [ ] 充好电池';
    await tester.enterText(find.byType(TextField).first, extended);
    await tester.pump(const Duration(milliseconds: 240));
    await tester.pumpAndSettle();
    expect(find.text('充好电池', findRichText: true), findsOneWidget);
    final previewHeight = tester.getSize(find.byType(LiveMarkdownPane)).height;
    final editorHeight = tester.getSize(find.byType(SingleChildScrollView).last).height;
    expect(previewHeight, lessThan(editorHeight));
    await capture('实时预览');
    await tap(find.byTooltip('关闭实时预览'));
    const doc =
        '$extended\n\n## 路线\n\n| 时间 | 地点 |\n| --- | --- |\n| 15:30 | 老码头 |\n| 17:00 | 灯塔 |\n\n```text\nISO 100   f/8   1/125s\n```';
    await tester.enterText(find.byType(TextField).first, doc);
    await tester.pumpAndSettle();
    await tap(find.byTooltip('完成'));
    await waitFor(find.byType(Table));
    await capture('便签阅读');
    await tap(find.byTooltip('返回'));
    await waitFor(find.textContaining('周末去看海'));
    await tap(find.textContaining('周末去看海'));
    await waitFor(find.byType(Table));
    await tap(find.text('路线', findRichText: true));
    await waitFor(find.byTooltip('实时预览'));
    final field = tester.widget<TextField>(find.byType(TextField).first);
    expect(field.controller!.text, doc);
    expect(
      field.controller!.selection.extentOffset,
      inInclusiveRange(doc.indexOf('路线'), doc.indexOf('路线') + 2),
    );
    expect(tester.takeException(), isNull);
  });
}
