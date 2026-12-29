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

  testWidgets('Full v5 root-cause save lifecycle and visual parity audit', (tester) async {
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
    await _snap(tester, captureKey, 'v5_audit_04_home_flat_titlebar.png');

    await tester.tap(find.byTooltip('新建便签'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(find.text('粗体'), findsOneWidget);
    expect(find.text('待办事项'), findsOneWidget);
    await _snap(tester, captureKey, 'v5_audit_01_editor_blank_ruled.png');

    await tester.tap(find.byTooltip('插入图片'));
    await _snap(tester, captureKey, 'v5_audit_02_image_menu_dialog.png');
    expect(find.text('请选择操作'), findsOneWidget);
    expect(find.text('从相册选取'), findsOneWidget);
    expect(find.text('拍摄照片'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    final firstField = find.byType(TextField).first;
    await tester.enterText(firstField, '实机保存验证标题\n第一行待办验证');
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    expect(find.textContaining('|  15'), findsOneWidget);
    await _snap(tester, captureKey, 'v5_audit_03_editor_typing_rtf.png');

    await tester.tap(find.byTooltip('完成'));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle(const Duration(milliseconds: 600));

    expect(find.text('实机保存验证标题'), findsOneWidget);

    await tester.tap(find.text('实机保存验证标题'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '实机保存验证标题'), findsOneWidget);
    expect(find.widgetWithText(TextField, '第一行待办验证'), findsOneWidget);

    final secondField = find.widgetWithText(TextField, '第一行待办验证');
    await tester.tap(secondField);
    await tester.pumpAndSettle();
    await tester.enterText(secondField, '第一行待办验证补充');
    await tester.pump(const Duration(milliseconds: 120));

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle(const Duration(milliseconds: 550));
    expect(find.text('实机保存验证标题'), findsOneWidget);

    await tester.tap(find.text('实机保存验证标题'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '第一行待办验证补充'), findsOneWidget);

    await tester.tap(find.byTooltip('删除便签'));
    await tester.pump(const Duration(milliseconds: 550));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
    expect(find.text('实机保存验证标题'), findsNothing);

    await tester.tap(find.byTooltip('新建便签'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));

    await tester.tap(find.text('全部便签'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('私密便签').last);
    await _snap(tester, captureKey, 'v5_audit_05_empty_list.png');
    expect(find.text('没有任何便签'), findsOneWidget);
    expect(find.text('点击右上角按钮新建便签'), findsOneWidget);
    expect(find.text('搜索便签'), findsNothing);

    await tester.tap(find.text('私密便签'));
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

    final starButtons = find.byType(StarBounceButton);
    expect(starButtons, findsWidgets);
    final beforeStarY = tester.getTopLeft(find.text('周末购物与阅读清单')).dy;
    await tester.tap(starButtons.at(1));
    await tester.pumpAndSettle(const Duration(milliseconds: 350));
    final afterStarY = tester.getTopLeft(find.text('周末购物与阅读清单')).dy;
    expect((afterStarY - beforeStarY).abs(), lessThan(2.0));
    await tester.tap(starButtons.at(1));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await tester.tap(find.text('周末购物与阅读清单'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    final todoField = find.widgetWithText(TextField, '挂耳咖啡豆一包');
    expect(todoField, findsOneWidget);
    await tester.tap(todoField);
    await _snap(tester, captureKey, 'v5_audit_06_editor_wysiwyg_ruled.png');
    expect(find.textContaining('- [ ]'), findsNothing);
    expect(find.textContaining('- [x]'), findsNothing);
    expect(find.text('粗体'), findsOneWidget);
    expect(find.text('待办事项'), findsOneWidget);

    await tester.tap(find.byTooltip('完成'));
    await tester.pumpAndSettle();
    await tester.tap(find.byWidgetPredicate(
      (w) => w is Image && w.image.toString().contains('icon_detail_mode_rtf'),
    ));
    await tester.pumpAndSettle();
    expect(find.text('选择排版模式'), findsOneWidget);
    await tester.tap(find.text('富文本'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle(const Duration(milliseconds: 450));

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
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextField, '挂耳咖啡豆一包'));
    await _snap(tester, captureKey, 'v5_audit_07_editor_dark_ruled.png');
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
