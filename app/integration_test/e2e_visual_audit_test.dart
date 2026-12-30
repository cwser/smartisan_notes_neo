import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:smartisan_notes_neo/main.dart';

late final String _outDir;

Future<void> _snap(WidgetTester tester, GlobalKey key, String name, {bool settle = true}) async {
  if (settle) {
    await tester.pumpAndSettle(const Duration(milliseconds: 450));
  } else {
    await tester.pump(const Duration(milliseconds: 120));
  }
  final boundary = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
  final img = await boundary.toImage(pixelRatio: 2.0);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  if (data != null) {
    await File('$_outDir/$name').writeAsBytes(data.buffer.asUint8List());
  }
}

Future<void> _enterPin(WidgetTester tester, String digits) async {
  for (final ch in digits.split('')) {
    await tester.tap(find.byKey(ValueKey('pin_key_$ch')));
    await tester.pump(const Duration(milliseconds: 120));
  }
  await tester.pumpAndSettle(const Duration(milliseconds: 450));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Mobile notes, folders, editor, settings and sharing on a fresh local database', (
    tester,
  ) async {
    tester.binding.platformDispatcher.localesTestValue = const [Locale('zh')];
    addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);
    _outDir = (await Directory.systemTemp.createTemp('neo-audit-')).path;
    debugPrint('QA output: $_outDir');
    final captureKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: captureKey,
        child: SmartisanNotesNeoApp(dataDirectory: '$_outDir/data'),
      ),
    );
    for (var i = 0; i < 150 && find.text('全部便签').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();

    expect(find.text('全部便签'), findsOneWidget);
    expect(find.text('欢迎使用锤子便签'), findsOneWidget);
    await _snap(tester, captureKey, 'v7_audit_01_home.png');

    final firstCard = find.text('欢迎使用锤子便签');
    await tester.timedDrag(firstCard, const Offset(130, 0), const Duration(milliseconds: 220));
    await _snap(tester, captureKey, 'v7_audit_02_swipe_delete_open.png');

    await tester.tap(firstCard);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    final cardCenter = tester.getCenter(find.text('周末购物与阅读清单'));
    final dragGesture = await tester.startGesture(cardCenter);
    await tester.pump(const Duration(milliseconds: 550));
    await dragGesture.moveBy(const Offset(0, 63));
    await tester.pump();
    expect(find.byKey(const ValueKey('floating_drag_card')), findsOneWidget);
    for (var k = 0; k < 6; k++) {
      await tester.pump(const Duration(milliseconds: 45));
    }
    await _snap(tester, captureKey, 'v7_audit_03_longpress_drag_active.png', settle: false);
    await dragGesture.up();
    await tester.pumpAndSettle(const Duration(milliseconds: 500));

    expect(
      tester.getCenter(find.text('周末购物与阅读清单')).dy,
      greaterThan(tester.getCenter(find.text('排版与快捷手势说明')).dy),
    );
    await tester.tap(find.text('全部便签'));
    await _snap(tester, captureKey, 'folders.png');
    await tester.tap(find.byTooltip('编辑'));
    await _snap(tester, captureKey, 'folder_edit.png');
    await tester.tapAt(const Offset(20, 500));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('新建便签'));
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('editor_more_actions_btn')), findsOneWidget);
    await _snap(tester, captureKey, 'v7_audit_04_editor_blank_rtf_bar.png');

    await tester.tap(find.byTooltip('插入图片'));
    await tester.pumpAndSettle(const Duration(milliseconds: 350));
    expect(find.text('请选择操作'), findsOneWidget);
    expect(find.text('从相册选取'), findsOneWidget);
    expect(find.text('拍摄照片'), findsOneWidget);
    await _snap(tester, captureKey, 'v7_audit_05_editor_image_menu.png');
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle(const Duration(milliseconds: 350));

    final firstField = find.byType(TextField).first;
    await tester.enterText(firstField, '实机保存验证标题\n第一行待办验证');
    await tester.pumpAndSettle(const Duration(milliseconds: 250));
    expect(find.textContaining('第一行待办验证'), findsOneWidget);

    await tester.tap(find.byTooltip('完成'));
    await tester.pumpAndSettle(const Duration(milliseconds: 350));

    await tester.tap(find.byKey(const ValueKey('editor_more_actions_btn')));
    await tester.pumpAndSettle(const Duration(milliseconds: 350));
    expect(find.text('更多操作'), findsOneWidget);
    expect(find.text('时光机历史版本'), findsOneWidget);
    expect(find.text('私密加密此便签'), findsOneWidget);
    expect(find.text('置顶此便签'), findsOneWidget);
    await _snap(tester, captureKey, 'v7_audit_06_editor_more_actions.png');
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle(const Duration(milliseconds: 350));

    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is Image && w.image.toString().contains('icon_detail_mode_rtf'),
      ),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('无'), findsOneWidget);
    expect(find.text('富文本模式'), findsOneWidget);
    expect(find.text('Markdown 模式'), findsOneWidget);
    await _snap(tester, captureKey, 'v7_audit_07_format_popover.png');
    await tester.tap(find.text('富文本模式'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    await tester.tap(find.byTooltip('AI 写作助手'));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    await tester.tap(find.text('润色'));
    await tester.pumpAndSettle(const Duration(milliseconds: 450));
    await _snap(tester, captureKey, 'v7_audit_08_inline_ai.png');
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle(const Duration(milliseconds: 350));

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
    expect(find.text('实机保存验证标题'), findsOneWidget);

    await tester.timedDrag(
      find.text('实机保存验证标题'),
      const Offset(130, 0),
      const Duration(milliseconds: 220),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    final deleteFinder = find.byWidgetPredicate(
      (w) => w is GestureDetector && w.key.toString().contains('slide_delete_btn_'),
    );
    expect(deleteFinder, findsOneWidget);
    await tester.tap(deleteFinder.first);
    await tester.pumpAndSettle();
    expect(find.text('确认删除'), findsNothing);
    await tester.pump(const Duration(milliseconds: 550));
    await tester.pumpAndSettle(const Duration(milliseconds: 450));
    expect(find.text('实机保存验证标题'), findsNothing);

    await tester.tap(find.text('全部便签'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('回收站  ').first);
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
    await tester.tap(find.textContaining('全部便签  ').first);
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle(const Duration(milliseconds: 450));
    await _snap(tester, captureKey, 'v7_audit_09_settings.png');

    await tester.tap(find.text('便签分享时的页脚显示'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义页脚'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '山海之间 · 我的周末手记');
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await _snap(tester, captureKey, 'footer-settings.png');
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('应用加密'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('app_lock_switch')));
    await tester.pumpAndSettle(const Duration(milliseconds: 450));
    await _snap(tester, captureKey, 'v7_audit_10_pin_pad.png');
    await _enterPin(tester, '1234');
    await _enterPin(tester, '1234');
    await tester.tap(find.byKey(const ValueKey('app_lock_switch')));
    await tester.pumpAndSettle(const Duration(milliseconds: 450));
    await _enterPin(tester, '1234');
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('周末购物与阅读清单'));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
    await tester.tap(find.byTooltip('分享'));
    await tester.pumpAndSettle();
    await _snap(tester, captureKey, 'share_menu.png');
    await tester.tap(find.text('以图片形式分享'));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
    expect(find.text('山海之间 · 我的周末手记'), findsOneWidget);
    await _snap(tester, captureKey, 'v7_audit_12_share_studio.png');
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

    await _snap(tester, captureKey, 'dark_list.png');
    await tester.tap(find.text('周末购物与阅读清单'));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
    await tester.tap(find.widgetWithText(TextField, '挂耳咖啡豆一包'));
    await _snap(tester, captureKey, 'v7_audit_11_dark_editor.png');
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

    for (final order in ['updated_desc', 'updated_asc', 'created_desc', 'created_asc', 'manual']) {
      await tester.tap(find.byTooltip('切换排序'));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('sort_$order')), findsOneWidget);
      await _snap(tester, captureKey, 'sort-$order.png');
    }
    await tester.tap(find.text('全部便签'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('新建文件夹'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '旅行灵感');
    await _snap(tester, captureKey, 'folder-new.png');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    if (find.text('全部便签').evaluate().isNotEmpty) {
      await tester.tap(find.text('全部便签'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('旅行灵感').first);
    }
    await _snap(tester, captureKey, 'folder-empty.png');
    expect(find.text('没有任何便签'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
