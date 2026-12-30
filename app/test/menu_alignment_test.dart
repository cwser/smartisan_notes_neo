import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartisan_notes_neo/l10n/strings.dart';
import 'package:smartisan_notes_neo/theme/smartisan_theme.dart';
import 'package:smartisan_notes_neo/widgets/settings_controls.dart';
import 'package:smartisan_notes_neo/widgets/smartisan_dialogs.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('设置值与标题同轴，导航箭头和右侧状态保留固定间距，dark=$dark', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final p = SmartisanPalette.resolve(isDark: dark);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildSmartisanThemeData(p),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: SettingsNavRow(title: '同步服务', status: '坚果云', palette: p, onTap: () {}),
            ),
          ),
        ),
      );
      final label = find.text('坚果云');
      final style = tester.widget<Text>(label).style!;
      expect(style.fontSize, 13.5);
      expect(style.fontWeight, FontWeight.bold);
      expect(style.color, dark ? const Color(0xFF696969) : const Color(0xFF3965CC));
      expect(tester.getCenter(label).dy, closeTo(tester.getCenter(find.text('同步服务')).dy, .01));
      expect(tester.getRect(label).right, closeTo(390 - 12 - 40, .01));
    });

    testWidgets('分享和更多操作按可见按钮面板居中，含 3 倍图阴影，dark=$dark', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      const names = ['复制文字', '以文字形式分享', '以图片形式分享', '发送邮件', '导出文件', '时光机历史版本', '私密加密此便签', '取消置顶'];
      const english = [
        'Copy text',
        'Share as text',
        'Share as image',
        'Send email',
        'Export file',
        'Version history',
        'Encrypt note',
        'Unpin',
      ];
      final key = GlobalKey();
      final p = SmartisanPalette.resolve(isDark: dark);
      int? selected;
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            theme: buildSmartisanThemeData(p),
            localizationsDelegates: [if (dark) const NotesLanguage()],
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    selected = await showSmartisanMenuDialog<int>(
                      context: context,
                      isDark: dark,
                      title: '更多操作',
                      options: [
                        for (final (index, label) in names.indexed)
                          SmartisanMenuOption(label: label, value: index),
                      ],
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      final context = tester.element(find.text('Open'));
      await tester.runAsync(() async {
        await precacheImage(
          ExactAssetImage('assets/ios/${dark ? 'dark_' : ''}pop_btn_long.png', scale: 3),
          context,
        );
      });
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final boundary = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final rgba = await tester.runAsync(() async {
        final frame = await boundary.toImage(pixelRatio: 3);
        final data = await frame.toByteData(format: ui.ImageByteFormat.rawRgba);
        frame.dispose();
        return data!;
      });
      final labels = dark ? english : names;
      for (final label in labels) {
        final center = tester.getCenter(find.text(label));
        expect(center.dx, closeTo(195, .01));
        final middle = (center.dy * 3).round();
        // The column is inside the button face and clear of all labels.
        final face = [
          for (var y = middle - 93; y < middle + 93; y++)
            if (rgba!.getUint8(4 * (y * 1170 + 3 * 45)) > (dark ? 56 : 250)) y,
        ];
        expect(face.length, closeTo(144, 5), reason: label);
        expect((face.first + face.last + 1) / 2, closeTo(middle, 2), reason: label);
      }
      await tester.tap(find.text(labels.last));
      await tester.pumpAndSettle();
      expect(selected, 7);
    });
  }
}
