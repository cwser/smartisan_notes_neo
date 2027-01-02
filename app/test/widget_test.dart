import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartisan_notes_neo/features/editor/markdown_text_controller.dart';
import 'package:smartisan_notes_neo/features/editor/rich_block_document.dart';
import 'package:smartisan_notes_neo/theme/smartisan_assets.dart';
import 'package:smartisan_notes_neo/theme/smartisan_theme.dart';
import 'package:smartisan_notes_neo/widgets/smartisan_app_bar.dart';
import 'package:smartisan_notes_neo/widgets/smartisan_icons.dart';

void main() {
  test('iOS list assets and editor metrics, plus local lock and refresh resources', () {
    expect(SmartisanMetrics.pullSyncHeaderHeight, 60);
    expect(SmartisanAssets.trashAnimFrames.length, 14);
    for (var d = 0; d <= 9; d++) {
      expect(SmartisanAssets.path('pin_key_$d', isDark: false), contains('pin_key_$d.png'));
      expect(
        SmartisanAssets.path('pin_key_${d}_press', isDark: false),
        contains('pin_key_${d}_press.png'),
      );
    }
    expect(SmartisanAssets.path('pin_key_blank', isDark: false), contains('pin_key_blank.png'));
    expect(SmartisanAssets.path('pin_key_del', isDark: false), contains('pin_key_del.png'));
    expect(SmartisanAssets.path('folder_checked', isDark: false), contains('folder_multiple_select.png'));
    expect(
      SmartisanAssets.path('folder_unchecked', isDark: false),
      contains('folder_multiple_unselect.png'),
    );
    expect(SmartisanAssets.path('img_btn_edit', isDark: false), contains('img_btn_edit.png'));
    expect(SmartisanAssets.path('dslv_item_shadow', isDark: false), contains('dslv_item_shadow.png'));
    expect(
      SmartisanAssets.path('detail_img_indicator', isDark: false),
      contains('detail_img_indicator.png'),
    );
    expect(
      SmartisanAssets.path('detail_img_indicator', isDark: true),
      contains('detail_img_indicator.png'),
    );

    expect(EditorFormatMode.plain.displayName, '无');
    expect(EditorFormatMode.richText.displayName, '富文本模式');
    expect(EditorFormatMode.markdown.displayName, 'Markdown 模式');
    expect(PaperStyle.light.displayName, '浅');
    expect(PaperStyle.classic.displayName, '默认');
    expect(PaperStyle.warm.displayName, '深');
    expect(PaperStyle.vintage.displayName, '最深');
    expect(SmartisanMetrics.titleBarHeight, 44.0);
    expect(SmartisanMetrics.detailHeaderHeight, 39.0);
    expect(SmartisanMetrics.quickInputBarHeight, 40.0);
    expect(SmartisanMetrics.rtfInputBarHeight, 49.0);
    expect(SmartisanMotion.bottomSheet, const Duration(milliseconds: 300));
  });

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
                        height: SmartisanMetrics.detailHeaderHeight,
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
                        width: 280,
                        height: 80,
                        decoration: BoxDecoration(
                          image: SmartisanAssets.ninePatchDecoration(
                            'dslv_item_shadow',
                            isDark: isDark,
                          ),
                        ),
                      ),
                      Container(
                        width: 300,
                        height: 134,
                        decoration: BoxDecoration(
                          image: SmartisanAssets.ninePatchDecoration(
                            'footer_item_bg_top',
                            isDark: false,
                          ),
                        ),
                      ),
                      Container(
                        width: 300,
                        height: 124,
                        decoration: BoxDecoration(
                          image: SmartisanAssets.ninePatchDecoration(
                            'footer_item_bg_bottom',
                            isDark: false,
                          ),
                        ),
                      ),
                      Container(
                        width: 260,
                        height: 98,
                        decoration: BoxDecoration(
                          image: SmartisanAssets.ninePatchDecoration(
                            'footer_smartisan',
                            isDark: false,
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
                        width: 218,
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

  test('RichBlockDocument parses and roundtrips GFM headings, checklists, quotes, center and bold', () {
    const sample =
        '<h1 align="center">周末清单</h1>\n<p align="center">**重要提示**</p>\n- [x] 已买 **咖啡豆**\n- [ ] 准备手冲壶\n- 列表条目\n> 引用一段话\n---';
    final parsed = parseMarkdownToBlocks(sample);
    expect(parsed.length, 7);
    expect(parsed[0].kind, RichBlockKind.heading);
    expect(parsed[0].centered, isTrue);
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
    expect(nodes.first.textCtrl!.ruledLineHeight, 38.0);
    nodes.first.textCtrl!.fontScale = 0.85;
    expect(nodes.first.textCtrl!.ruledLineHeight, 38.0);
    nodes.first.textCtrl!.fontScale = 1.18;
    expect(nodes.first.textCtrl!.ruledLineHeight, 46.0);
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
