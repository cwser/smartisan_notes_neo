import 'package:flutter/material.dart';

import '../../theme/smartisan_theme.dart';
import 'editor_surfaces.dart';

enum RichBlockKind {
  paragraph,
  heading,
  bullet,
  ordered,
  quote,
  todo,
  code,
  toggle,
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

  double get ruledLineHeight => editorLineHeight(fontScale);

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
      case RichBlockKind.code:
        final size = 13.5 * fontScale;
        return TextStyle(
          color: palette.bodyText,
          fontFamily: 'monospace',
          fontSize: size,
          height: 1.55,
        );
      case RichBlockKind.toggle:
        final size = SmartisanMetrics.detailBodySize * fontScale;
        return TextStyle(
          color: palette.listTitle,
          fontSize: size,
          fontWeight: FontWeight.w600,
          height: ruledLineHeight / size,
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

  static final _inlineRichRe = RegExp(
    r'==([^=\n]+)==|~~([^~\n]+)~~|`([^`\n]+)`|\*([^*\n]+)\*|\[\[([^\[\]\n]+)\]\]|(?<!\S)#[\u4e00-\u9fffA-Za-z0-9_/\-]+',
  );

  List<InlineSpan> _styleRichFragment(String text, TextStyle style) {
    if (kind == RichBlockKind.code || text.isEmpty) {
      return [TextSpan(text: text, style: style)];
    }
    final out = <InlineSpan>[];
    var pos = 0;
    for (final m in _inlineRichRe.allMatches(text)) {
      if (m.start > pos) {
        out.add(TextSpan(text: text.substring(pos, m.start), style: style));
      }
      final full = m.group(0)!;
      final muted = style.copyWith(color: palette.timeText.withValues(alpha: .55));
      if (full.startsWith('==') && full.endsWith('==')) {
        final inner = m.group(1)!;
        final hlBg = palette.isDark ? const Color(0x55B88B2B) : const Color(0x66F5D76E);
        out.add(TextSpan(text: '==', style: muted.copyWith(fontSize: 1)));
        out.add(TextSpan(text: inner, style: style.copyWith(backgroundColor: hlBg)));
        out.add(TextSpan(text: '==', style: muted.copyWith(fontSize: 1)));
      } else if (full.startsWith('~~') && full.endsWith('~~')) {
        final inner = m.group(2)!;
        out.add(TextSpan(text: '~~', style: muted.copyWith(fontSize: 1)));
        out.add(
          TextSpan(
            text: inner,
            style: style.copyWith(
              color: palette.timeText,
              decoration: TextDecoration.lineThrough,
              decorationColor: palette.timeText,
            ),
          ),
        );
        out.add(TextSpan(text: '~~', style: muted.copyWith(fontSize: 1)));
      } else if (full.startsWith('`') && full.endsWith('`')) {
        final inner = m.group(3)!;
        out.add(TextSpan(text: '`', style: muted.copyWith(fontSize: 1)));
        out.add(
          TextSpan(
            text: inner,
            style: style.copyWith(
              fontFamily: 'monospace',
              fontSize: (style.fontSize ?? 16) * 0.88,
              backgroundColor: palette.bodyText.withValues(alpha: .08),
            ),
          ),
        );
        out.add(TextSpan(text: '`', style: muted.copyWith(fontSize: 1)));
      } else if (full.startsWith('*') && full.endsWith('*')) {
        final inner = m.group(4)!;
        out.add(TextSpan(text: '*', style: muted.copyWith(fontSize: 1)));
        out.add(TextSpan(text: inner, style: style.copyWith(fontStyle: FontStyle.italic)));
        out.add(TextSpan(text: '*', style: muted.copyWith(fontSize: 1)));
      } else if (full.startsWith('[[')) {
        out.add(
          TextSpan(
            text: full,
            style: style.copyWith(
              color: palette.linkBlue,
              decoration: TextDecoration.underline,
              decorationColor: palette.linkBlue.withValues(alpha: .6),
            ),
          ),
        );
      } else if (full.startsWith('#')) {
        out.add(
          TextSpan(
            text: full,
            style: style.copyWith(
              color: palette.markdownAccent,
              fontWeight: FontWeight.w500,
            ),
          ),
        );
      } else {
        out.add(TextSpan(text: full, style: style));
      }
      pos = m.end;
    }
    if (pos < text.length) {
      out.add(TextSpan(text: text.substring(pos), style: style));
    }
    return out;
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
    if (withComposing && composing.isValid && !composing.isCollapsed) {
      return super.buildTextSpan(
        context: context,
        style: base,
        withComposing: withComposing,
      );
    }
    if (boldSpans.isEmpty) {
      if (kind == RichBlockKind.code || !_inlineRichRe.hasMatch(raw)) {
        return super.buildTextSpan(
          context: context,
          style: base,
          withComposing: withComposing,
        );
      }
      return TextSpan(style: base, children: _styleRichFragment(raw, base));
    }

    final normalized = normalizeBoldSpans(boldSpans, raw.length);
    final children = <InlineSpan>[];
    var cursor = 0;

    for (final span in normalized) {
      final s = span.start.clamp(0, raw.length);
      final e = span.end.clamp(0, raw.length);
      if (s > cursor) {
        children.addAll(_styleRichFragment(raw.substring(cursor, s), base));
      }
      if (e > s) {
        final boldStyle = base.copyWith(
          fontWeight: FontWeight.w700,
          color: kind == RichBlockKind.todo && checked
              ? palette.timeText
              : (kind == RichBlockKind.quote ? palette.quoteText : palette.listTitle),
        );
        children.addAll(_styleRichFragment(raw.substring(s, e), boldStyle));
      }
      cursor = e;
    }

    if (cursor < raw.length) {
      children.addAll(_styleRichFragment(raw.substring(cursor), base));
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
    this.indent = 0,
    this.orderedIndex = 1,
    this.codeLanguage = '',
    this.toggleBody = '',
    this.toggleExpanded = false,
    this.imageHash,
    this.imageCaption = '',
    this.showCaptionField = false,
    this.textCtrl,
    this.captionCtrl,
    this.toggleBodyCtrl,
    this.focusNode,
    this.captionFocusNode,
    this.toggleBodyFocusNode,
    this.lastCleanText = '',
    this.pendingBold,
  });

  final String id;
  RichBlockKind kind;
  bool centered;
  bool checked;
  int headingLevel;
  int indent;
  int orderedIndex;
  String codeLanguage;
  String toggleBody;
  bool toggleExpanded;
  String? imageHash;
  String imageCaption;
  bool showCaptionField;
  RichTextBlockController? textCtrl;
  TextEditingController? captionCtrl;
  TextEditingController? toggleBodyCtrl;
  FocusNode? focusNode;
  FocusNode? captionFocusNode;
  FocusNode? toggleBodyFocusNode;
  String lastCleanText;
  bool? pendingBold;

  bool get isTextBlock => kind != RichBlockKind.image && kind != RichBlockKind.divider;

  void dispose() {
    textCtrl?.dispose();
    captionCtrl?.dispose();
    toggleBodyCtrl?.dispose();
    focusNode?.dispose();
    captionFocusNode?.dispose();
    toggleBodyFocusNode?.dispose();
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
  required bool? pendingBold,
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
  for (final span in existing) {
    if (span.start < prefix) {
      updated.add(BoldSpanRange(span.start, span.end.clamp(span.start, prefix)));
    }
    if (span.end > oldEditEnd) {
      updated.add(BoldSpanRange(span.start.clamp(oldEditEnd, span.end) + delta, span.end + delta));
    }
  }
  if (insertedLen > 0 && (pendingBold ?? isRangeBold(existing, prefix, oldEditEnd))) {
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

final RegExp _kInlineBoldRe = RegExp(r'\*\*([^*\n]+)\*\*');

({String clean, List<BoldSpanRange> boldSpans}) parseInlineBold(String raw) {
  final buf = StringBuffer();
  final spans = <BoldSpanRange>[];
  var cursor = 0;

  for (final m in _kInlineBoldRe.allMatches(raw)) {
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
  if (spans.isEmpty) return clean;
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
    this.indent = 0,
    this.orderedIndex = 1,
    this.codeLanguage = '',
    this.toggleBody = '',
    this.imageHash,
    this.imageCaption = '',
  });

  final RichBlockKind kind;
  final String text;
  final List<BoldSpanRange> boldSpans;
  final bool centered;
  final bool checked;
  final int headingLevel;
  final int indent;
  final int orderedIndex;
  final String codeLanguage;
  final String toggleBody;
  final String? imageHash;
  final String imageCaption;
}

final RegExp _kOrderedRe = RegExp(r'^(\d+)\.\s+(.*)$');
final RegExp _kDetailsOpenRe = RegExp(r'^<details>\s*<summary>(.*)</summary>$', caseSensitive: false);
final RegExp _kSummaryLineRe = RegExp(r'^<summary>(.*)</summary>$', caseSensitive: false);
final RegExp _kCenterHeadingRe = RegExp(
  r'''^<h([1-6])\s+align\s*=\s*["']center["']\s*>(.*)</h\1>$''',
  caseSensitive: false,
);
final RegExp _kCenterParagraphRe = RegExp(
  r'''^<p\s+align\s*=\s*["']center["']\s*>(.*)</p>$''',
  caseSensitive: false,
);
final RegExp _kCenterDivSingleRe = RegExp(
  r'''^<div\s+align\s*=\s*["']center["']\s*>(.*)</div>$''',
  caseSensitive: false,
);

List<ParsedRichBlock> parseMarkdownToBlocks(String markdown) {
  if (markdown.isEmpty) {
    return const [ParsedRichBlock(kind: RichBlockKind.paragraph)];
  }
  final lines = markdown.split('\n');
  final blocks = <ParsedRichBlock>[];

  for (var i = 0; i < lines.length; i++) {
    final rawLine = lines[i];
    var line = rawLine;
    final trimmed = line.trim();

    if (trimmed.startsWith('```')) {
      final lang = trimmed.substring(3).trim();
      final codeLines = <String>[];
      var j = i + 1;
      while (j < lines.length && !lines[j].trim().startsWith('```')) {
        codeLines.add(lines[j]);
        j++;
      }
      blocks.add(
        ParsedRichBlock(
          kind: RichBlockKind.code,
          codeLanguage: lang,
          text: codeLines.join('\n'),
        ),
      );
      i = j;
      continue;
    }

    final detailsOpen = _kDetailsOpenRe.firstMatch(trimmed);
    if (detailsOpen != null || trimmed.toLowerCase() == '<details>') {
      var summary = detailsOpen?.group(1) ?? '';
      var j = i + 1;
      if (detailsOpen == null && j < lines.length) {
        final sumMatch = _kSummaryLineRe.firstMatch(lines[j].trim());
        if (sumMatch != null) {
          summary = sumMatch.group(1) ?? '';
          j++;
        }
      }
      final bodyLines = <String>[];
      while (j < lines.length && lines[j].trim().toLowerCase() != '</details>') {
        bodyLines.add(lines[j]);
        j++;
      }
      blocks.add(
        ParsedRichBlock(
          kind: RichBlockKind.toggle,
          text: summary,
          toggleBody: bodyLines.join('\n').trim(),
        ),
      );
      i = j;
      continue;
    }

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

    final centerH = _kCenterHeadingRe.firstMatch(trimmed);
    if (centerH != null) {
      final level = (int.tryParse(centerH.group(1)!) ?? 1).clamp(1, 3);
      final p = parseInlineBold(centerH.group(2)!);
      blocks.add(
        ParsedRichBlock(
          kind: RichBlockKind.heading,
          headingLevel: level,
          text: p.clean,
          boldSpans: p.boldSpans,
          centered: true,
        ),
      );
      continue;
    }

    final centerP = _kCenterParagraphRe.firstMatch(trimmed);
    if (centerP != null) {
      final p = parseInlineBold(centerP.group(1)!);
      blocks.add(
        ParsedRichBlock(
          kind: RichBlockKind.paragraph,
          text: p.clean,
          boldSpans: p.boldSpans,
          centered: true,
        ),
      );
      continue;
    }

    var centered = false;
    final centerDiv = _kCenterDivSingleRe.firstMatch(trimmed);
    if (centerDiv != null) {
      centered = true;
      line = centerDiv.group(1)!;
    }

    final leadingSpaces = line.length - line.trimLeft().length;
    final indent = (leadingSpaces ~/ 2).clamp(0, 3);
    final stripped = indent > 0 ? line.trimLeft() : line;

    if (stripped.startsWith('- [ ] ')) {
      final p = parseInlineBold(stripped.substring(6));
      blocks.add(
        ParsedRichBlock(
          kind: RichBlockKind.todo,
          text: p.clean,
          boldSpans: p.boldSpans,
          checked: false,
          centered: centered,
          indent: indent,
        ),
      );
    } else if (stripped.startsWith('- [x] ') || stripped.startsWith('- [X] ')) {
      final p = parseInlineBold(stripped.substring(6));
      blocks.add(
        ParsedRichBlock(
          kind: RichBlockKind.todo,
          text: p.clean,
          boldSpans: p.boldSpans,
          checked: true,
          centered: centered,
          indent: indent,
        ),
      );
    } else if (stripped.startsWith('- ')) {
      final p = parseInlineBold(stripped.substring(2));
      blocks.add(
        ParsedRichBlock(
          kind: RichBlockKind.bullet,
          text: p.clean,
          boldSpans: p.boldSpans,
          centered: centered,
          indent: indent,
        ),
      );
    } else if (_kOrderedRe.firstMatch(stripped) case final ord?) {
      final p = parseInlineBold(ord.group(2)!);
      blocks.add(
        ParsedRichBlock(
          kind: RichBlockKind.ordered,
          orderedIndex: int.tryParse(ord.group(1)!) ?? 1,
          text: p.clean,
          boldSpans: p.boldSpans,
          centered: centered,
          indent: indent,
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
  var ordRun = 0;
  for (final b in blocks) {
    if (b.kind != RichBlockKind.ordered) ordRun = 0;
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
    if (b.kind == RichBlockKind.code) {
      final lang = b.codeLanguage.trim();
      final body = b.textCtrl?.text ?? '';
      lines.add('```$lang\n$body\n```');
      continue;
    }
    if (b.kind == RichBlockKind.toggle) {
      final summary = (b.textCtrl?.text ?? '').replaceAll('\n', ' ').trim();
      final body = (b.toggleBodyCtrl?.text ?? b.toggleBody).trim();
      lines.add('<details>\n<summary>$summary</summary>\n\n$body\n\n</details>');
      continue;
    }

    final clean = b.textCtrl?.text ?? '';
    final spans = b.textCtrl?.boldSpans ?? const <BoldSpanRange>[];
    final body = serializeInlineBold(clean, spans);
    final indentPrefix = '  ' * b.indent.clamp(0, 3);

    switch (b.kind) {
      case RichBlockKind.heading:
        final lvl = b.headingLevel.clamp(1, 3);
        if (b.centered) {
          lines.add('<h$lvl align="center">$body</h$lvl>');
        } else {
          lines.add('${'#' * lvl} $body');
        }
        break;
      case RichBlockKind.bullet:
        final raw = '$indentPrefix- $body';
        lines.add(b.centered ? '<div align="center">$raw</div>' : raw);
        break;
      case RichBlockKind.ordered:
        ordRun++;
        final raw = '$indentPrefix$ordRun. $body';
        lines.add(b.centered ? '<div align="center">$raw</div>' : raw);
        break;
      case RichBlockKind.quote:
        final raw = '> $body';
        lines.add(b.centered ? '<div align="center">$raw</div>' : raw);
        break;
      case RichBlockKind.todo:
        final mark = b.checked ? 'x' : ' ';
        final raw = '$indentPrefix- [$mark] $body';
        lines.add(b.centered ? '<div align="center">$raw</div>' : raw);
        break;
      default:
        lines.add(b.centered ? '<p align="center">$body</p>' : body);
        break;
    }
  }
  return lines.join('\n');
}
