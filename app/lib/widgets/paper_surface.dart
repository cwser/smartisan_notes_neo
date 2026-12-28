import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/smartisan_theme.dart';

class PaperShaderCache {
  static ui.FragmentProgram? _program;
  static Future<ui.FragmentProgram?>? _loading;

  static Future<ui.FragmentProgram?> load() {
    if (_program != null) return Future.value(_program);
    return _loading ??= ui.FragmentProgram.fromAsset('shaders/paper_grain.frag')
        .then<ui.FragmentProgram?>((p) {
      _program = p;
      return p;
    }).catchError((Object _) => null);
  }
}

class PaperSurface extends StatefulWidget {
  const PaperSurface({
    super.key,
    required this.palette,
    required this.child,
    this.showLines = false,
    this.lineSpacing = 32.0,
    this.scrollOffset = 0.0,
    this.borderRadius,
  });

  final SmartisanPalette palette;
  final Widget child;
  final bool showLines;
  final double lineSpacing;
  final double scrollOffset;
  final BorderRadius? borderRadius;

  @override
  State<PaperSurface> createState() => _PaperSurfaceState();
}

class _PaperSurfaceState extends State<PaperSurface> {
  ui.FragmentProgram? _program;

  @override
  void initState() {
    super.initState();
    PaperShaderCache.load().then((p) {
      if (mounted && p != null) {
        setState(() => _program = p);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final content = CustomPaint(
      painter: _PaperGrainPainter(
        program: _program,
        baseColor: widget.palette.paperBg,
        grainStrength: widget.palette.grainStrength,
        showLines: widget.showLines,
        lineSpacing: widget.lineSpacing,
        scrollOffset: widget.scrollOffset,
      ),
      child: widget.child,
    );

    if (widget.borderRadius != null) {
      return ClipRRect(borderRadius: widget.borderRadius!, child: content);
    }
    return content;
  }
}

class _PaperGrainPainter extends CustomPainter {
  _PaperGrainPainter({
    required this.program,
    required this.baseColor,
    required this.grainStrength,
    required this.showLines,
    required this.lineSpacing,
    required this.scrollOffset,
  });

  final ui.FragmentProgram? program;
  final Color baseColor;
  final double grainStrength;
  final bool showLines;
  final double lineSpacing;
  final double scrollOffset;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (program == null) {
      canvas.drawRect(rect, Paint()..color = baseColor);
      return;
    }

    final shader = program!.fragmentShader();
    shader.setFloat(0, size.width);
    shader.setFloat(1, size.height);
    shader.setFloat(2, baseColor.r);
    shader.setFloat(3, baseColor.g);
    shader.setFloat(4, baseColor.b);
    shader.setFloat(5, baseColor.a);
    shader.setFloat(6, grainStrength);
    shader.setFloat(7, showLines ? 1.0 : 0.0);
    shader.setFloat(8, lineSpacing);
    shader.setFloat(9, scrollOffset);

    canvas.drawRect(rect, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _PaperGrainPainter old) {
    return old.program != program ||
        old.baseColor != baseColor ||
        old.grainStrength != grainStrength ||
        old.showLines != showLines ||
        old.lineSpacing != lineSpacing ||
        (old.scrollOffset - scrollOffset).abs() > 0.5;
  }
}
