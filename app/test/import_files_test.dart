import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:smartisan_notes_neo/features/ai_assistant/ai_files.dart';
import 'package:smartisan_notes_neo/features/transfer/import_files.dart';
import 'package:smartisan_notes_neo/features/transfer/transfer_data.dart';

Future<List<TransferNote>> read(String suffix, String text) =>
    parseNoteFile('行程.$suffix', utf8.encode(text));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('保留 Markdown 源码、UTF-8 BOM 和 UTF-16 字符', () async {
    const source = '  # 出行计划🍎\r\n**西湖**\n';
    for (final suffix in ['MD', 'markdown', 'mdown', 'mkd']) {
      final note = (await read(suffix, '\uFEFF$source')).single;
      expect(note.content, source);
      expect(note.mode, 'markdown');
    }
    for (final order in [Endian.little, Endian.big]) {
      final bytes = ByteData((source.length + 1) * 2)..setUint16(0, 0xfeff, order);
      for (var i = 0; i < source.length; i++) {
        bytes.setUint16((i + 1) * 2, source.codeUnitAt(i), order);
      }
      final note = (await parseNoteFile('行程.txt', bytes.buffer.asUint8List())).single;
      expect(note.content, source);
      expect(note.mode, 'plain');
    }
  });

  test('CSV 处理多行、引号、逗号和中英文表头，TSV 支持标题与正文', () async {
    final rows = await read(
      'csv',
      '标题,正文,文件夹,模式,星标,置顶\r\n'
          '预算,"# 预算\r\n餐饮, ""两人""",出行,Markdown,是,1\r\n第二篇,余下正文,,,,',
    );
    expect(rows.first.content, '# 预算\r\n餐饮, "两人"');
    expect(rows.first.folder, '出行');
    expect(rows.first.mode, 'markdown');
    expect(rows.first.starred && rows.first.pinned, isTrue);
    expect(rows.last.content, '第二篇\n\n余下正文');
    expect((await read('tsv', "title\tbody\n笔记\t'保留原文")).single.content, "笔记\n\n'保留原文");
    const head = 'title,content,folder,mode,starred,pinned\r\n';
    final decoded = (await read('csv', "$head'=1,'=1,''分类,richText,true,false")).single;
    expect(decoded.content, '=1');
    expect(decoded.folder, "'分类");
    expect(decoded.mode, 'rich');
  });

  test('通用表格变成可渲染的 Markdown 表格，补足空白列', () async {
    final note = (await read('tsv', '项目\t数量\n茶|咖啡\t2\n合计')).single;
    expect(note.content, '| 项目 | 数量 |\n| --- | --- |\n| 茶\\|咖啡 | 2 |\n| 合计 |  |');
    expect(note.mode, 'markdown');
  });

  test('JSON 识别长标题、简体中文表头、Keep、Simplenote 和 JSONL', () async {
    final title = '行' * 80;
    final json = jsonEncode({
      'notes': [
        {'title': title, 'content': '# $title程\n最新'},
        {'标题': '第二篇', '正文': '内容', '文件夹': '生活', '置顶': true},
      ],
    });
    final notes = await read('JSON', json);
    expect(notes.first.content, '# $title程\n最新');
    expect(notes.last.content, '第二篇\n\n内容');
    expect(notes.last.folder, '生活');
    expect(notes.last.pinned, isTrue);
    final keep = await read(
      'json',
      '[{"title":"代办","isPinned":true,"labels":[{"name":"个人"}],'
          '"listContent":[{"text":"整理","isChecked":true},{"text":"出发"}]},'
          '{"textContent":"新便签"},{"textContent":"已删除","isTrashed":true}]',
    );
    expect(keep, hasLength(2));
    expect(keep.first.content, '代办\n\n- [x] 整理\n- [ ] 出发');
    expect(keep.first.pinned, isTrue);
    expect(keep.first.folder, '个人');
    expect(keep.last.content, '新便签');
    final simple = (await read(
      'json',
      '{"active":[{"content":"正文","systemTags":["pinned","markdown"]}],'
          '"trashed":[{"content":"已删除"}]}',
    )).single;
    expect(simple.pinned, isTrue);
    expect(simple.mode, 'markdown');
    expect(await read('jsonl', '{"content":"甲"}\n{"content":"乙"}\n'), hasLength(2));
  });

  test('读取网页的正文、表格和相对图片，不跟随远程资源，不纳入脚本或隐藏内容', () async {
    final note = (await read(
      'HTM',
      '<h2>周末</h2><p>去<b>西湖</b></p><script>脚本</script>'
          '<aside hidden>隐藏</aside><img src="附件/a.jpg" alt="风景">'
          '<img src="https://example.org/view"><a href="javascript:bad()">详情</a>'
          '<table><tr><th>日期</th></tr><tr><td>周日</td></tr></table>',
    )).single;
    expect(note.content, contains('## 周末'));
    expect(note.content, contains('去**西湖**'));
    expect(note.content, contains('![风景](附件/a.jpg)'));
    expect(note.content, contains('| 周日 |'));
    expect(note.content, isNot(matches(RegExp('脚本|隐藏|example.org|javascript'))));
    final own = (await read(
      'html',
      '<article data-mode="plain" data-starred="true">'
          '可见正文<pre data-note-source hidden><span></span>\n&amp;原文\n</pre></article>',
    )).single;
    expect(own.content, '\n&原文\n');
    expect(own.starred, isTrue);
    expect(own.mode, 'plain');
  });

  test('拒绝未知格式、空文件、不可解析的文本和超限文件', () async {
    for (final (name, source) in [
      ('exe', 'binary'),
      ('md', ''),
      ('csv', '正文\n"不闭合'),
      ('txt', '\u0000'),
      ('json', '{}'),
      ('json', '[{"content":123}]'),
      ('docx', 'not a document'),
    ]) {
      await expectLater(read(name, source), throwsFormatException);
    }
    await expectLater(read('txt', '中' * 700000), throwsA(TransferException.tooLarge));
    await expectLater(
      read('json', jsonEncode(List.filled(2001, '正文'))),
      throwsA(TransferException.tooLarge),
    );
    await expectLater(
      parseNoteFile('文件.txt', Uint8List(aiFileMaxBytes + 1)),
      throwsA(TransferException.tooLarge),
    );
  });
  for (final format in [
    AiExportFormat.docx,
    AiExportFormat.xlsx,
    AiExportFormat.pptx,
    AiExportFormat.pdf,
  ]) {
    test('从真实 ${format.label} 文档提取内容', () async {
      final bytes = await exportAiDocument('# 旅行计划\n\n周末去看海', format);
      final note = (await parseNoteFile('文件.${format.extension}', bytes)).single;
      expect(note.content.replaceAll(RegExp(r'\s+'), ''), contains('周末去看海'));
      expect(note.mode, 'plain');
    });
  }
}
