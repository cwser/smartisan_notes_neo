import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/smartisan_assets.dart';
import '../theme/smartisan_theme.dart';

class SmartisanDivider extends StatelessWidget {
  const SmartisanDivider({super.key, required this.palette, this.indent = 0, this.endIndent = 0});

  final SmartisanPalette palette;
  final double indent;
  final double endIndent;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(left: indent, right: endIndent),
      child: Container(height: 0.7, color: palette.dividerDark),
    );
  }
}

class StarBounceButton extends StatefulWidget {
  const StarBounceButton({
    super.key,
    required this.starred,
    required this.isDark,
    required this.onTap,
    this.useDetailIcon = false,
    this.compact = false,
    this.size = 24,
  });

  final bool starred;
  final bool isDark;
  final VoidCallback onTap;
  final bool useDetailIcon;
  final bool compact;
  final double size;

  @override
  State<StarBounceButton> createState() => _StarBounceButtonState();
}

class _StarBounceButtonState extends State<StarBounceButton> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 240));
    _scale = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.74), weight: 25),
      TweenSequenceItem(tween: Tween(begin: 0.74, end: 1.24), weight: 45),
      TweenSequenceItem(tween: Tween(begin: 1.24, end: 1.0), weight: 30),
    ]).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOut));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final key = widget.useDetailIcon
        ? (widget.starred ? 'detail_star_checked' : 'detail_star_unchecked')
        : (widget.starred ? 'star_fav' : 'star_normal');
    final w = widget.useDetailIcon ? widget.size : 28.0;
    final h = widget.useDetailIcon ? widget.size : 24.0;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.lightImpact();
        _ctrl.forward(from: 0);
        widget.onTap();
      },
      child: Semantics(
        label: widget.starred ? '取消星标' : '设为星标',
        button: true,
        child: SizedBox(
          width: widget.useDetailIcon ? w : 40,
          height: widget.useDetailIcon ? h : 44,
          child: Padding(
            padding: EdgeInsets.only(bottom: widget.useDetailIcon || widget.compact ? 0 : 10),
            child: Center(
              child: ScaleTransition(
                scale: _scale,
                child: Image(
                  image: SmartisanAssets.imageProvider(key, isDark: widget.isDark, scale: 3.0),
                  width: w,
                  height: h,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
