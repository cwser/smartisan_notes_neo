import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_dialogs.dart';

class SmartisanImageCropPage extends StatefulWidget {
  const SmartisanImageCropPage({
    super.key,
    required this.imagePath,
    required this.isDark,
  });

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
  Rect _cropNorm = const Rect.fromLTRB(0.05, 0.05, 0.95, 0.95);
  _CropDragKind _dragKind = _CropDragKind.none;
  Offset _lastLocal = Offset.zero;

  static const List<(String, double?)> _ratios = [
    ('自由', null),
    ('1:1', 1.0),
    ('4:3', 4.0 / 3.0),
    ('16:9', 16.0 / 9.0),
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
      final frame = await codec.getNextFrame();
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
      _cropNorm = const Rect.fromLTRB(0.05, 0.05, 0.95, 0.95);
      if (_aspectRatio != null) {
        _applyAspectRatio(_aspectRatio!);
      }
    });
  }

  void _reset() {
    HapticFeedback.selectionClick();
    setState(() {
      _quarterTurns = 0;
      _aspectRatio = null;
      _cropNorm = const Rect.fromLTRB(0.05, 0.05, 0.95, 0.95);
    });
  }

  void _applyAspectRatio(double? ratio) {
    HapticFeedback.selectionClick();
    setState(() {
      _aspectRatio = ratio;
      if (ratio == null) return;
      final imgAspect = _rotatedWidth / _rotatedHeight;
      double w = 0.88;
      double h = (w * imgAspect) / ratio;
      if (h > 0.88) {
        h = 0.88;
        w = (h * ratio) / imgAspect;
      }
      w = w.clamp(0.15, 1.0);
      h = h.clamp(0.15, 1.0);
      _cropNorm = Rect.fromCenter(center: const Offset(0.5, 0.5), width: w, height: h);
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

    const minSize = 0.14;
    var l = _cropNorm.left;
    var t = _cropNorm.top;
    var r = _cropNorm.right;
    var b = _cropNorm.bottom;

    if (_dragKind == _CropDragKind.move) {
      final w = r - l;
      final h = b - t;
      l = (l + dx).clamp(0.0, 1.0 - w);
      t = (t + dy).clamp(0.0, 1.0 - h);
      r = l + w;
      b = t + h;
    } else {
      switch (_dragKind) {
        case _CropDragKind.topLeft:
          l = (l + dx).clamp(0.0, r - minSize);
          t = (t + dy).clamp(0.0, b - minSize);
          break;
        case _CropDragKind.topRight:
          r = (r + dx).clamp(l + minSize, 1.0);
          t = (t + dy).clamp(0.0, b - minSize);
          break;
        case _CropDragKind.bottomLeft:
          l = (l + dx).clamp(0.0, r - minSize);
          b = (b + dy).clamp(t + minSize, 1.0);
          break;
        case _CropDragKind.bottomRight:
          r = (r + dx).clamp(l + minSize, 1.0);
          b = (b + dy).clamp(t + minSize, 1.0);
          break;
        default:
          break;
      }
      if (_aspectRatio != null) {
        final imgAspect = _rotatedWidth / _rotatedHeight;
        final w = (r - l).clamp(minSize, 1.0);
        var h = (w * imgAspect) / _aspectRatio!;
        if (_dragKind == _CropDragKind.topLeft || _dragKind == _CropDragKind.topRight) {
          t = (b - h).clamp(0.0, b - minSize);
          h = b - t;
          final nw = (h * _aspectRatio!) / imgAspect;
          if (_dragKind == _CropDragKind.topLeft) {
            l = (r - nw).clamp(0.0, r - minSize);
          } else {
            r = (l + nw).clamp(l + minSize, 1.0);
          }
        } else {
          b = (t + h).clamp(t + minSize, 1.0);
          h = b - t;
          final nw = (h * _aspectRatio!) / imgAspect;
          if (_dragKind == _CropDragKind.bottomLeft) {
            l = (r - nw).clamp(0.0, r - minSize);
          } else {
            r = (l + nw).clamp(l + minSize, 1.0);
          }
        }
      }
    }

    setState(() => _cropNorm = Rect.fromLTRB(l, t, r, b));
  }

  Future<void> _confirmCrop() async {
    final src = _decoded;
    if (src == null || _exporting) return;
    setState(() => _exporting = true);
    try {
      final rotW = _rotatedWidth;
      final rotH = _rotatedHeight;

      final rotRec = ui.PictureRecorder();
      final rotCanvas = Canvas(rotRec);
      rotCanvas.translate(rotW / 2, rotH / 2);
      rotCanvas.rotate(_quarterTurns * math.pi / 2);
      rotCanvas.translate(-src.width / 2, -src.height / 2);
      rotCanvas.drawImage(src, Offset.zero, Paint()..filterQuality = FilterQuality.high);
      final rotPic = rotRec.endRecording();
      final rotatedImg = await rotPic.toImage(rotW.round(), rotH.round());

      final srcRect = Rect.fromLTRB(
        (_cropNorm.left * rotW).clamp(0.0, rotW - 1),
        (_cropNorm.top * rotH).clamp(0.0, rotH - 1),
        (_cropNorm.right * rotW).clamp(1.0, rotW),
        (_cropNorm.bottom * rotH).clamp(1.0, rotH),
      );
      final outW = math.max(1, srcRect.width.round());
      final outH = math.max(1, srcRect.height.round());

      final cropRec = ui.PictureRecorder();
      final cropCanvas = Canvas(cropRec);
      cropCanvas.drawImageRect(
        rotatedImg,
        srcRect,
        Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
        Paint()..filterQuality = FilterQuality.high,
      );
      final cropPic = cropRec.endRecording();
      final croppedImg = await cropPic.toImage(outW, outH);
      final byteData = await croppedImg.toByteData(format: ui.ImageByteFormat.png);

      rotatedImg.dispose();
      croppedImg.dispose();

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
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        child: Text(
                          '取消',
                          style: TextStyle(color: Color(0xFFCFCFCF), fontSize: 15),
                        ),
                      ),
                    ),
                    const Expanded(
                      child: Center(
                        child: Text(
                          '编辑图片',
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
                      onTap: _exporting ? null : _confirmCrop,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        child: Text(
                          _exporting ? '处理中…' : '完成',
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
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Color(0xFFE0A253),
                      ),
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
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (final item in _ratios) ...[
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _applyAspectRatio(item.$2),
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
                              item.$1,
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
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _CropToolBtn(
                        icon: Icons.rotate_90_degrees_cw_rounded,
                        label: '旋转 90°',
                        onTap: _rotate90,
                      ),
                      _CropToolBtn(
                        icon: Icons.refresh_rounded,
                        label: '重置',
                        onTap: _reset,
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

class _CropToolBtn extends StatelessWidget {
  const _CropToolBtn({
    required this.icon,
    required this.label,
    required this.onTap,
  });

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
              label,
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

    canvas.drawLine(cropRect.bottomRight, cropRect.bottomRight + const Offset(-arm, 0), cornerPaint);
    canvas.drawLine(cropRect.bottomRight, cropRect.bottomRight + const Offset(0, -arm), cornerPaint);
  }

  @override
  bool shouldRepaint(covariant _CropOverlayPainter oldDelegate) {
    return oldDelegate.cropRect != cropRect;
  }
}
