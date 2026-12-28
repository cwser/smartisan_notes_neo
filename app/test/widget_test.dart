import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartisan_notes_neo/features/editor/markdown_text_controller.dart';
import 'package:smartisan_notes_neo/theme/smartisan_theme.dart';
import 'package:smartisan_notes_neo/widgets/smartisan_app_bar.dart';
import 'package:smartisan_notes_neo/widgets/smartisan_icons.dart';

void main() {
  testWidgets('Smartisan title bar and theme render cleanly across light and dark skins', (tester) async {
    for (final style in PaperStyle.values) {
      final palette = SmartisanPalette.forPaper(style);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildSmartisanThemeData(palette),
          home: Scaffold(
            body: Column(
              children: [
                SmartisanTitleBar(
                  palette: palette,
                  title: '全部便签',
                  showDropdownArrow: true,
                ),
                PaperclipPinBadge(isDark: palette.isDark),
                StarBounceButton(
                  starred: true,
                  palette: palette,
                  onTap: () {},
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('全部便签'), findsOneWidget);
    }
  });

  testWidgets('SmartisanMarkdownController renders headings, checklists, tags and links', (tester) async {
    final palette = SmartisanPalette.forPaper(PaperStyle.classic);
    final ctrl = SmartisanMarkdownController(
      text: '# 标题\n- [x] 已完成\n- [ ] 未完成\n参考 [[双链]] **加粗** #标签',
      palette: palette,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TextField(controller: ctrl, maxLines: null),
        ),
      ),
    );
    expect(find.byType(TextField), findsOneWidget);
    ctrl.dispose();
  });
}
