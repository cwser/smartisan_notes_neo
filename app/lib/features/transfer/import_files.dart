import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;
import 'package:xml/xml.dart';

import '../ai_assistant/ai_files.dart';
import 'transfer_data.dart';

part 'evernote.dart';

const _maxNotes = 2000;
const _maxContent = 2 * 1024 * 1024;

Future<List<TransferNote>> parseNoteFile(String name, Uint8List bytes) async {
  if (name.toLowerCase().endsWith('.enex')) return Isolate.run(() => readEnex(bytes));
  if (bytes.length > aiFileMaxBytes) throw TransferException.tooLarge;
  if (bytes.isEmpty) throw const FormatException('文件为空');
  final ext = name.split('.').last.toLowerCase();
  if (const {'docx', 'xlsx', 'pptx', 'pdf'}.contains(ext)) {
    final body = await extractAiText(name, bytes);
    return _validate([TransferNote(content: body, mode: 'plain')]);
  }
  return Isolate.run(() => parseTextNotes(name, bytes));
}

List<TransferNote> parseTextNotes(String name, Uint8List bytes) {
  if (bytes.length > aiFileMaxBytes) throw TransferException.tooLarge;
  final ext = name.split('.').last.toLowerCase();
  final text = _decode(bytes);
  if (text.contains('\x00')) throw const FormatException('无效的文本文件');
  return _validate(switch (ext) {
    'md' || 'markdown' || 'mdown' || 'mkd' => [_markdownFile(text)],
    'txt' => [TransferNote(content: text, mode: 'plain')],
    'json' => _jsonNotes(jsonDecode(text)),
    'jsonl' => LineSplitter.split(
      text,
    ).where((line) => line.trim().isNotEmpty).expand((line) => _jsonNotes(jsonDecode(line))),
    'csv' || 'tsv' => _tabularNotes(text, ext == 'csv' ? ',' : '\t'),
    'html' || 'htm' => parseHtmlNotes(text),
    _ => throw const FormatException('不支持此文件格式'),
  });
}

// Joplin's Markdown + Front Matter export carries its title above the body.
// Leave general YAML (including Obsidian properties) untouched.
TransferNote _markdownFile(String text) {
  const ordinary = 'markdown';
  if (text.startsWith('---\n') || text.startsWith('---\r\n')) {
    final match = RegExp(r'\r?\n---\r?\n').firstMatch(text);
    if (match != null && match.start < 16384) {
      final front = text.substring(0, match.start);
      final name = RegExp(r'^title:[ \t]*(.+)$', multiLine: true).firstMatch(front)?[1]?.trim();
      if (name != null &&
          name.isNotEmpty &&
          front.contains(RegExp(r'^created: \d{4}-', multiLine: true)) &&
          front.contains(RegExp(r'^updated: \d{4}-', multiLine: true))) {
        final quoted =
            name.length > 1 &&
            ((name.startsWith("'") && name.endsWith("'")) ||
                (name.startsWith('"') && name.endsWith('"')));
        final title = quoted ? name.substring(1, name.length - 1).replaceAll("''", "'") : name;
        final body = text.substring(match.end).trimLeft();
        return _record({'title': title, 'content': body, 'mode': ordinary});
      }
    }
  }
  return TransferNote(content: text, mode: ordinary);
}

List<TransferNote> _validate(Iterable<TransferNote> notes) {
  final valid = <TransferNote>[];
  for (final note in notes) {
    if (note.content.trim().isEmpty) continue;
    if (note.content.contains('\x00') || (note.folder?.contains('\x00') ?? false)) {
      throw const FormatException('无效的便签');
    }
    if (valid.length >= _maxNotes || utf8.encode(note.content).length > _maxContent) {
      throw TransferException.tooLarge;
    }
    valid.add(note);
  }
  if (valid.isEmpty) throw const FormatException('没有可读取的便签');
  return valid;
}

String _decode(Uint8List bytes) {
  if (bytes.length >= 2) {
    final data = ByteData.sublistView(bytes);
    final bom = data.getUint16(0);
    if (bom == 0xfffe || bom == 0xfeff) {
      if (bytes.length.isOdd) throw const FormatException('UTF-16 数据不完整');
      final order = bom == 0xfffe ? Endian.little : Endian.big;
      final units = Uint16List(bytes.length ~/ 2 - 1);
      for (var i = 0; i < units.length; i++) {
        units[i] = data.getUint16(2 + 2 * i, order);
      }
      final text = String.fromCharCodes(units);
      if (text.runes.any((r) => r >= 0xd800 && r <= 0xdfff)) {
        throw const FormatException('UTF-16 数据不完整');
      }
      return text;
    }
  }
  return utf8.decode(bytes);
}

bool _checked(Object? value) => const {
  'true',
  '1',
  'yes',
  '是',
  '√',
  '✓',
  '置顶',
  '星标',
}.contains(value?.toString().trim().toLowerCase());

String? _mode(Object? value) => switch (value?.toString().trim().toLowerCase()) {
  'markdown' || 'md' => 'markdown',
  'plain' || 'txt' || '纯文本' => 'plain',
  'rich' || 'richtext' || '富文本' => 'rich',
  _ => null,
};

String? _name(Object? value) => value is String && value.trim().isNotEmpty ? value.trim() : null;

TransferNote _record(Map row) {
  final title = _name(row['title'] ?? row['name'] ?? row['标题']);
  final list = row['listContent'];
  final tags = row['systemTags'];
  final labels = row['labels'];
  var folder = _name(row['folder'] ?? row['folderName'] ?? row['文件夹']);
  if (folder == null && labels is List && labels.isNotEmpty && labels.first is Map) {
    folder = _name(labels.first['name']);
  }
  String? mode = _mode(row['mode'] ?? row['模式']);
  var body =
      row['content'] ?? row['body'] ?? row['textContent'] ?? row['text'] ?? row['正文'] ?? row['内容'];
  if (list is List && list.isNotEmpty) {
    body = list
        .whereType<Map>()
        .map((item) => "- [${_checked(item['isChecked']) ? 'x' : ' '}] ${item['text'] ?? ''}")
        .join('\n');
    mode = 'markdown';
  }
  if (body != null && body is! String) throw const FormatException('便签正文不是文本');
  var content = (body as String?) ?? '';
  if (title != null &&
      (content.trim().isEmpty || title != TransferNote(content: content).title) &&
      title !=
          content.trimLeft().split('\n').first.replaceFirst(RegExp(r'^#{1,6}\s+'), '').trim()) {
    content = content.isEmpty ? title : '$title\n\n$content';
  }
  final attachments = row['attachments'];
  if (attachments is List) {
    final links = <String>[];
    for (final item in attachments.whereType<Map>()) {
      final path = _name(item['filePath']);
      if (path == null ||
          path.length > 1024 ||
          path.startsWith('/') ||
          path.contains(RegExp(r'[:\\\x00-\x1f]')) ||
          path.split('/').contains('..')) {
        continue;
      }
      final uri = Uri(path: path).toString().replaceAll('(', '%28').replaceAll(')', '%29');
      links.add('![]($uri)');
    }
    if (links.isNotEmpty) {
      content = [if (content.isNotEmpty) content, ...links].join('\n\n');
      mode = 'markdown';
    }
  }
  return TransferNote(
    content: content,
    folder: folder,
    mode: mode ?? (tags is List && tags.contains('markdown') ? 'markdown' : null),
    starred: _checked(row['starred'] ?? row['isStarred'] ?? row['星标']),
    pinned:
        _checked(row['pinned'] ?? row['isPinned'] ?? row['置顶']) ||
        (tags is List && tags.contains('pinned')),
  );
}

Iterable<TransferNote> _jsonNotes(Object? data) sync* {
  final items = data is Map ? data['notes'] ?? data['active'] ?? [data] : data;
  if (items is! List) throw const FormatException('未识别便签列表');
  for (final row in items) {
    if (row is String) {
      yield TransferNote(content: row);
    } else if (row is Map) {
      if (_checked(row['isTrashed']) || _checked(row['deleted']) || _checked(row['isLocked'])) {
        continue;
      }
      yield _record(row);
    } else {
      throw const FormatException('未识别便签对象');
    }
  }
}

const _fields = ['title', 'content', 'folder', 'mode', 'starred', 'pinned'];
String _field(String name) {
  final key = name.trim().toLowerCase();
  return switch (key) {
    '标题' || '便签标题' => 'title',
    '正文' || '内容' || '便签内容' || 'body' || 'text' => 'content',
    '文件夹' || '目录' => 'folder',
    '格式' || '模式' => 'mode',
    '星标' || '收藏' => 'starred',
    '置顶' => 'pinned',
    _ => key,
  };
}

Iterable<TransferNote> _tabularNotes(String text, String delimiter) sync* {
  final rows = _rows(text, delimiter);
  if (rows.isEmpty) return;
  final keys = rows.first.map(_field).toList();
  final own = rows.first.join(',') == _fields.join(',');
  final escaped = RegExp(r"^'(?:['\t\r\n]|\s*[=+@-])");
  if (!keys.contains('content') && !(keys.contains('title') && keys.every(_fields.contains))) {
    yield TransferNote(content: _table(rows), mode: 'markdown');
    return;
  }
  for (final cells in rows.skip(1)) {
    if (cells.length > keys.length) throw const FormatException('列数超出表头');
    final row = <String, String>{};
    for (var i = 0; i < cells.length; i++) {
      final value = cells[i];
      row[keys[i]] = own && escaped.hasMatch(value) ? value.substring(1) : value;
    }
    yield _record(row);
  }
}

// Quoted cells may contain literal newlines, commas and doubled double quotes.
List<List<String>> _rows(String text, String delimiter) {
  final rows = <List<String>>[];
  var row = <String>[];
  var count = 0;
  var i = 0;
  while (i <= text.length) {
    if (++count > 150000 || row.length >= 1024) throw TransferException.tooLarge;
    if (i < text.length && text[i] == '"') {
      final cell = StringBuffer();
      i++;
      while (true) {
        final closing = text.indexOf('"', i);
        if (closing == -1) throw const FormatException('引号不匹配');
        cell.write(text.substring(i, closing));
        i = closing + 1;
        if (i == text.length || text[i] != '"') break;
        cell.write('"');
        i++;
      }
      while (i < text.length && text[i] == ' ') {
        i++;
      }
      row.add(cell.toString());
    } else {
      final start = i;
      while (i < text.length && text[i] != delimiter && text[i] != '\r' && text[i] != '\n') {
        i++;
      }
      row.add(text.substring(start, i));
    }
    if (i == text.length || text[i] == '\r' || text[i] == '\n') {
      if (row.any((v) => v.trim().isNotEmpty)) rows.add(row);
      row = [];
      if (i + 1 < text.length && text[i] == '\r' && text[i + 1] == '\n') i++;
    } else if (text[i] != delimiter) {
      throw const FormatException('引号后缺少分隔符');
    }
    i++;
  }
  return rows;
}

String _table(List<List<String>> rows) {
  if (rows.isEmpty) return '';
  final columns = rows.fold(0, (n, cells) => n > cells.length ? n : cells.length);
  if (columns * rows.length > 150000) throw TransferException.tooLarge;
  final out = StringBuffer();
  final lineBreak = RegExp(r'\r\n?|\n');
  for (final row in rows) {
    out.write('|');
    for (var i = 0; i < columns; i++) {
      final value = i < row.length ? row[i] : '';
      out.write(' ${value.replaceAll('|', r'\|').replaceAll(lineBreak, ' ')} |');
    }
    out.writeln();
    if (identical(row, rows.first)) out.writeln("|${' --- |' * columns}");
  }
  return out.toString().trimRight();
}

List<TransferNote> parseHtmlNotes(String source) {
  final body = html.parse(source).body!;
  for (final node in body.querySelectorAll(
    'script,style,noscript,template,iframe,object,[hidden]',
  )) {
    if (node.localName != 'pre' || !node.attributes.containsKey('data-note-source')) {
      node.remove();
    }
  }
  final articles = body.querySelectorAll('article').where((node) {
    for (Element? parent = node.parent; parent != null; parent = parent.parent) {
      if (parent.localName == 'article') return false;
    }
    return true;
  }).toList();
  if (articles.isEmpty) articles.add(body);
  return _validate(
    articles.map((section) {
      final attrs = section.attributes;
      final raw = section.querySelector('pre[data-note-source]')?.text;
      return TransferNote(
        content: raw ?? _render(section, 0).trim(),
        mode: _mode(attrs['data-mode']) ?? 'markdown',
        folder: _name(attrs['data-folder']),
        starred: _checked(attrs['data-starred']),
        pinned: _checked(attrs['data-pinned']),
      );
    }),
  );
}

final _space = RegExp(r'[ \t\r\n]+');
final _heading = RegExp(r'^h[1-6]$');
String _render(Node node, int depth) {
  if (depth > 96) throw TransferException.tooLarge;
  if (node is Text) return node.data.replaceAll(_space, ' ');
  if (node is! Element) return '';
  final tag = node.localName;
  if (tag == 'pre') {
    var fence = '```';
    final text = node.text;
    while (text.contains(fence)) {
      if (fence.length > 32) return '\n$text\n';
      fence += '`';
    }
    return '\n$fence\n$text\n$fence\n';
  }
  if (tag == 'table') {
    final rows = <List<String>>[];
    for (final tr in node.querySelectorAll('tr')) {
      final cells = tr.children
          .where((c) => c.localName == 'td' || c.localName == 'th')
          .map((c) => c.text.trim())
          .toList();
      if (cells.isNotEmpty) rows.add(cells);
    }
    return '\n${_table(rows)}\n';
  }
  if (tag == 'img') {
    final label = (node.attributes['alt'] ?? '').replaceAll(']', '');
    final src = node.attributes['src'] ?? '';
    final uri = Uri.tryParse(src);
    if (src.isEmpty || uri == null || uri.hasScheme || uri.hasAuthority || src.startsWith('/')) {
      return label;
    }
    return '![$label](${src.replaceAll('(', '%28').replaceAll(')', '%29')})';
  }
  final inner = node.nodes.map((child) => _render(child, depth + 1)).join();
  if (tag != null && _heading.hasMatch(tag)) {
    return "\n${'#' * int.parse(tag[1])} ${inner.trim()}\n";
  }
  if (tag == 'a') {
    final target = Uri.tryParse(node.attributes['href'] ?? '');
    if (target != null && {'http', 'https'}.contains(target.scheme) && target.host.isNotEmpty) {
      return '[${inner.trim()}](${target.toString().replaceAll(')', '%29')})';
    }
  }
  return switch (tag) {
    'div' when node.parent?.localName == 'en-note' => inner == '\n' ? inner : '$inner\n',
    'br' => '\n',
    'hr' => '\n---\n',
    'b' || 'strong' => '**$inner**',
    'em' || 'i' => '*$inner*',
    'code' => '`$inner`',
    's' || 'del' => '~~$inner~~',
    'blockquote' => '\n> ${inner.trim().replaceAll('\n', '\n> ')}\n',
    'li' => "${node.parent?.localName == 'ol' ? '1.' : '-'} ${inner.trim()}\n",
    'p' || 'div' || 'section' || 'main' || 'ul' || 'ol' => '\n${inner.trim()}\n',
    _ => inner,
  };
}
