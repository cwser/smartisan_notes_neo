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
  await tester.pumpAndSettle(const Duration(milliseconds: 350));
  final boundary = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
  final img = await boundary.toImage(pixelRatio: 2.0);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  if (data != null) {
    await File('$_outDir/$name').writeAsBytes(data.buffer.asUint8List());
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Full E2E visual and behavioral audit', (tester) async {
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
    await _snap(tester, captureKey, 'v2_audit_1_home_light.png');

    await tester.tap(find.text('全部便签'));
    await _snap(tester, captureKey, 'v2_audit_2_folder_popover.png');
    await tester.tap(find.textContaining('星标便签'));
    await tester.pumpAndSettle();
    expect(find.text('星标便签'), findsOneWidget);
    await tester.tap(find.text('星标便签'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('全部便签'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('新建便签'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('无标题便签'), findsNothing);

    await tester.enterText(find.byType(TextField).first, 'czbq');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(find.text('欢迎使用锤子便签'), findsWidgets);
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();

    await tester.tap(find.text('欢迎使用锤子便签'));
    await _snap(tester, captureKey, 'v2_audit_3_editor_view.png');

    await tester.tap(find.byType(TextField).first);
    await _snap(tester, captureKey, 'v2_audit_4_editor_edit.png');

    await tester.tap(find.byTooltip('完成'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('以图片形式分享'));
    await _snap(tester, captureKey, 'v2_audit_5_share.png');
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('设置'));
    await _snap(tester, captureKey, 'v2_audit_6_settings.png');

    await tester.tap(find.text('外观与背景色'));
    await _snap(tester, captureKey, 'v2_audit_7_appearance.png');

    await tester.tap(find.text('深色').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('返回'));
    await _snap(tester, captureKey, 'v2_audit_8_home_dark.png');

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观与背景色'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('浅色').first);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}
