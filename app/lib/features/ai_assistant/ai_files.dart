import 'dart:convert';
import 'dart:isolate';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf_document/pdf_document.dart' as reader;
import 'package:pdf_graphics/pdf_graphics.dart' show PdfTextExtractor;
import 'package:quds_office_engine/quds_office_engine.dart' as office;
import 'package:xml/xml.dart';

part 'ai_office.dart';

const aiTextExtensions = ['txt', 'md', 'csv', 'tsv', 'json', 'html', 'docx', 'xlsx', 'pptx', 'pdf'];
const aiFileMaxBytes = 12 * 1024 * 1024;

enum AiExportFormat {
  xlsx('Excel', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'),
  docx('Word', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'),
  pptx('PowerPoint', 'application/vnd.openxmlformats-officedocument.presentationml.presentation'),
  pdf('PDF', 'application/pdf'),
  md('Markdown', 'text/markdown');

  const AiExportFormat(this.label, this.mimeType);
  final String label;
  final String mimeType;
  String get extension => name;
}

Future<String> extractAiText(String name, Uint8List bytes) async {
  final ext = name.split('.').last.toLowerCase();
  if (!aiTextExtensions.contains(ext)) throw const FormatException('不支持此文件格式');
  if (bytes.isEmpty) throw const FormatException('文件为空');
  if (bytes.length > aiFileMaxBytes) throw const FormatException('文件不能超过 12 MB');
  String text;
  try {
    text = await Isolate.run(
      () => switch (ext) {
        'docx' || 'xlsx' || 'pptx' => _readOffice(ext, bytes),
        'pdf' => _readPdf(bytes),
        _ => utf8.decode(bytes),
      },
    );
  } catch (_) {
    throw const FormatException('无法读取文件，请检查文件格式、UTF-8 编码或密码保护');
  }
  text = text.trim();
  if (text.isEmpty || text.contains('\x00')) {
    throw const FormatException('没有可读取的文本，扫描件请使用图片上传');
  }
  return text;
}

String _readPdf(Uint8List bytes) {
  final doc = reader.PdfDocument.open(bytes);
  final output = StringBuffer();
  for (var page = 0; page < doc.pageCount; page++) {
    output.writeln(PdfTextExtractor.extract(doc, page).text);
    if (output.length > aiFileMaxBytes) throw const FormatException();
  }
  return output.toString();
}

Iterable<XmlElement> _elements(XmlNode node, String name) =>
    node.findAllElements(name, namespaceUri: '*');

String _text(XmlNode node) => _elements(node, 't').map((e) => e.innerText).join();

String _readOffice(String ext, Uint8List bytes) {
  final archive = ZipDecoder().decodeBytes(bytes);
  var remaining = 24 * 1024 * 1024;
  XmlDocument xml(String path) {
    final entry = archive.findFile(path);
    if (entry == null || entry.size > 8 * 1024 * 1024 || (remaining -= entry.size) < 0) {
      throw const FormatException();
    }
    return XmlDocument.parse(utf8.decode(entry.readBytes()!));
  }

  final output = StringBuffer();
  if (ext == 'docx') {
    final body = _elements(xml('word/document.xml'), 'body').first;
    for (final node in body.childElements) {
      if (node.localName == 'tbl') {
        for (final row in _elements(node, 'tr')) {
          output.writeln(_elements(row, 'tc').map(_text).join('\t'));
        }
      } else {
        output.writeln(_text(node));
      }
    }
    return output.toString();
  }
  // Read the relationship order, not ZIP or filename order. PowerPoint
  // keeps the old slide file names after a slide has been moved.
  final slides = ext == 'pptx';
  final folder = slides ? 'ppt' : 'xl';
  final root = slides ? 'presentation' : 'workbook';
  final rels = xml('$folder/_rels/$root.xml.rels');
  final targets = {
    for (final rel in _elements(rels, 'Relationship'))
      if (rel.getAttribute('TargetMode') != 'External')
        rel.getAttribute('Id'): rel.getAttribute('Target'),
  };
  final shared = archive.findFile('xl/sharedStrings.xml') == null
      ? <String>[]
      : _elements(xml('xl/sharedStrings.xml'), 'si').map(_text).toList();
  final parts = _elements(xml('$folder/$root.xml'), slides ? 'sldId' : 'sheet');
  for (final part in parts) {
    final ref = part.attributes.where((a) => a.localName == 'id' && a.name.prefix != null).first;
    final target = targets[ref.value]!;
    final path = Uri.parse('/$folder/').resolve(target).path.substring(1);
    final item = xml(path);
    if (slides) {
      for (final p in _elements(item, 'p')) {
        output.writeln(_text(p));
      }
      output.writeln();
      continue;
    }
    output.writeln(part.getAttribute('name') ?? '');
    for (final row in _elements(item, 'row')) {
      var col = 0;
      for (final c in row.childElements.where((e) => e.localName == 'c')) {
        final address = c.getAttribute('r') ?? '';
        var index = 0;
        for (final unit in address.codeUnits) {
          if (unit < 65 || unit > 90) break;
          index = index * 26 + unit - 64;
          if (index > 16384) throw const FormatException();
        }
        if (index == 0) index = col + 1;
        if (index > col) output.write('\t' * (index - col - (col == 0 ? 1 : 0)));
        col = index;
        final value = _elements(c, 'v').firstOrNull?.innerText ?? '';
        final cell = switch (c.getAttribute('t')) {
          's' => shared[int.parse(value)],
          'inlineStr' => _text(c),
          'b' => value == '1' ? 'TRUE' : 'FALSE',
          _ => value,
        };
        output.write(cell);
        if (output.length > aiFileMaxBytes) throw const FormatException();
      }
      output.writeln();
    }
  }
  return output.toString();
}

Future<Uint8List> exportAiDocument(String markdown, AiExportFormat format) async {
  if (markdown.trim().isEmpty) throw const FormatException('没有可导出的内容');
  if (format == AiExportFormat.md) return utf8.encode(markdown);
  final font = format == AiExportFormat.pdf
      ? await rootBundle.load('assets/ai_fonts/NotoSansSC-Regular.ttf')
      : null;
  return Isolate.run(() async {
    final blocks = _parse(markdown);
    if (blocks.isEmpty) throw const FormatException('没有可导出的文字');
    return switch (format) {
      AiExportFormat.docx => _word(blocks),
      AiExportFormat.xlsx => _workbook(blocks),
      AiExportFormat.pptx => _presentation(blocks),
      AiExportFormat.pdf => await _pdf(blocks, font!),
      AiExportFormat.md => throw StateError('unexpected format'),
    };
  });
}

typedef _Grid = List<List<String>>;

class _Block {
  const _Block(this.text, {this.level = 0, this.grid, this.quote = false, this.bullet = false});
  final String text;
  final int level;
  final _Grid? grid;
  final bool quote;
  final bool bullet;
}

List<_Block> _parse(String input) {
  final parser = md.Document(extensionSet: md.ExtensionSet.gitHubFlavored, encodeHtml: false);
  final nodes = parser.parse(input.replaceAll(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f]'), ''));
  final blocks = <_Block>[];
  Iterable<md.Element> children(md.Element node) =>
      node.children?.whereType<md.Element>() ?? const [];
  String visible(md.Node node) {
    if (node is! md.Element) return node.textContent;
    if (node.tag == 'br') return '\n';
    if (node.tag == 'img') return node.attributes['alt'] ?? '';
    final text = (node.children ?? []).map(visible).join();
    if (node.tag == 'a' && node.attributes['href'] != text) {
      return '$text (${node.attributes['href']})';
    }
    return text;
  }

  for (final node in nodes) {
    if (node is! md.Element) continue;
    switch (node.tag) {
      case 'table':
        final rows = <List<String>>[
          for (final section in children(node))
            for (final row in children(section))
              [for (final cell in children(row)) visible(cell).trim()],
        ];
        if (rows.isNotEmpty && rows.first.isNotEmpty) blocks.add(_Block('', grid: rows));
      case 'ul' || 'ol':
        var i = int.tryParse(node.attributes['start'] ?? '') ?? 1;
        for (final li in children(node)) {
          if (li.tag != 'li') continue;
          final text = visible(li).trim();
          if (text.isNotEmpty) {
            blocks.add(node.tag == 'ol' ? _Block('${i++}. $text') : _Block(text, bullet: true));
          }
        }
      default:
        final level = node.tag.startsWith('h') ? int.tryParse(node.tag.substring(1)) : null;
        for (final line in const LineSplitter().convert(visible(node))) {
          if (line.trim().isNotEmpty) {
            blocks.add(
              _Block(line.trimRight(), level: level ?? 0, quote: node.tag == 'blockquote'),
            );
          }
        }
    }
  }
  return blocks;
}
