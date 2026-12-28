import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../../bridge/rust_bridge.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/paper_surface.dart';
import '../../widgets/smartisan_app_bar.dart';
import '../../widgets/smartisan_icons.dart';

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
  late PaperStyle _cardStyle;
  late bool _showFooter;
  late TextEditingController _footerCtrl;
  bool _showLines = false;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _cardStyle = widget.note.paperStyle;
    _showFooter = widget.controller.showShareFooter;
    _footerCtrl = TextEditingController(text: widget.controller.shareFooterText);
  }

  @override
  void dispose() {
    _footerCtrl.dispose();
    super.dispose();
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
      final file = File(
        '${dir.path}/smartisan_card_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await file.writeAsBytes(byteData.buffer.asUint8List());
      await Share.shareXFiles([XFile(file.path)], text: widget.note.title);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportNineGridImages() async {
    setState(() => _exporting = true);
    try {
      final fullImage = await _captureCardImage(pixelRatio: 2.5);
      final w = fullImage.width;
      final h = fullImage.height;
      final sliceCount = (h / (w * 1.15)).ceil().clamp(1, 9);
      final sliceHeight = (h / sliceCount).ceil();
      final dir = await getTemporaryDirectory();
      final files = <XFile>[];

      for (var i = 0; i < sliceCount; i++) {
        final top = i * sliceHeight;
        final actualH = (top + sliceHeight > h) ? (h - top) : sliceHeight;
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
          final f = File(
            '${dir.path}/smartisan_grid_${DateTime.now().millisecondsSinceEpoch}_${i + 1}.png',
          );
          await f.writeAsBytes(bytes.buffer.asUint8List());
          files.add(XFile(f.path));
        }
      }
      if (files.isNotEmpty) {
        await Share.shareXFiles(files, text: '${widget.note.title}（分页卡片）');
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportMarkdown() async {
    final dir = await getTemporaryDirectory();
    final safeName = widget.note.title.replaceAll(RegExp(r'[/\\:*?"<>|]'), '_');
    final file = File('${dir.path}/$safeName.md');
    await file.writeAsString(widget.note.content);
    await Share.shareXFiles([XFile(file.path)], text: widget.note.title);
  }

  Future<void> _exportPdf() async {
    setState(() => _exporting = true);
    try {
      final image = await _captureCardImage(pixelRatio: 2.5);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;
      final Uint8List pngBytes = byteData.buffer.asUint8List();

      final doc = pw.Document();
      final memImage = pw.MemoryImage(pngBytes);
      doc.addPage(
        pw.Page(
          margin: const pw.EdgeInsets.all(18),
          build: (ctx) => pw.Center(child: pw.Image(memImage, fit: pw.BoxFit.contain)),
        ),
      );
      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}/smartisan_note_${DateTime.now().millisecondsSinceEpoch}.pdf',
      );
      await file.writeAsBytes(await doc.save());
      await Share.shareXFiles([XFile(file.path)], text: widget.note.title);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final appPalette = widget.controller.palette;
    final cardPalette = SmartisanPalette.forPaper(_cardStyle);

    return Scaffold(
      backgroundColor: appPalette.isDark ? const Color(0xFF100F10) : const Color(0xFFE7DFD3),
      body: Column(
        children: [
          SmartisanTitleBar(
            palette: appPalette,
            title: '长图与导出工作室',
            leading: SmartisanBarButton(
              palette: appPalette,
              icon: Icons.arrow_back_ios_new_rounded,
              label: '返回',
              onTap: () => Navigator.pop(context),
            ),
            trailing: SmartisanBarButton(
              palette: appPalette,
              icon: Icons.copy_all_rounded,
              tooltip: '复制纯 Markdown',
              onTap: () {
                Clipboard.setData(ClipboardData(text: widget.note.content));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('已复制 Markdown 全文')),
                );
              },
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: RepaintBoundary(
                    key: _captureKey,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.22),
                            blurRadius: 22,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: PaperSurface(
                        palette: cardPalette,
                        showLines: _showLines,
                        borderRadius: BorderRadius.circular(10),
                        child: _ClassicLongCardBody(
                          note: widget.note,
                          palette: cardPalette,
                          showFooter: _showFooter,
                          footerText: _footerCtrl.text,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Container(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              MediaQuery.paddingOf(context).bottom + 12,
            ),
            decoration: BoxDecoration(
              color: appPalette.surfaceElevated,
              border: Border(top: BorderSide(color: appPalette.dividerDark)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                PaperStyleSelector(
                  selected: _cardStyle,
                  onSelect: (s) => setState(() => _cardStyle = s),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    FilterChip(
                      label: const Text('信纸横线'),
                      selected: _showLines,
                      onSelected: (v) => setState(() => _showLines = v),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: const Text('经典落款'),
                      selected: _showFooter,
                      onSelected: (v) {
                        setState(() => _showFooter = v);
                        widget.controller.setShareFooter(show: v);
                      },
                    ),
                    const SizedBox(width: 8),
                    if (_showFooter)
                      Expanded(
                        child: TextField(
                          controller: _footerCtrl,
                          style: TextStyle(fontSize: 12.5, color: appPalette.bodyText),
                          decoration: const InputDecoration(
                            isDense: true,
                            hintText: '自定义落款',
                            border: UnderlineInputBorder(),
                          ),
                          onChanged: (v) {
                            setState(() {});
                            widget.controller.setShareFooter(text: v);
                          },
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _exporting ? null : _exportLongImage,
                        icon: const Icon(Icons.image_outlined, size: 18),
                        label: const Text('3x 长图'),
                        style: FilledButton.styleFrom(
                          backgroundColor: appPalette.titleBarBottom,
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _exporting ? null : _exportNineGridImages,
                        icon: const Icon(Icons.grid_view_rounded, size: 17),
                        label: const Text('切图卡片'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.outlined(
                      tooltip: '导出 PDF',
                      onPressed: _exporting ? null : _exportPdf,
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 19),
                    ),
                    const SizedBox(width: 4),
                    IconButton.outlined(
                      tooltip: '导出 Markdown',
                      onPressed: _exporting ? null : _exportMarkdown,
                      icon: const Icon(Icons.description_outlined, size: 19),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ClassicLongCardBody extends StatelessWidget {
  const _ClassicLongCardBody({
    required this.note,
    required this.palette,
    required this.showFooter,
    required this.footerText,
  });

  final NoteDetailModel note;
  final SmartisanPalette palette;
  final bool showFooter;
  final String footerText;

  static final RegExp _imgRe = RegExp(r'^!\[([^\]]*)\]\(attachment://([a-fA-F0-9]{64})\)$');

  @override
  Widget build(BuildContext context) {
    final lines = note.content.split('\n');
    final blocks = <Widget>[];
    for (final raw in lines) {
      final line = raw.trimRight();
      final imgMatch = _imgRe.firstMatch(line.trim());
      if (imgMatch != null) {
        blocks.add(
          FutureBuilder<String?>(
            future: RustCore.instance.getAttachmentPath(imgMatch.group(2)!),
            builder: (ctx, snap) {
              if (snap.data == null) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Column(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image.file(File(snap.data!), fit: BoxFit.cover),
                    ),
                    if (imgMatch.group(1)!.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        imgMatch.group(1)!,
                        style: TextStyle(
                          color: palette.quoteText,
                          fontSize: 12.5,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        );
      } else if (line.startsWith('# ')) {
        blocks.add(Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            line.substring(2),
            style: TextStyle(
              color: palette.listTitle,
              fontSize: 22,
              fontWeight: FontWeight.w700,
              height: 1.4,
            ),
          ),
        ));
      } else if (line.startsWith('## ')) {
        blocks.add(Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 6),
          child: Text(
            line.substring(3),
            style: TextStyle(
              color: palette.listTitle,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
        ));
      } else if (line.startsWith('> ')) {
        blocks.add(Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: palette.cursorColor, width: 3)),
          ),
          child: Text(
            line.substring(2),
            style: TextStyle(
              color: palette.quoteText,
              fontSize: 14.5,
              fontStyle: FontStyle.italic,
              height: 1.65,
            ),
          ),
        ));
      } else if (line.startsWith('- [x] ') || line.startsWith('- [X] ')) {
        blocks.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Text(
            '☑ ${line.substring(6)}',
            style: TextStyle(
              color: palette.timeText,
              fontSize: 15,
              decoration: TextDecoration.lineThrough,
              height: 1.6,
            ),
          ),
        ));
      } else if (line.startsWith('- [ ] ')) {
        blocks.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Text(
            '☐ ${line.substring(6)}',
            style: TextStyle(color: palette.bodyText, fontSize: 15, height: 1.6),
          ),
        ));
      } else if (line.trim().isEmpty) {
        blocks.add(const SizedBox(height: 8));
      } else {
        blocks.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 2.5),
          child: Text(
            line.replaceAll('**', ''),
            style: TextStyle(color: palette.bodyText, fontSize: 15.5, height: 1.78),
          ),
        ));
      }
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 26, 26, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                DateFormat('yyyy年M月d日  HH:mm').format(note.updatedAt.toLocal()),
                style: TextStyle(
                  color: palette.timeText,
                  fontSize: 11.5,
                  letterSpacing: 0.6,
                ),
              ),
              const Spacer(),
              Text(
                '${note.wordCount} 字',
                style: TextStyle(color: palette.timeText, fontSize: 11.5),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SmartisanDivider(palette: palette),
          const SizedBox(height: 18),
          ...blocks,
          if (showFooter) ...[
            const SizedBox(height: 26),
            SmartisanDivider(palette: palette),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.edit_note_rounded, size: 16, color: palette.quoteText),
                const SizedBox(width: 6),
                Text(
                  footerText.trim().isEmpty ? '发自锤子便签 Neo' : footerText.trim(),
                  style: TextStyle(
                    color: palette.quoteText,
                    fontSize: 12,
                    letterSpacing: 1.2,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
