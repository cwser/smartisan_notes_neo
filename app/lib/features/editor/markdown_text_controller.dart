import 'package:flutter/material.dart';

import '../../theme/smartisan_theme.dart';

class SmartisanMarkdownController extends TextEditingController {
  SmartisanMarkdownController({
    super.text,
    required this.palette,
    this.fontScale = 1.0,
  });

  SmartisanPalette palette;
  double fontScale;

  static final RegExp _inlinePattern = RegExp(
    r'(\*\*[^*\n]+\*\*)|(\*[^*\n]+\*)|(`[^`\n]+`)|(~~[^~\n]+~~)|(\[\[[^\[\]\n]+\]\])|((?:^|\s)#[\u4e00-\u9fffA-Za-z0-9_/\-]+)',
  );

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final ruledH = fontScale <= 1.0 ? 42.0 : 42.0 * fontScale;
    final bodySize = SmartisanMetrics.detailBodySize * fontScale;
    final baseStyle = (style ?? const TextStyle()).copyWith(
      color: palette.bodyText,
      fontSize: bodySize,
      height: ruledH / bodySize,
    );

    final composing = value.composing;
    if (withComposing && composing.isValid && !composing.isCollapsed) {
      return super.buildTextSpan(
        context: context,
        style: baseStyle,
        withComposing: withComposing,
      );
    }

    final lines = text.split('\n');
    final children = <InlineSpan>[];

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      children.addAll(_styleLine(line, baseStyle));
      if (i < lines.length - 1) {
        children.add(const TextSpan(text: '\n'));
      }
    }

    return TextSpan(style: baseStyle, children: children);
  }

  List<InlineSpan> _styleLine(String line, TextStyle base) {
    final syntaxMuted = base.copyWith(
      color: palette.timeText.withValues(alpha: 0.45),
      fontWeight: FontWeight.w400,
    );

    if (line.startsWith('### ')) {
      final hStyle = base.copyWith(
        fontSize: 17.5 * fontScale,
        fontWeight: FontWeight.w700,
        color: palette.listTitle,
        height: 1.5,
      );
      return [
        TextSpan(text: '### ', style: syntaxMuted.copyWith(fontSize: 14 * fontScale)),
        ..._styleInline(line.substring(4), hStyle, syntaxMuted),
      ];
    }
    if (line.startsWith('## ')) {
      final hStyle = base.copyWith(
        fontSize: 19.0 * fontScale,
        fontWeight: FontWeight.w700,
        color: palette.listTitle,
        height: 1.48,
      );
      return [
        TextSpan(text: '## ', style: syntaxMuted.copyWith(fontSize: 15 * fontScale)),
        ..._styleInline(line.substring(3), hStyle, syntaxMuted),
      ];
    }
    if (line.startsWith('# ')) {
      final hStyle = base.copyWith(
        fontSize: 21.5 * fontScale,
        fontWeight: FontWeight.w700,
        color: palette.listTitle,
        height: 1.42,
      );
      return [
        TextSpan(text: '# ', style: syntaxMuted.copyWith(fontSize: 16 * fontScale)),
        ..._styleInline(line.substring(2), hStyle, syntaxMuted),
      ];
    }
    if (line.startsWith('> ')) {
      final qStyle = base.copyWith(
        color: palette.quoteText,
        fontSize: SmartisanMetrics.detailQuoteSize * fontScale,
        fontStyle: FontStyle.italic,
      );
      return [
        TextSpan(
          text: '> ',
          style: base.copyWith(color: palette.cursorColor, fontWeight: FontWeight.w700),
        ),
        ..._styleInline(line.substring(2), qStyle, syntaxMuted),
      ];
    }
    if (line.startsWith('- [x] ') || line.startsWith('- [X] ')) {
      final doneStyle = base.copyWith(
        color: palette.timeText,
        decoration: TextDecoration.lineThrough,
        decorationColor: palette.timeText,
      );
      return [
        TextSpan(
          text: line.substring(0, 6),
          style: base.copyWith(color: palette.markdownAccent, fontWeight: FontWeight.w700),
        ),
        TextSpan(text: line.substring(6), style: doneStyle),
      ];
    }
    if (line.startsWith('- [ ] ')) {
      return [
        TextSpan(
          text: '- [ ] ',
          style: base.copyWith(color: palette.cursorColor, fontWeight: FontWeight.w700),
        ),
        ..._styleInline(line.substring(6), base, syntaxMuted),
      ];
    }
    if (line.startsWith('- ')) {
      return [
        TextSpan(
          text: '- ',
          style: base.copyWith(color: palette.cursorColor, fontWeight: FontWeight.w700),
        ),
        ..._styleInline(line.substring(2), base, syntaxMuted),
      ];
    }
    if (line.startsWith('[居中] ')) {
      return [
        TextSpan(text: '[居中] ', style: syntaxMuted.copyWith(fontSize: 12 * fontScale)),
        ..._styleInline(line.substring(5), base, syntaxMuted),
      ];
    }
    if (line.startsWith('```')) {
      return [
        TextSpan(
          text: line,
          style: base.copyWith(
            fontFamily: 'monospace',
            fontSize: 13.5 * fontScale,
            color: palette.markdownAccent,
          ),
        ),
      ];
    }
    if (line.startsWith('![')) {
      return [
        TextSpan(
          text: line,
          style: base.copyWith(
            color: palette.linkBlue,
            fontSize: 13.5 * fontScale,
          ),
        ),
      ];
    }
    return _styleInline(line, base, syntaxMuted);
  }

  List<InlineSpan> _styleInline(String text, TextStyle base, TextStyle muted) {
    final spans = <InlineSpan>[];
    var cursor = 0;

    for (final m in _inlinePattern.allMatches(text)) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, m.start), style: base));
      }
      final token = m.group(0)!;
      if (token.startsWith('**') && token.endsWith('**') && token.length > 4) {
        spans.add(TextSpan(text: '**', style: muted));
        spans.add(
          TextSpan(
            text: token.substring(2, token.length - 2),
            style: base.copyWith(fontWeight: FontWeight.w700, color: palette.listTitle),
          ),
        );
        spans.add(TextSpan(text: '**', style: muted));
      } else if (token.startsWith('*') && token.endsWith('*') && token.length > 2) {
        spans.add(TextSpan(text: '*', style: muted));
        spans.add(
          TextSpan(
            text: token.substring(1, token.length - 1),
            style: base.copyWith(fontStyle: FontStyle.italic),
          ),
        );
        spans.add(TextSpan(text: '*', style: muted));
      } else if (token.startsWith('`') && token.endsWith('`') && token.length > 2) {
        spans.add(
          TextSpan(
            text: token,
            style: base.copyWith(
              fontFamily: 'monospace',
              fontSize: (base.fontSize ?? 15) * 0.9,
              color: palette.listTitle,
              backgroundColor: palette.selectionBg.withValues(alpha: 0.45),
            ),
          ),
        );
      } else if (token.startsWith('~~') && token.endsWith('~~') && token.length > 4) {
        spans.add(
          TextSpan(
            text: token,
            style: base.copyWith(
              color: palette.timeText,
              decoration: TextDecoration.lineThrough,
            ),
          ),
        );
      } else if (token.startsWith('[[') && token.endsWith(']]')) {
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
            style: base.copyWith(
              color: palette.markdownAccent,
              fontWeight: FontWeight.w500,
            ),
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
