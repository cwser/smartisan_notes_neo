import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:html/parser.dart' as html;
import 'package:markdown/markdown.dart' as md;

import 'import_files.dart' show parseHtmlNotes, parseTextNotes;
import 'transfer_data.dart';

export 'transfer_data.dart' show imageMime;

const _mb = 1024 * 1024;
const _manifest = 'neo-backup.json';
const _maxEntries = 4000;
const _maxNotes = 2000;
final _attachment = RegExp(r'!\[([^\]\n]*)\]\(attachment://([a-fA-F0-9]{64})\)');
final _picture = RegExp(
  r'!\[([^\]\r\n]{0,1024})\]\((<[^>\r\n]+>|(?:[^()\r\n]|\([^()\r\n]*\))+)\)'
  r'|!\[\[([^\]|\r\n]{1,1024})(?:\|([^\]\r\n]{0,1024}))?\]\]',
);
final _resourceId = RegExp(r'^:/([a-f0-9]{32})$', caseSensitive: false);
final _pageId = RegExp(r' [a-f0-9]{32}$', caseSensitive: false);
final _imageExtension = RegExp(r'\.(?:png|jpe?g|gif|webp)$', caseSensitive: false);
final _invalidPath = RegExp(r'[\x00-\x1f\\:*?"<>|/]');

// Restrict the directory before inflating anything, even symbolic links.
// Each entry also enforces its declared size and CRC at read time.
Map<String, ArchiveFile> openNoteArchive(Uint8List bytes) {
  if (bytes.length > 64 * _mb) throw TransferException.tooLarge;
  final entries = <String, ArchiveFile>{};
  var count = 0;
  var remaining = 128 * _mb;
  try {
    final directory = ZipDirectory();
    for (final h in directory.headers(InputMemoryStream(bytes), verify: true)) {
      if (++count > _maxEntries ||
          h.uncompressedSize < 0 ||
          (remaining -= h.uncompressedSize) < 0) {
        throw TransferException.tooLarge;
      }
      if (h.generalPurposeBitFlag & 1 != 0 ||
          (h.externalFileAttributes >> 16) & 0xf000 == 0xa000 ||
          (h.compressionMethod != 0 && h.compressionMethod != 8)) {
        throw const FormatException();
      }
      final path = h.filename.replaceAll('\\', '/');
      if (path.startsWith('/') ||
          path.contains('\x00') ||
          path.contains(':') ||
          path.length > 1024 ||
          path.split('/').contains('..')) {
        throw const FormatException();
      }
      if (path.endsWith('/') || path.startsWith('__MACOSX/')) continue;
      final name = path.split('/').where((s) => s.isNotEmpty && s != '.').join('/');
      if (name.isEmpty || entries.containsKey(name)) throw const FormatException();
      final file = h.file!;
      if (file.uncompressedSize != h.uncompressedSize ||
          file.flags & 1 != 0 ||
          file.filename != h.filename ||
          (file.compressionMethod != CompressionType.none &&
              file.compressionMethod != CompressionType.deflate)) {
        throw const FormatException();
      }
      file.verify = file.throwOnError = true;
      entries[name] = ArchiveFile.file(name, h.uncompressedSize, file);
    }
    if (directory.filePosition < 0 || count != directory.totalCentralDirectoryEntries) {
      throw const FormatException();
    }
    return entries;
  } on TransferException {
    rethrow;
  } catch (_) {
    throw const FormatException('Invalid ZIP');
  }
}

String _filePart(String value) {
  final safe = String.fromCharCodes(
    value.runes.take(50),
  ).replaceAll(_invalidPath, '_').replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
  if (safe.isEmpty) return 'Note';
  return RegExp(r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\.|$)', caseSensitive: false).hasMatch(safe)
      ? '_$safe'
      : safe;
}

String _htmlDocument(TransferNote note, String source, Set<String> imagePaths) {
  const escape = HtmlEscape();
  final fragment = html.parseFragment(
    md.markdownToHtml(source, extensionSet: md.ExtensionSet.gitHubFlavored),
  );
  const allowed = {
    'p',
    'br',
    'strong',
    'em',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'code',
    'pre',
    'table',
    'thead',
    'tbody',
    'tr',
    'td',
    'th',
    'hr',
    'a',
    'del',
    'ul',
    'ol',
    'li',
    'blockquote',
    'img',
  };
  // Markdown may contain raw HTML. Only render known tags and local images.
  for (final node in fragment.querySelectorAll('*')) {
    if (!allowed.contains(node.localName)) {
      node.remove();
      continue;
    }
    final src = node.attributes['src'];
    final alt = node.attributes['alt'];
    final href = node.attributes['href'];
    node.attributes.clear();
    if (node.localName == 'img') {
      if (!imagePaths.contains(src)) {
        node.remove();
        continue;
      }
      node.attributes['src'] = src!;
      node.attributes['alt'] = alt ?? '';
    }
    if (node.localName == 'a' &&
        href != null &&
        {'http', 'https'}.contains(Uri.tryParse(href)?.scheme)) {
      node.attributes['href'] = href;
    }
  }
  return '''<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>${escape.convert(note.title)}</title>
<style>body{font:17px/1.7 system-ui;max-width:44em;margin:3em auto;padding:0 1.4em;color:#44382f;background:#fffbf4;overflow-wrap:anywhere}img{max-width:100%}table{border-collapse:collapse}td,th{padding:.5em;border:1px solid #cebea9}pre{white-space:pre-wrap}</style></head>
<body><article data-folder="${escape.convert(note.folder ?? "")}" data-mode="${escape.convert(note.mode ?? "")}" data-starred="${note.starred}" data-pinned="${note.pinned}">
${fragment.outerHtml}<pre style="display:none" data-note-source><span></span>${escape.convert(source)}</pre></article></body></html>''';
}

Uint8List createNoteArchive(List<TransferNote> notes, TransferFormat format) {
  if (notes.isEmpty) throw TransferException.empty;
  if (notes.length > _maxNotes) throw TransferException.tooLarge;
  final archive = Archive();
  final stored = <String, String>{};
  final manifest = <Map<String, Object?>>[];
  final backup = format == TransferFormat.backup;
  var remaining = 128 * _mb;
  void add(String path, Uint8List bytes) {
    if (archive.length >= _maxEntries || (remaining -= bytes.length) < 0) {
      throw TransferException.tooLarge;
    }
    archive.add(ArchiveFile.bytes(path, bytes));
  }

  final ext = switch (format) {
    TransferFormat.backup || TransferFormat.markdown => 'md',
    TransferFormat.html => 'html',
    TransferFormat.text => 'txt',
    _ => throw const FormatException(),
  };
  for (final (index, note) in notes.indexed) {
    final content = note.content;
    if (utf8.encode(content).length > 2 * _mb) throw TransferException.tooLarge;
    final folder = note.folder?.trim() ?? '';
    final dir = backup
        ? 'notes/'
        : folder.isEmpty
        ? ''
        : '${_filePart(folder)}/';
    final indexText = (index + 1).toString().padLeft(4, '0');
    final path = backup ? '$dir$indexText.md' : '$dir$indexText-${_filePart(note.title)}.$ext';
    final local = <String>{};
    var text = content;
    if (format != TransferFormat.text) {
      text = content.replaceAllMapped(_attachment, (m) {
        final hash = m[2]!.toLowerCase();
        final file = stored.putIfAbsent(hash, () {
          final bytes = note.images[hash];
          if (bytes == null || sha256.convert(bytes).toString() != hash) {
            throw TransferException.missingImage;
          }
          if (bytes.length > 16 * _mb) throw TransferException.tooLarge;
          final suffix = backup ? 'bin' : imageMime(bytes)?.split('/').last;
          if (suffix == null) throw TransferException.missingImage;
          final file = 'assets/$hash.$suffix';
          add(file, bytes);
          return file;
        });
        if (backup) return m[0]!;
        final relative = dir.isEmpty ? file : '../$file';
        local.add(relative);
        return '![${m[1]}]($relative)';
      });
    }
    if (format == TransferFormat.html) text = _htmlDocument(note, text, local);
    final bytes = utf8.encode(text);
    if (bytes.length > (format == TransferFormat.html ? 16 : 2) * _mb) {
      throw TransferException.tooLarge;
    }
    add(path, bytes);
    if (backup) {
      manifest.add({
        'file': path,
        'sha256': sha256.convert(bytes).toString(),
        'folder': note.folder,
        'mode': note.mode,
        'starred': note.starred,
        'pinned': note.pinned,
      });
    }
  }
  if (backup) {
    final metadata = utf8.encode(jsonEncode({'version': 1, 'notes': manifest}));
    if (metadata.length > 2 * _mb) throw TransferException.tooLarge;
    add(_manifest, metadata);
  }
  final result = ZipEncoder().encodeBytes(archive);
  if (result.length > 64 * _mb) throw TransferException.tooLarge;
  return result;
}

String? _resolveImage(String notePath, String raw) {
  var ref = raw.trim();
  if (ref.startsWith('<') && ref.endsWith('>')) ref = ref.substring(1, ref.length - 1);
  if (ref.contains(':') || ref.startsWith('/') || ref.startsWith('\\')) return null;
  try {
    ref = ref
        .split(RegExp(r'[?#]'))
        .first
        .replaceAllMapped(RegExp(r'(?:%[0-9a-fA-F]{2})+'), (m) => Uri.decodeComponent(m[0]!))
        .replaceAll('\\', '/');
  } on FormatException {
    return null;
  }
  if (ref.startsWith('/') || ref.contains(':')) return null;
  final parts = notePath.split('/')..removeLast();
  for (final component in ref.split('/')) {
    if (component == '.' || component.isEmpty) continue;
    if (component == '..') {
      if (parts.isEmpty) return null;
      parts.removeLast();
    } else {
      parts.add(component);
    }
  }
  return parts.join('/');
}

List<TransferNote> parseNoteArchive(Uint8List bytes) {
  try {
    return _parse(openNoteArchive(bytes));
  } on TransferException {
    rethrow;
  } catch (_) {
    throw const FormatException('Invalid note archive');
  }
}

List<TransferNote> _parse(Map<String, ArchiveFile> entries) {
  final notes = <TransferNote>[];
  final images = <String, (String, Uint8List)>{};
  var remaining = 128 * _mb;
  Uint8List read(String path, int limit) {
    final entry = entries[path];
    if (entry == null) throw const FormatException();
    if (entry.size > limit) throw TransferException.tooLarge;
    final data = entry.readBytes();
    if (data == null || data.length != entry.size) throw const FormatException();
    return data;
  }

  (String, Uint8List) loadImage(String name) => images.putIfAbsent(name, () {
    final data = read(name, 16 * _mb);
    return (sha256.convert(data).toString(), data);
  });

  void add(TransferNote note) {
    final size = utf8.encode(note.content).length;
    if (notes.length >= _maxNotes || size > 2 * _mb || (remaining -= size) < 0) {
      throw TransferException.tooLarge;
    }
    if (note.content.contains('\x00')) throw const FormatException();
    notes.add(note);
  }

  if (entries.containsKey(_manifest)) {
    final manifest = jsonDecode(utf8.decode(read(_manifest, 2 * _mb))) as Map<String, dynamic>;
    if (manifest['version'] != 1) throw const FormatException();
    final list = manifest['notes'] as List<dynamic>;
    if (list.length > _maxNotes) throw TransferException.tooLarge;
    final seen = <String>{};
    for (final item in list) {
      final path = item['file'] as String;
      if (!path.startsWith('notes/') || !seen.add(path)) throw const FormatException();
      final raw = read(path, 2 * _mb);
      if (item['sha256'] != sha256.convert(raw).toString()) throw const FormatException();
      final content = utf8.decode(raw);
      final refs = <String, Uint8List>{};
      for (final match in _attachment.allMatches(content)) {
        final hash = match[2]!.toLowerCase();
        final image = 'assets/$hash.bin';
        if (!entries.containsKey(image)) throw TransferException.missingImage;
        final (checksum, data) = loadImage(image);
        if (checksum != hash) throw TransferException.missingImage;
        refs[hash] = data;
      }
      final mode = item['mode'] as String?;
      if (!{null, 'markdown', 'rich', 'richText', 'plain'}.contains(mode)) {
        throw const FormatException();
      }
      add(
        TransferNote(
          content: content,
          folder: item['folder'] as String?,
          mode: mode,
          starred: item['starred'] as bool,
          pinned: item['pinned'] as bool,
          images: refs,
        ),
      );
    }
  } else {
    // Keep exports contain two representations of each note. Read the JSON
    // first to retain checklist state, and skip the corresponding HTML copy.
    final paired = <String>{};
    final names = entries.keys
        .where((name) => !name.split('/').any((p) => p.startsWith('.')))
        .toList();
    // Obsidian allows just a unique filename. Joplin can refer to an image by
    // its resource id instead of its path. Never guess between duplicate names.
    final aliases = <String, String?>{};
    void index(String key, String path) {
      aliases[key] = aliases.containsKey(key) ? null : path;
    }

    for (final name in names.where(_imageExtension.hasMatch)) {
      final parts = name.split('/');
      final base = parts.last.toLowerCase();
      index(base, name);
      if (parts.length > 1 && const {'_resources', 'resources'}.contains(parts[parts.length - 2])) {
        index(':/${base.substring(0, base.lastIndexOf('.'))}', name);
      }
    }
    String? localImage(String from, String ref, bool wiki) {
      if (_resourceId.hasMatch(ref)) return aliases[ref.toLowerCase()];
      final relative = _resolveImage(from, ref);
      if (relative == null || entries.containsKey(relative)) return relative;
      if (!wiki) return null;
      final root = _resolveImage('', ref);
      if (root == null || !_imageExtension.hasMatch(root)) return null;
      if (entries.containsKey(root)) return root;
      if (!root.contains('/')) return aliases[root.toLowerCase()];
      final top = from.split('/').first;
      return entries.containsKey('$top/$root') ? '$top/$root' : null;
    }

    bool jsonEntry(String name) => name.toLowerCase().endsWith('.json');
    for (final name in names.where(jsonEntry).followedBy(names.where((n) => !jsonEntry(n)))) {
      final parts = name.split('/');
      final ext = parts.last.split('.').last.toLowerCase();
      const formats = {
        'md',
        'markdown',
        'mdown',
        'mkd',
        'txt',
        'html',
        'htm',
        'csv',
        'tsv',
        'json',
        'jsonl',
      };
      if (!formats.contains(ext) || !parts.last.contains('.')) continue;
      final stem = name.substring(0, name.lastIndexOf('.'));
      final isHtml = ext == 'html' || ext == 'htm';
      if (isHtml && paired.contains(stem)) continue;
      final maxMb = switch (ext) {
        'htm' || 'html' => 16,
        'csv' || 'tsv' || 'json' || 'jsonl' => 12,
        _ => 2,
      };
      final data = read(name, maxMb * _mb);
      if (data.isEmpty) continue;
      if (ext == 'json') {
        // Ignore unrelated JSON sidecars (settings, plugin metadata, etc).
        Object? root;
        try {
          root = jsonDecode(utf8.decode(data));
        } on FormatException {
          continue;
        }
        if (root is Map) {
          if (root.containsKey('textContent') ||
              root.containsKey('listContent') ||
              root.containsKey('attachments') ||
              root.containsKey('isTrashed')) {
            paired.add(stem);
          }
          if (!root.keys.any(
            const {
              'textContent',
              'attachments',
              'listContent',
              'notes',
              'active',
              'content',
              'text',
              'body',
              '正文',
              '内容',
            }.contains,
          )) {
            continue;
          }
        }
      }
      List<TransferNote> parsed;
      try {
        parsed = isHtml && data.length > 12 * _mb
            ? parseHtmlNotes(utf8.decode(data))
            : parseTextNotes(name, data);
      } on FormatException {
        if (ext == 'json' || data.every((v) => v == 32 || v == 9 || v == 13 || v == 10)) continue;
        rethrow;
      }
      for (final note in parsed) {
        final refs = <String, Uint8List>{};
        var budget = 2 * _mb;
        final content = note.content.replaceAllMapped(_picture, (match) {
          final wiki = match[3] != null;
          final ref = (match[2] ?? match[3]!).trim();
          if (ref.length > 1024 || (wiki && note.mode != 'markdown')) return match[0]!;
          final image = localImage(name, ref, wiki);
          if (image == null || !entries.containsKey(image)) return match[0]!;
          final (hash, data) = loadImage(image);
          if (imageMime(data) == null) return match[0]!;
          refs[hash] = data;
          final label = match[1] ?? match[4] ?? '';
          final alt = wiki && RegExp(r'^\d+(?:x\d+)?$').hasMatch(label) ? '' : label;
          final replacement = '![$alt](attachment://$hash)';
          if ((budget -= replacement.length) < 0) throw TransferException.tooLarge;
          return replacement;
        });
        add(
          TransferNote(
            content: content,
            folder:
                note.folder ??
                (parts.length > 1 ? parts[parts.length - 2].replaceFirst(_pageId, '') : null),
            mode: note.mode,
            starred: note.starred,
            pinned: note.pinned,
            images: refs,
          ),
        );
      }
    }
  }
  if (notes.isEmpty) throw TransferException.empty;
  return notes;
}
