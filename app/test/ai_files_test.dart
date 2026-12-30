import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartisan_notes_neo/features/ai_assistant/ai_files.dart';
import 'package:xml/xml.dart';

const report = '''
# 春季出行计划

## 周末行程

- 周六去看海
- 周日回家

## 预算

| 物品 | 单价 | 编号 |
| :--- | ---: | :--- |
| 咖啡豆 | 58.6 | 0007 |
| 牛奶 | 16 | =1+1 |

> 请留好发票。
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final format in AiExportFormat.values) {
    test('导出并重新读取 ${format.label}，包含标题、正文和表格', () async {
      final data = await exportAiDocument(report, format);
      final file = 'test.${format.extension}';
      final out = Platform.environment['NEO_EXPORT_DIR'];
      if (out != null) await File('$out/$file').writeAsBytes(data);
      if (format == AiExportFormat.md) {
        expect(utf8.decode(data), report);
      } else if (format == AiExportFormat.pdf) {
        expect(ascii.decode(data.take(4).toList()), '%PDF');
      } else {
        final archive = ZipDecoder().decodeBytes(data, verify: true);
        for (final entry in archive.files.where((f) => f.name.endsWith('.xml'))) {
          final xml = XmlDocument.parse(utf8.decode(entry.readBytes()!));
          if (format == AiExportFormat.xlsx) {
            expect(xml.findAllElements('f', namespaceUri: '*'), isEmpty);
          }
        }
      }
      final raw = await extractAiText(file, data);
      final text = raw.replaceAll(RegExp(r'\s+'), '');
      expect(text, contains('春季出行计划'));
      expect(text, contains('周六去看海'));
      expect(text, contains('咖啡豆'));
      expect(text, contains('0007'));
      if (format == AiExportFormat.xlsx) expect(raw, contains('咖啡豆\t58.6\t0007'));
    });
  }
  test('支持 UTF-8 与 BOM，拒绝空文件、损坏包、过大附件和不支持的格式', () async {
    expect(await extractAiText('项目.TXT', utf8.encode('\uFEFF你好')), '你好');
    for (final (name, bytes) in [
      ('空.md', Uint8List(0)),
      ('损坏.docx', utf8.encode('not zip')),
      ('文件.txt', Uint8List(aiFileMaxBytes + 1)),
      ('未知.exe', utf8.encode('data')),
    ]) {
      await expectLater(extractAiText(name, bytes), throwsFormatException);
    }
  });
}
