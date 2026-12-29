import 'package:flutter/material.dart';

import '../../theme/smartisan_theme.dart';

enum RichBlockKind {
  paragraph,
  heading,
  bullet,
  quote,
  todo,
  divider,
  image,
}

class BoldSpanRange {
  const BoldSpanRange(this.start, this.end);

  final int start;
  final int end;

  int get length => end - start;
  bool get isValid => end > start;
}

class RichTextBlockController extends TextEditingController {
  RichTextBlockController({
    super.text,
    required this.palette,
    required this.fontScale,
    required this.kind,
    required this.checked,
    required this.headingLevel,
    List<BoldSpanRange>? boldSpans,
  }) : boldSpans = List<BoldSpanRange>.from(boldSpans ?? const []);

  SmartisanPalette palette;
  double fontScale;
  RichBlockKind kind;
  bool checked;
  int headingLevel;
  List<BoldSpanRange> boldSpans;

  String get cleanText => text;

  int cleanOffset(int rawOffset) => rawOffset.clamp(0, text.length);

  double get ruledLineHeight => fontScale <= 1.0 ? 42.0 : 42.0 * fontScale;

  TextStyle resolveBaseStyle() {
    switch (kind) {
      case RichBlockKind.heading:
        final size = (headingLevel == 1 ? 18.0 : (headingLevel == 2 ? 17.0 : 16.5)) * fontScale;
        return TextStyle(
          color: palette.listTitle,
          fontSize: size,
          fontWeight: FontWeight.w700,
          height: ruledLineHeight / size,
        );
      case RichBlockKind.quote:
        final size = SmartisanMetrics.detailQuoteSize * fontScale;
        return TextStyle(
          color: palette.quoteText,
          fontSize: size,
          height: ruledLineHeight / size,
        );
      case RichBlockKind.todo:
        final size = SmartisanMetrics.detailBodySize * fontScale;
        return TextStyle(
          color: checked ? palette.timeText : palette.bodyText,
          fontSize: size,
          height: ruledLineHeight / size,
          decoration: checked ? TextDecoration.lineThrough : null,
          decorationColor: palette.timeText,
        );
      default:
        final size = SmartisanMetrics.detailBodySize * fontScale;
        return TextStyle(
          color: palette.bodyText,
          fontSize: size,
          height: ruledLineHeight / size,
        );
    }
  }

  StrutStyle resolveStrutStyle() {
    final style = resolveBaseStyle();
    return StrutStyle(
      fontSize: style.fontSize,
      height: style.height,
      forceStrutHeight: true,
    );
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final base = resolveBaseStyle();
    final raw = text;
    final composing = value.composing;
    if (boldSpans.isEmpty || (withComposing && composing.isValid && !composing.isCollapsed)) {
      return super.buildTextSpan(
        context: context,
        style: base,
        withComposing: withComposing,
      );
    }

    final normalized = normalizeBoldSpans(boldSpans, raw.length);
    final children = <InlineSpan>[];
    var cursor = 0;

    for (final span in normalized) {
      final s = span.start.clamp(0, raw.length);
      final e = span.end.clamp(0, raw.length);
      if (s > cursor) {
        children.add(TextSpan(text: raw.substring(cursor, s), style: base));
      }
      if (e > s) {
        children.add(
          TextSpan(
            text: raw.substring(s, e),
            style: base.copyWith(
              fontWeight: FontWeight.w700,
              color: kind == RichBlockKind.todo && checked
                  ? palette.timeText
                  : (kind == RichBlockKind.quote ? palette.quoteText : palette.listTitle),
            ),
          ),
        );
      }
      cursor = e;
    }

    if (cursor < raw.length) {
      children.add(TextSpan(text: raw.substring(cursor), style: base));
    }

    return TextSpan(style: base, children: children);
  }
}

class RichBlockNode {
  RichBlockNode({
    required this.id,
    required this.kind,
    this.centered = false,
    this.checked = false,
    this.headingLevel = 1,
    this.imageHash,
    this.imageCaption = '',
    this.showCaptionField = false,
    this.textCtrl,
    this.captionCtrl,
    this.focusNode,
    this.captionFocusNode,
    this.lastCleanText = '',
    this.pendingBold = false,
  });

  final String id;
  RichBlockKind kind;
  bool centered;
  bool checked;
  int headingLevel;
  String? imageHash;
  String imageCaption;
  bool showCaptionField;
  RichTextBlockController? textCtrl;
  TextEditingController? captionCtrl;
  FocusNode? focusNode;
  FocusNode? captionFocusNode;
  String lastCleanText;
  bool pendingBold;

  bool get isTextBlock => kind != RichBlockKind.image && kind != RichBlockKind.divider;

  void dispose() {
    textCtrl?.dispose();
    captionCtrl?.dispose();
    focusNode?.dispose();
    captionFocusNode?.dispose();
  }
}

List<BoldSpanRange> normalizeBoldSpans(List<BoldSpanRange> spans, int maxLen) {
  final valid = spans
      .map((s) => BoldSpanRange(s.start.clamp(0, maxLen), s.end.clamp(0, maxLen)))
      .where((s) => s.isValid)
      .toList()
    ..sort((a, b) => a.start.compareTo(b.start));

  if (valid.isEmpty) return const [];
  final merged = <BoldSpanRange>[valid.first];
  for (var i = 1; i < valid.length; i++) {
    final prev = merged.last;
    final cur = valid[i];
    if (cur.start <= prev.end) {
      merged[merged.length - 1] = BoldSpanRange(
        prev.start,
        cur.end > prev.end ? cur.end : prev.end,
      );
    } else {
      merged.add(cur);
    }
  }
  return merged;
}

List<BoldSpanRange> adjustBoldSpansForEdit({
  required List<BoldSpanRange> existing,
  required String oldText,
  required String newText,
  required bool pendingBold,
}) {
  if (oldText == newText) return existing;

  var prefix = 0;
  final minLen = oldText.length < newText.length ? oldText.length : newText.length;
  while (prefix < minLen && oldText.codeUnitAt(prefix) == newText.codeUnitAt(prefix)) {
    prefix++;
  }

  var suffix = 0;
  while (suffix < (oldText.length - prefix) &&
      suffix < (newText.length - prefix) &&
      oldText.codeUnitAt(oldText.length - 1 - suffix) ==
          newText.codeUnitAt(newText.length - 1 - suffix)) {
    suffix++;
  }

  final oldEditEnd = oldText.length - suffix;
  final newEditEnd = newText.length - suffix;
  final delta = newText.length - oldText.length;
  final insertedLen = newEditEnd - prefix;

  final updated = <BoldSpanRange>[];
  var coveredBySpan = false;

  for (final s in existing) {
    if (s.end <= prefix) {
      if (s.end == prefix && insertedLen > 0 && pendingBold) {
        updated.add(BoldSpanRange(s.start, newEditEnd));
        coveredBySpan = true;
      } else {
        updated.add(s);
      }
    } else if (s.start >= oldEditEnd) {
      updated.add(BoldSpanRange(s.start + delta, s.end + delta));
    } else if (s.start <= prefix && s.end >= oldEditEnd) {
      final nextEnd = s.end + delta;
      if (nextEnd > s.start) {
        updated.add(BoldSpanRange(s.start, nextEnd));
        coveredBySpan = true;
      }
    } else if (s.start < prefix && s.end > prefix && s.end < oldEditEnd) {
      if (prefix > s.start) {
        updated.add(BoldSpanRange(s.start, prefix));
      }
    } else if (s.start >= prefix && s.start < oldEditEnd && s.end > oldEditEnd) {
      final nextEnd = s.end + delta;
      if (nextEnd > newEditEnd) {
        updated.add(BoldSpanRange(newEditEnd, nextEnd));
      }
    }
  }

  if (insertedLen > 0 && pendingBold && !coveredBySpan) {
    updated.add(BoldSpanRange(prefix, newEditEnd));
  }

  return normalizeBoldSpans(updated, newText.length);
}

bool isRangeBold(List<BoldSpanRange> spans, int start, int end) {
  if (spans.isEmpty) return false;
  if (end <= start) {
    for (final s in spans) {
      if (start > s.start && start <= s.end) return true;
      if (start == 0 && s.start == 0 && s.end > 0) return true;
    }
    return false;
  }
  var covered = start;
  for (final s in normalizeBoldSpans(spans, end)) {
    if (s.end <= covered) continue;
    if (s.start > covered) return false;
    covered = s.end;
    if (covered >= end) return true;
  }
  return covered >= end;
}

List<BoldSpanRange> toggleBoldRange(
  List<BoldSpanRange> spans,
  int start,
  int end,
  int textLen,
) {
  if (end <= start) return spans;
  final norm = normalizeBoldSpans(spans, textLen);
  if (isRangeBold(norm, start, end)) {
    final result = <BoldSpanRange>[];
    for (final s in norm) {
      if (s.end <= start || s.start >= end) {
        result.add(s);
      } else {
        if (s.start < start) result.add(BoldSpanRange(s.start, start));
        if (s.end > end) result.add(BoldSpanRange(end, s.end));
      }
    }
    return normalizeBoldSpans(result, textLen);
  }
  return normalizeBoldSpans([...norm, BoldSpanRange(start, end)], textLen);
}

({String clean, List<BoldSpanRange> boldSpans}) parseInlineBold(String raw) {
  final re = RegExp(r'\*\*([^*\n]+)\*\*');
  final buf = StringBuffer();
  final spans = <BoldSpanRange>[];
  var cursor = 0;

  for (final m in re.allMatches(raw)) {
    if (m.start > cursor) {
      buf.write(raw.substring(cursor, m.start));
    }
    final inner = m.group(1)!;
    final start = buf.length;
    buf.write(inner);
    spans.add(BoldSpanRange(start, buf.length));
    cursor = m.end;
  }
  if (cursor < raw.length) {
    buf.write(raw.substring(cursor));
  }
  final clean = buf.toString();
  return (clean: clean, boldSpans: normalizeBoldSpans(spans, clean.length));
}

String serializeInlineBold(String clean, List<BoldSpanRange> spans) {
  final norm = normalizeBoldSpans(spans, clean.length);
  if (norm.isEmpty) return clean;
  final buf = StringBuffer();
  var cursor = 0;
  for (final s in norm) {
    if (s.start > cursor) {
      buf.write(clean.substring(cursor, s.start));
    }
    buf.write('**');
    buf.write(clean.substring(s.start, s.end));
    buf.write('**');
    cursor = s.end;
  }
  if (cursor < clean.length) {
    buf.write(clean.substring(cursor));
  }
  return buf.toString();
}

final RegExp _kImageLineRe = RegExp(r'^!\[([^\]]*)\]\(attachment://([a-fA-F0-9]{64})\)$');

class ParsedRichBlock {
  const ParsedRichBlock({
    required this.kind,
    this.text = '',
    this.boldSpans = const [],
    this.centered = false,
    this.checked = false,
    this.headingLevel = 1,
    this.imageHash,
    this.imageCaption = '',
  });

  final RichBlockKind kind;
  final String text;
  final List<BoldSpanRange> boldSpans;
  final bool centered;
  final bool checked;
  final int headingLevel;
  final String? imageHash;
  final String imageCaption;
}

List<ParsedRichBlock> parseMarkdownToBlocks(String markdown) {
  if (markdown.isEmpty) {
    return const [ParsedRichBlock(kind: RichBlockKind.paragraph)];
  }
  final lines = markdown.split('\n');
  final blocks = <ParsedRichBlock>[];

  for (final rawLine in lines) {
    var line = rawLine;
    final trimmed = line.trim();

    final imgMatch = _kImageLineRe.firstMatch(trimmed);
    if (imgMatch != null) {
      blocks.add(
        ParsedRichBlock(
          kind: RichBlockKind.image,
          imageCaption: imgMatch.group(1) ?? '',
          imageHash: imgMatch.group(2)!,
        ),
      );
      continue;
    }

    if (trimmed == '---' || trimmed == '***') {
      blocks.add(const ParsedRichBlock(kind: RichBlockKind.divider));
      continue;
    }

    var centered = false;
    if (line.startsWith('[居中] ')) {
      centered = true;
      line = line.substring(5);
    }

    if (line.startsWith('- [ ] ')) {
      final p = parseInlineBold(line.substring(6));
      blocks.add(
        ParsedRichBlock(
          kind: RichBlockKind.todo,
          text: p.clean,
          boldSpans: p.boldSpans,
          checked: false,
          centered: centered,
        ),
      );
    } else if (line.startsWith('- [x] ') || line.startsWith('- [X] ')) {
      final p = parseInlineBold(line.substring(6));
      blocks.add(
        ParsedRichBlock(
          kind: RichBlockKind.todo,
          text: p.clean,
          boldSpans: p.boldSpans,
          checked: true,
          centered: centered,
        ),
      );
    } else if (line.startsWith('- ')) {
      final p = parseInlineBold(line.substring(2));
      blocks.add(
        ParsedRichBlock(
          kind: RichBlockKind.bullet,
          text: p.clean,
          boldSpans: p.boldSpans,
          centered: centered,
        ),
      );
    } else if (line.startsWith('> ')) {
      final p = parseInlineBold(line.substring(2));
      blocks.add(
        ParsedRichBlock(
          kind: RichBlockKind.quote,
          text: p.clean,
          boldSpans: p.boldSpans,
          centered: centered,
        ),
      );
    } else if (line.startsWith('### ')) {
      final p = parseInlineBold(line.substring(4));
      blocks.add(
        ParsedRichBlock(
          kind: RichBlockKind.heading,
          headingLevel: 3,
          text: p.clean,
          boldSpans: p.boldSpans,
          centered: centered,
        ),
      );
    } else if (line.startsWith('## ')) {
      final p = parseInlineBold(line.substring(3));
      blocks.add(
        ParsedRichBlock(
          kind: RichBlockKind.heading,
          headingLevel: 2,
          text: p.clean,
          boldSpans: p.boldSpans,
          centered: centered,
        ),
      );
    } else if (line.startsWith('# ')) {
      final p = parseInlineBold(line.substring(2));
      blocks.add(
        ParsedRichBlock(
          kind: RichBlockKind.heading,
          headingLevel: 1,
          text: p.clean,
          boldSpans: p.boldSpans,
          centered: centered,
        ),
      );
    } else {
      final p = parseInlineBold(line);
      blocks.add(
        ParsedRichBlock(
          kind: RichBlockKind.paragraph,
          text: p.clean,
          boldSpans: p.boldSpans,
          centered: centered,
        ),
      );
    }
  }

  if (blocks.isEmpty) {
    return const [ParsedRichBlock(kind: RichBlockKind.paragraph)];
  }
  return blocks;
}

String serializeBlocksToMarkdown(List<RichBlockNode> blocks) {
  final lines = <String>[];
  for (final b in blocks) {
    if (b.kind == RichBlockKind.image && b.imageHash != null) {
      final cap = (b.captionCtrl?.text ?? b.imageCaption)
          .replaceAll('\n', ' ')
          .replaceAll(']', '')
          .trim();
      lines.add('![$cap](attachment://${b.imageHash})');
      continue;
    }
    if (b.kind == RichBlockKind.divider) {
      lines.add('---');
      continue;
    }

    final clean = b.textCtrl?.text ?? '';
    final spans = b.textCtrl?.boldSpans ?? const <BoldSpanRange>[];
    final body = serializeInlineBold(clean, spans);
    final centerPrefix = b.centered ? '[居中] ' : '';

    switch (b.kind) {
      case RichBlockKind.heading:
        final hashes = '#' * b.headingLevel.clamp(1, 3);
        lines.add('$centerPrefix$hashes $body');
        break;
      case RichBlockKind.bullet:
        lines.add('$centerPrefix- $body');
        break;
      case RichBlockKind.quote:
        lines.add('$centerPrefix> $body');
        break;
      case RichBlockKind.todo:
        final mark = b.checked ? 'x' : ' ';
        lines.add('$centerPrefix- [$mark] $body');
        break;
      default:
        lines.add('$centerPrefix$body');
        break;
    }
  }
  return lines.join('\n');
}
