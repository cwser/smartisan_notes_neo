import 'package:flutter/material.dart';

import '../../theme/smartisan_theme.dart';
import 'editor_surfaces.dart';

class SmartisanMarkdownController extends TextEditingController {
  SmartisanMarkdownController({super.text, required this.palette, this.fontScale = 1.0});

  SmartisanPalette palette;
  double fontScale;
  bool plain = false;

  // Incremental line-level cache with flat child list compatibility:
  // Only touched line(s) are re-tokenized; unchanged lines reuse their cached
  // TextSpan lists directly, and native String.startsWith finds common prefix in C++.
  List<String> _prevLines = [];
  List<int> _prevLineStarts = [];
  List<List<TextSpan>> _prevLineSpans = [];
  List<String?> _prevFenceAfter = [];
  List<int> _prevFlatStarts = [];
  List<TextSpan> _flatChildren = [];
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
    final len = line.length;
    if (len < 3) return current;
    var i = 0;
    while (i < 3 && i < len && line.codeUnitAt(i) == 0x20) {
      i++;
    }
    if (i + 2 >= len) return current;
    final c = line.codeUnitAt(i);
    if (c != 0x60 && c != 0x7E) return current;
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
    var linePos = 0;
    while (linePos < start) {
      var nl = text.indexOf('\n', linePos);
      if (nl < 0 || nl > start) nl = start;
      fence = _nextFence(fence, text.substring(linePos, nl));
      linePos = nl + 1;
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

  List<TextSpan> _styleOneLine(
    String line,
    String? fenceBefore,
    String? fenceAfter,
    TextStyle baseStyle,
    TextStyle codeStyle,
  ) {
    if (fenceAfter != fenceBefore) {
      return [TextSpan(text: line, style: codeStyle.copyWith(color: palette.markdownAccent))];
    }
    if (fenceBefore != null) {
      return [TextSpan(text: line, style: codeStyle)];
    }
    return _styleLine(line, baseStyle);
  }

  static int _lineIndexForOffset(List<int> starts, int offset) {
    var lo = 0;
    var hi = starts.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (starts[mid] <= offset) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  /// Direct UTF-16 code-unit common prefix scan (~39x faster than String.startsWith
  /// on large two-byte strings in Dart VM).
  static int _commonPrefixLen(String a, String b) {
    final minLen = a.length < b.length ? a.length : b.length;
    var i = 0;
    while (i < minLen && a.codeUnitAt(i) == b.codeUnitAt(i)) {
      i++;
    }
    return i;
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
    final styleInvalidated = _colors != colors || _rendered?.style != baseStyle;
    if (!styleInvalidated && text == _source && composing == _composition) {
      return _rendered!;
    }

    final codeStyle = baseStyle.copyWith(
      fontFamily: 'monospace',
      fontSize: 14 * fontScale,
      height: ruledH / (14 * fontScale),
      backgroundColor: palette.bodyText.withValues(alpha: .08),
    );

    final prevSrc = _source;
    if (!styleInvalidated && prevSrc != null && text == prevSrc && _prevLines.isNotEmpty) {
      // Only IME composing changed; cached flat spans are already up to date.
    } else if (!styleInvalidated && prevSrc != null && _prevLines.isNotEmpty) {
      final oldLen = prevSrc.length;
      final newLen = text.length;
      final prefix = _commonPrefixLen(prevSrc, text);
      final minLen = oldLen < newLen ? oldLen : newLen;
      var suffix = 0;
      final maxSuffix = minLen - prefix;
      while (suffix < maxSuffix &&
          prevSrc.codeUnitAt(oldLen - 1 - suffix) == text.codeUnitAt(newLen - 1 - suffix)) {
        suffix++;
      }

      final startLine = _lineIndexForOffset(
        _prevLineStarts,
        prefix >= oldLen && oldLen > 0 ? oldLen - 1 : prefix,
      );
      final oldDirtyEndOffset = (oldLen - suffix).clamp(prefix, oldLen);
      final oldEndLine = _lineIndexForOffset(
        _prevLineStarts,
        oldDirtyEndOffset >= oldLen && oldLen > 0 ? oldLen - 1 : oldDirtyEndOffset,
      );

      final dirtyByteStart = _prevLineStarts[startLine];
      final oldDirtyLineEnd = oldEndLine + 1 < _prevLineStarts.length
          ? _prevLineStarts[oldEndLine + 1] - 1
          : oldLen;
      final tailBytes = oldLen - oldDirtyLineEnd;
      final newDirtyLineEnd = (newLen - tailBytes).clamp(dirtyByteStart, newLen);

      final changedSegment = text.substring(dirtyByteStart, newDirtyLineEnd);
      final newMidLines = changedSegment.split('\n');
      final oldCount = oldEndLine - startLine + 1;
      final newCount = newMidLines.length;
      final lineDelta = newCount - oldCount;
      final byteDelta = newLen - oldLen;

      var fence = startLine > 0 ? _prevFenceAfter[startLine - 1] : null;
      final prevFenceAfterDirty = _prevFenceAfter[oldEndLine];

      // O(1) IN-PLACE FAST PATH: single-line edit with unchanged fence parity (99% of keystrokes!).
      if (lineDelta == 0 && newCount == 1) {
        final line = newMidLines[0];
        final nextFence = _nextFence(fence, line);
        if (nextFence == prevFenceAfterDirty) {
          final newSpans = _styleOneLine(line, fence, nextFence, baseStyle, codeStyle);
          final oldFlatStart = _prevFlatStarts[startLine];
          final hasNl = startLine < _prevLines.length - 1;
          final oldSpanLen = _prevLineSpans[startLine].length + (hasNl ? 1 : 0);
          final newSpanLen = newSpans.length + (hasNl ? 1 : 0);
          final spanDelta = newSpanLen - oldSpanLen;

          _prevLines[startLine] = line;
          _prevLineSpans[startLine] = newSpans;
          _prevFenceAfter[startLine] = nextFence;

          if (spanDelta == 0) {
            for (var k = 0; k < newSpans.length; k++) {
              _flatChildren[oldFlatStart + k] = newSpans[k];
            }
          } else {
            _flatChildren.replaceRange(
              oldFlatStart,
              oldFlatStart + oldSpanLen,
              hasNl ? [...newSpans, const TextSpan(text: '\n')] : newSpans,
            );
            for (var i = startLine + 1; i < _prevFlatStarts.length; i++) {
              _prevFlatStarts[i] += spanDelta;
            }
          }
          if (byteDelta != 0) {
            for (var i = startLine + 1; i < _prevLineStarts.length; i++) {
              _prevLineStarts[i] += byteDelta;
            }
          }
          _source = text;
          _composition = composing;
          _colors = colors;
          return _rendered = _finalizeSpan(baseStyle, composing);
        }
      }

      // General incremental path (multi-line insert/delete or fence parity flip).
      final midStarts = List<int>.filled(newCount, 0);
      final midSpans = List<List<TextSpan>>.filled(newCount, const []);
      final midFences = List<String?>.filled(newCount, null);
      var cursor = dirtyByteStart;
      for (var k = 0; k < newCount; k++) {
        final line = newMidLines[k];
        final nf = _nextFence(fence, line);
        midStarts[k] = cursor;
        midSpans[k] = _styleOneLine(line, fence, nf, baseStyle, codeStyle);
        midFences[k] = nf;
        fence = nf;
        cursor += line.length + 1;
      }

      _prevLines.replaceRange(startLine, oldEndLine + 1, newMidLines);
      _prevLineStarts.replaceRange(startLine, oldEndLine + 1, midStarts);
      _prevLineSpans.replaceRange(startLine, oldEndLine + 1, midSpans);
      _prevFenceAfter.replaceRange(startLine, oldEndLine + 1, midFences);

      final suffixStart = startLine + newCount;
      if (fence != prevFenceAfterDirty) {
        for (var i = suffixStart; i < _prevLines.length; i++) {
          _prevLineStarts[i] += byteDelta;
          final line = _prevLines[i];
          final nf = _nextFence(fence, line);
          _prevLineSpans[i] = _styleOneLine(line, fence, nf, baseStyle, codeStyle);
          _prevFenceAfter[i] = nf;
          fence = nf;
        }
      } else if (byteDelta != 0) {
        for (var i = suffixStart; i < _prevLines.length; i++) {
          _prevLineStarts[i] += byteDelta;
        }
      }
      _rebuildFlatFromLines();
    } else {
      // Initial or theme/scale-changed full build.
      final lines = text.split('\n');
      final n = lines.length;
      final starts = List<int>.filled(n, 0, growable: true);
      final spans = List<List<TextSpan>>.filled(n, const [], growable: true);
      final fences = List<String?>.filled(n, null, growable: true);
      String? fence;
      var pos = 0;
      for (var i = 0; i < n; i++) {
        final line = lines[i];
        final next = _nextFence(fence, line);
        starts[i] = pos;
        spans[i] = _styleOneLine(line, fence, next, baseStyle, codeStyle);
        fences[i] = next;
        fence = next;
        pos += line.length + 1;
      }
      _prevLines = lines;
      _prevLineStarts = starts;
      _prevLineSpans = spans;
      _prevFenceAfter = fences;
      _rebuildFlatFromLines();
    }

    _source = text;
    _composition = composing;
    _colors = colors;
    return _rendered = _finalizeSpan(baseStyle, composing);
  }

  void _rebuildFlatFromLines() {
    final n = _prevLines.length;
    final flatStarts = List<int>.filled(n, 0);
    final flat = <TextSpan>[];
    for (var i = 0; i < n; i++) {
      flatStarts[i] = flat.length;
      flat.addAll(_prevLineSpans[i]);
      if (i < n - 1) flat.add(const TextSpan(text: '\n'));
    }
    _prevFlatStarts = flatStarts;
    _flatChildren = flat;
  }

  TextSpan _finalizeSpan(TextStyle baseStyle, TextRange composing) {
    if (!composing.isValid || composing.isCollapsed) {
      return TextSpan(style: baseStyle, children: _flatChildren);
    }
    final firstLine = _lineIndexForOffset(_prevLineStarts, composing.start);
    final lastLine = _lineIndexForOffset(
      _prevLineStarts,
      (composing.end - 1).clamp(0, text.length),
    );
    final flatBegin = _prevFlatStarts[firstLine];
    final flatEnd = lastLine + 1 < _prevFlatStarts.length
        ? _prevFlatStarts[lastLine + 1]
        : _flatChildren.length;

    final out = <TextSpan>[..._flatChildren.sublist(0, flatBegin)];
    var offset = _prevLineStarts[firstLine];
    for (var i = flatBegin; i < flatEnd; i++) {
      final span = _flatChildren[i];
      final raw = span.text!;
      final end = offset + raw.length;
      if (composing.start < end && composing.end > offset) {
        final from = (composing.start - offset).clamp(0, raw.length);
        final to = (composing.end - offset).clamp(0, raw.length);
        final original = span.style ?? baseStyle;
        if (from > 0) out.add(TextSpan(text: raw.substring(0, from), style: original));
        out.add(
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
        if (to < raw.length) out.add(TextSpan(text: raw.substring(to), style: original));
      } else {
        out.add(span);
      }
      offset = end;
    }
    if (flatEnd < _flatChildren.length) {
      out.addAll(_flatChildren.sublist(flatEnd));
    }
    return TextSpan(style: baseStyle, children: out);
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
