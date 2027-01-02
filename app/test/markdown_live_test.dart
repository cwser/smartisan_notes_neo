import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartisan_notes_neo/features/editor/markdown_text_controller.dart';
import 'package:smartisan_notes_neo/features/editor/markdown_preview.dart';
import 'package:smartisan_notes_neo/theme/smartisan_theme.dart';

void main() {
  final palette = SmartisanPalette.resolve(isDark: false, paperStyle: PaperStyle.classic);
  testWidgets('长文光标移动与局部输入', (tester) async {
    await tester.pumpWidget(const SizedBox());
    final context = tester.element(find.byType(SizedBox));
    final initial = List.generate(
      1000,
      (n) => '# 标题$n **加粗** [链接](https://example.org)',
    ).join('\n');
    final ctrl = SmartisanMarkdownController(palette: palette, text: initial);
    addTearDown(ctrl.dispose);
    TextSpan span() => ctrl.buildTextSpan(context: context, withComposing: true);
    final first = span();
    final sw = Stopwatch()..start();
    TextSpan last = first;
    for (var i = 0; i < 30; ++i) {
      ctrl.selection = TextSelection.collapsed(offset: i);
      last = span();
    }
    sw.stop();
    debugPrint('Cursor 30 times: ${sw.elapsedMicroseconds} microseconds');
    expect(last, same(first));
    expect(last.toPlainText(), initial);
    sw.reset();
    sw.start();
    for (var i = 0; i < 20; ++i) {
      ctrl.text = '$initial$i';
      last = span();
    }
    sw.stop();
    debugPrint('Typing 20 times: ${sw.elapsedMicroseconds} microseconds');
    expect(last.toPlainText(), ctrl.text);
  });

  testWidgets('输入 Markdown 后立即显示样式且保留全部语法、表情和选择索引', (tester) async {
    final ctrl = SmartisanMarkdownController(palette: palette);
    addTearDown(ctrl.dispose);
    final field = find.byType(TextField);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TextField(controller: ctrl, maxLines: null)),
      ),
    );
    const source = '  ## 🌎 标题\n>引用\n__粗体__ _斜体_ ***强调*** snake_case_value\n\\*普通\\*';
    await tester.enterText(field, source);
    await tester.pump();
    final editable = tester.state<EditableTextState>(find.byType(EditableText));
    final span = editable.renderEditable.text! as TextSpan;
    final spans = span.children!.whereType<TextSpan>();
    TextStyle? style(String text) => spans.singleWhere((s) => s.text == text).style;
    expect(span.toPlainText(), source);
    expect(style('🌎 标题')?.fontSize, greaterThan(16));
    expect(style('引用')?.fontStyle, FontStyle.italic);
    expect(style('粗体')?.fontWeight, FontWeight.w700);
    expect(style('斜体')?.fontStyle, FontStyle.italic);
    expect(style('强调')?.fontWeight, FontWeight.w700);
    expect(style('强调')?.fontStyle, FontStyle.italic);
    expect(style('普通')?.fontStyle, isNot(FontStyle.italic));
    expect(spans.any((s) => s.text!.contains('snake_case_value')), isTrue);
    expect(ctrl.selection.extentOffset, source.length);
  });

  testWidgets('调整围栏、组字区间、主题和字号后复用的段落仍正确', (tester) async {
    await tester.pumpWidget(const SizedBox());
    final context = tester.element(find.byType(SizedBox));
    final ctrl = SmartisanMarkdownController(palette: palette, text: '**拼音**\n**拼音**');
    addTearDown(ctrl.dispose);
    List<TextSpan> spans() {
      final span = ctrl.buildTextSpan(context: context, withComposing: true);
      expect(span.toPlainText(), ctrl.text);
      return span.children!.whereType<TextSpan>().toList();
    }

    expect(spans().where((s) => s.text == '拼音'), hasLength(2));
    ctrl.value = ctrl.value.copyWith(composing: const TextRange(start: 9, end: 11));
    final parts = spans().where((s) => s.text == '拼音');
    expect(parts.first.style?.decoration, isNot(TextDecoration.underline));
    expect(parts.last.style?.decoration, TextDecoration.underline);
    expect(parts.last.style?.fontWeight, FontWeight.w700);
    ctrl.text = '~~~\n**拼音**\n~~~\n**拼音**';
    expect(spans().singleWhere((s) => s.text == '**拼音**').style?.fontFamily, 'monospace');
    expect(
      spans().singleWhere((s) => s.text == '拼音').style?.decoration,
      isNot(TextDecoration.underline),
    );
    ctrl.palette = SmartisanPalette.resolve(isDark: true, paperStyle: PaperStyle.classic);
    ctrl.fontScale = 1.5;
    final emphasis = spans().singleWhere((s) => s.text == '拼音');
    expect(emphasis.style?.fontSize, 24);
    expect(emphasis.style?.color, ctrl.palette.listTitle);
    ctrl.plain = true;
    expect(ctrl.buildTextSpan(context: context, withComposing: true).text, ctrl.text);
  });

  testWidgets('预览不发起远程图片请求或直接读取本机路径，GFM 居中/折叠块/Alerts 正确渲染且代码围栏保留原文', (tester) async {
    final hash = 'a' * 64;
    final lookups = <String>[];
    int editCalls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: NoteMarkdownPreview(
              source: '''<div align="center">

# 居中大标题

正文居中段落

</div>

> [!TIP]
> 这是一条 GFM 建议提示

<details>
<summary>点击展开详情</summary>

折叠隐藏正文
</details>

![外链](https://example.org/image.png)

![路径](file:///tmp/a)

![附件](attachment://$hash)

```
<p align="center">代码原文</p>
```''',
              palette: palette,
              scale: 1,
              onEdit: (_) => editCalls++,
              attachment: (key) {
                lookups.add(key);
                return null;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(lookups, isNotEmpty);
    expect(lookups.toSet(), {hash});
    expect(find.byType(Image), findsNothing);
    expect(find.text('居中大标题', findRichText: true), findsOneWidget);
    expect(find.text('正文居中段落', findRichText: true), findsOneWidget);
    expect(find.text('建议'), findsOneWidget);
    expect(find.text('这是一条 GFM 建议提示', findRichText: true), findsOneWidget);
    expect(find.text('点击展开详情'), findsOneWidget);
    expect(find.text('折叠隐藏正文', findRichText: true), findsNothing);
    // Tap summary to expand <details> without triggering edit mode!
    await tester.tap(find.text('点击展开详情'));
    await tester.pumpAndSettle();
    expect(editCalls, 0);
    expect(find.text('折叠隐藏正文', findRichText: true), findsOneWidget);
    expect(find.textContaining('<p align="center">代码原文</p>', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('预览连续输入只展示最新内容，关闭面板后停止更新', (tester) async {
    final ctrl = TextEditingController(text: '旧标题');
    addTearDown(ctrl.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LiveMarkdownPane(
            controller: ctrl,
            palette: palette,
            scale: 1,
            attachment: (_) => null,
          ),
        ),
      ),
    );
    ctrl.text = '## 中间内容';
    await tester.pump(const Duration(milliseconds: 30));
    ctrl.text = '## 新标题';
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.text('新标题', findRichText: true), findsOneWidget);
    expect(find.text('中间内容', findRichText: true), findsNothing);
    ctrl.text = '下一段';
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
  });
}
