import 'package:flutter/material.dart';

import '../../theme/smartisan_theme.dart';
import 'editor_surfaces.dart';

class SmartisanMarkdownController extends TextEditingController {
  SmartisanMarkdownController({super.text, required this.palette, this.fontScale = 1.0});

  SmartisanPalette palette;
  double fontScale;
  bool plain = false;

  // Keep only the current document. The composing underline is applied after
  // line styling, so a moving IME range cannot contaminate another occurrence.
  Map<String, List<TextSpan>> _styledLines = {};
  String? _source;
  TextSpan? _rendered;
  TextRange? _composition;
  (Color, Color, Color, Color, Color, Color)? _colors;

  static final _inlinePattern = RegExp(
    r'\\[\\*_~`\[\]#]|\*\*\*[^*]+\*\*\*|\*\*[^*]+\*\*|\*[^*]+\*'
    r'|(?<![A-Za-z0-9_])(?:___[^_]+___|__[^_]+__|_[^_]+_)(?![A-Za-z0-9_])'
    r'|`[^`]+`|~~[^~]+~~|<mark>[^<\n]+</mark>|\[\[[^\[\]]+\]\]|!?\[[^\[\]]*\]\([^)]+\)'
    r'|(?<!\S)#[\u4e00-\u9fffA-Za-z0-9_/\-]+',
    caseSensitive: false,
  );

  static final _fence = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$');
  static final _heading = RegExp(r'^ {0,3}(#{1,6})[ \t]+');
  static final _quote = RegExp(r'^ {0,3}(?:> ?)+');
  static final _alertTag = RegExp(r'^\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]\s*$', caseSensitive: false);
  static final _list = RegExp(r'^(\s*)(?:([-+*]) (\[[ xX]\] )?|(\d{1,9})([.)]) )');
  static final _centerHeading = RegExp(
    r'''^(<h([1-6])\s+align\s*=\s*["']center["']\s*>)(.*)(</h\2>)$''',
    caseSensitive: false,
  );
  static final _centerWrapper = RegExp(
    r'''^(<(?:p|div)\s+align\s*=\s*["']center["']\s*>)(.*)(</(?:p|div)>)$''',
    caseSensitive: false,
  );
  static final _htmlStructuralLine = RegExp(
    r'^(?:</?(?:div|p|details|summary)(?:\s+[^>]*)?>|<details>\s*<summary>.*</summary>)$',
    caseSensitive: false,
  );

  static String? _nextFence(String? current, String line) {
    final match = _fence.firstMatch(line);
    if (match == null) return current;
    final marker = match[1]!;
    if (current == null) return marker;
    return marker.startsWith(current) && match[2]!.trim().isEmpty ? null : current;
  }

  // '' exits an empty list, null leaves an ordinary newline untouched.
  static String? continuedList(String text, int start, int end) {
    final line = text.substring(start, end);
    final match = _list.firstMatch(line);
    if (match == null) return null;
    String? fence;
    for (final earlier in text.substring(0, start).split('\n')) {
      fence = _nextFence(fence, earlier);
    }
    if (fence != null) return null;
    if (match.end == line.length) return '';
    final indent = match[1]!;
    if (match[4] case final digits?) {
      final next = (int.parse(digits) + 1).toString().padLeft(digits.length, '0');
      return '$indent$next${match[5]} ';
    }
    return '$indent${match[2]} ${match[3] == null ? '' : '[ ] '}';
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final ruledH = editorLineHeight(fontScale);
    final bodySize = SmartisanMetrics.detailBodySize * fontScale;
    final baseStyle = (style ?? const TextStyle()).copyWith(
      color: palette.bodyText,
      fontSize: bodySize,
      height: ruledH / bodySize,
    );

    if (plain) {
      return super.buildTextSpan(context: context, style: baseStyle, withComposing: withComposing);
    }
    final composing = withComposing && value.isComposingRangeValid && !value.composing.isCollapsed
        ? value.composing
        : TextRange.empty;
    final colors = (
      palette.listTitle,
      palette.timeText,
      palette.quoteText,
      palette.markdownAccent,
      palette.cursorColor,
      palette.linkBlue,
    );
    if (_colors != colors || _rendered?.style != baseStyle) {
      _styledLines.clear();
    } else if (text == _source && composing == _composition) {
      return _rendered!;
    }
    final lines = text.split('\n');
    final current = <String, List<TextSpan>>{};

    final children = <TextSpan>[];
    var offset = 0;
    void add(TextSpan span) {
      final raw = span.text!;
      final end = offset + raw.length;
      if (composing.start < end && composing.end > offset) {
        final from = (composing.start - offset).clamp(0, raw.length);
        final to = (composing.end - offset).clamp(0, raw.length);
        final original = span.style ?? baseStyle;
        if (from > 0) children.add(TextSpan(text: raw.substring(0, from), style: original));
        children.add(
          TextSpan(
            text: raw.substring(from, to),
            style: original.copyWith(
              decoration: TextDecoration.combine([
                if (original.decoration != null) original.decoration!,
                TextDecoration.underline,
              ]),
            ),
          ),
        );
        if (to < raw.length) children.add(TextSpan(text: raw.substring(to), style: original));
      } else {
        children.add(span);
      }
      offset = end;
    }

    String? fence;
    final codeStyle = baseStyle.copyWith(
      fontFamily: 'monospace',
      fontSize: 14 * fontScale,
      height: ruledH / (14 * fontScale),
      backgroundColor: palette.bodyText.withValues(alpha: .08),
    );
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final next = _nextFence(fence, line);
      if (next != fence) {
        add(
          TextSpan(
            text: line,
            style: codeStyle.copyWith(color: palette.markdownAccent),
          ),
        );
      } else if (fence != null) {
        add(TextSpan(text: line, style: codeStyle));
      } else {
        final spans = current[line] ?? _styledLines[line] ?? _styleLine(line, baseStyle);
        current[line] = spans;
        if (composing.isValid) {
          spans.forEach(add);
        } else {
          children.addAll(spans);
        }
      }
      fence = next;
      if (i < lines.length - 1) add(const TextSpan(text: '\n'));
    }
    _source = text;
    _composition = composing;
    _colors = colors;
    _styledLines = current;
    return _rendered = TextSpan(style: baseStyle, children: children);
  }

  List<TextSpan> _styleLine(String line, TextStyle base) {
    final syntaxMuted = base.copyWith(
      color: palette.bodyText.withValues(alpha: .55),
      fontWeight: FontWeight.w400,
    );

    final heading = _heading.firstMatch(line);
    if (heading != null) {
      final level = heading[1]!.length;
      final size = const [21.5, 19.0, 17.5, 16.5, 16.0, 15.5][level - 1] * fontScale;
      final style = base.copyWith(
        fontSize: size,
        fontWeight: FontWeight.w700,
        color: palette.listTitle,
        height: editorLineHeight(fontScale) / size,
      );
      return [
        TextSpan(text: heading[0], style: syntaxMuted),
        ..._styleInline(line.substring(heading.end), style, syntaxMuted),
      ];
    }
    final quote = _quote.firstMatch(line);
    if (quote != null) {
      final rest = line.substring(quote.end);
      final alertMatch = _alertTag.firstMatch(rest.trim());
      if (alertMatch != null) {
        return [
          TextSpan(
            text: quote[0],
            style: base.copyWith(color: palette.cursorColor, fontWeight: FontWeight.w700),
          ),
          TextSpan(
            text: rest,
            style: base.copyWith(color: palette.markdownAccent, fontWeight: FontWeight.w700),
          ),
        ];
      }
      final qStyle = base.copyWith(
        color: palette.quoteText,
        fontSize: SmartisanMetrics.detailQuoteSize * fontScale,
        fontStyle: FontStyle.italic,
      );
      return [
        TextSpan(
          text: quote[0],
          style: base.copyWith(color: palette.cursorColor, fontWeight: FontWeight.w700),
        ),
        ..._styleInline(rest, qStyle, syntaxMuted),
      ];
    }
    final list = _list.firstMatch(line);
    if (list != null) {
      final checked = list[3]?.toLowerCase() == '[x] ';
      final content = checked
          ? base.copyWith(
              color: palette.timeText,
              decoration: TextDecoration.lineThrough,
              decorationColor: palette.timeText,
            )
          : base;
      return [
        TextSpan(
          text: list[0],
          style: base.copyWith(
            color: checked ? palette.markdownAccent : palette.cursorColor,
            fontWeight: FontWeight.w700,
          ),
        ),
        ..._styleInline(line.substring(list.end), content, syntaxMuted),
      ];
    }
    final tagMuted = syntaxMuted.copyWith(fontSize: 12 * fontScale);
    final ch = _centerHeading.firstMatch(line);
    if (ch != null) {
      final level = (int.tryParse(ch[2]!) ?? 1).clamp(1, 6);
      final size = const [21.5, 19.0, 17.5, 16.5, 16.0, 15.5][level - 1] * fontScale;
      final style = base.copyWith(
        fontSize: size,
        fontWeight: FontWeight.w700,
        color: palette.listTitle,
        height: editorLineHeight(fontScale) / size,
      );
      return [
        TextSpan(text: ch[1], style: tagMuted),
        ..._styleInline(ch[3]!, style, syntaxMuted),
        TextSpan(text: ch[4], style: tagMuted),
      ];
    }
    final cw = _centerWrapper.firstMatch(line);
    if (cw != null) {
      return [
        TextSpan(text: cw[1], style: tagMuted),
        ..._styleInline(cw[2]!, base, syntaxMuted),
        TextSpan(text: cw[3], style: tagMuted),
      ];
    }
    if (_htmlStructuralLine.hasMatch(line.trim())) {
      return [TextSpan(text: line, style: tagMuted)];
    }
    return _styleInline(line, base, syntaxMuted);
  }

  List<TextSpan> _styleInline(String text, TextStyle base, TextStyle muted) {
    final spans = <TextSpan>[];
    var cursor = 0;

    for (final m in _inlinePattern.allMatches(text)) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, m.start), style: base));
      }
      final token = m.group(0)!;
      if (token.startsWith('\\')) {
        spans.add(TextSpan(text: token, style: base));
      } else if (token.startsWith('*') || token.startsWith('_')) {
        final marker = token[0];
        final count = token.startsWith(marker * 3)
            ? 3
            : token.startsWith(marker * 2)
            ? 2
            : 1;
        final delimiter = TextSpan(text: marker * count, style: muted);
        spans.add(delimiter);
        spans.add(
          TextSpan(
            text: token.substring(count, token.length - count),
            style: base.copyWith(
              fontWeight: count >= 2 ? FontWeight.w700 : null,
              color: count >= 2 ? palette.listTitle : null,
              fontStyle: count.isOdd ? FontStyle.italic : null,
            ),
          ),
        );
        spans.add(delimiter);
      } else if (token.startsWith('`') && token.endsWith('`') && token.length > 2) {
        spans.add(
          TextSpan(
            text: token,
            style: base.copyWith(
              fontFamily: 'monospace',
              fontSize: (base.fontSize ?? 15) * 0.9,
              color: palette.listTitle,
              backgroundColor: palette.bodyText.withValues(alpha: .10),
            ),
          ),
        );
      } else if (token.startsWith('~~') && token.endsWith('~~') && token.length > 4) {
        spans.add(
          TextSpan(
            text: token,
            style: base.copyWith(color: palette.timeText, decoration: TextDecoration.lineThrough),
          ),
        );
      } else if (token.toLowerCase().startsWith('<mark>') &&
          token.toLowerCase().endsWith('</mark>') &&
          token.length > 13) {
        final inner = token.substring(6, token.length - 7);
        final tagStyle = muted.copyWith(fontSize: 12 * fontScale);
        spans.add(TextSpan(text: token.substring(0, 6), style: tagStyle));
        spans.add(
          TextSpan(
            text: inner,
            style: base.copyWith(
              backgroundColor: palette.isDark ? const Color(0x55B88B2B) : const Color(0x66F5D76E),
            ),
          ),
        );
        spans.add(TextSpan(text: token.substring(token.length - 7), style: tagStyle));
      } else if (token.startsWith('[') || token.startsWith('![')) {
        spans.add(
          TextSpan(
            text: token,
            style: base.copyWith(
              color: palette.linkBlue,
              decoration: TextDecoration.underline,
              decorationColor: palette.linkBlue.withValues(alpha: 0.5),
            ),
          ),
        );
      } else {
        spans.add(
          TextSpan(
            text: token,
            style: base.copyWith(color: palette.markdownAccent, fontWeight: FontWeight.w500),
          ),
        );
      }
      cursor = m.end;
    }

    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor), style: base));
    }
    return spans;
  }
}
