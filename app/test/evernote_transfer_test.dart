import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartisan_notes_neo/features/transfer/import_files.dart';
import 'package:smartisan_notes_neo/features/transfer/transfer_batch.dart';
import 'package:smartisan_notes_neo/features/transfer/transfer_data.dart';
import 'package:xml/xml.dart';

void main() {
  final bytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAusB9Wl2XmwAAAAASUVORK5CYII=',
  );
  final hash = sha256.convert(bytes).toString();
  final resourceId = md5.convert(bytes).toString();
  final sample =
      '''
  <note>
    <title>野餐 &amp; 旅行</title>
    <content><![CDATA[<?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE en-note SYSTEM "http://xml.evernote.com/pub/enml2.dtd">
    <en-note><div>带上<b>相机</b>。</div><div><en-todo checked="true"/>买水果</div><div><en-todo/>备水</div>
    <div><en-media type="image/png" hash="$resourceId" alt="海 &amp; 夕阳"/></div></en-note>]]></content>
    <created>20260101T030405Z</created>
    <tag>假期</tag><tag>旅行</tag>
    <resource><data encoding="base64">
      ${base64Encode(bytes)}
    </data><mime>image/png</mime><resource-attributes><file-name>a.png</file-name></resource-attributes></resource>
  </note>
  ''';
  Uint8List enex(String records) => utf8.encode('''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE en-export SYSTEM "http://xml.evernote.com/pub/evernote-export4.dtd">
<en-export application="Evernote" version="10" export-date="20260101T030405Z">
$records</en-export>''');
  test('印象笔记 ENEX 读取图片、标题、待办和标签，忽略 DTD 网址', () async {
    expect(transferExtensions, contains('enex'));
    final note = (await parseNoteFile('笔记.ENEX', enex(sample))).single;
    expect(note.title, '野餐 & 旅行');
    expect(note.folder, '假期');
    expect(note.content, contains('带上**相机**。'));
    expect(note.content, contains('- [x] 买水果\n- [ ] 备水'));
    expect(note.content, contains('![海 & 夕阳](attachment://$hash)'));
    expect(note.images[hash], bytes);
  });
  test('导出的 ENML 可解析为 XML，图片去重，多篇便签含特殊符号可再导入', () {
    final notes = [
      TransferNote(
        content:
            '# 轻旅行 & 购物\n\n- [x] 买水果\n- [ ] 备水\n![海 & 夕阳](attachment://$hash)\n![](attachment://$hash)',
        images: {hash: bytes},
        folder: '计划 & 目标',
      ),
      const TransferNote(content: '<script>不执行</script>\n]]>与 & 原样保留'),
    ];
    final data = encodeTransferBatch(notes, {TransferFormat.enex});
    final root = XmlDocument.parse(utf8.decode(data)).rootElement;
    expect(root.name.local, 'en-export');
    expect(root.findElements('note'), hasLength(2));
    final first = root.findElements('note').first;
    final enml = XmlDocument.parse(first.getElement('content')!.innerText).rootElement;
    expect(enml.findAllElements('en-todo').map((e) => e.getAttribute('checked')), [
      'true',
      'false',
    ]);
    expect(enml.findAllElements('en-media').map((e) => e.getAttribute('hash')), [
      resourceId,
      resourceId,
    ]);
    expect(first.findElements('resource'), hasLength(1));
    final copy = readEnex(data);
    expect(copy.first.folder, notes.first.folder);
    expect(copy.first.content, notes.first.content);
    expect(copy.first.images[hash], bytes);
    expect(copy.last.content, notes.last.content);
  });
  test('批量预览保留可用条目，单独列出含加密片段和缺图的笔记', () async {
    final port = ReceivePort();
    addTearDown(port.close);
    final records =
        '$sample${sample.replaceFirst(resourceId, 'missing')}'
        '<note><title>私密</title><content><![CDATA[<en-note><en-crypt>私密内容</en-crypt></en-note>]]></content></note>';
    final file = XFile.fromData(enex(records), path: '笔记.enex');
    final plan = await readTransferBatch([file], [], port.sendPort);
    expect(plan.errors, ['笔记.enex · 野餐 & 旅行', '笔记.enex · 私密']);
    expect(plan.notes.single.images[hash], bytes);
  });
  test('拒绝内联实体、内容不符和缺少图片的导出', () {
    expect(
      () => readEnex(utf8.encode('<!DOCTYPE en-export [<!ENTITY x "value">]><en-export/>')),
      throwsFormatException,
    );
    expect(() => readEnex(enex(sample.replaceAll(resourceId, '0000'))), throwsFormatException);
    expect(
      () => writeEnex([TransferNote(content: '![](attachment://$hash)')]),
      throwsA(TransferException.missingImage),
    );
  });
}
