import 'dart:io';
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

class ShareStudioPage extends StatefulWidget {
  const ShareStudioPage({
    super.key,
    required this.controller,
    required this.note,
  });

  final AppController controller;
  final NoteDetailModel note;

  @override
  State<ShareStudioPage> createState() => _ShareStudioPageState();
}

class _ShareStudioPageState extends State<ShareStudioPage> {
  final GlobalKey _captureKey = GlobalKey();
  late bool _cardDark;
  late bool _showFooter;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _cardDark = false;
    _showFooter = widget.controller.showShareFooter;
  }

  Future<ui.Image> _captureCardImage({double pixelRatio = 3.0}) async {
    final boundary = _captureKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
    return boundary.toImage(pixelRatio: pixelRatio);
  }

  Future<void> _exportLongImage() async {
    setState(() => _exporting = true);
    try {
      final image = await _captureCardImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/smartisan_${DateTime.now().millisecondsSinceEpoch}.png');
      await file.writeAsBytes(byteData.buffer.asUint8List());
      await Share.shareXFiles([XFile(file.path)], text: widget.note.title);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportNineGrid() async {
    setState(() => _exporting = true);
    try {
      final fullImage = await _captureCardImage(pixelRatio: 2.5);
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
        final sliceImg = await recorder.endRecording().toImage(w, actualH);
        final bytes = await sliceImg.toByteData(format: ui.ImageByteFormat.png);
        if (bytes != null) {
          final f = File('${dir.path}/smartisan_part_${i + 1}.png');
          await f.writeAsBytes(bytes.buffer.asUint8List());
          files.add(XFile(f.path));
        }
      }
      if (files.isNotEmpty) {
        await Share.shareXFiles(files, text: widget.note.title);
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportPdf() async {
    setState(() => _exporting = true);
    try {
      final image = await _captureCardImage(pixelRatio: 2.5);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;
      final doc = pw.Document();
      final memImage = pw.MemoryImage(byteData.buffer.asUint8List());
      doc.addPage(
        pw.Page(
          margin: const pw.EdgeInsets.all(18),
          build: (ctx) => pw.Center(child: pw.Image(memImage, fit: pw.BoxFit.contain)),
        ),
      );
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/smartisan_${DateTime.now().millisecondsSinceEpoch}.pdf');
      await file.writeAsBytes(await doc.save());
      await Share.shareXFiles([XFile(file.path)], text: widget.note.title);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportMarkdown() async {
    final dir = await getTemporaryDirectory();
    final safe = widget.note.title.replaceAll(RegExp(r'[/\\:*?"<>|]'), '_');
    final file = File('${dir.path}/$safe.md');
    await file.writeAsString(widget.note.content);
    await Share.shareXFiles([XFile(file.path)], text: widget.note.title);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.paletteFor(context);
    final isDark = p.isDark;
    final cardPalette = SmartisanPalette.resolve(isDark: _cardDark);
    final cardPaperColor = _cardDark ? const Color(0xFF1E1D1F) : const Color(0xFFFDFBF6);
    final frameLineColor = _cardDark ? const Color(0xFF3E3B3E) : const Color(0xFFD9CFBF);

    return Scaffold(
      backgroundColor: p.windowBg,
      body: SmartisanWoodBackground(
        isDark: isDark,
        child: Column(
          children: [
            SmartisanTitleBar(
              palette: p,
              title: '以图片形式分享',
              leading: SmartisanTitleBarIconButton(
                isDark: isDark,
                assetKey: 'btn_back',
                tooltip: '返回',
                onTap: () => Navigator.pop(context),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SmartisanTitleBarIconButton(
                    isDark: isDark,
                    assetKey: 'btn_save_pic',
                    tooltip: '保存长图',
                    onTap: _exporting ? () {} : _exportLongImage,
                  ),
                  const SizedBox(width: 8),
                  SmartisanTitleBarIconButton(
                    isDark: isDark,
                    assetKey: 'btn_share',
                    tooltip: '分享长图',
                    onTap: _exporting ? () {} : _exportLongImage,
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 16, 12, 24),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 400),
                    child: RepaintBoundary(
                      key: _captureKey,
                      child: Container(
                        width: double.infinity,
                        color: cardPaperColor,
                        padding: const EdgeInsets.fromLTRB(16, 22, 16, 26),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            CustomPaint(
                              painter: _NotchedCalligraphyFramePainter(lineColor: frameLineColor),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(22, 24, 22, 26),
                                child: _LongImageContent(
                                  content: widget.note.content,
                                  palette: cardPalette,
                                ),
                              ),
                            ),
                            if (_showFooter) ...[
                              const SizedBox(height: 18),
                              Padding(
                                padding: const EdgeInsets.only(left: 12),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 18,
                                      height: 18,
                                      decoration: BoxDecoration(
                                        color: frameLineColor,
                                        shape: BoxShape.circle,
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(
                                        'T',
                                        style: TextStyle(
                                          color: cardPaperColor,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          height: 1.0,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      widget.controller.shareFooterText,
                                      style: TextStyle(
                                        color: cardPalette.timeText,
                                        fontSize: 12.5,
                                        letterSpacing: 0.6,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Container(
              padding: EdgeInsets.fromLTRB(
                14,
                10,
                14,
                MediaQuery.paddingOf(context).bottom + 10,
              ),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1F1D1F) : const Color(0xFFF9F4EA),
                border: Border(top: BorderSide(color: p.dividerDark)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      _ShareTogglePill(
                        label: '浅色信纸',
                        selected: !_cardDark,
                        isDark: isDark,
                        onTap: () => setState(() => _cardDark = false),
                      ),
                      const SizedBox(width: 8),
                      _ShareTogglePill(
                        label: '深色信纸',
                        selected: _cardDark,
                        isDark: isDark,
                        onTap: () => setState(() => _cardDark = true),
                      ),
                      const Spacer(),
                      _ShareTogglePill(
                        label: '页脚落款',
                        selected: _showFooter,
                        isDark: isDark,
                        onTap: () {
                          final next = !_showFooter;
                          setState(() => _showFooter = next);
                          widget.controller.setShareFooter(show: next);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          onPressed: _exporting ? null : _exportLongImage,
                          style: FilledButton.styleFrom(
                            backgroundColor: p.titleBarColor,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          ),
                          child: const Text('分享长图', maxLines: 1, softWrap: false),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: _exporting ? null : _exportNineGrid,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.listTitle,
                          side: BorderSide(color: p.dividerDark),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        ),
                        child: const Text('九宫格', maxLines: 1, softWrap: false),
                      ),
                      const SizedBox(width: 6),
                      IconButton.outlined(
                        onPressed: _exporting ? null : _exportPdf,
                        tooltip: '导出 PDF',
                        style: IconButton.styleFrom(
                          foregroundColor: p.listTitle,
                          side: BorderSide(color: p.dividerDark),
                        ),
                        icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                      ),
                      const SizedBox(width: 4),
                      IconButton.outlined(
                        onPressed: _exporting ? null : _exportMarkdown,
                        tooltip: '导出 Markdown',
                        style: IconButton.styleFrom(
                          foregroundColor: p.listTitle,
                          side: BorderSide(color: p.dividerDark),
                        ),
                        icon: const Icon(Icons.description_outlined, size: 18),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LongImageContent extends StatelessWidget {
  const _LongImageContent({
    required this.content,
    required this.palette,
  });

  final String content;
  final SmartisanPalette palette;

  static final RegExp _imgRe = RegExp(r'^!\[([^\]]*)\]\(attachment://([a-fA-F0-9]{64})\)$');

  @override
  Widget build(BuildContext context) {
    final lines = content.split('\n');
    final children = <Widget>[];
    for (final raw in lines) {
      final line = raw.trimRight();
      final m = _imgRe.firstMatch(line.trim());
      if (m != null) {
        final path = RustCore.instance.cachedAttachmentPath(m.group(2)!);
        if (path != null) {
          children.add(Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: Image.file(File(path), fit: BoxFit.cover),
            ),
          ));
        }
      } else if (line.startsWith('# ')) {
        children.add(Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            line.substring(2),
            style: TextStyle(
              color: palette.listTitle,
              fontSize: 20,
              fontWeight: FontWeight.w700,
              height: 1.45,
            ),
          ),
        ));
      } else if (line.startsWith('## ')) {
        children.add(Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 6),
          child: Text(
            line.substring(3),
            style: TextStyle(
              color: palette.listTitle,
              fontSize: 17.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ));
      } else if (line.startsWith('> ')) {
        children.add(Padding(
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
                child: Text(
                  line.substring(2).replaceAll('**', ''),
                  style: TextStyle(color: palette.quoteText, fontSize: 14.5, height: 1.7),
                ),
              ),
            ],
          ),
        ));
      } else if (line.startsWith('- [x] ') || line.startsWith('- [X] ')) {
        children.add(Padding(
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
                child: Text(
                  line.substring(6).replaceAll('**', ''),
                  style: TextStyle(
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
        ));
      } else if (line.startsWith('- [ ] ')) {
        children.add(Padding(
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
                child: Text(
                  line.substring(6).replaceAll('**', ''),
                  style: TextStyle(color: palette.bodyText, fontSize: 15, height: 1.65),
                ),
              ),
            ],
          ),
        ));
      } else if (line.startsWith('- ')) {
        children.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Text(
            '•  ${line.substring(2).replaceAll('**', '')}',
            style: TextStyle(color: palette.bodyText, fontSize: 15.5, height: 1.75),
          ),
        ));
      } else if (line.startsWith('[居中] ')) {
        children.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Text(
            line.substring(5).replaceAll('**', ''),
            textAlign: TextAlign.center,
            style: TextStyle(color: palette.bodyText, fontSize: 15.5, height: 1.75),
          ),
        ));
      } else if (line.trim().isEmpty) {
        children.add(const SizedBox(height: 8));
      } else {
        children.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Text(
            line.replaceAll('**', ''),
            style: TextStyle(color: palette.bodyText, fontSize: 15.5, height: 1.8),
          ),
        ));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }
}

class _NotchedCalligraphyFramePainter extends CustomPainter {
  const _NotchedCalligraphyFramePainter({required this.lineColor});

  final Color lineColor;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9;

    const notch = 4.5;
    const gap = 3.0;

    final outer = Rect.fromLTWH(notch, notch, size.width - notch * 2, size.height - notch * 2);
    final inner = outer.deflate(gap);

    canvas.drawRect(outer, paint);
    canvas.drawRect(inner, paint);

    canvas.drawRect(const Rect.fromLTWH(0, 0, notch, notch), paint);
    canvas.drawRect(Rect.fromLTWH(size.width - notch, 0, notch, notch), paint);
    canvas.drawRect(Rect.fromLTWH(0, size.height - notch, notch, notch), paint);
    canvas.drawRect(
      Rect.fromLTWH(size.width - notch, size.height - notch, notch, notch),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _NotchedCalligraphyFramePainter oldDelegate) {
    return oldDelegate.lineColor != lineColor;
  }
}

class _ShareTogglePill extends StatelessWidget {
  const _ShareTogglePill({
    required this.label,
    required this.selected,
    required this.isDark,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = selected
        ? (isDark ? const Color(0xFF3E3B3E) : const Color(0xFF786353))
        : (isDark ? const Color(0xFF282628) : const Color(0xFFFAF6EE));
    final fg = selected
        ? Colors.white
        : (isDark ? const Color(0xFFCFCFCF) : const Color(0xFF5C3C2A));
    final border = selected
        ? Colors.transparent
        : (isDark ? const Color(0xFF3E3B3E) : const Color(0xFFD6C7B2));

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: border, width: 0.8),
        ),
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          style: TextStyle(fontSize: 12.5, color: fg, fontWeight: FontWeight.w500),
        ),
      ),
    );
  }
}
