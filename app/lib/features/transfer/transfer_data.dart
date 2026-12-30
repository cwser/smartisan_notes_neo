import 'dart:typed_data';

enum TransferFormat { backup, markdown, text, html, json, csv, enex }

enum TransferException { empty, tooLarge, missingImage, busy }

class TransferNote {
  const TransferNote({
    required this.content,
    this.folder,
    this.mode,
    this.starred = false,
    this.pinned = false,
    this.images = const {},
  });

  final String content;
  final String? folder;
  final String? mode;
  final bool starred;
  final bool pinned;
  final Map<String, Uint8List> images;

  String get title {
    final start = content.trimLeft();
    final newline = start.indexOf('\n');
    final first = newline == -1 ? start : start.substring(0, newline);
    final line = first.replaceFirst(RegExp(r'^#{1,6}\s+'), '').trim();
    return line.isEmpty ? 'Note' : String.fromCharCodes(line.runes.take(80));
  }
}

class ImportPlan {
  const ImportPlan({required this.notes, this.duplicates = 0, this.errors = const []});
  final List<TransferNote> notes;
  final int duplicates;
  final List<String> errors;
}

class ImportResult {
  const ImportResult({required this.imported, required this.skipped, required this.failed});
  final int imported;
  final int skipped;
  final int failed;
}

String? imageMime(Uint8List bytes) {
  bool starts(List<int> prefix, [int offset = 0]) {
    if (bytes.length < offset + prefix.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (bytes[i + offset] != prefix[i]) return false;
    }
    return true;
  }

  if (starts(const [137, 80, 78, 71, 13, 10, 26, 10])) return 'image/png';
  if (starts(const [255, 216, 255])) return 'image/jpeg';
  if (starts(const [71, 73, 70, 56, 55, 97]) || starts(const [71, 73, 70, 56, 57, 97])) {
    return 'image/gif';
  }
  if (starts(const [82, 73, 70, 70]) && starts(const [87, 69, 66, 80], 8)) return 'image/webp';
  return null;
}
