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
}
