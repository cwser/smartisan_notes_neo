import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';

import 'import_files.dart';
import 'transfer_archive.dart';
import 'transfer_data.dart';

const _mb = 1024 * 1024;
const _imageExtensions = {'jpg', 'jpeg', 'png', 'gif', 'webp'};
const _officeExtensions = {'docx', 'pptx', 'xlsx', 'pdf'};
const transferExtensions = [
  'txt',
  'md',
  'markdown',
  'mkd',
  'mdown',
  'csv',
  'tsv',
  'html',
  'htm',
  'json',
  'jsonl',
  'enex',
  ..._officeExtensions,
  ..._imageExtensions,
  'zip',
];
const _bundle = 'neo-exports.json';
const _filenames = {
  TransferFormat.backup: 'backup.zip',
  TransferFormat.html: 'html.zip',
  TransferFormat.markdown: 'markdown.zip',
  TransferFormat.enex: 'notes.enex',
  TransferFormat.text: 'text.zip',
  TransferFormat.json: 'notes.json',
  TransferFormat.csv: 'notes.csv',
};

List<TransferNote> _unpack(Uint8List bytes) {
  final entries = openNoteArchive(bytes);
  final marker = entries[_bundle];
  if (marker == null) return parseNoteArchive(bytes);
  if (marker.size > 1024) throw const FormatException();
  final manifest = jsonDecode(utf8.decode(marker.readBytes()!));
  if (manifest['version'] != 1) throw const FormatException();
  // These are alternative representations of the same notes. Load exactly one.
  for (final file in _filenames.values) {
    final item = entries[file];
    if (item == null) continue;
    if (item.size > 64 * _mb) throw TransferException.tooLarge;
    final data = item.readBytes()!;
    if (file.endsWith('.enex')) return readEnex(data);
    return file.endsWith('.zip') ? parseNoteArchive(data) : parseTextNotes(file, data);
  }
  throw const FormatException();
}

Future<List<TransferNote>> _readFile(XFile file, List<String> errors) async {
  final name = file.name;
  final ext = name.split('.').last.toLowerCase();
  final image = _imageExtensions.contains(ext);
  final limit =
      (ext == 'zip' || ext == 'enex'
          ? 64
          : image
          ? 16
          : 12) *
      _mb;
  if (await file.length() > limit) throw TransferException.tooLarge;
  final data = await file.readAsBytes();
  if (data.length > limit) throw TransferException.tooLarge;
  if (ext == 'zip') return _unpack(data);
  if (ext == 'enex') return readEnex(data, onSkipped: (title) => errors.add('$name · $title'));
  if (_officeExtensions.contains(ext)) return parseNoteFile(name, data);
  if (!image) return parseTextNotes(name, data);
  if (imageMime(data) == null) throw const FormatException();
  final hash = sha256.convert(data).toString();
  final title = name.substring(0, name.lastIndexOf('.')).replaceAll(RegExp(r'[\r\n]'), ' ');
  return [
    TransferNote(
      content: '$title\n\n![](attachment://$hash)',
      mode: 'markdown',
      images: {hash: data},
    ),
  ];
}

// Runs in a single worker for the whole selection, even with hundreds of short files.
Future<ImportPlan> readTransferBatch(
  List<XFile> files,
  List<dynamic> existing,
  SendPort progress,
) async {
  if (files.length > 2000) throw TransferException.tooLarge;
  final notes = <TransferNote>[];
  final errors = <String>[];
  final seen = {for (final row in existing) (row[0] as String, row[1] as String)};
  final images = <String, Uint8List>{};
  var duplicates = 0;
  var textRemaining = 24 * _mb;
  var imageRemaining = 64 * _mb;
  final watch = Stopwatch()..start();
  // Read image-bearing archives before their text-only copies.
  final ordered = [
    for (final file in files)
      if (file.name.toLowerCase().endsWith('.zip')) file,
    for (final file in files)
      if (!file.name.toLowerCase().endsWith('.zip')) file,
  ];
  for (final (i, file) in ordered.indexed) {
    try {
      final incoming = await _readFile(file, errors);
      for (final n in incoming) {
        final content = utf8.encode(n.content);
        final folder = n.folder?.trim() ?? '';
        if (content.length > 2 * _mb ||
            utf8.encode(folder).length > 1024 ||
            n.content.contains('\x00') ||
            folder.contains('\x00') ||
            n.content.trim().isEmpty) {
          errors.add(file.name);
          continue;
        }
        if (!seen.add((folder, sha256.convert(content).toString()))) {
          duplicates++;
          continue;
        }
        if (notes.length >= 2000 || (textRemaining -= content.length) < 0) {
          throw TransferException.tooLarge;
        }
        final refs = <String, Uint8List>{};
        for (final image in n.images.entries) {
          refs[image.key] = images.putIfAbsent(image.key, () {
            if ((imageRemaining -= image.value.length) < 0) throw TransferException.tooLarge;
            return image.value;
          });
        }
        notes.add(
          TransferNote(
            content: n.content,
            folder: folder.isEmpty ? null : folder,
            mode: n.mode,
            starred: n.starred,
            pinned: n.pinned,
            images: refs,
          ),
        );
      }
    } catch (_) {
      if (textRemaining < 0 || imageRemaining < 0 || notes.length >= 2000) {
        throw TransferException.tooLarge;
      }
      errors.add(file.name);
    }
    if (watch.elapsedMilliseconds >= 80 || i + 1 == files.length) {
      progress.send(i + 1);
      watch.reset();
    }
  }
  return ImportPlan(notes: notes, duplicates: duplicates, errors: errors);
}

Map<String, Object?> transferFields(TransferNote n) => {
  'content': n.content,
  'folder': n.folder,
  'mode': n.mode,
  'starred': n.starred,
  'pinned': n.pinned,
};

String _quoted(Object? field) {
  var text = field?.toString() ?? '';
  if (text.startsWith("'") || RegExp(r'^[\t\r\n]|^\s*[=+@-]').hasMatch(text)) text = "'$text";
  return '"${text.replaceAll('"', '""')}"';
}

Uint8List _encode(List<TransferNote> notes, TransferFormat format) {
  if (format == TransferFormat.enex) return writeEnex(notes);
  if (format == TransferFormat.json || format == TransferFormat.csv) {
    final rows = notes.map((note) => {'title': note.title, ...transferFields(note)});
    final bytes = format == TransferFormat.json
        ? utf8.encode(jsonEncode({'version': 1, 'notes': rows.toList()}))
        : utf8.encode(
            '\ufefftitle,content,folder,mode,starred,pinned\r\n${rows.map((row) => row.values.map(_quoted).join(',')).join('\r\n')}\r\n',
          );
    if (bytes.length > 12 * _mb) throw TransferException.tooLarge;
    return bytes;
  }
  return createNoteArchive(notes, format);
}

Uint8List encodeTransferBatch(
  List<TransferNote> notes,
  Set<TransferFormat> formats, {
  SendPort? progress,
}) {
  if (notes.isEmpty || formats.isEmpty) throw TransferException.empty;
  if (formats.length == 1) return _encode(notes, formats.single);
  final archive = Archive();
  archive.add(
    ArchiveFile.bytes(
      _bundle,
      utf8.encode(jsonEncode({'version': 1, 'formats': formats.map((f) => f.name).toList()})),
    ),
  );
  var remaining = 64 * _mb;
  for (final (i, format) in formats.indexed) {
    final data = _encode(notes, format);
    if ((remaining -= data.length) < 0) throw TransferException.tooLarge;
    archive.add(ArchiveFile.bytes(_filenames[format]!, data));
    progress?.send(i + 1);
  }
  final result = ZipEncoder().encodeBytes(archive, level: 0);
  if (result.length > 64 * _mb) throw TransferException.tooLarge;
  return result;
}
