part of 'ai_files.dart';

const _palette = office.OfficePalette(
  primary: '253E56',
  primaryLight: 'E5EEF6',
  accent: 'C88244',
  tableHeader: '28536B',
  tableBand: 'F2F6F8',
  rule: 'C0D0DA',
);
const _theme = office.OfficeDocumentTheme(palette: _palette);

Uint8List _word(List<_Block> blocks) {
  final doc = office.DocxDocumentBuilder(theme: _theme);
  for (final b in blocks) {
    if (b.grid != null) {
      doc.table(b.grid!);
      doc.spacer();
    } else if (b.level > 0) {
      doc.heading(b.text, level: b.level);
    } else if (b.quote) {
      doc.note(b.text);
    } else if (b.bullet) {
      doc.bulletList([b.text]);
    } else {
      doc.paragraph(b.text, fontSizeHalfPoints: 22);
    }
  }
  return doc.build();
}

final _literalNumber = RegExp(r'^-?(?:0|[1-9]\d*)(?:\.\d+)?$');

Object _cell(String value) {
  // Keep identifiers with leading zeros, long numbers and formula-like strings as literals.
  if (value.length <= 15 && _literalNumber.hasMatch(value)) return num.parse(value);
  if (value.length > 32767) throw const FormatException('表格单元格过长，请拆分后导出');
  return value;
}

Uint8List _workbook(List<_Block> blocks) {
  final book = office.XlsxWorkbookBuilder(theme: _theme);
  final header = book.style(bold: true, color: 'FFFFFF', fillRgb: _palette.tableHeader, wrap: true);
  final body = book.style(color: '243746', wrap: true);
  final alternate = book.style(color: '243746', fillRgb: _palette.tableBand, wrap: true);
  void write(String name, _Grid grid) {
    final sheet = book.addSheet(name)..freezeRows = 1;
    final widths = <int, int>{};
    for (final (row, values) in grid.indexed) {
      sheet.addRow(
        row == 0 ? values : values.map(_cell).toList(),
        style: row == 0
            ? header
            : row.isOdd
            ? body
            : alternate,
      );
      if (row == 0) sheet.rowHeight(0, 26);
      for (final (column, value) in values.indexed) {
        final units = value.runes.fold(0, (n, r) => n + (r >= 256 ? 2 : 1));
        widths[column] = max(widths[column] ?? 0, units);
      }
    }
    widths.forEach((i, n) => sheet.colWidth(i, (n + 5).clamp(14, 70).toDouble()));
  }

  final prose = <List<String>>[];
  var count = 0;
  for (final block in blocks) {
    if (block.grid != null) {
      write('Table ${++count}', block.grid!);
    } else {
      prose.add(block.text.split('\t'));
    }
  }
  if (prose.isNotEmpty) {
    write('Notes', prose);
  }
  return book.build();
}

// Wide scripts occupy about twice as much space as Latin characters. Split
// oversized paragraphs before handing them to fixed-size slide and page boxes.
Iterable<String> _chunks(String text, int width) sync* {
  var used = 0;
  final buffer = StringBuffer();
  for (final rune in text.runes) {
    final advance = rune > 255 ? 2 : 1;
    if (used + advance > width) {
      yield buffer.toString();
      buffer.clear();
      used = 0;
    }
    buffer.writeCharCode(rune);
    used += advance;
  }
  if (buffer.isNotEmpty) yield buffer.toString();
}

Uint8List _presentation(List<_Block> blocks) {
  final deck = office.PptxDeckBuilder(theme: _theme, showSlideNumber: true);
  var title = '';
  final points = <String>[];
  var lineCount = 0;
  var needsTitle = false;
  void flush() {
    if (points.isNotEmpty) {
      deck.addTitleBodySlide(title: title, bullets: points);
      points.clear();
      lineCount = 0;
      needsTitle = false;
    }
  }

  void addPoint(String text) {
    for (final fragment in _chunks(text, 288)) {
      final lines = _chunks(fragment, 72).length;
      if (lineCount + lines > 10 || points.length == 7) flush();
      points.add(fragment);
      lineCount += lines;
    }
  }

  for (final (i, b) in blocks.indexed) {
    final grid = b.grid;
    if (b.level > 0) {
      flush();
      if (needsTitle) deck.addCoverSlide(title: title, accentRail: true);
      final parts = _chunks(b.text, 62).toList();
      title = parts.first;
      needsTitle = true;
      if (i == 0 && b.level == 1 && parts.length == 1 && title.runes.length <= 32) {
        deck.addCoverSlide(title: title, accentRail: true);
        needsTitle = false;
      }
      for (final continuation in parts.skip(1)) {
        addPoint(continuation);
      }
    } else if (grid != null) {
      flush();
      needsTitle = false;
      final columns = grid.first.length;
      if (columns > 8 || grid.expand((r) => r).any((s) => s.length > 90 ~/ columns)) {
        for (final row in grid) {
          addPoint(row.join('  ·  '));
        }
        flush();
      } else {
        for (var r = 1; r < max(2, grid.length); r += 8) {
          deck.addTableSlide(title: title, rows: [grid.first, ...grid.skip(r).take(8)]);
        }
      }
    } else {
      addPoint(b.text);
    }
  }
  flush();
  if (needsTitle) deck.addCoverSlide(title: title, accentRail: true);
  return deck.build();
}

Future<Uint8List> _pdf(List<_Block> blocks, ByteData data) async {
  final face = pw.Font.ttf(data);
  final doc = pw.Document(
    theme: pw.ThemeData.withFont(base: face, bold: face, italic: face, boldItalic: face),
  );
  const ink = PdfColor.fromInt(0xff253e56);
  const grey = PdfColor.fromInt(0xff667688);
  final widgets = <pw.Widget>[];
  void paragraph(String text, {int level = 0, bool quote = false}) {
    final size = level == 1
        ? 21.0
        : level > 0
        ? 15.0
        : 11.0;
    for (final chunk in _chunks(text, level == 0 ? 950 : 360)) {
      widgets.add(
        pw.Padding(
          padding: pw.EdgeInsets.only(top: level > 0 ? 12 : 0, left: quote ? 14 : 0, bottom: 8),
          child: pw.Text(
            chunk,
            style: pw.TextStyle(
              font: face,
              fontSize: size,
              lineSpacing: 3,
              color: level > 0
                  ? ink
                  : quote
                  ? grey
                  : PdfColors.black,
            ),
          ),
        ),
      );
    }
  }

  for (final b in blocks) {
    final grid = b.grid;
    if (grid == null) {
      paragraph(b.bullet ? '• ${b.text}' : b.text, level: b.level, quote: b.quote);
    } else if (grid.first.length > 10 ||
        grid.expand((row) => row).any((s) => s.length > 700 ~/ grid.first.length)) {
      for (final row in grid) {
        paragraph(row.join('  ·  '));
      }
    } else {
      widgets.add(
        pw.TableHelper.fromTextArray(
          data: grid,
          defaultColumnWidth: const pw.FlexColumnWidth(),
          cellStyle: pw.TextStyle(font: face, fontSize: 10),
          headerStyle: pw.TextStyle(font: face, fontSize: 10, color: PdfColors.white),
          headerDecoration: const pw.BoxDecoration(color: ink),
          headerAlignment: pw.Alignment.centerLeft,
          oddRowDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xfff2f6f8)),
          cellPadding: const pw.EdgeInsets.all(7),
          border: null,
        ),
      );
      widgets.add(pw.SizedBox(height: 12));
    }
  }
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(46),
      maxPages: 500,
      footer: (ctx) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          '${ctx.pageNumber} / ${ctx.pagesCount}',
          style: pw.TextStyle(font: face, fontSize: 9, color: grey),
        ),
      ),
      build: (_) => widgets,
    ),
  );
  return doc.save();
}
