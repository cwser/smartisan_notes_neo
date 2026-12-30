import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartisan_notes_neo/features/transfer/transfer_data.dart';
import 'package:smartisan_notes_neo/features/transfer/transfer_archive.dart';

void main() {
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAusB9Wl2XmwAAAAASUVORK5CYII=',
  );
  final hash = sha256.convert(png).toString();
  final note = TransferNote(
    content: '# 海边\n\n**日落** & 海\n![相机](attachment://$hash)\n',
    folder: '周末',
    mode: 'markdown',
    starred: true,
    pinned: true,
    images: {hash: png},
  );
  Uint8List pack(Map<String, List<int>> files) {
    final archive = Archive();
    files.forEach((name, data) => archive.add(ArchiveFile.bytes(name, data)));
    return ZipEncoder().encodeBytes(archive);
  }

  for (final format in [TransferFormat.backup, TransferFormat.markdown, TransferFormat.html]) {
    test('$format 保持顺序、同标题、目录、图片和正文，复用同一张图片', () {
      final other = TransferNote(content: '${note.content}另一天', images: note.images);
      final bytes = createNoteArchive([note, other], format);
      final files = openNoteArchive(bytes);
      expect(files.keys.where((n) => n.startsWith('assets/')), hasLength(1));
      final notes = parseNoteArchive(bytes);
      expect(notes, hasLength(2));
      expect(notes.first.content, note.content);
      expect(notes.last.content, other.content);
      expect(notes.first.folder, '周末');
      expect(notes.first.mode, note.mode);
      expect(notes.first.images[hash], png);
      expect(notes.first.images[hash], same(notes.last.images[hash]));
      if (format != TransferFormat.markdown) {
        expect(notes.first.starred, isTrue);
        expect(notes.first.pinned, isTrue);
      }
      if (format == TransferFormat.html) {
        expect(
          utf8.decode(files.values.firstWhere((f) => f.name.endsWith('.html')).readBytes()!),
          contains('src="../assets/$hash.png"'),
        );
      }
    });
  }
  test('普通压缩包可从父级目录读取中文与空格文件名，不读取本地或远程网址', () {
    final files = pack({
      '周末/海边.markdown': utf8.encode(
        '![第一张](../图/夕阳%20海.png)\n![远程](https://example.org/a.png)\n![本机](file:///a.png)',
      ),
      '周末/海边.htm': utf8.encode('<h1>海边</h1><img src="../图/夕阳 海.png" alt="海">'),
      '图/夕阳 海.png': png,
      '旅行/中文.TXT': utf8.encode('旅途'),
    });
    final result = parseNoteArchive(files);
    expect(result, hasLength(3));
    expect(result.first.images[hash], png);
    expect(result.first.content, contains('![第一张](attachment://$hash)'));
    expect(result.first.content, contains('https://example.org'));
    expect(result.first.content, contains('file:///a.png'));
    expect(result[1].content, contains('attachment://$hash'));
    expect(result.last.mode, 'plain');
    expect(result.last.folder, '旅行');
  });
  test('TXT 不携带附件，路径中不能有目录跳转', () {
    final files = createNoteArchive([
      const TransferNote(content: '../../想法', folder: '../folder'),
    ], TransferFormat.text);
    expect(openNoteArchive(files).keys.single.split('/'), isNot(contains('..')));
    expect(parseNoteArchive(files).single.content, '../../想法');
  });
  test('不允许危险路径、文件别名、超长正文、损坏 ZIP', () {
    for (final path in ['../notes.md', '/etc/notes.md', 'C:/notes.md', 'a/../../notes.md']) {
      expect(() => parseNoteArchive(pack({path: png})), throwsFormatException);
    }
    expect(() => parseNoteArchive(pack({'a.md': png, './a.md': png})), throwsFormatException);
    expect(
      () => parseNoteArchive(pack({'a.md': Uint8List(2 * 1024 * 1024 + 1)})),
      throwsA(TransferException.tooLarge),
    );
    expect(() => parseNoteArchive(png), throwsFormatException);
  });
  test('备份无法忽略丢失的图片、图片内容不一致或损坏的正文', () {
    final original = openNoteArchive(createNoteArchive([note], TransferFormat.backup));
    final map = {for (final e in original.entries) e.key: e.value.readBytes()!};
    final file = map.keys.firstWhere((e) => e.startsWith('assets/'));
    final body = map.keys.firstWhere((e) => e.startsWith('notes/'));
    expect(
      () => parseNoteArchive(pack({...map, body: utf8.encode('不同内容')})),
      throwsFormatException,
    );
    expect(
      () => parseNoteArchive(pack({...map, file: utf8.encode('不同图片')})),
      throwsA(TransferException.missingImage),
    );
    expect(
      () => parseNoteArchive(pack(map..remove(file))),
      throwsA(TransferException.missingImage),
    );
  });
  test('网页不执行原始标记和链接，重新导入仍保留原文', () {
    const doc = TransferNote(
      content:
          '<script>alert(1)</script>\n\n[链接](javascript:alert)\n\n![图](https://example.org/b.png)',
    );
    final output = createNoteArchive([doc], TransferFormat.html);
    final html = utf8.decode(openNoteArchive(output).values.single.readBytes()!);
    expect(html, isNot(contains('<script>')));
    expect(html, isNot(contains('href="javascript:')));
    expect(html, isNot(contains('src="https://')));
    expect(parseNoteArchive(output).single.content, doc.content);
  });

  test('混合 ZIP 里可导入 JSON、JSONL、CSV、TSV，跳过配置与重复的 Keep 网页', () {
    final result = parseNoteArchive(
      pack({
        'Keep/海边.html': utf8.encode('<p>重复的网页</p>'),
        'Keep/海边.json': utf8.encode('{"title":"海边","textContent":"日落","isPinned":true}'),
        'Keep/已删.html': utf8.encode('<p>不应该出现</p>'),
        'Keep/已删.json': utf8.encode('{"textContent":"已删除","isTrashed":true}'),
        'config.json': utf8.encode('{"name":"用户首选项","font":16}'),
        'a.csv': utf8.encode('title,content\n明天,出门'),
        'b.tsv': utf8.encode('title\tcontent\n后天\t回家'),
        'c.jsonl': utf8.encode('{"content":"开会"}\n{"content":"读书"}'),
      }),
    );
    expect(result.map((e) => e.title), ['海边', '明天', '后天', '开会', '读书']);
    expect(result.first.pinned, isTrue);
    expect(result.first.folder, 'Keep');
  });

  test('Keep Takeout 图片、待办、标签与置顶，跳过网页副本和已删记录', () {
    final files = pack({
      'Takeout/Keep/游记.html': utf8.encode('<p>本条重复</p>'),
      'Takeout/Keep/游记.json': utf8.encode(
        jsonEncode({
          'title': '游记',
          'isPinned': true,
          'listContent': [
            {'text': '登山', 'isChecked': true},
          ],
          'attachments': [
            {'filePath': '海边 (1).png', 'mimetype': 'image/png'},
          ],
          'labels': [
            {'name': '旅行'},
          ],
        }),
      ),
      'Takeout/Keep/海边 (1).png': png,
      'Takeout/Keep/照片.json': utf8.encode(
        '{"title":"照片","attachments":[{"filePath":"海边 (1).png"}]}',
      ),
      'Takeout/Keep/垃圾.json': utf8.encode(
        '{"title":"已删除","isTrashed":true,"attachments":[{"filePath":"海边 (1).png"}]}',
      ),
    });
    final copy = parseNoteArchive(files);
    expect(copy.length, 2);
    expect(copy.first.folder, '旅行');
    expect(copy.first.content, contains('- [x] 登山'));
    expect(copy.first.images[hash], png);
    expect(copy.last.title, '照片');
    expect(copy.last.content, contains('attachment://$hash'));
    expect(copy.first.pinned, isTrue);
  });
  test('Obsidian 唯一短文件名和库根路径图片，重名文件不猜测，保留双链', () {
    final copy = parseNoteArchive(
      pack({
        '资料库/记录/游记.md': utf8.encode(
          '# 去看海\n![[海.jpg|320x200]]\n![[图/路线.png|路线图]]\n![[重复.png]]\n[[西湖]]\n![[../行程]]',
        ),
        '资料库/图/海.jpg': png,
        '资料库/图/路线.png': png,
        '资料库/图/重复.png': png,
        '资料库/其他/重复.png': png,
        '资料库/.obsidian/设置.json': utf8.encode('{"content":"隐藏"}'),
      }),
    ).single;
    expect(copy.images[hash], png);
    expect(copy.content, contains('![](attachment://$hash)'));
    expect(copy.content, contains('![路线图](attachment://$hash)'));
    expect(copy.content, contains('![[重复.png]]\n[[西湖]]\n![[../行程]]'));
  });
  test('Joplin Markdown 含元信息、资源 ID 和常规相对链接，Notion 目录去除页面 ID', () {
    const id = 'abcdef0123456789abcdef0123456789';
    final notes = parseNoteArchive(
      pack({
        'Joplin/旅行/行程.md': utf8.encode(
          '---\ntitle: "一次旅行"\ncreated: 2025-01-01 00:05:25Z\nupdated: 2026-01-01 00:05:25Z\n---\n\n日记\n![](:/$id)\n![图](../_resources/$id.png)',
        ),
        'Joplin/_resources/$id.png': png,
        'Notion/周末 $id/旅行 $id.md': utf8.encode('# 旅行\n![图](旅行%20$id/海%20(1).png)'),
        'Notion/周末 $id/旅行 $id/海 (1).png': png,
      }),
    );
    expect(notes.first.title, '一次旅行');
    expect(notes.first.content, contains('日记\n![](attachment://$hash)\n![图](attachment://$hash)'));
    expect(notes.first.images[hash], png);
    expect(notes.last.title, '旅行');
    expect(notes.last.folder, '周末');
    expect(notes.last.images[hash], png);
  });
}
