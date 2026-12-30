part of 'import_files.dart';

const _enexLimit = 64 * 1024 * 1024;
const _imageLimit = 16 * 1024 * 1024;
final _enexAttachment = RegExp(r'!\[([^\]\n]*)\]\(attachment://([a-fA-F0-9]{64})\)');
final _enexCheck = RegExp(r'^\s*[-*+] \[([xX ])\](?:\s+|$)');
final _enexHeading = RegExp(r'^(#{1,6})[ \t]+');

XmlElement _xmlRoot(String xml, String expected) {
  // Use fixed named entities only. ENEX files normally include a DOCTYPE;
  // the XML reader never loads the remote DTD.
  if (xml.contains('<!ENTITY')) throw const FormatException();
  if ('<'.allMatches(xml).take(200001).length > 200000) throw TransferException.tooLarge;
  final root = XmlDocument.parse(
    xml.trim(),
    entityMapping: const XmlDefaultEntityMapping.html5(),
    validateAttributes: true,
  ).rootElement;
  if (root.localName != expected) throw const FormatException();
  return root;
}

List<TransferNote> readEnex(Uint8List bytes, {void Function(String title)? onSkipped}) {
  if (bytes.length > _enexLimit) throw TransferException.tooLarge;
  final root = _xmlRoot(_decode(bytes), 'en-export');
  final notes = <TransferNote>[];
  var count = 0;
  var remaining = 24 * 1024 * 1024;
  for (final item in root.findElements('note')) {
    if (++count > _maxNotes) throw TransferException.tooLarge;
    final title = item.getElement('title')?.innerText.trim() ?? '';
    try {
      final note = _enexNote(item, title);
      if ((remaining -= utf8.encode(note.content).length) < 0) throw TransferException.tooLarge;
      notes.add(note);
    } on FormatException {
      if (onSkipped == null) rethrow;
      onSkipped(title.isEmpty ? '#$count' : String.fromCharCodes(title.runes.take(80)));
    }
  }
  if (count == 0) throw const FormatException();
  return notes;
}

TransferNote _enexNote(XmlElement note, String title) {
  final enml = note.getElement('content')?.innerText ?? '';
  if (enml.length > 8 * 1024 * 1024) throw TransferException.tooLarge;
  final body = _xmlRoot(enml, 'en-note');
  if (body.findAllElements('en-crypt').isNotEmpty) throw const FormatException();
  final resources = <String, Uint8List>{};
  for (final resource in note.findElements('resource')) {
    final data = resource.getElement('data');
    if (data == null || data.getAttribute('encoding') != 'base64') throw const FormatException();
    final encoded = data.innerText.replaceAll(RegExp(r'\s+'), '');
    if (encoded.length > ((_imageLimit + 2) ~/ 3) * 4) throw TransferException.tooLarge;
    final bytes = base64Decode(encoded);
    if (bytes.length > _imageLimit) throw TransferException.tooLarge;
    if (imageMime(bytes) == null) throw const FormatException();
    // ENML addresses resources by MD5. Local notes always use SHA-256.
    resources[md5.convert(bytes).toString()] = bytes;
  }
  final images = <String, Uint8List>{};
  final hashes = <String, String>{};
  final nodes = body.descendantElements
      .where((e) => e.localName == 'en-media' || e.localName == 'en-todo')
      .toList();
  if (nodes.length > 10000) throw TransferException.tooLarge;
  for (final node in nodes) {
    if (node.localName == 'en-todo') {
      final checked = _checked(node.getAttribute('checked'));
      node.replace(XmlText(checked ? '- [x] ' : '- [ ] '));
      continue;
    }
    final id = node.getAttribute('hash')?.toLowerCase();
    final data = resources[id];
    if (data == null || id == null) throw const FormatException();
    final hash = hashes.putIfAbsent(id, () => sha256.convert(data).toString());
    images[hash] = data;
    final alt = (node.getAttribute('alt') ?? '').replaceAll(RegExp(r'[\r\n\]]'), '');
    node.replace(XmlText('![$alt](attachment://$hash)'));
  }
  final htmlBody = html.parse(body.toXmlString()).body!;
  final text = _render(htmlBody, 0).trim();
  final firstTag = note.findElements('tag').firstOrNull?.innerText;
  final result = _record({'content': text, 'title': title, 'mode': 'markdown', 'folder': firstTag});
  if (result.content.trim().isEmpty) throw const FormatException();
  if (utf8.encode(result.content).length > _maxContent) throw TransferException.tooLarge;
  return TransferNote(
    content: result.content,
    folder: result.folder,
    mode: result.mode,
    images: images,
  );
}

String _escapeXml(String text) {
  if (RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\ufffe\uffff]').hasMatch(text)) {
    throw const FormatException();
  }
  return const XmlDefaultEntityMapping.xml().encodeText(text);
}

Uint8List writeEnex(List<TransferNote> notes) {
  if (notes.isEmpty) throw TransferException.empty;
  if (notes.length > _maxNotes) throw TransferException.tooLarge;
  final now = DateTime.now()
      .toUtc()
      .toIso8601String()
      .split('.')
      .first
      .replaceAll(RegExp('[-:]'), '');
  final out = BytesBuilder(copy: false);
  void add(String xml) {
    final chunk = utf8.encode(xml);
    if (out.length + chunk.length > _enexLimit) throw TransferException.tooLarge;
    out.add(chunk);
  }

  add(
    '<?xml version="1.0" encoding="UTF-8"?>\n'
    '<!DOCTYPE en-export SYSTEM "http://xml.evernote.com/pub/evernote-export3.dtd">\n'
    '<en-export export-date="${now}Z" application="Smartisan Notes Neo" version="1.0">\n',
  );
  for (final note in notes) {
    if (utf8.encode(note.content).length > _maxContent) throw TransferException.tooLarge;
    final embedded = <String, (String, String)>{};
    final title = note.title.contains('attachment://') ? 'Note' : note.title;
    add(
      '<note><title>${_escapeXml(title)}</title><content><![CDATA['
      '<?xml version="1.0" encoding="UTF-8"?>'
      '<!DOCTYPE en-note SYSTEM "http://xml.evernote.com/pub/enml2.dtd"><en-note>',
    );
    for (final raw in LineSplitter.split(note.content)) {
      final check = _enexCheck.firstMatch(raw);
      final heading = _enexHeading.firstMatch(raw);
      final tag = heading == null ? 'div' : 'h${heading[1]!.length}';
      final line = raw.substring(check?.end ?? heading?.end ?? 0);
      final block = StringBuffer('<$tag>');
      if (check != null) {
        block.write('<en-todo checked="${check[1] != ' '}"/>');
      } else if (line.isEmpty) {
        block.write('<br/>');
      }
      var start = 0;
      for (final ref in _enexAttachment.allMatches(line)) {
        block.write(_escapeXml(line.substring(start, ref.start)));
        final hash = ref[2]!.toLowerCase();
        final (id, mime) = embedded.putIfAbsent(hash, () {
          final bytes = note.images[hash];
          if (bytes == null) throw TransferException.missingImage;
          if (bytes.length > _imageLimit) throw TransferException.tooLarge;
          final type = imageMime(bytes);
          if (type == null || sha256.convert(bytes).toString() != hash) {
            throw TransferException.missingImage;
          }
          return (md5.convert(bytes).toString(), type);
        });
        final alt = const HtmlEscape().convert(ref[1]!);
        block.write('<en-media hash="$id" type="$mime" alt="$alt"/>');
        start = ref.end;
      }
      block.write(_escapeXml(line.substring(start)));
      block.write('</$tag>');
      add(block.toString().replaceAll(']]>', ']]&gt;'));
    }
    add('</en-note>]]></content>');
    if (note.folder?.trim().isNotEmpty == true) add('<tag>${_escapeXml(note.folder!)}</tag>');
    for (final entry in embedded.entries) {
      final bytes = note.images[entry.key]!;
      if (out.length + ((bytes.length + 2) ~/ 3) * 4 > _enexLimit) throw TransferException.tooLarge;
      add(
        '<resource><data encoding="base64">${base64Encode(bytes)}</data>'
        '<mime>${entry.value.$2}</mime></resource>',
      );
    }
    add('</note>\n');
  }
  add('</en-export>');
  return out.takeBytes();
}
