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

class _CenterSyntax extends md.BlockSyntax {
  const _CenterSyntax();
  static final _marker = RegExp(r'^\[居中\] ');
  @override
  RegExp get pattern => _marker;
  @override
  md.Node parse(md.BlockParser parser) {
    final body = parser.current.content.substring(5);
    parser.advance();
    return md.Element('center', [md.UnparsedContent(body)]);
  }
}

class _CenterBuilder extends MarkdownElementBuilder {
  @override
  bool isBlockElement() => true;
  @override
  Widget wrapBlockWidget(BuildContext context, md.Element element, Widget child) =>
      Center(child: child);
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

class _HighlightSyntax extends md.InlineSyntax {
  _HighlightSyntax() : super(r'==([^=\n]+)==');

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

  static final _tokenRe = RegExp(
    r'(//[^\n]*|#[^\n]*|/\*[\s\S]*?\*/|'
    r'"(?:\\.|[^"\\])*"|'
    r"'(?:\\.|[^'\\])*'|"
    r'\b(?:fn|let|mut|pub|struct|enum|impl|async|await|return|if|else|for|while|match|class|final|const|void|import|from|def|try|catch|throw|new|switch|case|break|continue|true|false|null|None|Some|Ok|Err|SELECT|FROM|WHERE|INSERT|UPDATE|DELETE|CREATE|TABLE)\b|'
    r'\b\d+(?:\.\d+)?\b)',
  );

  List<TextSpan> _highlight(String code, TextStyle base) {
    final kwColor = p.isDark ? const Color(0xFFE0A56B) : const Color(0xFF9C4B1A);
    final strColor = p.isDark ? const Color(0xFF9CC984) : const Color(0xFF3E7232);
    final commentColor = p.timeText;
    final numColor = p.isDark ? const Color(0xFF8AB4E8) : const Color(0xFF2F5E9E);
    final out = <TextSpan>[];
    var pos = 0;
    for (final m in _tokenRe.allMatches(code)) {
      if (m.start > pos) {
        out.add(TextSpan(text: code.substring(pos, m.start), style: base));
      }
      final tok = m.group(0)!;
      Color color = base.color ?? p.bodyText;
      FontStyle? fontStyle;
      FontWeight? fontWeight;
      if (tok.startsWith('//') || tok.startsWith('#') || tok.startsWith('/*')) {
        color = commentColor;
        fontStyle = FontStyle.italic;
      } else if (tok.startsWith('"') || tok.startsWith("'")) {
        color = strColor;
      } else if (tok.isNotEmpty && tok.codeUnitAt(0) >= 0x30 && tok.codeUnitAt(0) <= 0x39) {
        color = numColor;
      } else {
        color = kwColor;
        fontWeight = FontWeight.w600;
      }
      out.add(
        TextSpan(
          text: tok,
          style: base.copyWith(color: color, fontStyle: fontStyle, fontWeight: fontWeight),
        ),
      );
      pos = m.end;
    }
    if (pos < code.length) {
      out.add(TextSpan(text: code.substring(pos), style: base));
    }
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
  });
  final String source;
  final SmartisanPalette palette;
  final double scale;
  final String? Function(String) attachment;
  final ValueChanged<int>? onEdit;
  final ValueChanged<String>? onTapWikiLink;
  final bool live;
  static final _hash = RegExp(r'^[a-f0-9]{64}$');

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
    final rendered = MarkdownBody(
      data: source,
      softLineBreak: true,
      fitContent: false,
      blockSyntaxes: const [_CenterSyntax(), _BlockMathSyntax()],
      inlineSyntaxes: [_InlineMathSyntax(), _HighlightSyntax(), _WikiLinkSyntax()],
      builders: {
        'center': _CenterBuilder(),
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
      styleSheet: MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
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
      ),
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
