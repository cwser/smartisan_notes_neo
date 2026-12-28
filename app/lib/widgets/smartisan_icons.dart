import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/smartisan_theme.dart';

class SmartisanDivider extends StatelessWidget {
  const SmartisanDivider({
    super.key,
    required this.palette,
    this.indent = 0,
    this.endIndent = 0,
  });

  final SmartisanPalette palette;
  final double indent;
  final double endIndent;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(left: indent, right: endIndent),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(height: 0.8, color: palette.dividerDark),
          Container(height: 0.8, color: palette.dividerLight),
        ],
      ),
    );
  }
}

class PaperclipPinBadge extends StatelessWidget {
  const PaperclipPinBadge({
    super.key,
    required this.isDark,
    this.size = 26,
  });

  final bool isDark;
  final double size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(size * 0.56, size),
      painter: _PaperclipPainter(isDark: isDark),
    );
  }
}

class _PaperclipPainter extends CustomPainter {
  const _PaperclipPainter({required this.isDark});

  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final path = Path()
      ..moveTo(w * 0.26, h * 0.08)
      ..lineTo(w * 0.26, h * 0.74)
      ..cubicTo(w * 0.26, h * 0.94, w * 0.78, h * 0.94, w * 0.78, h * 0.72)
      ..lineTo(w * 0.78, h * 0.22)
      ..cubicTo(w * 0.78, h * 0.04, w * 0.42, h * 0.04, w * 0.42, h * 0.22)
      ..lineTo(w * 0.42, h * 0.66)
      ..cubicTo(w * 0.42, h * 0.76, w * 0.62, h * 0.76, w * 0.62, h * 0.65)
      ..lineTo(w * 0.62, h * 0.28);

    final shadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: isDark ? 0.5 : 0.24)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.18
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.4);

    canvas.save();
    canvas.translate(1.2, 1.5);
    canvas.drawPath(path, shadowPaint);
    canvas.restore();

    final wirePaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? const [Color(0xFF7B7678), Color(0xFF494648), Color(0xFF8C8688)]
            : const [Color(0xFFD5CECA), Color(0xFF9F9690), Color(0xFFE3DDD9)],
      ).createShader(Offset.zero & size)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.16
      ..strokeCap = StrokeCap.round;

    canvas.drawPath(path, wirePaint);
  }

  @override
  bool shouldRepaint(covariant _PaperclipPainter old) => old.isDark != isDark;
}

class StarBounceButton extends StatefulWidget {
  const StarBounceButton({
    super.key,
    required this.starred,
    required this.palette,
    required this.onTap,
    this.size = 22,
  });

  final bool starred;
  final SmartisanPalette palette;
  final VoidCallback onTap;
  final double size;

  @override
  State<StarBounceButton> createState() => _StarBounceButtonState();
}

class _StarBounceButtonState extends State<StarBounceButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
    _scale = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.72), weight: 25),
      TweenSequenceItem(tween: Tween(begin: 0.72, end: 1.28), weight: 45),
      TweenSequenceItem(tween: Tween(begin: 1.28, end: 1.0), weight: 30),
    ]).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOut));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.lightImpact();
        _ctrl.forward(from: 0);
        widget.onTap();
      },
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: ScaleTransition(
          scale: _scale,
          child: Icon(
            widget.starred ? Icons.star_rounded : Icons.star_outline_rounded,
            size: widget.size,
            color: widget.starred ? widget.palette.favStar : widget.palette.favStarMuted,
          ),
        ),
      ),
    );
  }
}

class PaperStyleSelector extends StatelessWidget {
  const PaperStyleSelector({
    super.key,
    required this.selected,
    required this.onSelect,
  });

  final PaperStyle selected;
  final ValueChanged<PaperStyle> onSelect;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: PaperStyle.values.map((style) {
        final sp = SmartisanPalette.forPaper(style);
        final isSel = style == selected;
        return GestureDetector(
          onTap: () {
            HapticFeedback.selectionClick();
            onSelect(style);
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: SmartisanMotion.navTransit,
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: sp.paperBg,
                  border: Border.all(
                    color: isSel ? sp.markdownAccent : sp.dividerDark,
                    width: isSel ? 2.6 : 1.2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isSel ? 0.22 : 0.08),
                      blurRadius: isSel ? 6 : 2,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: isSel
                    ? Icon(Icons.check_rounded, size: 18, color: sp.markdownAccent)
                    : null,
              ),
              const SizedBox(height: 5),
              Text(
                style.displayName,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: isSel ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}
