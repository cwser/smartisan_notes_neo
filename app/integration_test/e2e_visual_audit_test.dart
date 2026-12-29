import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:smartisan_notes_neo/main.dart';
import 'package:smartisan_notes_neo/widgets/smartisan_icons.dart';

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

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Full v4 total-alignment visual and behavioral parity audit', (tester) async {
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
    await _snap(tester, captureKey, 'v4_audit_01_home_light.png');

    await tester.tap(find.byTooltip('切换排序'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    final beforeStarY = tester.getTopLeft(find.text('周末购物与阅读清单')).dy;
    final starButtons = find.byType(StarBounceButton);
    expect(starButtons, findsWidgets);
    await tester.tap(starButtons.at(1));
    await tester.pumpAndSettle(const Duration(milliseconds: 350));
    final afterStarY = tester.getTopLeft(find.text('周末购物与阅读清单')).dy;
    expect((afterStarY - beforeStarY).abs(), lessThan(2.0));
    await tester.tap(starButtons.at(1));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await tester.tap(find.text('全部便签'));
    await _snap(tester, captureKey, 'v4_audit_02_folder_light.png');
    await tester.tap(find.textContaining('全部便签').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('周末购物与阅读清单'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    final todoField = find.widgetWithText(TextField, '挂耳咖啡豆一包');
    expect(todoField, findsOneWidget);
    await tester.tap(todoField);
    await _snap(tester, captureKey, 'v4_audit_03_editor_wysiwyg_edit.png');
    expect(find.textContaining('- [ ]'), findsNothing);
    expect(find.textContaining('- [x]'), findsNothing);
    expect(find.text('待办'), findsOneWidget);

    await tester.tap(find.byTooltip('完成'));
    await tester.pumpAndSettle();

    await tester.tap(find.byWidgetPredicate(
      (w) => w is Image && w.image.toString().contains('icon_mode_rtf'),
    ));
    await _snap(tester, captureKey, 'v4_audit_04_format_popover.png');
    expect(find.text('选择排版模式'), findsOneWidget);
    await tester.tap(find.text('富文本'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('AI 写作助手'));
    await _snap(tester, captureKey, 'v4_audit_05_ai_grid.png');
    expect(find.text('AI 助手'), findsOneWidget);
    expect(find.text('头脑风暴'), findsOneWidget);
    expect(find.text('语气转变'), findsOneWidget);

    await tester.tap(find.text('润色'));
    await tester.pump(const Duration(milliseconds: 500));
    await _snap(tester, captureKey, 'v4_audit_06_ai_detail_page.png');
    expect(find.text('润色'), findsOneWidget);

    await tester.tap(find.byWidgetPredicate(
      (w) => w is Image && w.image.toString().contains('ai_close_icon'),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('以图片形式分享'));
    await _snap(tester, captureKey, 'v4_audit_07_share_studio.png');
    expect(find.text('九宫格'), findsNothing);

    await tester.tap(find.byTooltip('分享与导出'));
    await _snap(tester, captureKey, 'v4_audit_08_share_sheet.png');
    expect(find.text('切分九宫格分享'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle(const Duration(milliseconds: 450));

    await tester.tap(find.byTooltip('设置'));
    await _snap(tester, captureKey, 'v4_audit_09_settings_light.png');
    expect(find.text('外观与背景'), findsOneWidget);

    await tester.tap(find.text('页脚展示'));
    await _snap(tester, captureKey, 'v4_audit_10_footer_cards.png');
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('私密密码锁'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开启私密密码'));
    await _snap(tester, captureKey, 'v4_audit_11_pin_keypad.png');
    expect(find.text('请输入 4 位数字密码'), findsOneWidget);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('便签列表排序方式'));
    await _snap(tester, captureKey, 'v4_audit_12_sort_5_modes.png');
    expect(find.text('修改时间-正序排序'), findsOneWidget);
    expect(find.text('创建时间-正序排序'), findsOneWidget);
    await tester.tap(find.text('手动拖拽排序'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('外观与背景'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('深色').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('全部便签'));
    await _snap(tester, captureKey, 'v4_audit_13_home_dark_popover.png');
    await tester.tap(find.textContaining('全部便签').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('周末购物与阅读清单'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextField, '挂耳咖啡豆一包'));
    await _snap(tester, captureKey, 'v4_audit_14_editor_dark_wysiwyg.png');
    await tester.tap(find.byTooltip('完成'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle(const Duration(milliseconds: 450));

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
