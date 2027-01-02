import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/strings.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_dialogs.dart';
import '../../widgets/smartisan_resize.dart';

class _GfmCenterBlockSyntax extends md.BlockSyntax {
  const _GfmCenterBlockSyntax();

  static final _openRe = RegExp(
    r'''^\s*<(p|div|h([1-6]))\s+align\s*=\s*["']center["']\s*>(.*)$''',
    caseSensitive: false,
  );
  static final Map<String, RegExp> _closeReByTag = {
    for (final t in const ['p', 'div', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6'])
      t: RegExp('</$t\\s*>\\s*\$', caseSensitive: false),
  };

  @override
  RegExp get pattern => _openRe;

  @override
  md.Node parse(md.BlockParser parser) {
    final firstLine = parser.current.content;
    final m = _openRe.firstMatch(firstLine)!;
    final tag = m.group(1)!.toLowerCase();
    final headingLevel = m.group(2);
    final rest = m.group(3)!;
    final closeRe = _closeReByTag[tag]!;
    parser.advance();

    String body;
    final singleClose = closeRe.firstMatch(rest);
    if (singleClose != null) {
      body = rest.substring(0, singleClose.start).trim();
    } else {
      final lines = <String>[if (rest.trim().isNotEmpty) rest];
      while (!parser.isDone) {
        final line = parser.current.content;
        parser.advance();
        final cm = closeRe.firstMatch(line);
        if (cm != null) {
          final before = line.substring(0, cm.start).trimRight();
          if (before.trim().isNotEmpty) lines.add(before);
          break;
        }
        lines.add(line);
      }
      body = lines.join('\n').trim();
    }

    if (headingLevel != null) {
      // Single/inline centered heading: parsed directly in the parent MarkdownBody
      // with ZERO nested MarkdownBody widget trees!
      final el = md.Element('h$headingLevel', [md.UnparsedContent(body)]);
      el.attributes['align'] = 'center';
      return el;
    }

    // Single-line centered paragraph without block-level markdown prefixes:
    // parsed directly inline in the parent MarkdownBody (zero nested tree).
    final isSimpleInline = !body.contains('\n') &&
        !body.startsWith('#') &&
        !body.startsWith('-') &&
        !body.startsWith('*') &&
        !body.startsWith('>') &&
        !body.startsWith('```') &&
        !body.startsWith('|');
    if (isSimpleInline) {
      return md.Element('gfm_center_p', [md.UnparsedContent(body)]);
    }

    return md.Element.text('gfm_center', body);
  }
}

class _GfmDetailsSyntax extends md.BlockSyntax {
  const _GfmDetailsSyntax();

  static final _openRe = RegExp(r'^\s*<details(?:\s+open)?\s*>(.*)$', caseSensitive: false);
  static final _summaryRe = RegExp(r'<summary>(.*?)</summary>', caseSensitive: false);
  static final _closeRe = RegExp(r'</details\s*>', caseSensitive: false);

  @override
  RegExp get pattern => _openRe;

  @override
  md.Node parse(md.BlockParser parser) {
    final first = parser.current.content;
    final openMatch = _openRe.firstMatch(first)!;
    final openInitially = first.toLowerCase().contains('open');
    var rest = openMatch.group(1) ?? '';
    parser.advance();

    var summary = '';
    final bodyLines = <String>[];

    final sumOnFirst = _summaryRe.firstMatch(rest);
    if (sumOnFirst != null) {
      summary = sumOnFirst.group(1)!.trim();
      rest = rest.substring(sumOnFirst.end);
    }

    final closeOnFirst = _closeRe.firstMatch(rest);
    if (closeOnFirst != null) {
      final before = rest.substring(0, closeOnFirst.start).trim();
      if (before.isNotEmpty) bodyLines.add(before);
    } else {
      if (rest.trim().isNotEmpty) bodyLines.add(rest);
      while (!parser.isDone) {
        final line = parser.current.content;
        parser.advance();
        if (summary.isEmpty) {
          final sm = _summaryRe.firstMatch(line);
          if (sm != null) {
            summary = sm.group(1)!.trim();
            final after = line.substring(sm.end);
            final cm = _closeRe.firstMatch(after);
            if (cm != null) {
              final before = after.substring(0, cm.start).trim();
              if (before.isNotEmpty) bodyLines.add(before);
              break;
            }
            if (after.trim().isNotEmpty) bodyLines.add(after);
            continue;
          }
        }
        final cm = _closeRe.firstMatch(line);
        if (cm != null) {
          final before = line.substring(0, cm.start).trimRight();
          if (before.trim().isNotEmpty) bodyLines.add(before);
          break;
        }
        bodyLines.add(line);
      }
    }

    final el = md.Element.text('gfm_details', bodyLines.join('\n').trim());
    el.attributes['summary'] = summary.isEmpty ? '详情' : summary;
    if (openInitially) el.attributes['open'] = 'true';
    return el;
  }
}

class _GfmAlertSyntax extends md.BlockSyntax {
  const _GfmAlertSyntax();

  static final _openRe = RegExp(
    r'^\s*>\s*\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]\s*$',
    caseSensitive: false,
  );
  static final _quoteLineRe = RegExp(r'^\s*>[ \t]?(.*)$');

  @override
  RegExp get pattern => _openRe;

  @override
  md.Node parse(md.BlockParser parser) {
    final m = _openRe.firstMatch(parser.current.content)!;
    final kind = m.group(1)!.toUpperCase();
    parser.advance();

    final bodyLines = <String>[];
    while (!parser.isDone) {
      final line = parser.current.content;
      final qm = _quoteLineRe.firstMatch(line);
      if (qm == null) break;
      bodyLines.add(qm.group(1)!);
      parser.advance();
    }
    final el = md.Element.text('gfm_alert', bodyLines.join('\n').trim());
    el.attributes['kind'] = kind;
    return el;
  }
}

class _GfmCenterInlineBuilder extends MarkdownElementBuilder {
  _GfmCenterInlineBuilder();

  @override
  bool isBlockElement() => true;

  @override
  Widget wrapBlockWidget(BuildContext context, md.Element element, Widget child) {
    return SizedBox(width: double.infinity, child: Center(child: child));
  }
}

class _GfmCenterBuilder extends MarkdownElementBuilder {
  _GfmCenterBuilder({
    required this.palette,
    required this.scale,
    required this.attachment,
    required this.onTapWikiLink,
    required this.depth,
    required this.baseStyleSheet,
  });

  final SmartisanPalette palette;
  final double scale;
  final String? Function(String) attachment;
  final ValueChanged<String>? onTapWikiLink;
  final int depth;
  final MarkdownStyleSheet baseStyleSheet;

  @override
  bool isBlockElement() => true;

  @override
  Widget? visitElementAfter(md.Element element, TextStyle? preferredStyle) {
    final src = element.textContent;
    if (src.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      width: double.infinity,
      child: NoteMarkdownPreview(
        source: src,
        palette: palette,
        scale: scale,
        attachment: attachment,
        onTapWikiLink: onTapWikiLink,
        live: true,
        centered: true,
        depth: depth + 1,
        sharedStyleSheet: baseStyleSheet,
      ),
    );
  }
}

class _GfmDetailsBuilder extends MarkdownElementBuilder {
  _GfmDetailsBuilder({
    required this.palette,
    required this.scale,
    required this.attachment,
    required this.onTapWikiLink,
    required this.depth,
    required this.baseStyleSheet,
  });

  final SmartisanPalette palette;
  final double scale;
  final String? Function(String) attachment;
  final ValueChanged<String>? onTapWikiLink;
  final int depth;
  final MarkdownStyleSheet baseStyleSheet;

  @override
  bool isBlockElement() => true;

  @override
  Widget? visitElementAfter(md.Element element, TextStyle? preferredStyle) {
    return _GfmDetailsCard(
      summary: element.attributes['summary'] ?? '详情',
      body: element.textContent,
      initiallyOpen: element.attributes['open'] == 'true',
      palette: palette,
      scale: scale,
      attachment: attachment,
      onTapWikiLink: onTapWikiLink,
      depth: depth + 1,
      baseStyleSheet: baseStyleSheet,
    );
  }
}

class _GfmDetailsCard extends StatefulWidget {
  const _GfmDetailsCard({
    required this.summary,
    required this.body,
    required this.initiallyOpen,
    required this.palette,
    required this.scale,
    required this.attachment,
    required this.onTapWikiLink,
    required this.depth,
    required this.baseStyleSheet,
  });

  final String summary;
  final String body;
  final bool initiallyOpen;
  final SmartisanPalette palette;
  final double scale;
  final String? Function(String) attachment;
  final ValueChanged<String>? onTapWikiLink;
  final int depth;
  final MarkdownStyleSheet baseStyleSheet;

  @override
  State<_GfmDetailsCard> createState() => _GfmDetailsCardState();
}

class _GfmDetailsCardState extends State<_GfmDetailsCard> {
  late bool _open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final accent = p.isDark ? const Color(0xFFD1AF85) : p.titleBarColor;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: p.bodyText.withValues(alpha: p.isDark ? .06 : .035),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: p.dividerDark, width: .65),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _open = !_open);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
              child: Row(
                children: [
                  AnimatedRotation(
                    turns: _open ? 0.25 : 0,
                    duration: SmartisanMotion.listAdjust,
                    curve: SmartisanMotion.decelerateQuint,
                    child: Icon(Icons.chevron_right_rounded, size: 18, color: accent),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      widget.summary,
                      style: TextStyle(
                        color: p.listTitle,
                        fontSize: 15 * widget.scale,
                        fontWeight: FontWeight.w600,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SmartisanResize(
            child: _open && widget.body.isNotEmpty
                ? Container(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 11),
                    child: NoteMarkdownPreview(
                      source: widget.body,
                      palette: p,
                      scale: widget.scale,
                      attachment: widget.attachment,
                      onTapWikiLink: widget.onTapWikiLink,
                      live: true,
                      depth: widget.depth,
                      sharedStyleSheet: widget.baseStyleSheet,
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

class _GfmAlertBuilder extends MarkdownElementBuilder {
  _GfmAlertBuilder({
    required this.palette,
    required this.scale,
    required this.attachment,
    required this.onTapWikiLink,
    required this.depth,
    required this.baseStyleSheet,
  });

  final SmartisanPalette palette;
  final double scale;
  final String? Function(String) attachment;
  final ValueChanged<String>? onTapWikiLink;
  final int depth;
  final MarkdownStyleSheet baseStyleSheet;

  @override
  bool isBlockElement() => true;

  static bool _isPlainTextAlertBody(String s) {
    for (var i = 0; i < s.length; i++) {
      final c = s.codeUnitAt(i);
      if (c == 0x2A || // *
          c == 0x5F || // _
          c == 0x60 || // `
          c == 0x5B || // [
          c == 0x3C || // <
          c == 0x24 || // $
          c == 0x7E || // ~
          c == 0x23 || // #
          c == 0x3E) { // >
        return false;
      }
    }
    return true;
  }

  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final p = palette;
    final kind = element.attributes['kind'] ?? 'NOTE';
    final (IconData icon, String zhLabel, String enLabel, Color accent) = switch (kind) {
      'TIP' => (
        Icons.lightbulb_outline_rounded,
        '建议',
        'Tip',
        p.isDark ? const Color(0xFF7CB983) : const Color(0xFF3A7B47),
      ),
      'IMPORTANT' => (
        Icons.bookmark_border_rounded,
        '重要',
        'Important',
        p.isDark ? const Color(0xFFB79CED) : const Color(0xFF6B4EA0),
      ),
      'WARNING' => (
        Icons.warning_amber_rounded,
        '注意',
        'Warning',
        p.isDark ? const Color(0xFFE0B46A) : const Color(0xFFAD6D1A),
      ),
      'CAUTION' => (
        Icons.error_outline_rounded,
        '警告',
        'Caution',
        p.warningRed,
      ),
      _ => (
        Icons.info_outline_rounded,
        '提示',
        'Note',
        p.linkBlue,
      ),
    };
    final body = element.textContent;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: p.isDark ? 0.11 : 0.065),
        borderRadius: const BorderRadius.only(
          topRight: Radius.circular(8),
          bottomRight: Radius.circular(8),
        ),
        border: Border(left: BorderSide(color: accent, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 15.5, color: accent),
              const SizedBox(width: 6),
              Text(
                context.english ? enLabel : zhLabel,
                style: TextStyle(
                  color: accent,
                  fontSize: 13.5 * scale,
                  fontWeight: FontWeight.w700,
                  height: 1.3,
                ),
              ),
            ],
          ),
          if (body.isNotEmpty) ...[
            const SizedBox(height: 5),
            if (_isPlainTextAlertBody(body))
              Text(
                body,
                style: TextStyle(color: p.bodyText, fontSize: 16 * scale, height: 1.65),
              )
            else
              NoteMarkdownPreview(
                source: body,
                palette: p,
                scale: scale,
                attachment: attachment,
                onTapWikiLink: onTapWikiLink,
                live: true,
                depth: depth + 1,
                sharedStyleSheet: baseStyleSheet,
              ),
          ],
        ],
      ),
    );
  }
}

class _HeadingRuleBuilder extends MarkdownElementBuilder {
  _HeadingRuleBuilder(this.p, {required this.centered, this.drawRule = true});

  final SmartisanPalette p;
  final bool centered;
  final bool drawRule;

  @override
  bool isBlockElement() => true;

  @override
  Widget wrapBlockWidget(BuildContext context, md.Element element, Widget child) {
    final isCentered = centered || element.attributes['align'] == 'center';
    final content = isCentered ? Center(child: child) : child;
    if (!drawRule) return SizedBox(width: double.infinity, child: content);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.only(bottom: 5),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: p.dividerDark.withValues(alpha: p.isDark ? 0.72 : 0.62),
            width: 0.7,
          ),
        ),
      ),
      child: content,
    );
  }
}

class _BlockMathSyntax extends md.BlockSyntax {
  const _BlockMathSyntax();
  static final _open = RegExp(r'^\s*\$\$');
  @override
  RegExp get pattern => _open;

  @override
  md.Node parse(md.BlockParser parser) {
    final first = parser.current.content.trim();
    if (first.length > 4 && first.endsWith(r'$$')) {
      parser.advance();
      return md.Element.text('mathblock', first.substring(2, first.length - 2).trim());
    }
    parser.advance();
    final lines = <String>[];
    while (!parser.isDone) {
      final line = parser.current.content;
      parser.advance();
      if (line.trim() == r'$$') break;
      lines.add(line);
    }
    return md.Element.text('mathblock', lines.join('\n').trim());
  }
}

class _InlineMathSyntax extends md.InlineSyntax {
  _InlineMathSyntax() : super(r'\$([^$\n]+?)\$');

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    final expr = match.group(1)?.trim() ?? '';
    if (expr.isEmpty) return false;
    parser.addNode(md.Element.text('mathinline', expr));
    return true;
  }
}

class _GfmMarkSyntax extends md.InlineSyntax {
  _GfmMarkSyntax() : super(r'<mark>([^<\n]+?)</mark>', caseSensitive: false);

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    parser.addNode(md.Element.text('mark', match.group(1)!));
    return true;
  }
}

class _WikiLinkSyntax extends md.InlineSyntax {
  _WikiLinkSyntax() : super(r'\[\[([^\[\]\n]{1,120})\]\]');

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    final raw = match.group(1)!.trim();
    if (raw.isEmpty) return false;
    parser.addNode(md.Element.text('wikilink', raw));
    return true;
  }
}

final _kMathFracRe = RegExp(r'\\frac\{([^{}]+)\}\{([^{}]+)\}');
final _kMathSupRe = RegExp(r'\^([0-9n+-])');
final _kMathSubRe = RegExp(r'_([0-9inx])');

String _prettifyLatexMath(String raw) {
  var s = raw;
  const replacements = <String, String>{
    r'\alpha': 'α',
    r'\beta': 'β',
    r'\gamma': 'γ',
    r'\delta': 'δ',
    r'\Delta': 'Δ',
    r'\epsilon': 'ε',
    r'\theta': 'θ',
    r'\lambda': 'λ',
    r'\mu': 'μ',
    r'\pi': 'π',
    r'\sigma': 'σ',
    r'\Sigma': 'Σ',
    r'\omega': 'ω',
    r'\Omega': 'Ω',
    r'\sum': '∑',
    r'\prod': '∏',
    r'\int': '∫',
    r'\infty': '∞',
    r'\sqrt': '√',
    r'\pm': '±',
    r'\times': '×',
    r'\div': '÷',
    r'\cdot': '·',
    r'\leq': '≤',
    r'\le': '≤',
    r'\geq': '≥',
    r'\ge': '≥',
    r'\neq': '≠',
    r'\ne': '≠',
    r'\approx': '≈',
    r'\equiv': '≡',
    r'\rightarrow': '→',
    r'\to': '→',
    r'\leftarrow': '←',
    r'\Rightarrow': '⇒',
    r'\in': '∈',
    r'\notin': '∉',
    r'\subset': '⊂',
    r'\forall': '∀',
    r'\exists': '∃',
    r'\partial': '∂',
  };
  s = s.replaceAllMapped(_kMathFracRe, (m) => '(${m.group(1)}) / (${m.group(2)})');
  for (final e in replacements.entries) {
    s = s.replaceAll(e.key, e.value);
  }
  const sup = {'0': '⁰', '1': '¹', '2': '²', '3': '³', '4': '⁴', '5': '⁵', '6': '⁶', '7': '⁷', '8': '⁸', '9': '⁹', 'n': 'ⁿ', '+': '⁺', '-': '⁻'};
  const sub = {'0': '₀', '1': '₁', '2': '₂', '3': '₃', '4': '₄', '5': '₅', '6': '₆', '7': '₇', '8': '₈', '9': '₉', 'i': 'ᵢ', 'n': 'ₙ', 'x': 'ₓ'};
  s = s.replaceAllMapped(_kMathSupRe, (m) => sup[m.group(1)!] ?? m.group(0)!);
  s = s.replaceAllMapped(_kMathSubRe, (m) => sub[m.group(1)!] ?? m.group(0)!);
  return s;
}

class _MathBlockBuilder extends MarkdownElementBuilder {
  _MathBlockBuilder(this.p, this.scale);
  final SmartisanPalette p;
  final double scale;

  @override
  bool isBlockElement() => true;

  @override
  Widget? visitElementAfter(md.Element element, TextStyle? preferredStyle) {
    final pretty = _prettifyLatexMath(element.textContent);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: p.bodyText.withValues(alpha: p.isDark ? .07 : .045),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: p.dividerDark, width: .6),
      ),
      child: Center(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Text(
            pretty,
            style: TextStyle(
              color: p.listTitle,
              fontSize: 17 * scale,
              fontStyle: FontStyle.italic,
              fontFamily: 'Georgia',
              height: 1.5,
            ),
          ),
        ),
      ),
    );
  }
}

class _MathInlineBuilder extends MarkdownElementBuilder {
  _MathInlineBuilder(this.p, this.scale);
  final SmartisanPalette p;
  final double scale;

  @override
  Widget? visitElementAfter(md.Element element, TextStyle? preferredStyle) {
    final pretty = _prettifyLatexMath(element.textContent);
    return Text.rich(
      WidgetSpan(
        alignment: PlaceholderAlignment.baseline,
        baseline: TextBaseline.alphabetic,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0.5),
          decoration: BoxDecoration(
            color: p.bodyText.withValues(alpha: .06),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            pretty,
            style: TextStyle(
              color: p.listTitle,
              fontSize: 15 * scale,
              fontStyle: FontStyle.italic,
              fontFamily: 'Georgia',
            ),
          ),
        ),
      ),
    );
  }
}

class _MarkBuilder extends MarkdownElementBuilder {
  _MarkBuilder(this.p);
  final SmartisanPalette p;

  @override
  Widget? visitElementAfter(md.Element element, TextStyle? preferredStyle) {
    final base = preferredStyle ?? TextStyle(color: p.bodyText);
    return Text.rich(
      TextSpan(
        text: element.textContent,
        style: base.copyWith(
          backgroundColor: p.isDark ? const Color(0x55B88B2B) : const Color(0x66F5D76E),
        ),
      ),
    );
  }
}

class _WikiLinkBuilder extends MarkdownElementBuilder {
  _WikiLinkBuilder(this.p, this.onTap);
  final SmartisanPalette p;
  final ValueChanged<String>? onTap;

  @override
  Widget? visitElementAfter(md.Element element, TextStyle? preferredStyle) {
    final raw = element.textContent;
    final parts = raw.split('|');
    final target = parts.first.trim();
    final label = parts.length > 1 && parts[1].trim().isNotEmpty ? parts[1].trim() : target;
    return Text.rich(
      WidgetSpan(
        alignment: PlaceholderAlignment.baseline,
        baseline: TextBaseline.alphabetic,
        child: GestureDetector(
          onTap: onTap == null ? null : () => onTap!(target),
          child: Text(
            '[[$label]]',
            style: (preferredStyle ?? TextStyle(color: p.bodyText)).copyWith(
              color: p.linkBlue,
              decoration: TextDecoration.underline,
              decorationColor: p.linkBlue.withValues(alpha: .65),
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _CodeBlockBuilder extends MarkdownElementBuilder {
  _CodeBlockBuilder(this.p, this.scale);
  final SmartisanPalette p;
  final double scale;

  static const Set<String> _kKeywords = {
    'fn', 'let', 'mut', 'pub', 'struct', 'enum', 'impl', 'async', 'await', 'return',
    'if', 'else', 'for', 'while', 'match', 'class', 'final', 'const', 'void', 'import',
    'from', 'def', 'try', 'catch', 'throw', 'new', 'switch', 'case', 'break', 'continue',
    'true', 'false', 'null', 'None', 'Some', 'Ok', 'Err',
    'SELECT', 'FROM', 'WHERE', 'INSERT', 'UPDATE', 'DELETE', 'CREATE', 'TABLE',
  };

  @pragma('vm:prefer-inline')
  static bool _isIdentStart(int c) =>
      (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || c == 0x5F;

  @pragma('vm:prefer-inline')
  static bool _isIdentPart(int c) => _isIdentStart(c) || (c >= 0x30 && c <= 0x39);

  /// Single-pass O(N) hand-written lexer (zero RegExp backtracking).
  List<TextSpan> _highlight(String code, TextStyle base) {
    final kwStyle = base.copyWith(
      color: p.isDark ? const Color(0xFFE0A56B) : const Color(0xFF9C4B1A),
      fontWeight: FontWeight.w600,
    );
    final strStyle = base.copyWith(
      color: p.isDark ? const Color(0xFF9CC984) : const Color(0xFF3E7232),
    );
    final commentStyle = base.copyWith(color: p.timeText, fontStyle: FontStyle.italic);
    final numStyle = base.copyWith(
      color: p.isDark ? const Color(0xFF8AB4E8) : const Color(0xFF2F5E9E),
    );

    final out = <TextSpan>[];
    final len = code.length;
    var i = 0;
    var plainStart = 0;

    void flushPlain(int end) {
      if (end > plainStart) {
        out.add(TextSpan(text: code.substring(plainStart, end), style: base));
      }
    }

    while (i < len) {
      final c = code.codeUnitAt(i);
      // Line comment: // or #
      if ((c == 0x2F && i + 1 < len && code.codeUnitAt(i + 1) == 0x2F) || c == 0x23) {
        flushPlain(i);
        var j = code.indexOf('\n', i);
        if (j < 0) j = len;
        out.add(TextSpan(text: code.substring(i, j), style: commentStyle));
        i = j;
        plainStart = i;
        continue;
      }
      // Block comment: /* ... */
      if (c == 0x2F && i + 1 < len && code.codeUnitAt(i + 1) == 0x2A) {
        flushPlain(i);
        var j = code.indexOf('*/', i + 2);
        j = j < 0 ? len : j + 2;
        out.add(TextSpan(text: code.substring(i, j), style: commentStyle));
        i = j;
        plainStart = i;
        continue;
      }
      // String literal: "..." or '...'
      if (c == 0x22 || c == 0x27) {
        flushPlain(i);
        var j = i + 1;
        while (j < len) {
          final ch = code.codeUnitAt(j);
          if (ch == 0x5C) {
            j += 2;
            continue;
          }
          if (ch == c) {
            j++;
            break;
          }
          if (ch == 0x0A) break;
          j++;
        }
        out.add(TextSpan(text: code.substring(i, j), style: strStyle));
        i = j;
        plainStart = i;
        continue;
      }
      // Number literal
      if (c >= 0x30 && c <= 0x39 && (i == 0 || !_isIdentPart(code.codeUnitAt(i - 1)))) {
        flushPlain(i);
        var j = i + 1;
        while (j < len && code.codeUnitAt(j) >= 0x30 && code.codeUnitAt(j) <= 0x39) {
          j++;
        }
        if (j + 1 < len &&
            code.codeUnitAt(j) == 0x2E &&
            code.codeUnitAt(j + 1) >= 0x30 &&
            code.codeUnitAt(j + 1) <= 0x39) {
          j += 2;
          while (j < len && code.codeUnitAt(j) >= 0x30 && code.codeUnitAt(j) <= 0x39) {
            j++;
          }
        }
        out.add(TextSpan(text: code.substring(i, j), style: numStyle));
        i = j;
        plainStart = i;
        continue;
      }
      // Identifier / keyword
      if (_isIdentStart(c)) {
        var j = i + 1;
        while (j < len && _isIdentPart(code.codeUnitAt(j))) {
          j++;
        }
        if (j - i <= 8) {
          final word = code.substring(i, j);
          if (_kKeywords.contains(word)) {
            flushPlain(i);
            out.add(TextSpan(text: word, style: kwStyle));
            plainStart = j;
          }
        }
        i = j;
        continue;
      }
      i++;
    }
    flushPlain(len);
    return out;
  }

  @override
  bool isBlockElement() => true;

  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final codeEl = element.children?.whereType<md.Element>().firstOrNull;
    final rawClass = codeEl?.attributes['class'] ?? element.attributes['class'] ?? '';
    final lang = rawClass.startsWith('language-') ? rawClass.substring(9).trim() : '';
    final code = element.textContent.trimRight();
    final isMermaid = lang.toLowerCase() == 'mermaid';
    final baseStyle = TextStyle(
      fontFamily: 'monospace',
      fontSize: 13.5 * scale,
      color: p.bodyText,
      height: 1.55,
    );
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: p.bodyText.withValues(alpha: p.isDark ? .08 : .055),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: p.dividerDark, width: .6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: p.dividerDark.withValues(alpha: .6), width: .5)),
            ),
            child: Row(
              children: [
                if (isMermaid) ...[
                  Icon(Icons.account_tree_outlined, size: 13, color: p.markdownAccent),
                  const SizedBox(width: 4),
                ],
                Text(
                  isMermaid
                      ? (context.english ? 'Mermaid diagram' : 'Mermaid 图表')
                      : (lang.isEmpty ? 'CODE' : lang.toUpperCase()),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: p.quoteText,
                    letterSpacing: .4,
                  ),
                ),
                const Spacer(),
                InkWell(
                  borderRadius: BorderRadius.circular(4),
                  onTap: () async {
                    await Clipboard.setData(ClipboardData(text: code));
                    if (context.mounted) showSmartisanToast(context, '已复制代码');
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.copy_rounded, size: 12, color: p.quoteText),
                        const SizedBox(width: 3),
                        Text(
                          context.tr('复制'),
                          style: TextStyle(fontSize: 11, color: p.quoteText),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(11),
            child: RichText(
              text: TextSpan(style: baseStyle, children: _highlight(code, baseStyle)),
            ),
          ),
        ],
      ),
    );
  }
}

class NoteMarkdownPreview extends StatelessWidget {
  const NoteMarkdownPreview({
    super.key,
    required this.source,
    required this.palette,
    required this.scale,
    required this.attachment,
    this.onEdit,
    this.onTapWikiLink,
    this.live = false,
    this.centered = false,
    this.depth = 0,
    this.sharedStyleSheet,
  });
  final String source;
  final SmartisanPalette palette;
  final double scale;
  final String? Function(String) attachment;
  final ValueChanged<int>? onEdit;
  final ValueChanged<String>? onTapWikiLink;
  final bool live;
  final bool centered;
  final int depth;
  final MarkdownStyleSheet? sharedStyleSheet;
  static final _hash = RegExp(r'^[a-f0-9]{64}$');
  static final _kCenterInlineBuilder = _GfmCenterInlineBuilder();
  static const List<md.BlockSyntax> _kTopBlockSyntaxes = [
    _GfmCenterBlockSyntax(),
    _GfmDetailsSyntax(),
    _GfmAlertSyntax(),
    _BlockMathSyntax(),
  ];
  static const List<md.BlockSyntax> _kLeafBlockSyntaxes = [_BlockMathSyntax()];
  static final List<md.InlineSyntax> _kInlineSyntaxes = [
    _InlineMathSyntax(),
    _GfmMarkSyntax(),
    _WikiLinkSyntax(),
  ];

  // Match the touched run, including when emphasis markers interrupt a sentence.
  int _offset(BuildContext context, TapUpDetails tap) {
    final box = context.findRenderObject() as RenderBox;
    final hit = BoxHitTestResult();
    box.hitTest(hit, position: box.globalToLocal(tap.globalPosition));
    final fraction = (box.globalToLocal(tap.globalPosition).dy / box.size.height).clamp(0.0, 1.0);
    final estimate = (fraction * source.length).round();
    for (final run in hit.path.map((e) => e.target).whereType<RenderParagraph>()) {
      final visible = run.text.toPlainText();
      final pos = run.getPositionForOffset(run.globalToLocal(tap.globalPosition)).offset;
      for (final radius in [32, 12, 5, 2, 1]) {
        final start = (pos - radius).clamp(0, visible.length);
        final end = (pos + radius).clamp(0, visible.length);
        for (final part in [(start, end), (start, pos), (pos, end)]) {
          if (part.$2 <= part.$1) continue;
          final fragment = visible.substring(part.$1, part.$2);
          var nearest = -1;
          for (final match in fragment.allMatches(source)) {
            final index = match.start + pos - part.$1;
            if (nearest == -1 || (index - estimate).abs() < (nearest - estimate).abs()) {
              nearest = index;
            }
            if (index >= estimate) break;
          }
          if (nearest >= 0) return nearest;
        }
      }
    }
    return source.lastIndexOf('\n', estimate) + 1;
  }

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final body = TextStyle(color: p.bodyText, fontSize: 16 * scale, height: 1.65);
    TextStyle heading(double size) => body.copyWith(
      color: p.listTitle,
      fontWeight: FontWeight.w700,
      fontSize: size * scale,
      height: 1.45,
    );
    final tint = p.bodyText.withValues(alpha: .065);
    final align = centered ? WrapAlignment.center : WrapAlignment.start;
    final allowNestedBlocks = depth < 2;
    final baseStyleSheet =
        sharedStyleSheet ??
        MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
          p: body,
          h1: heading(25),
          h2: heading(21),
          h3: heading(19),
          h4: heading(17),
          h5: heading(16),
          h6: heading(15),
          blockSpacing: 11,
          listBullet: body,
          listIndent: 23 * scale,
          strong: TextStyle(color: p.listTitle, fontWeight: FontWeight.bold),
          a: TextStyle(color: p.linkBlue, decoration: TextDecoration.underline),
          blockquote: body.copyWith(color: p.quoteText),
          blockquoteDecoration: BoxDecoration(
            color: tint,
            border: Border(left: BorderSide(width: 3, color: p.cursorColor)),
          ),
          code: TextStyle(
            fontFamily: 'monospace',
            fontSize: 14 * scale,
            color: p.bodyText,
            height: 1.55,
          ),
          codeblockDecoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(7)),
          tableHead: heading(15),
          tableBody: body.copyWith(fontSize: 15 * scale),
          tableBorder: TableBorder.all(color: p.bodyText.withValues(alpha: .24)),
          tableCellsPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          horizontalRuleDecoration: BoxDecoration(
            border: Border(top: BorderSide(color: p.dividerDark)),
          ),
        );
    final effectiveStyleSheet = centered
        ? baseStyleSheet.copyWith(
            textAlign: align,
            h1Align: align,
            h2Align: align,
            h3Align: align,
            h4Align: align,
            h5Align: align,
            h6Align: align,
            unorderedListAlign: align,
            orderedListAlign: align,
            blockquoteAlign: align,
          )
        : baseStyleSheet;
    final rendered = MarkdownBody(
      data: source,
      softLineBreak: true,
      fitContent: false,
      blockSyntaxes: allowNestedBlocks ? _kTopBlockSyntaxes : _kLeafBlockSyntaxes,
      inlineSyntaxes: _kInlineSyntaxes,
      builders: {
        'gfm_center_p': _kCenterInlineBuilder,
        'gfm_center': _GfmCenterBuilder(
          palette: p,
          scale: scale,
          attachment: attachment,
          onTapWikiLink: onTapWikiLink,
          depth: depth,
          baseStyleSheet: baseStyleSheet,
        ),
        'gfm_details': _GfmDetailsBuilder(
          palette: p,
          scale: scale,
          attachment: attachment,
          onTapWikiLink: onTapWikiLink,
          depth: depth,
          baseStyleSheet: baseStyleSheet,
        ),
        'gfm_alert': _GfmAlertBuilder(
          palette: p,
          scale: scale,
          attachment: attachment,
          onTapWikiLink: onTapWikiLink,
          depth: depth,
          baseStyleSheet: baseStyleSheet,
        ),
        'h1': _HeadingRuleBuilder(p, centered: centered),
        'h2': _HeadingRuleBuilder(p, centered: centered),
        'h3': _HeadingRuleBuilder(p, centered: centered, drawRule: false),
        'h4': _HeadingRuleBuilder(p, centered: centered, drawRule: false),
        'h5': _HeadingRuleBuilder(p, centered: centered, drawRule: false),
        'h6': _HeadingRuleBuilder(p, centered: centered, drawRule: false),
        'mathblock': _MathBlockBuilder(p, scale),
        'mathinline': _MathInlineBuilder(p, scale),
        'mark': _MarkBuilder(p),
        'wikilink': _WikiLinkBuilder(p, onTapWikiLink),
        'pre': _CodeBlockBuilder(p, scale),
      },
      onTapLink: (label, href, title) async {
        final uri = Uri.tryParse(href ?? '');
        if (uri == null || !['https', 'http'].contains(uri.scheme) || uri.host.isEmpty) return;
        try {
          if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
        } catch (_) {
          // No browser available.
        }
        if (context.mounted) {
          showSmartisanToast(context, context.english ? 'Cannot open link' : '无法打开链接');
        }
      },
      imageBuilder: (uri, title, alt) {
        final hash = uri.host;
        final path = uri.scheme == 'attachment' && _hash.hasMatch(hash) ? attachment(hash) : null;
        final label = Text(
          alt?.isNotEmpty == true ? alt! : context.tr('图片'),
          style: body.copyWith(color: p.quoteText),
        );
        if (path == null) return label;
        return ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: Image.file(
            File(path),
            cacheWidth: live ? 480 : 1080,
            fit: BoxFit.contain,
            semanticLabel: alt,
            errorBuilder: (_, _, _) => label,
          ),
        );
      },
      checkboxBuilder: (done) => Icon(
        done ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
        color: p.cursorColor,
        size: 18 * scale,
      ),
      styleSheet: effectiveStyleSheet,
    );
    if (live) return rendered;
    return SelectionArea(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: onEdit == null ? null : (tap) => onEdit!(_offset(context, tap)),
        child: rendered,
      ),
    );
  }
}

/// Keep parsing off the keystroke path. Cursor movement alone never rebuilds the preview.
class LiveMarkdownPane extends StatefulWidget {
  const LiveMarkdownPane({
    super.key,
    required this.controller,
    required this.palette,
    required this.scale,
    required this.attachment,
    this.onTapWikiLink,
    this.sideBySide = false,
  });
  final TextEditingController controller;
  final SmartisanPalette palette;
  final double scale;
  final String? Function(String) attachment;
  final ValueChanged<String>? onTapWikiLink;
  final bool sideBySide;
  @override
  State<LiveMarkdownPane> createState() => _LiveMarkdownPaneState();
}

class _LiveMarkdownPaneState extends State<LiveMarkdownPane> {
  final _scroll = ScrollController();
  Timer? _timer;
  late String _source;
  @override
  void initState() {
    super.initState();
    _source = widget.controller.text;
    widget.controller.addListener(_changed);
    _follow();
  }

  void _follow() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || _scroll.position.isScrollingNotifier.value) return;
      final cursor = widget.controller.selection.extentOffset;
      if (cursor < 0 || _source.isEmpty) return;
      final position = _scroll.position;
      final target =
          (cursor / _source.length) * (position.maxScrollExtent + position.viewportDimension) -
          position.viewportDimension * .65;
      if (target < position.pixels - 40 ||
          target > position.pixels + 20 ||
          cursor == _source.length) {
        _scroll.jumpTo(target.clamp(0.0, position.maxScrollExtent));
      }
    });
  }

  void _changed() {
    if (widget.controller.text == _source) return;
    final long = widget.controller.text.length > 8000;
    if (long) {
      _timer?.cancel();
    } else if (_timer != null) {
      return;
    }
    _timer = Timer(Duration(milliseconds: long ? 300 : 110), () {
      _timer = null;
      if (widget.controller.text == _source) return;
      setState(() => _source = widget.controller.text);
      _follow();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.controller.removeListener(_changed);
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextFieldTapRegion(
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: widget.sideBySide ? widget.palette.paperBg : widget.palette.cardBg,
        border: widget.sideBySide
            ? Border(left: BorderSide(color: widget.palette.dividerDark, width: 0.7))
            : Border(bottom: BorderSide(color: widget.palette.dividerDark)),
      ),
      child: SingleChildScrollView(
        controller: _scroll,
        primary: false,
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
        child: NoteMarkdownPreview(
          source: _source,
          palette: widget.palette,
          scale: widget.scale,
          attachment: widget.attachment,
          onTapWikiLink: widget.onTapWikiLink,
          live: true,
        ),
      ),
    ),
  );
}
