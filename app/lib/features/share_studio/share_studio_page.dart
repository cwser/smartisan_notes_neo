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
import '../../widgets/smartisan_dialogs.dart';

enum _ShareMenuAction {
  shareLongImage,
  shareNineGrid,
  exportPdf,
  exportMarkdown,
  toggleCardTheme,
  toggleFooter,
}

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
  late String _footerStyle;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _cardDark = false;
    _showFooter = widget.controller.showShareFooter;
    _footerStyle = widget.controller.shareFooterStyle;
  }

  Future<ui.Image> _captureCardImage({double pixelRatio = 3.0}) async {
    final boundary = _captureKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
    return boundary.toImage(pixelRatio: pixelRatio);
  }

  Future<void> _exportLongImage() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final image = await _captureCardImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/smartisan_${DateTime.now().millisecondsSinceEpoch}.png');
      await file.writeAsBytes(byteData.buffer.asUint8List());
      await Share.shareXFiles([XFile(file.path)], text: widget.note.title);
    } catch (_) {
      if (mounted) showSmartisanToast(context, '生成长图失败');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportNineGrid() async {
    if (_exporting) return;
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
    if (_exporting) return;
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

  Future<void> _openShareActionSheet(bool isDark) async {
    final choice = await showSmartisanActionSheet<_ShareMenuAction>(
      context: context,
      isDark: isDark,
      title: '以图片形式分享',
      actions: [
        const SmartisanSheetAction(
          label: '分享长图',
          value: _ShareMenuAction.shareLongImage,
        ),
        const SmartisanSheetAction(
          label: '切分九宫格分享',
          value: _ShareMenuAction.shareNineGrid,
        ),
        const SmartisanSheetAction(
          label: '导出 PDF 文档',
          value: _ShareMenuAction.exportPdf,
        ),
        const SmartisanSheetAction(
          label: '导出 Markdown 文件',
          value: _ShareMenuAction.exportMarkdown,
        ),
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
        final next = !_showFooter;
        setState(() => _showFooter = next);
        await widget.controller.setShareFooter(show: next);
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
                  const SizedBox(width: 4),
                  SmartisanTitleBarIconButton(
                    isDark: isDark,
                    assetKey: 'btn_share',
                    tooltip: '分享与导出',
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
                    padding: EdgeInsets.fromLTRB(10, 14, 10, 28 + bottomInset),
                    child: Center(
                      child: SizedBox(
                        width: cardWidth,
                        child: RepaintBoundary(
                          key: _captureKey,
                          child: _buildAuthenticStationeryCard(cardPalette, isDark),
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

  Widget _buildAuthenticStationeryCard(SmartisanPalette cardPalette, bool hostDark) {
    final cardPaperColor = _cardDark ? const Color(0xFF1F1E20) : const Color(0xFFFDFBF5);
    final frameLineColor = _cardDark ? const Color(0xFF3E3B3E) : const Color(0xFFDAD1C2);

    return Container(
      decoration: BoxDecoration(
        color: cardPaperColor,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: hostDark ? 0.36 : 0.14),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: EdgeInsets.fromLTRB(14, 22, 14, _showFooter ? 28 : 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CustomPaint(
            painter: _NotchedCalligraphyFramePainter(lineColor: frameLineColor),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 24, 22, 28),
              child: _LongImageContent(
                content: widget.note.content,
                palette: cardPalette,
              ),
            ),
          ),
          if (_showFooter) ...[
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.only(left: 10),
              child: (_footerStyle == 'smartisan' || _footerStyle == 'some')
                  ? Align(
                      alignment: Alignment.centerLeft,
                      child: Image(
                        image: SmartisanAssets.imageProvider(
                          _footerStyle == 'some'
                              ? 'footer_sender_some'
                              : 'footer_sender_smartisan',
                          isDark: false,
                          scale: 3.0,
                        ),
                        height: 18,
                        fit: BoxFit.contain,
                        color: _cardDark ? const Color(0xFF8C8680) : null,
                      ),
                    )
                  : Row(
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
  static final RegExp _boldRe = RegExp(r'\*\*([^*\n]+)\*\*');

  @override
  Widget build(BuildContext context) {
    final lines = content.split('\n');
    final children = <Widget>[];
    for (final raw in lines) {
      final line = raw.trimRight();
      final m = _imgRe.firstMatch(line.trim());
      if (m != null) {
        final cap = (m.group(1) ?? '').trim();
        final path = RustCore.instance.cachedAttachmentPath(m.group(2)!);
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
                color: palette.listTitle,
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
                color: palette.listTitle,
                fontSize: 16.66,
                fontWeight: FontWeight.w700,
                height: 1.55,
              ),
            ),
          ),
        );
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
                    TextStyle(color: palette.quoteText, fontSize: 14.5, height: 1.7),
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
                    TextStyle(color: palette.bodyText, fontSize: 15, height: 1.65),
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
                    TextStyle(color: palette.bodyText, fontSize: 15.5, height: 1.75),
                  ),
                ),
              ],
            ),
          ),
        );
      } else if (line.startsWith('[居中] ')) {
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: _styledText(
              line.substring(5),
              TextStyle(color: palette.bodyText, fontSize: 15.5, height: 1.75),
              align: TextAlign.center,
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
            child: _styledText(
              line,
              TextStyle(color: palette.bodyText, fontSize: 15.5, height: 1.72),
            ),
          ),
        );
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }

  Widget _styledText(String raw, TextStyle base, {TextAlign align = TextAlign.start}) {
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final m in _boldRe.allMatches(raw)) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: raw.substring(cursor, m.start), style: base));
      }
      spans.add(
        TextSpan(
          text: m.group(1),
          style: base.copyWith(fontWeight: FontWeight.w700, color: palette.listTitle),
        ),
      );
      cursor = m.end;
    }
    if (cursor < raw.length) {
      spans.add(TextSpan(text: raw.substring(cursor), style: base));
    }
    return Text.rich(TextSpan(children: spans), textAlign: align);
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
