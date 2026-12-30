import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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

class NoteMarkdownPreview extends StatelessWidget {
  const NoteMarkdownPreview({
    super.key,
    required this.source,
    required this.palette,
    required this.scale,
    required this.attachment,
    this.onEdit,
    this.live = false,
  });
  final String source;
  final SmartisanPalette palette;
  final double scale;
  final String? Function(String) attachment;
  final ValueChanged<int>? onEdit;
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
      blockSyntaxes: const [_CenterSyntax()],
      builders: {'center': _CenterBuilder()},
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
  });
  final TextEditingController controller;
  final SmartisanPalette palette;
  final double scale;
  final String? Function(String) attachment;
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
        color: widget.palette.cardBg,
        border: Border(bottom: BorderSide(color: widget.palette.dividerDark)),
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
          live: true,
        ),
      ),
    ),
  );
}
