import '../../widgets/smartisan_resize.dart';
import '../../l10n/strings.dart';
import 'dart:io';
import 'dart:typed_data';
import 'dart:math' as math;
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
import '../../theme/smartisan_assets.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_app_bar.dart';
import '../../widgets/smartisan_dialogs.dart';
import 'share_sender.dart';

enum ShareCardTemplate {
  classic('经典信纸', Color(0xFFFFFCF6), Color(0xFF7A5635)),
  minimal('极简白卡', Color(0xFFFFFFFF), Color(0xFF444444)),
  obsidian('黑金夜读', Color(0xFF171619), Color(0xFFC9A96E)),
  magazine('杂志排版', Color(0xFFFAF6EE), Color(0xFF9C4B31)),
  celadon('清新青瓷', Color(0xFFF0F5F0), Color(0xFF4E6E5D));

  const ShareCardTemplate(this.label, this.swatchBg, this.swatchAccent);
  final String label;
  final Color swatchBg;
  final Color swatchAccent;
}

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
  ShareCardTemplate _template = ShareCardTemplate.classic;
  double _fontScale = 1.0; // 0.90 (小), 1.00 (中), 1.12 (大)
  double _padScale = 1.0; // 0.80 (紧凑), 1.00 (适中), 1.22 (舒展)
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
                    padding: const EdgeInsets.fromLTRB(10, 14, 10, 18),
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
                              child: _buildTemplateCard(cardPalette, cardWidth / 495),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            _buildStudioToolbar(p, bottomInset),
          ],
        ),
      ),
    );
  }

  Widget _buildStudioToolbar(SmartisanPalette p, double bottomInset) {
    final isDark = p.isDark;
    final barBg = isDark ? p.cardBg : p.paperBg;
    final border = p.dividerDark;
    final accent = isDark ? const Color(0xFFD1AF85) : p.titleBarColor;
    final subText = p.quoteText;

    Widget segBtn(String label, bool active, VoidCallback onTap) {
      return GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
          decoration: BoxDecoration(
            color: active ? accent.withValues(alpha: isDark ? 0.24 : 0.14) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active ? accent.withValues(alpha: 0.7) : Colors.transparent,
              width: 0.7,
            ),
          ),
          child: Text(
            context.tr(label),
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              color: active ? accent : subText,
            ),
          ),
        ),
      );
    }

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: barBg,
        border: Border(top: BorderSide(color: border, width: 0.7)),
      ),
      padding: EdgeInsets.fromLTRB(10, 8, 10, 8 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final tpl in ShareCardTemplate.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 7),
                    child: GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _template = tpl);
                      },
                      child: AnimatedContainer(
                        duration: SmartisanMotion.navTransit,
                        curve: SmartisanMotion.decelerateQuint,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: _template == tpl
                              ? accent.withValues(alpha: isDark ? 0.22 : 0.14)
                              : (isDark ? const Color(0xFF2A282A) : Colors.white.withValues(alpha: 0.72)),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: _template == tpl ? accent : border,
                            width: _template == tpl ? 1.0 : 0.7,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 11,
                              height: 11,
                              decoration: BoxDecoration(
                                color: tpl.swatchBg,
                                shape: BoxShape.circle,
                                border: Border.all(color: tpl.swatchAccent, width: 1.4),
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              context.tr(tpl.label),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: _template == tpl ? FontWeight.w600 : FontWeight.w500,
                                color: _template == tpl ? accent : (isDark ? p.listTitle : const Color(0xFF55473A)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                Text(context.tr('字号'), style: TextStyle(fontSize: 11.5, color: subText)),
                const SizedBox(width: 4),
                segBtn('小', _fontScale < 0.95, () => setState(() => _fontScale = 0.90)),
                segBtn('中', _fontScale >= 0.95 && _fontScale <= 1.05, () => setState(() => _fontScale = 1.0)),
                segBtn('大', _fontScale > 1.05, () => setState(() => _fontScale = 1.12)),
                Container(
                  width: 0.7,
                  height: 14,
                  margin: const EdgeInsets.symmetric(horizontal: 10),
                  color: border,
                ),
                Text(context.tr('边距'), style: TextStyle(fontSize: 11.5, color: subText)),
                const SizedBox(width: 4),
                segBtn('紧凑', _padScale < 0.9, () => setState(() => _padScale = 0.80)),
                segBtn('适中', _padScale >= 0.9 && _padScale <= 1.1, () => setState(() => _padScale = 1.0)),
                segBtn('舒展', _padScale > 1.1, () => setState(() => _padScale = 1.22)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTemplateCard(SmartisanPalette cardPalette, double scale) {
    if (_template == ShareCardTemplate.classic) {
      return _buildAuthenticStationeryCard(cardPalette, scale);
    }
    return _buildStyledEditorialCard(scale);
  }

  Widget _buildFooterWidget(double scale, {required bool darkFooter, Color? customColor}) {
    if (!_showFooter) return SizedBox(height: 18 * scale);
    return Padding(
      padding: EdgeInsets.fromLTRB(24 * scale, 4.33 * scale, 24 * scale, 22 * scale),
      child: _footerStyle == 'custom'
          ? Text(
              widget.controller.shareFooterText,
              style: TextStyle(
                color: customColor ??
                    (darkFooter ? const Color(0xFFACA5A0) : const Color(0xFFAA9E91)),
                fontSize: 14 * scale,
                height: 1.35,
              ),
            )
          : Align(
              alignment: Alignment.centerLeft,
              child: ShareSender(
                some: _footerStyle == 'some',
                isDark: darkFooter,
                height: 16 * scale,
              ),
            ),
    );
  }

  Widget _buildStyledEditorialCard(double scale) {
    final bool darkCard;
    final Color bg;
    final Color border;
    final Color accent;
    final Color ink;
    final Color titleColor;
    final Color quoteColor;
    switch (_template) {
      case ShareCardTemplate.minimal:
        darkCard = _cardDark;
        bg = darkCard ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF);
        border = darkCard ? const Color(0xFF323236) : const Color(0xFFE6E6E6);
        accent = darkCard ? const Color(0xFF8E8E93) : const Color(0xFF333333);
        ink = darkCard ? const Color(0xFFE5E5EA) : const Color(0xFF2B2B2B);
        titleColor = darkCard ? const Color(0xFFFFFFFF) : const Color(0xFF111111);
        quoteColor = darkCard ? const Color(0xFF98989D) : const Color(0xFF6E6E73);
      case ShareCardTemplate.obsidian:
        darkCard = true;
        bg = const Color(0xFF171619);
        border = const Color(0xFF4A3D28);
        accent = const Color(0xFFC9A96E);
        ink = const Color(0xFFE6DFD3);
        titleColor = const Color(0xFFF6EFE2);
        quoteColor = const Color(0xFFA89C89);
      case ShareCardTemplate.magazine:
        darkCard = _cardDark;
        bg = darkCard ? const Color(0xFF221E1B) : const Color(0xFFFAF6EE);
        border = darkCard ? const Color(0xFF3E352E) : const Color(0xFFE4D8C5);
        accent = darkCard ? const Color(0xFFD98B6C) : const Color(0xFF9C4B31);
        ink = darkCard ? const Color(0xFFE5DDD3) : const Color(0xFF3D3127);
        titleColor = darkCard ? const Color(0xFFF7EFE4) : const Color(0xFF241B14);
        quoteColor = darkCard ? const Color(0xFFA7998B) : const Color(0xFF7D6B5A);
      case ShareCardTemplate.celadon:
        darkCard = _cardDark;
        bg = darkCard ? const Color(0xFF19211D) : const Color(0xFFF0F5F0);
        border = darkCard ? const Color(0xFF2E3E36) : const Color(0xFFD2E0D4);
        accent = darkCard ? const Color(0xFF8AB39A) : const Color(0xFF4E6E5D);
        ink = darkCard ? const Color(0xFFDCE6DF) : const Color(0xFF2C3A32);
        titleColor = darkCard ? const Color(0xFFF1F7F3) : const Color(0xFF1A2820);
        quoteColor = darkCard ? const Color(0xFF95A89D) : const Color(0xFF5D7266);
      case ShareCardTemplate.classic:
        return _buildAuthenticStationeryCard(SmartisanPalette.resolve(isDark: _cardDark), scale);
    }

    final resolvedPalette = SmartisanPalette.resolve(isDark: darkCard);
    final padH = 44 * scale * _padScale;
    final padTop = 36 * scale * _padScale;
    final padBot = 28 * scale * _padScale;
    final dateStr = DateFormat('yyyy · MM · dd').format(widget.note.updatedAt.toLocal());

    return ColoredBox(
      color: bg,
      child: Container(
        margin: EdgeInsets.all(14 * scale),
        decoration: BoxDecoration(
          border: Border.all(color: border, width: _template == ShareCardTemplate.obsidian ? 1.1 : 0.9),
          borderRadius: BorderRadius.circular(_template == ShareCardTemplate.minimal ? 4 : 2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_template == ShareCardTemplate.magazine) ...[
              Container(height: 3.5, color: accent),
              Padding(
                padding: EdgeInsets.fromLTRB(padH, 16 * scale, padH, 0),
                child: Row(
                  children: [
                    Text(
                      dateStr,
                      style: TextStyle(
                        color: accent,
                        fontSize: 11.5 * scale,
                        letterSpacing: 1.6,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      context.tr('锤子便签'),
                      style: TextStyle(
                        color: quoteColor,
                        fontSize: 11 * scale,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(padH, 8 * scale, padH, 0),
                child: Container(height: 0.7, color: border),
              ),
            ] else if (_template == ShareCardTemplate.obsidian) ...[
              Padding(
                padding: EdgeInsets.fromLTRB(padH, 20 * scale, padH, 0),
                child: Row(
                  children: [
                    Container(width: 24 * scale, height: 1.5, color: accent),
                    const SizedBox(width: 8),
                    Text(
                      dateStr,
                      style: TextStyle(
                        color: accent.withValues(alpha: 0.85),
                        fontSize: 11 * scale,
                        letterSpacing: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            Padding(
              padding: EdgeInsets.fromLTRB(padH, padTop, padH, padBot),
              child: _LongImageContent(
                content: widget.note.content,
                palette: resolvedPalette,
                core: widget.controller.core,
                fontScale: _fontScale,
                inkOverride: ink,
                titleOverride: titleColor,
                quoteOverride: quoteColor,
                accentOverride: accent,
              ),
            ),
            if (_showFooter)
              Padding(
                padding: EdgeInsets.fromLTRB(padH, 0, padH, 8 * scale),
                child: Container(height: 0.6, color: border),
              ),
            _buildFooterWidget(scale, darkFooter: darkCard, customColor: quoteColor),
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
                54.5 * scale * _padScale,
                47 * scale * _padScale,
                54.5 * scale * _padScale,
                32 * scale * _padScale,
              ),
              child: _LongImageContent(
                content: widget.note.content,
                palette: palette,
                core: widget.controller.core,
                fontScale: _fontScale,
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
    this.fontScale = 1.0,
    this.inkOverride,
    this.titleOverride,
    this.quoteOverride,
    this.accentOverride,
  });

  final RustCore core;
  final String content;
  final double fontScale;
  final Color? inkOverride;
  final Color? titleOverride;
  final Color? quoteOverride;
  final Color? accentOverride;
  Color get _ink => inkOverride ?? (palette.isDark ? palette.bodyText : const Color(0xFF65523E));
  Color get _title => titleOverride ?? palette.listTitle;
  Color get _quote => quoteOverride ?? palette.quoteText;
  final SmartisanPalette palette;

  static final RegExp _imgRe = RegExp(r'^!\[([^\]]*)\]\(attachment://([a-fA-F0-9]{64})\)$');
  static final RegExp _inlineTokenRe = RegExp(
    r'\*\*([^*\n]+)\*\*|==([^=\n]+)==|`([^`\n]+)`|\$([^$\n]+)\$|\[\[([^\[\]\n]+)\]\]',
  );

  static String _prettyMath(String raw) {
    const sup = {'0': '⁰', '1': '¹', '2': '²', '3': '³', '4': '⁴', '5': '⁵', '6': '⁶', '7': '⁷', '8': '⁸', '9': '⁹', 'n': 'ⁿ'};
    return raw
        .replaceAll(r'\times', '×')
        .replaceAll(r'\pi', 'π')
        .replaceAll(r'\alpha', 'α')
        .replaceAll(r'\beta', 'β')
        .replaceAll(r'\sum', '∑')
        .replaceAll(r'\sqrt', '√')
        .replaceAllMapped(RegExp(r'\^([0-9n])'), (m) => sup[m.group(1)!] ?? m.group(0)!);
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
                      fontSize: 10.5 * fontScale,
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
                    fontSize: 12.5 * fontScale,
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
                  fontSize: 16 * fontScale,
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
                fontSize: 18.0 * fontScale,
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
                fontSize: 16.66 * fontScale,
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
                    color: accentOverride ??
                        (palette.isDark ? const Color(0xFF77716A) : const Color(0x55724F2D)),
                  ),
                ),
                Expanded(
                  child: _styledText(
                    line.substring(2),
                    TextStyle(color: _quote, fontSize: 14.5 * fontScale, height: 1.7),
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
                      fontSize: 15 * fontScale,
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
                    TextStyle(color: _ink, fontSize: 15 * fontScale, height: 1.65),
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
                      color: accentOverride ??
                          (palette.isDark ? const Color(0xFF8A827A) : const Color(0x4C724F2D)),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Expanded(
                  child: _styledText(
                    line.substring(2),
                    TextStyle(color: _ink, fontSize: 15.5 * fontScale, height: 1.75),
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
              TextStyle(color: _ink, fontSize: 15.5 * fontScale, height: 1.75),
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
            child: _styledText(line, TextStyle(color: _ink, fontSize: 15.5 * fontScale, height: 1.72)),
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
              backgroundColor: (accentOverride ?? const Color(0xFFD6A943)).withValues(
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
              color: accentOverride ?? palette.linkBlue,
              decoration: TextDecoration.underline,
              decorationColor: (accentOverride ?? palette.linkBlue).withValues(alpha: 0.55),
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
