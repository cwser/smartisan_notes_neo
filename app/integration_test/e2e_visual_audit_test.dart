import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:smartisan_notes_neo/main.dart';

const _outDir =
    '/Users/chengweisong/.gemini/antigravity/brain/b5e4b053-b7c4-4c36-87d0-7de1e30166a3';

Future<void> _snap(WidgetTester tester, GlobalKey key, String name) async {
  await tester.pumpAndSettle(const Duration(milliseconds: 500));
  final boundary = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
  final img = await boundary.toImage(pixelRatio: 2.0);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  if (data != null) {
    await File('$_outDir/$name').writeAsBytes(data.buffer.asUint8List());
  }
}

Future<void> _enterPin(WidgetTester tester, String digits) async {
  for (final ch in digits.split('')) {
    await tester.tap(find.byKey(ValueKey('pin_key_$ch')));
    await tester.pump(const Duration(milliseconds: 120));
  }
  await tester.pumpAndSettle(const Duration(milliseconds: 500));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Full v6 total APK parity visual and functional E2E audit', (tester) async {
    final captureKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: captureKey,
        child: const SmartisanNotesNeoApp(),
      ),
    );
    await tester.pumpAndSettle(const Duration(seconds: 2));

    expect(find.text('全部便签'), findsOneWidget);
    expect(find.text('欢迎使用锤子便签'), findsOneWidget);
    await _snap(tester, captureKey, 'v6_audit_01_home.png');

    final searchField = find.byType(TextField).first;
    await tester.tap(searchField);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('取消'), findsOneWidget);
    await _snap(tester, captureKey, 'v6_audit_02_search_cancel.png');
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('取消'), findsNothing);

    await tester.tap(find.text('全部便签'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('编辑'), findsOneWidget);
    expect(find.text('新建文件夹'), findsOneWidget);
    expect(find.text('纯本地存储'), findsNothing);
    await tester.tap(find.text('新建文件夹'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '审计分组');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));

    await tester.tap(find.text('全部便签'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    await tester.tap(find.textContaining('审计分组').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    expect(find.text('删除 (1)'), findsOneWidget);
    await _snap(tester, captureKey, 'v6_audit_03_folder_multiselect.png');
    await tester.tap(find.text('删除 (1)'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));

    await tester.tap(find.byTooltip('新建便签'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    final firstField = find.byType(TextField).first;
    await tester.enterText(firstField, '实机保存验证标题\n第一行待办验证');
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    expect(find.textContaining('|  15'), findsOneWidget);

    await tester.tap(find.byTooltip('完成'));
    await tester.pumpAndSettle(const Duration(milliseconds: 350));

    await tester.tap(find.byWidgetPredicate(
      (w) => w is Image && w.image.toString().contains('icon_detail_mode_rtf'),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('无'), findsOneWidget);
    expect(find.text('富文本模式'), findsOneWidget);
    expect(find.text('Markdown 模式'), findsOneWidget);
    expect(find.text('时光机历史版本'), findsNothing);
    await _snap(tester, captureKey, 'v6_audit_04_format_popover_3items.png');
    await tester.tap(find.text('富文本模式'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const ValueKey('editor_meta_more_btn')));
    await tester.pumpAndSettle(const Duration(milliseconds: 350));
    expect(find.text('更多操作'), findsOneWidget);
    expect(find.text('时光机历史版本'), findsOneWidget);
    expect(find.text('私密加密此便签'), findsOneWidget);
    expect(find.text('置顶此便签'), findsOneWidget);
    await _snap(tester, captureKey, 'v6_audit_05_more_actions_sheet.png');
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle(const Duration(milliseconds: 350));

    await tester.tap(find.byTooltip('AI 写作助手'));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    expect(find.text('AI 助手'), findsOneWidget);
    await tester.tap(find.text('润色'));
    await tester.pumpAndSettle(const Duration(milliseconds: 450));
    expect(find.text('去配置 AI 接口'), findsOneWidget);
    await _snap(tester, captureKey, 'v6_audit_06_inline_ai.png');
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle(const Duration(milliseconds: 350));

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
    expect(find.text('实机保存验证标题'), findsOneWidget);

    await tester.tap(find.text('实机保存验证标题'));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
    expect(find.widgetWithText(TextField, '实机保存验证标题'), findsOneWidget);
    await tester.tap(find.byTooltip('删除便签'));
    await tester.pump(const Duration(milliseconds: 550));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
    expect(find.text('实机保存验证标题'), findsNothing);

    await tester.tap(find.text('全部便签'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('回收站').last);
    await tester.pumpAndSettle();
    final clearTrashBtn = find.byTooltip('清空回收站');
    if (clearTrashBtn.evaluate().isNotEmpty) {
      await tester.tap(clearTrashBtn);
      await tester.pumpAndSettle();
      if (find.text('清空').evaluate().isNotEmpty) {
        await tester.tap(find.text('清空'));
        await tester.pumpAndSettle();
      }
    }
    await tester.tap(find.text('回收站'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('全部便签').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle(const Duration(milliseconds: 450));
    expect(find.text('默认排版模式'), findsOneWidget);
    expect(find.text('文字大小'), findsOneWidget);
    expect(find.text('外观与背景'), findsOneWidget);
    expect(find.text('便签列表排序方式'), findsOneWidget);
    expect(find.text('便签分享时的页脚显示'), findsOneWidget);
    expect(find.text('应用加密'), findsOneWidget);
    await _snap(tester, captureKey, 'v6_audit_07_settings.png');

    await tester.tap(find.text('文字大小'));
    await tester.pumpAndSettle();
    expect(find.text('默认'), findsOneWidget);
    expect(find.text('大'), findsOneWidget);
    expect(find.text('超大'), findsNothing);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('便签分享时的页脚显示'));
    await tester.pumpAndSettle();
    await _snap(tester, captureKey, 'v6_audit_08_footer_cards.png');
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('应用加密'));
    await tester.pumpAndSettle();
    expect(find.text('启用密码'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('app_lock_switch')));
    await tester.pumpAndSettle(const Duration(milliseconds: 450));
    expect(find.byKey(const ValueKey('pin_key_1')), findsOneWidget);
    await _snap(tester, captureKey, 'v6_audit_09_pin_metallic_keypad.png');
    await _enterPin(tester, '1234');
    await _enterPin(tester, '1234');

    expect(find.text('更改密码'), findsOneWidget);
    await tester.tap(find.text('更改密码'));
    await tester.pumpAndSettle(const Duration(milliseconds: 450));
    await _enterPin(tester, '1234');
    await _enterPin(tester, '5678');
    await _enterPin(tester, '5678');

    await tester.tap(find.byKey(const ValueKey('app_lock_switch')));
    await tester.pumpAndSettle(const Duration(milliseconds: 450));
    await _enterPin(tester, '5678');

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('周末购物与阅读清单'));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
    await tester.tap(find.byTooltip('以图片形式分享'));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
    await _snap(tester, captureKey, 'v6_audit_10_share_studio.png');
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观与背景'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('深色').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('周末购物与阅读清单'));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
    await tester.tap(find.widgetWithText(TextField, '挂耳咖啡豆一包'));
    await _snap(tester, captureKey, 'v6_audit_11_dark_editor.png');
    await tester.tap(find.byTooltip('完成'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观与背景'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('浅色').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}
