import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:smartisan_notes_neo/features/transfer/transfer_archive.dart';
import 'package:smartisan_notes_neo/features/transfer/transfer_batch.dart';
import 'package:smartisan_notes_neo/features/transfer/transfer_data.dart';

import 'package:smartisan_notes_neo/features/transfer/transfer_service.dart';

void main() {
  late Directory dir;
  late ReceivePort port;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('transfer-test-');
    port = ReceivePort();
  });
  tearDown(() async {
    port.close();
    await dir.delete(recursive: true);
  });
  Future<XFile> file(String name, List<int> data) async =>
      XFile((await File('${dir.path}/$name').writeAsBytes(data)).path);
  test('混选单篇、多篇、图片、损坏文件及重复内容，区分同文不同文件夹', () async {
    final data = await File('assets/ios/bar_add_note.png').readAsBytes();
    final files = [
      await file('行程.md', utf8.encode('# 旅行')),
      await file('记录.txt', utf8.encode('已有')),
      await file('文章.json', utf8.encode('[{"content":"# 旅行"},{"content":"已有","folder":"文档"}]')),
      await file('成本.csv', utf8.encode('标题,正文\n甲,乙\n丙,丁')),
      await file('坏文件.zip', [10, 20, 30]),
      await file('海.png', data),
    ];
    final existing = [
      ['', sha256.convert(utf8.encode('已有')).toString()],
    ];
    final send = port.sendPort;
    final plan = await readTransferFiles(files, existing, send);
    expect(plan.errors, ['坏文件.zip']);
    expect(plan.duplicates, 2);
    expect(plan.notes.length, 5);
    expect(plan.notes.singleWhere((n) => n.folder == '文档').content, '已有');
    expect(plan.notes.last.images.values.single, data);
  });
  test('勾选七种格式后再导入，保留附件与属性，只生成一份便签', () async {
    final image = await File('assets/ios/bar_add_note.png').readAsBytes();
    final hash = sha256.convert(image).toString();
    final note = TransferNote(
      content: '# 画册\n![](attachment://$hash)',
      images: {hash: image},
      folder: '图片',
      mode: 'markdown',
      starred: true,
      pinned: true,
    );
    final send = port.sendPort;
    final data = await packTransferFiles([note], TransferFormat.values.toSet(), send);
    expect(
      openNoteArchive(data).keys,
      containsAll([
        'notes.json',
        'backup.zip',
        'notes.csv',
        'notes.enex',
        'text.zip',
        'html.zip',
        'markdown.zip',
      ]),
    );
    final output = await file('七种.zip', data);
    final text = await file('重复.json', encodeTransferBatch([note], {TransferFormat.json}));
    final plan = await readTransferBatch([text, output], [], send);
    expect(plan.errors, isEmpty);
    expect(plan.duplicates, 1);
    final copy = plan.notes.single;
    expect(copy.images[hash], image);
    expect(copy.content, note.content);
    expect(copy.starred && copy.pinned, isTrue);
  });
  test('表格防公式前缀和换行、长标题、引号无损往返', () async {
    final inputs = [
      '=123\n第二行,带"引号"',
      ' +SUM(1,2)',
      "'开头",
      '# ${'中文' * 90}\n\n正文',
      '@开头',
      '- [x] 任务',
    ];
    final notes = inputs
        .map(
          (s) =>
              TransferNote(content: s, folder: '文件夹', pinned: true, starred: true, mode: 'plain'),
        )
        .toList();
    for (final f in [TransferFormat.csv, TransferFormat.json]) {
      final bytes = encodeTransferBatch(notes, {f});
      if (f == TransferFormat.csv) expect(utf8.decode(bytes), contains("'=123"));
      final plan = await readTransferBatch([await file('out.${f.name}', bytes)], [], port.sendPort);
      expect(plan.notes.map((n) => n.content), inputs);
      expect(plan.notes.every((n) => n.starred && n.pinned), isTrue);
    }
  });
  test('后台批量处理千篇，只有进度通知进入界面线程', () async {
    final files = List.generate(
      1000,
      (i) => XFile.fromData(utf8.encode('# 行程 $i\n正文'), path: '$i.md'),
    );
    final send = port.sendPort;
    final watch = Stopwatch()..start();
    final job = readTransferFiles(files, [], send);
    expect(await port.first, greaterThan(0));
    final plan = await job;
    expect(plan.notes.length, 1000);
    final parsed = watch.elapsedMilliseconds;
    final data = await packTransferFiles(plan.notes, {
      TransferFormat.backup,
      TransferFormat.json,
      TransferFormat.csv,
    }, send);
    final packed = watch.elapsedMilliseconds;
    final copy = await readTransferBatch([await file('千篇.zip', data)], [], send);
    expect(copy.notes.length, 1000);
    expect(copy.notes.last.content, plan.notes.last.content);
    debugPrint(
      '1000 notes: read ${parsed}ms, pack ${packed - parsed}ms, restore ${watch.elapsedMilliseconds - packed}ms',
    );
  });
}
