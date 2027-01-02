import '../../widgets/smartisan_resize.dart';
import '../../l10n/strings.dart';
import 'dart:io';
import 'dart:typed_data';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../../bridge/rust_bridge.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_assets.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_app_bar.dart';
import '../../widgets/smartisan_dialogs.dart';
import 'share_sender.dart';

enum _ShareMenuAction {
  shareLongImage,
  shareNineGrid,
  exportPdf,
  exportMarkdown,
  toggleCardTheme,
  toggleFooter,
}

class ShareStudioPage extends StatefulWidget {
  const ShareStudioPage({super.key, required this.controller, required this.note});

  final AppController controller;
  final NoteDetailModel note;

  @override
  State<ShareStudioPage> createState() => _ShareStudioPageState();
}

class _ShareStudioPageState extends State<ShareStudioPage> {
  final GlobalKey _captureKey = GlobalKey();
  late bool _cardDark;
  bool get _showFooter => widget.controller.showShareFooter;
  String get _footerStyle => widget.controller.shareFooterStyle;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _cardDark = false;
  }

  Future<ui.Image> _captureCardImage({double pixelRatio = 3.0}) async {
    final boundary = _captureKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final size = boundary.size;
    // Bound the capture surface for long notes on memory constrained devices.
    final limit = math.min(16384 / size.height, math.sqrt(16000000 / (size.width * size.height)));
    return boundary.toImage(pixelRatio: math.min(pixelRatio, limit));
  }

  Future<void> _shareFiles(List<XFile> files) async {
    if (!mounted) return;
    final box = context.findRenderObject()! as RenderBox;
    await SharePlus.instance.share(
      ShareParams(
        files: files,
        subject: widget.note.title,
        sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  }

  Future<Uint8List> _encodePng(ui.Image image) async {
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('Image encoding failed');
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      image.dispose();
    }
  }

  Future<void> _exportLongImage() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final image = await _captureCardImage(pixelRatio: 3.0);
      final bytes = await _encodePng(image);
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/smartisan_${DateTime.now().millisecondsSinceEpoch}.png');
      await file.writeAsBytes(bytes);
      await _shareFiles([XFile(file.path)]);
    } catch (_) {
      if (mounted) showSmartisanToast(context, '生成长图失败');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportNineGrid() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    ui.Image? fullImage;
    try {
      fullImage = await _captureCardImage(pixelRatio: 2.5);
      final w = fullImage.width;
      final h = fullImage.height;
      final sliceCount = (h / (w * 1.15)).ceil().clamp(1, 9);
      final sliceH = (h / sliceCount).ceil();
      final dir = await getTemporaryDirectory();
      final files = <XFile>[];
      for (var i = 0; i < sliceCount; i++) {
        final top = i * sliceH;
        final actualH = (top + sliceH > h) ? (h - top) : sliceH;
        if (actualH <= 0) continue;
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.drawImageRect(
          fullImage,
          Rect.fromLTWH(0, top.toDouble(), w.toDouble(), actualH.toDouble()),
          Rect.fromLTWH(0, 0, w.toDouble(), actualH.toDouble()),
          Paint(),
        );
        final picture = recorder.endRecording();
        try {
          final bytes = await _encodePng(await picture.toImage(w, actualH));
          final f = File('${dir.path}/smartisan_part_${i + 1}.png');
          await f.writeAsBytes(bytes);
          files.add(XFile(f.path));
        } finally {
          picture.dispose();
        }
      }
      if (files.isNotEmpty) await _shareFiles(files);
    } catch (_) {
      if (mounted) showSmartisanToast(context, '分享失败');
    } finally {
      fullImage?.dispose();
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportPdf() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final image = await _captureCardImage(pixelRatio: 2.5);
      final bytes = await _encodePng(image);
      final doc = pw.Document();
      final memImage = pw.MemoryImage(bytes);
      doc.addPage(
        pw.Page(
          margin: const pw.EdgeInsets.all(18),
          build: (ctx) => pw.Center(child: pw.Image(memImage, fit: pw.BoxFit.contain)),
        ),
      );
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/smartisan_${DateTime.now().millisecondsSinceEpoch}.pdf');
      await file.writeAsBytes(await doc.save());
      await _shareFiles([XFile(file.path)]);
    } catch (_) {
      if (mounted) showSmartisanToast(context, '分享失败');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportMarkdown() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final dir = await getTemporaryDirectory();
      final safe = widget.note.title.replaceAll(RegExp(r'[/\:*?"<>|]'), '_');
      final file = File('${dir.path}/${safe.isEmpty ? 'Notes' : safe}.md');
      await file.writeAsString(widget.note.content);
      await _shareFiles([XFile(file.path)]);
    } catch (_) {
      if (mounted) showSmartisanToast(context, '分享失败');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _openShareActionSheet(bool isDark) async {
    final choice = await showSmartisanActionSheet<_ShareMenuAction>(
      context: context,
      isDark: isDark,
      title: '以图片形式分享',
      actions: [
        const SmartisanSheetAction(label: '分享长图', value: _ShareMenuAction.shareLongImage),
        const SmartisanSheetAction(label: '切分九宫格分享', value: _ShareMenuAction.shareNineGrid),
        const SmartisanSheetAction(label: '导出 PDF 文档', value: _ShareMenuAction.exportPdf),
        const SmartisanSheetAction(label: '导出 Markdown 文件', value: _ShareMenuAction.exportMarkdown),
        SmartisanSheetAction(
          label: _cardDark ? '切换为浅色信纸' : '切换为深色信纸',
          value: _ShareMenuAction.toggleCardTheme,
        ),
        SmartisanSheetAction(
          label: _showFooter ? '隐藏页脚落款' : '显示页脚落款',
          value: _ShareMenuAction.toggleFooter,
        ),
      ],
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case _ShareMenuAction.shareLongImage:
        await _exportLongImage();
        break;
      case _ShareMenuAction.shareNineGrid:
        await _exportNineGrid();
        break;
      case _ShareMenuAction.exportPdf:
        await _exportPdf();
        break;
      case _ShareMenuAction.exportMarkdown:
        await _exportMarkdown();
        break;
      case _ShareMenuAction.toggleCardTheme:
        setState(() => _cardDark = !_cardDark);
        break;
      case _ShareMenuAction.toggleFooter:
        try {
          await widget.controller.setShareFooter(show: !_showFooter);
          if (mounted) setState(() {});
        } catch (_) {
          if (mounted) showSmartisanToast(context, '页脚保存失败，请重试');
        }
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.paletteFor(context);
    final isDark = p.isDark;
    final cardPalette = SmartisanPalette.resolve(isDark: _cardDark);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: p.windowBg,
      body: SmartisanWoodBackground(
        isDark: isDark,
        child: Column(
          children: [
            SmartisanTitleBar(
              palette: p,
              title: context.tr('以图片形式分享'),
              leading: SmartisanTitleBarIconButton(
                isDark: isDark,
                assetKey: 'btn_back',
                tooltip: context.tr('返回'),
                onTap: () => Navigator.pop(context),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SmartisanTitleBarIconButton(
                    isDark: isDark,
                    assetKey: 'btn_save_pic',
                    tooltip: context.tr('保存长图'),
                    onTap: _exporting ? () {} : _exportLongImage,
                  ),
                  const SizedBox(width: 4),
                  SmartisanTitleBarIconButton(
                    isDark: isDark,
                    assetKey: 'bar_share',
                    tooltip: context.tr('分享与导出'),
                    onTap: _exporting ? () {} : () => _openShareActionSheet(isDark),
                  ),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (ctx, box) {
                  final cardWidth = (box.maxWidth - 20).clamp(280.0, 404.0);
                  return SingleChildScrollView(
                    physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                    padding: EdgeInsets.fromLTRB(10, 14, 10, 24 + bottomInset),
                    child: Center(
                      child: SizedBox(
                        width: cardWidth,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.20),
                                blurRadius: 2,
                                offset: const Offset(0, 1),
                              ),
                              BoxShadow(
                                color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.17),
                                blurRadius: 12,
                                offset: const Offset(0, 5),
                              ),
                            ],
                          ),
                          child: SmartisanResize(
                            child: RepaintBoundary(
                              key: _captureKey,
                              child: _buildAuthenticStationeryCard(cardPalette, cardWidth / 495),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAuthenticStationeryCard(SmartisanPalette palette, double scale) {
    // iOS uses a 495 pt stationery template. Stretch only the straight edges.
    return ColoredBox(
      color: _cardDark ? const Color(0xFF1F1E20) : const Color(0xFFFFFCF6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              image: DecorationImage(
                image: ExactAssetImage('assets/ios/share_frame.png', scale: 3 / scale),
                fit: BoxFit.fill,
                centerSlice: Rect.fromLTRB(24 * scale, 34 * scale, 471 * scale, 108 * scale),
                colorFilter: _cardDark
                    ? const ColorFilter.mode(Color(0xFF45403D), BlendMode.srcIn)
                    : null,
              ),
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                54.5 * scale,
                47 * scale,
                54.5 * scale,
                32 * scale,
              ),
              child: _LongImageContent(
                content: widget.note.content,
                palette: palette,
                core: widget.controller.core,
              ),
            ),
          ),
          if (_showFooter)
            Padding(
              padding: EdgeInsets.fromLTRB(24 * scale, 4.33 * scale, 24 * scale, 22 * scale),
              child: _footerStyle == 'custom'
                  ? Text(
                      widget.controller.shareFooterText,
                      style: TextStyle(
                        color: _cardDark ? const Color(0xFFACA5A0) : const Color(0xFFAA9E91),
                        fontSize: 14 * scale,
                        height: 1.35,
                      ),
                    )
                  : Align(
                      alignment: Alignment.centerLeft,
                      child: ShareSender(
                        some: _footerStyle == 'some',
                        isDark: _cardDark,
                        height: 16 * scale,
                      ),
                    ),
            )
          else
            SizedBox(height: 18 * scale),
        ],
      ),
    );
  }
}

class _LongImageContent extends StatelessWidget {
  const _LongImageContent({
    required this.content,
    required this.palette,
    required this.core,
  });

  final RustCore core;
  final String content;
  Color get _ink => palette.isDark ? palette.bodyText : const Color(0xFF65523E);
  Color get _title => palette.listTitle;
  Color get _quote => palette.quoteText;
  final SmartisanPalette palette;

  static final RegExp _imgRe = RegExp(r'^!\[([^\]]*)\]\(attachment://([a-fA-F0-9]{64})\)$');
  static final RegExp _centerHRe = RegExp(
    r'''^<h([1-6])\s+align\s*=\s*["']center["']\s*>(.*)</h\1>$''',
    caseSensitive: false,
  );
  static final RegExp _centerPRe = RegExp(
    r'''^<(p|div)\s+align\s*=\s*["']center["']\s*>(.*)</\1>$''',
    caseSensitive: false,
  );
  static final RegExp _centerDivOpenRe = RegExp(
    r'''^<div\s+align\s*=\s*["']center["']\s*>$''',
    caseSensitive: false,
  );
  static final RegExp _alertOpenRe = RegExp(
    r'^>\s*\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]\s*$',
    caseSensitive: false,
  );
  static final RegExp _detailsOpenRe = RegExp(
    r'^<details(?:\s+open)?\s*>(?:\s*<summary>(.*?)</summary>)?$',
    caseSensitive: false,
  );
  static final RegExp _summaryLineRe = RegExp(r'^<summary>(.*?)</summary>$', caseSensitive: false);
  static final RegExp _inlineTokenRe = RegExp(
    r'\*\*([^*\n]+)\*\*|<mark>([^<\n]+)</mark>|`([^`\n]+)`|\$([^$\n]+)\$|\[\[([^\[\]\n]+)\]\]',
    caseSensitive: false,
  );

  static final RegExp _shareSupRe = RegExp(r'\^([0-9n])');

  static String _prettyMath(String raw) {
    const sup = {'0': '⁰', '1': '¹', '2': '²', '3': '³', '4': '⁴', '5': '⁵', '6': '⁶', '7': '⁷', '8': '⁸', '9': '⁹', 'n': 'ⁿ'};
    return raw
        .replaceAll(r'\times', '×')
        .replaceAll(r'\pi', 'π')
        .replaceAll(r'\alpha', 'α')
        .replaceAll(r'\beta', 'β')
        .replaceAll(r'\sum', '∑')
        .replaceAll(r'\sqrt', '√')
        .replaceAllMapped(_shareSupRe, (m) => sup[m.group(1)!] ?? m.group(0)!);
  }

  @override
  Widget build(BuildContext context) {
    final lines = content.split('\n');
    final children = <Widget>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trimRight();
      final trimmed = line.trim();
      if (trimmed.startsWith('```')) {
        final lang = trimmed.substring(3).trim().toUpperCase();
        final codeLines = <String>[];
        i++;
        while (i < lines.length && !lines[i].trim().startsWith('```')) {
          codeLines.add(lines[i]);
          i++;
        }
        children.add(
          Container(
            margin: const EdgeInsets.symmetric(vertical: 8),
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
            decoration: BoxDecoration(
              color: _ink.withValues(alpha: palette.isDark ? 0.08 : 0.055),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: _ink.withValues(alpha: 0.14), width: 0.6),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (lang.isNotEmpty) ...[
                  Text(
                    lang,
                    style: TextStyle(
                      color: _quote,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.9,
                    ),
                  ),
                  const SizedBox(height: 5),
                ],
                Text(
                  codeLines.join('\n'),
                  style: TextStyle(
                    color: _ink,
                    fontFamily: 'monospace',
                    fontSize: 12.5,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        );
        continue;
      }
      if (trimmed == r'$$') {
        final mathLines = <String>[];
        i++;
        while (i < lines.length && lines[i].trim() != r'$$') {
          mathLines.add(lines[i].trim());
          i++;
        }
        children.add(
          Container(
            margin: const EdgeInsets.symmetric(vertical: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: _ink.withValues(alpha: palette.isDark ? 0.07 : 0.04),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: _ink.withValues(alpha: 0.12), width: 0.6),
            ),
            child: Center(
              child: Text(
                _prettyMath(mathLines.join(' ')),
                style: TextStyle(
                  color: _title,
                  fontFamily: 'Georgia',
                  fontStyle: FontStyle.italic,
                  fontSize: 16,
                  height: 1.45,
                ),
              ),
            ),
          ),
        );
        continue;
      }
      final m = _imgRe.firstMatch(trimmed);
      if (m != null) {
        final cap = (m.group(1) ?? '').trim();
        final path = core.cachedAttachmentPath(m.group(2)!);
        if (path != null) {
          children.add(
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: Image.file(File(path), fit: BoxFit.cover),
                  ),
                  if (cap.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      cap,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: palette.quoteText, fontSize: 13),
                    ),
                  ],
                ],
              ),
            ),
          );
        }
      } else if (line.startsWith('# ')) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _styledText(
              line.substring(2),
              TextStyle(
                color: _title,
                fontSize: 18.0,
                fontWeight: FontWeight.w700,
                height: 1.52,
              ),
            ),
          ),
        );
      } else if (line.startsWith('## ')) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 6),
            child: _styledText(
              line.substring(3),
              TextStyle(
                color: _title,
                fontSize: 16.66,
                fontWeight: FontWeight.w700,
                height: 1.55,
              ),
            ),
          ),
        );
      } else if (_alertOpenRe.firstMatch(trimmed) case final alert?) {
        final kind = alert.group(1)!.toUpperCase();
        final alertLines = <String>[];
        while (i + 1 < lines.length && lines[i + 1].trimLeft().startsWith('>')) {
          i++;
          final q = lines[i].trimLeft();
          alertLines.add(q.length > 1 && q[1] == ' ' ? q.substring(2) : q.substring(1));
        }
        final label = switch (kind) {
          'TIP' => '建议',
          'IMPORTANT' => '重要',
          'WARNING' => '注意',
          'CAUTION' => '警告',
          _ => '提示',
        };
        final accent = switch (kind) {
          'TIP' => palette.isDark ? const Color(0xFF7CB983) : const Color(0xFF3A7B47),
          'IMPORTANT' => palette.isDark ? const Color(0xFFB79CED) : const Color(0xFF6B4EA0),
          'WARNING' => palette.isDark ? const Color(0xFFE0B46A) : const Color(0xFFAD6D1A),
          'CAUTION' => palette.warningRed,
          _ => palette.linkBlue,
        };
        children.add(
          Container(
            margin: const EdgeInsets.symmetric(vertical: 6),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 9),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: palette.isDark ? 0.12 : 0.065),
              borderRadius: const BorderRadius.only(
                topRight: Radius.circular(6),
                bottomRight: Radius.circular(6),
              ),
              border: Border(left: BorderSide(color: accent, width: 3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  label,
                  style: TextStyle(color: accent, fontSize: 13, fontWeight: FontWeight.w700),
                ),
                if (alertLines.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  _styledText(
                    alertLines.join('\n'),
                    TextStyle(color: _ink, fontSize: 14.5, height: 1.65),
                  ),
                ],
              ],
            ),
          ),
        );
      } else if (_detailsOpenRe.firstMatch(trimmed) case final det?) {
        var summary = (det.group(1) ?? '').trim();
        final detLines = <String>[];
        while (i + 1 < lines.length && lines[i + 1].trim().toLowerCase() != '</details>') {
          i++;
          final t = lines[i].trim();
          if (summary.isEmpty) {
            final sm = _summaryLineRe.firstMatch(t);
            if (sm != null) {
              summary = sm.group(1)!.trim();
              continue;
            }
          }
          detLines.add(lines[i]);
        }
        if (i + 1 < lines.length && lines[i + 1].trim().toLowerCase() == '</details>') {
          i++;
        }
        children.add(
          Container(
            margin: const EdgeInsets.symmetric(vertical: 6),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 9),
            decoration: BoxDecoration(
              color: _ink.withValues(alpha: palette.isDark ? 0.07 : 0.04),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: palette.dividerDark, width: 0.6),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '▸ ${summary.isEmpty ? '详情' : summary}',
                  style: TextStyle(color: _title, fontSize: 14.5, fontWeight: FontWeight.w600),
                ),
                if (detLines.join('\n').trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  _styledText(
                    detLines.join('\n').trim(),
                    TextStyle(color: _quote, fontSize: 14.2, height: 1.65),
                  ),
                ],
              ],
            ),
          ),
        );
      } else if (_centerHRe.firstMatch(trimmed) case final ch?) {
        final lvl = int.parse(ch.group(1)!);
        final fontSize = lvl == 1 ? 18.0 : (lvl == 2 ? 16.66 : 15.8);
        children.add(
          Padding(
            padding: EdgeInsets.only(top: lvl == 1 ? 0 : 8, bottom: lvl == 1 ? 10 : 6),
            child: _styledText(
              ch.group(2)!.trim(),
              TextStyle(color: _title, fontSize: fontSize, fontWeight: FontWeight.w700, height: 1.52),
              align: TextAlign.center,
            ),
          ),
        );
      } else if (_centerPRe.firstMatch(trimmed) case final cp?) {
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: _styledText(
              cp.group(2)!.trim(),
              TextStyle(color: _ink, fontSize: 15.5, height: 1.75),
              align: TextAlign.center,
            ),
          ),
        );
      } else if (_centerDivOpenRe.hasMatch(trimmed)) {
        final blockLines = <String>[];
        while (i + 1 < lines.length && lines[i + 1].trim().toLowerCase() != '</div>') {
          i++;
          final t = lines[i].trim();
          if (t.isNotEmpty) blockLines.add(t);
        }
        if (i + 1 < lines.length && lines[i + 1].trim().toLowerCase() == '</div>') {
          i++;
        }
        for (final bl in blockLines) {
          final isH1 = bl.startsWith('# ');
          final isH2 = bl.startsWith('## ');
          children.add(
            Padding(
              padding: EdgeInsets.symmetric(vertical: isH1 || isH2 ? 5 : 3),
              child: _styledText(
                isH1 ? bl.substring(2) : (isH2 ? bl.substring(3) : bl),
                isH1 || isH2
                    ? TextStyle(
                        color: _title,
                        fontSize: isH1 ? 18.0 : 16.66,
                        fontWeight: FontWeight.w700,
                        height: 1.52,
                      )
                    : TextStyle(color: _ink, fontSize: 15.5, height: 1.75),
                align: TextAlign.center,
              ),
            ),
          );
        }
      } else if (line.startsWith('> ')) {
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 5, right: 8),
                  child: Image(
                    image: SmartisanAssets.imageProvider(
                      palette.isDark ? 'quote_sign_dark' : 'quote_sign',
                      isDark: false,
                      scale: 3.0,
                    ),
                    width: 13,
                    height: 10,
                    color: palette.isDark ? const Color(0xFF77716A) : const Color(0x55724F2D),
                  ),
                ),
                Expanded(
                  child: _styledText(
                    line.substring(2),
                    TextStyle(color: _quote, fontSize: 14.5, height: 1.7),
                  ),
                ),
              ],
            ),
          ),
        );
      } else if (line.startsWith('- [x] ') || line.startsWith('- [X] ')) {
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Image(
                  image: SmartisanAssets.imageProvider('todo_checked', isDark: false, scale: 3.0),
                  width: 24,
                  height: 24,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: _styledText(
                    line.substring(6),
                    TextStyle(
                      color: palette.timeText,
                      fontSize: 15,
                      decoration: TextDecoration.lineThrough,
                      decorationColor: palette.timeText,
                      height: 1.65,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      } else if (line.startsWith('- [ ] ')) {
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Image(
                  image: SmartisanAssets.imageProvider('todo_unchecked', isDark: false, scale: 3.0),
                  width: 24,
                  height: 24,
                  color: palette.isDark ? const Color(0xFF7B7670) : null,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: _styledText(
                    line.substring(6),
                    TextStyle(color: _ink, fontSize: 15, height: 1.65),
                  ),
                ),
              ],
            ),
          ),
        );
      } else if (line.startsWith('- ')) {
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 10.5, right: 9),
                  child: Container(
                    width: 4.5,
                    height: 4.5,
                    decoration: BoxDecoration(
                      color: palette.isDark ? const Color(0xFF8A827A) : const Color(0x4C724F2D),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Expanded(
                  child: _styledText(
                    line.substring(2),
                    TextStyle(color: _ink, fontSize: 15.5, height: 1.75),
                  ),
                ),
              ],
            ),
          ),
        );
      } else if (line.trim() == '---' || line.trim() == '***') {
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Container(height: 0.7, color: palette.dividerDark),
          ),
        );
      } else if (line.trim().isEmpty) {
        children.add(const SizedBox(height: 8));
      } else {
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: _styledText(line, TextStyle(color: _ink, fontSize: 15.5, height: 1.72)),
          ),
        );
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }

  Widget _styledText(String raw, TextStyle base, {TextAlign align = TextAlign.start}) {
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final m in _inlineTokenRe.allMatches(raw)) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: raw.substring(cursor, m.start), style: base));
      }
      if (m.group(1) != null) {
        spans.add(
          TextSpan(
            text: m.group(1),
            style: base.copyWith(fontWeight: FontWeight.w700, color: _title),
          ),
        );
      } else if (m.group(2) != null) {
        spans.add(
          TextSpan(
            text: m.group(2),
            style: base.copyWith(
              backgroundColor: const Color(0xFFD6A943).withValues(
                alpha: palette.isDark ? 0.28 : 0.22,
              ),
            ),
          ),
        );
      } else if (m.group(3) != null) {
        spans.add(
          TextSpan(
            text: ' ${m.group(3)} ',
            style: base.copyWith(
              fontFamily: 'monospace',
              fontSize: (base.fontSize ?? 15) * 0.9,
              backgroundColor: _ink.withValues(alpha: 0.08),
            ),
          ),
        );
      } else if (m.group(4) != null) {
        spans.add(
          TextSpan(
            text: _prettyMath(m.group(4)!),
            style: base.copyWith(
              fontFamily: 'Georgia',
              fontStyle: FontStyle.italic,
              color: _title,
            ),
          ),
        );
      } else if (m.group(5) != null) {
        spans.add(
          TextSpan(
            text: m.group(5)!.split('|').last.trim(),
            style: base.copyWith(
              color: palette.linkBlue,
              decoration: TextDecoration.underline,
              decorationColor: palette.linkBlue.withValues(alpha: 0.55),
            ),
          ),
        );
      }
      cursor = m.end;
    }
    if (cursor < raw.length) {
      spans.add(TextSpan(text: raw.substring(cursor), style: base));
    }
    return Text.rich(TextSpan(children: spans), textAlign: align);
  }
}
