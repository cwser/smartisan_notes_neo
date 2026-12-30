import '../../l10n/strings.dart';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_dialogs.dart';

class SmartisanImageCropPage extends StatefulWidget {
  const SmartisanImageCropPage({super.key, required this.imagePath, required this.isDark});

  final String imagePath;
  final bool isDark;

  @override
  State<SmartisanImageCropPage> createState() => _SmartisanImageCropPageState();
}

enum _CropDragKind { none, move, topLeft, topRight, bottomLeft, bottomRight }

class _SmartisanImageCropPageState extends State<SmartisanImageCropPage> {
  ui.Image? _decoded;
  bool _loading = true;
  bool _exporting = false;
  int _quarterTurns = 0;
  double? _aspectRatio;
  static const _full = Rect.fromLTRB(0, 0, 1, 1);
  Rect _cropNorm = _full;
  _CropDragKind _dragKind = _CropDragKind.none;
  Offset _lastLocal = Offset.zero;

  static const List<(String, double?)> _ratios = [
    ('自由', null),
    ('1:1', 1.0),
    ('4:3', 4.0 / 3.0),
    ('16:9', 16.0 / 9.0),
    ('3:4', 3.0 / 4.0),
    ('9:16', 9.0 / 16.0),
  ];

  @override
  void initState() {
    super.initState();
    _loadImage();
  }

  Future<void> _loadImage() async {
    try {
      final bytes = await File(widget.imagePath).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame().whenComplete(codec.dispose);
      if (!mounted) {
        frame.image.dispose();
        return;
      }
      setState(() {
        _decoded = frame.image;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        showSmartisanToast(context, '无法加载图片');
        Navigator.of(context).pop();
      }
    }
  }

  @override
  void dispose() {
    _decoded?.dispose();
    super.dispose();
  }

  double get _rotatedWidth {
    final img = _decoded;
    if (img == null) return 1;
    return _quarterTurns.isOdd ? img.height.toDouble() : img.width.toDouble();
  }

  double get _rotatedHeight {
    final img = _decoded;
    if (img == null) return 1;
    return _quarterTurns.isOdd ? img.width.toDouble() : img.height.toDouble();
  }

  void _rotate90() {
    HapticFeedback.selectionClick();
    setState(() {
      _quarterTurns = (_quarterTurns + 1) % 4;
      final r = _cropNorm;
      _cropNorm = Rect.fromLTRB(1 - r.bottom, r.left, 1 - r.top, r.right);
      if (_aspectRatio != null) _aspectRatio = 1 / _aspectRatio!;
    });
  }

  void _reset() {
    HapticFeedback.selectionClick();
    setState(() {
      _quarterTurns = 0;
      _aspectRatio = null;
      _cropNorm = _full;
    });
  }

  void _applyAspectRatio(double? ratio) {
    HapticFeedback.selectionClick();
    setState(() {
      _aspectRatio = ratio;
      if (ratio == null) return;
      final relative = ratio * _rotatedHeight / _rotatedWidth;
      final w = math.min(1.0, relative);
      final h = math.min(1.0, 1 / relative);
      final center = _cropNorm.center;
      _cropNorm = Rect.fromLTWH(
        (center.dx - w / 2).clamp(0.0, 1 - w),
        (center.dy - h / 2).clamp(0.0, 1 - h),
        w,
        h,
      );
    });
  }

  Rect _imageRectInBox(Size box) {
    final imgAspect = _rotatedWidth / _rotatedHeight;
    final boxAspect = box.width / box.height;
    double w;
    double h;
    if (imgAspect > boxAspect) {
      w = box.width;
      h = w / imgAspect;
    } else {
      h = box.height;
      w = h * imgAspect;
    }
    return Rect.fromCenter(center: Offset(box.width / 2, box.height / 2), width: w, height: h);
  }

  _CropDragKind _hitTest(Offset pt, Rect cropPx) {
    const r = 28.0;
    if ((pt - cropPx.topLeft).distance <= r) return _CropDragKind.topLeft;
    if ((pt - cropPx.topRight).distance <= r) return _CropDragKind.topRight;
    if ((pt - cropPx.bottomLeft).distance <= r) return _CropDragKind.bottomLeft;
    if ((pt - cropPx.bottomRight).distance <= r) return _CropDragKind.bottomRight;
    if (cropPx.contains(pt)) return _CropDragKind.move;
    return _CropDragKind.none;
  }

  void _onPanUpdate(Offset localPos, Rect imgRect) {
    if (_dragKind == _CropDragKind.none || imgRect.width <= 0 || imgRect.height <= 0) return;
    final dx = (localPos.dx - _lastLocal.dx) / imgRect.width;
    final dy = (localPos.dy - _lastLocal.dy) / imgRect.height;
    _lastLocal = localPos;

    final crop = _cropNorm;
    if (_dragKind == _CropDragKind.move) {
      setState(
        () => _cropNorm = Rect.fromLTWH(
          (crop.left + dx).clamp(0.0, math.max(0.0, 1 - crop.width)),
          (crop.top + dy).clamp(0.0, math.max(0.0, 1 - crop.height)),
          crop.width,
          crop.height,
        ),
      );
      return;
    }
    final left = _dragKind == _CropDragKind.topLeft || _dragKind == _CropDragKind.bottomLeft;
    final top = _dragKind == _CropDragKind.topLeft || _dragKind == _CropDragKind.topRight;
    final fixedX = left ? crop.right : crop.left;
    final fixedY = top ? crop.bottom : crop.top;
    final maxW = left ? fixedX : 1 - fixedX;
    final maxH = top ? fixedY : 1 - fixedY;
    final minW = math.min(maxW, 38 / imgRect.width);
    final minH = math.min(maxH, 38 / imgRect.height);
    var w = (crop.width + (left ? -dx : dx)).clamp(minW, maxW);
    var h = (crop.height + (top ? -dy : dy)).clamp(minH, maxH);
    if (_aspectRatio case final ratio?) {
      final relative = ratio * imgRect.height / imgRect.width;
      final cap = math.min(maxW, maxH * relative);
      final floor = math.min(cap, math.max(minW, minH * relative));
      w = (dx.abs() > dy.abs() ? w : h * relative).clamp(floor, cap);
      h = w / relative;
    }
    setState(
      () => _cropNorm = Rect.fromLTWH(left ? fixedX - w : fixedX, top ? fixedY - h : fixedY, w, h),
    );
  }

  Future<void> _confirmCrop() async {
    final src = _decoded;
    if (src == null || _exporting) return;
    if (_cropNorm == _full && _quarterTurns == 0) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _exporting = true);
    try {
      final rotW = _rotatedWidth;
      final rotH = _rotatedHeight;
      final outW = math.max(1, (_cropNorm.width * rotW).round());
      final outH = math.max(1, (_cropNorm.height * rotH).round());

      // Draw directly into the final crop instead of allocating a second
      // full-resolution, rotated photo.
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.translate(
        rotW / 2 - (rotW * _cropNorm.left).round(),
        rotH / 2 - (rotH * _cropNorm.top).round(),
      );
      canvas.rotate(_quarterTurns * math.pi / 2);
      canvas.translate(-src.width / 2, -src.height / 2);
      canvas.drawImage(src, Offset.zero, Paint());
      final picture = recorder.endRecording();
      final image = await picture.toImage(outW, outH).whenComplete(picture.dispose);
      final byteData = await image
          .toByteData(format: ui.ImageByteFormat.png)
          .whenComplete(image.dispose);
      if (!mounted) return;
      if (byteData == null) {
        showSmartisanToast(context, '图片裁剪失败');
        setState(() => _exporting = false);
        return;
      }
      Navigator.of(context).pop(byteData.buffer.asUint8List());
    } catch (_) {
      if (mounted) {
        showSmartisanToast(context, '图片裁剪失败');
        setState(() => _exporting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent),
      child: Scaffold(
        backgroundColor: const Color(0xFF141314),
        body: Column(
          children: [
            Container(
              padding: EdgeInsets.only(top: topInset),
              color: const Color(0xFF1E1C1E),
              child: SizedBox(
                height: SmartisanMetrics.titleBarHeight,
                child: Row(
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => Navigator.of(context).pop(),
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        child: Text(
                          context.tr('取消'),
                          style: TextStyle(color: Color(0xFFCFCFCF), fontSize: 15),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Center(
                        child: Text(
                          context.tr('编辑图片'),
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _exporting || _loading ? null : _confirmCrop,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        child: Text(
                          context.tr(_exporting ? '处理中…' : '完成'),
                          style: TextStyle(
                            color: _exporting ? const Color(0xFF777777) : const Color(0xFFE0A253),
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: _loading || _decoded == null
                  ? const Center(
                      child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFE0A253)),
                    )
                  : Padding(
                      padding: const EdgeInsets.all(20),
                      child: LayoutBuilder(
                        builder: (ctx, box) {
                          final size = Size(box.maxWidth, box.maxHeight);
                          final imgRect = _imageRectInBox(size);
                          final cropPx = Rect.fromLTRB(
                            imgRect.left + _cropNorm.left * imgRect.width,
                            imgRect.top + _cropNorm.top * imgRect.height,
                            imgRect.left + _cropNorm.right * imgRect.width,
                            imgRect.top + _cropNorm.bottom * imgRect.height,
                          );

                          return GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            dragStartBehavior: DragStartBehavior.down,
                            onPanStart: (d) {
                              _dragKind = _hitTest(d.localPosition, cropPx);
                              _lastLocal = d.localPosition;
                            },
                            onPanUpdate: (d) => _onPanUpdate(d.localPosition, imgRect),
                            onPanEnd: (_) => _dragKind = _CropDragKind.none,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Positioned.fromRect(
                                  rect: imgRect,
                                  child: RotatedBox(
                                    quarterTurns: _quarterTurns,
                                    child: RawImage(
                                      image: _decoded,
                                      fit: BoxFit.fill,
                                      filterQuality: FilterQuality.medium,
                                    ),
                                  ),
                                ),
                                CustomPaint(
                                  size: size,
                                  painter: _CropOverlayPainter(cropRect: cropPx),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
            ),
            Container(
              color: const Color(0xFF1E1C1E),
              padding: EdgeInsets.fromLTRB(14, 12, 14, 12 + bottomInset),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final item in _ratios) ...[
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: _loading || _exporting ? null : () => _applyAspectRatio(item.$2),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              margin: const EdgeInsets.symmetric(horizontal: 4),
                              decoration: BoxDecoration(
                                color: _aspectRatio == item.$2
                                    ? const Color(0x33E0A253)
                                    : const Color(0xFF2A282A),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: _aspectRatio == item.$2
                                      ? const Color(0xFFE0A253)
                                      : const Color(0xFF3A383A),
                                  width: 0.8,
                                ),
                              ),
                              child: Text(
                                context.tr(item.$1),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: _aspectRatio == item.$2
                                      ? const Color(0xFFE0A253)
                                      : const Color(0xFFCFCFCF),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _CropToolBtn(
                        icon: Icons.rotate_90_degrees_cw_rounded,
                        label: '旋转 90°',
                        onTap: _rotate90,
                      ),
                      _CropToolBtn(icon: Icons.refresh_rounded, label: '重置', onTap: _reset),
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

class _CropToolBtn extends StatelessWidget {
  const _CropToolBtn({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: const Color(0xFFDCDCDC)),
            const SizedBox(width: 6),
            Text(
              context.tr(label),
              style: const TextStyle(color: Color(0xFFDCDCDC), fontSize: 13.5),
            ),
          ],
        ),
      ),
    );
  }
}

class _CropOverlayPainter extends CustomPainter {
  const _CropOverlayPainter({required this.cropRect});

  final Rect cropRect;

  @override
  void paint(Canvas canvas, Size size) {
    final full = Offset.zero & size;
    final scrim = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(full)
      ..addRect(cropRect);
    canvas.drawPath(scrim, Paint()..color = const Color(0xA6000000));

    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = 0.7;
    for (var i = 1; i <= 2; i++) {
      final dx = cropRect.left + cropRect.width * i / 3;
      final dy = cropRect.top + cropRect.height * i / 3;
      canvas.drawLine(Offset(dx, cropRect.top), Offset(dx, cropRect.bottom), gridPaint);
      canvas.drawLine(Offset(cropRect.left, dy), Offset(cropRect.right, dy), gridPaint);
    }

    canvas.drawRect(
      cropRect,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.90)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    final cornerPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.square;
    const arm = 18.0;

    canvas.drawLine(cropRect.topLeft, cropRect.topLeft + const Offset(arm, 0), cornerPaint);
    canvas.drawLine(cropRect.topLeft, cropRect.topLeft + const Offset(0, arm), cornerPaint);

    canvas.drawLine(cropRect.topRight, cropRect.topRight + const Offset(-arm, 0), cornerPaint);
    canvas.drawLine(cropRect.topRight, cropRect.topRight + const Offset(0, arm), cornerPaint);

    canvas.drawLine(cropRect.bottomLeft, cropRect.bottomLeft + const Offset(arm, 0), cornerPaint);
    canvas.drawLine(cropRect.bottomLeft, cropRect.bottomLeft + const Offset(0, -arm), cornerPaint);

    canvas.drawLine(
      cropRect.bottomRight,
      cropRect.bottomRight + const Offset(-arm, 0),
      cornerPaint,
    );
    canvas.drawLine(
      cropRect.bottomRight,
      cropRect.bottomRight + const Offset(0, -arm),
      cornerPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _CropOverlayPainter oldDelegate) {
    return oldDelegate.cropRect != cropRect;
  }
}
