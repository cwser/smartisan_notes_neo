import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartisan_notes_neo/features/editor/markdown_text_controller.dart';
import 'package:smartisan_notes_neo/features/editor/rich_block_document.dart';
import 'package:smartisan_notes_neo/theme/smartisan_assets.dart';
import 'package:smartisan_notes_neo/theme/smartisan_theme.dart';
import 'package:smartisan_notes_neo/widgets/smartisan_app_bar.dart';
import 'package:smartisan_notes_neo/widgets/smartisan_icons.dart';

void main() {
  testWidgets('All Smartisan 9-patch cards, papers, buttons and skins render without assertions',
      (tester) async {
    for (final isDark in [false, true]) {
      final papers = isDark
          ? [PaperStyle.classic]
          : [PaperStyle.light, PaperStyle.classic, PaperStyle.warm, PaperStyle.vintage];
      for (final paper in papers) {
        final palette = SmartisanPalette.resolve(isDark: isDark, paperStyle: paper);
        await tester.pumpWidget(
          MaterialApp(
            theme: buildSmartisanThemeData(palette),
            home: Scaffold(
              body: SmartisanWoodBackground(
                isDark: isDark,
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      SmartisanTitleBar(
                        palette: palette,
                        title: '全部便签',
                        showDropdownArrow: true,
                        leading: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SmartisanTitleBarIconButton(
                              isDark: isDark,
                              assetKey: 'btn_settings',
                              onTap: () {},
                            ),
                            SmartisanUndoRedoButton(
                              isDark: isDark,
                              isRedo: false,
                              onTap: () {},
                            ),
                            SmartisanUndoRedoButton(
                              isDark: isDark,
                              isRedo: true,
                              onTap: () {},
                            ),
                          ],
                        ),
                        trailing: SmartisanTitleBarIconButton(
                          isDark: isDark,
                          assetKey: 'btn_create',
                          onTap: () {},
                        ),
                      ),
                      Container(
                        height: 36,
                        margin: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          image: SmartisanAssets.ninePatchDecoration(
                            'search_field',
                            isDark: isDark,
                          ),
                        ),
                      ),
                      Container(
                        height: 78,
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        decoration: BoxDecoration(
                          image: SmartisanAssets.ninePatchDecoration(
                            'list_item_bg',
                            isDark: isDark,
                          ),
                        ),
                        child: Center(
                          child: StarBounceButton(
                            starred: true,
                            isDark: isDark,
                            onTap: () {},
                          ),
                        ),
                      ),
                      Container(
                        height: 51,
                        decoration: BoxDecoration(
                          image: SmartisanAssets.ninePatchDecoration(
                            paper.headerAssetKey,
                            isDark: isDark,
                          ),
                        ),
                      ),
                      Container(
                        height: 80,
                        decoration: BoxDecoration(
                          image: SmartisanAssets.ninePatchDecoration(
                            paper.itemAssetKey,
                            isDark: isDark,
                          ),
                        ),
                      ),
                      Container(
                        height: 49,
                        decoration: BoxDecoration(
                          image: SmartisanAssets.ninePatchDecoration(
                            paper.footerAssetKey,
                            isDark: isDark,
                          ),
                        ),
                      ),
                      Container(
                        width: 100,
                        height: 22,
                        decoration: BoxDecoration(
                          image: SmartisanAssets.ninePatchDecoration(
                            'detail_folder_all',
                            isDark: isDark,
                          ),
                        ),
                      ),
                      Container(
                        width: 72,
                        height: 48,
                        decoration: BoxDecoration(
                          image: SmartisanAssets.ninePatchDecoration(
                            'small_btn_normal',
                            isDark: isDark,
                          ),
                        ),
                      ),
                      Container(
                        width: 280,
                        height: 48,
                        decoration: BoxDecoration(
                          image: SmartisanAssets.ninePatchDecoration(
                            'long_btn_gray',
                            isDark: isDark,
                          ),
                        ),
                      ),
                      Container(
                        width: 72,
                        height: 44,
                        decoration: BoxDecoration(
                          image: SmartisanAssets.ninePatchDecoration(
                            'folder_btn',
                            isDark: isDark,
                          ),
                        ),
                      ),
                      Container(
                        width: 248,
                        height: 56,
                        decoration: BoxDecoration(
                          image: SmartisanAssets.ninePatchDecoration(
                            'pin_input_bg',
                            isDark: false,
                          ),
                        ),
                      ),
                      Container(
                        width: 220,
                        height: 180,
                        decoration: BoxDecoration(
                          image: SmartisanAssets.ninePatchDecoration(
                            'popup_mode_bg',
                            isDark: false,
                          ),
                        ),
                      ),
                      Container(
                        width: 340,
                        height: 180,
                        decoration: BoxDecoration(
                          image: SmartisanAssets.ninePatchDecoration(
                            isDark ? 'weibo_bg_dark' : 'weibo_bg',
                            isDark: false,
                          ),
                        ),
                      ),
                      Container(
                        width: 300,
                        height: 60,
                        decoration: BoxDecoration(
                          image: SmartisanAssets.ninePatchDecoration(
                            'ai_round_btn_shadow',
                            isDark: isDark,
                          ),
                        ),
                      ),
                      for (final g in ['group_single', 'group_top', 'group_mid', 'group_bottom'])
                        Container(
                          height: 54,
                          decoration: BoxDecoration(
                            image: SmartisanAssets.ninePatchDecoration(g, isDark: isDark),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('全部便签'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    }
  });

  test('RichBlockDocument parses and roundtrips headings, checklists, quotes, center and bold', () {
    const sample =
        '# 周末清单\n[居中] **重要提示**\n- [x] 已买 **咖啡豆**\n- [ ] 准备手冲壶\n- 列表条目\n> 引用一段话\n---';
    final parsed = parseMarkdownToBlocks(sample);
    expect(parsed.length, 7);
    expect(parsed[0].kind, RichBlockKind.heading);
    expect(parsed[0].text, '周末清单');
    expect(parsed[1].centered, isTrue);
    expect(parsed[1].text, '重要提示');
    expect(parsed[1].boldSpans.length, 1);
    expect(parsed[2].kind, RichBlockKind.todo);
    expect(parsed[2].checked, isTrue);
    expect(parsed[2].text, '已买 咖啡豆');
    expect(parsed[3].kind, RichBlockKind.todo);
    expect(parsed[3].checked, isFalse);
    expect(parsed[4].kind, RichBlockKind.bullet);
    expect(parsed[5].kind, RichBlockKind.quote);
    expect(parsed[6].kind, RichBlockKind.divider);

    final palette = SmartisanPalette.resolve(isDark: false);
    final nodes = parsed
        .map(
          (p) => RichBlockNode(
            id: 't_${p.kind.name}',
            kind: p.kind,
            centered: p.centered,
            checked: p.checked,
            headingLevel: p.headingLevel,
            textCtrl: p.kind == RichBlockKind.divider
                ? null
                : RichTextBlockController(
                    text: p.text,
                    palette: palette,
                    fontScale: 1.0,
                    kind: p.kind,
                    checked: p.checked,
                    headingLevel: p.headingLevel,
                    boldSpans: p.boldSpans,
                  ),
          ),
        )
        .toList();

    expect(serializeBlocksToMarkdown(nodes), sample);
    expect(nodes.first.textCtrl!.ruledLineHeight, 42.0);
    nodes.first.textCtrl!.fontScale = 0.85;
    expect(nodes.first.textCtrl!.ruledLineHeight, 42.0);
    nodes.first.textCtrl!.fontScale = 1.25;
    expect(nodes.first.textCtrl!.ruledLineHeight, 52.5);
    for (final n in nodes) {
      n.dispose();
    }
  });

  testWidgets('SmartisanMarkdownController renders headings, checklists, tags and links',
      (tester) async {
    final palette = SmartisanPalette.resolve(isDark: false, paperStyle: PaperStyle.classic);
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
