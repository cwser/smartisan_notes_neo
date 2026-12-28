import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/smartisan_theme.dart';

class SmartisanTitleBar extends StatelessWidget {
  const SmartisanTitleBar({
    super.key,
    required this.palette,
    required this.title,
    this.leading,
    this.trailing,
    this.onTitleTap,
    this.showDropdownArrow = false,
    this.dropdownExpanded = false,
    this.subtitle,
  });

  final SmartisanPalette palette;
  final String title;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTitleTap;
  final bool showDropdownArrow;
  final bool dropdownExpanded;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: EdgeInsets.only(top: topInset),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  palette.titleBarTop,
                  palette.titleBarBottom,
                ],
              ),
              border: Border(
                top: BorderSide(
                  color: Colors.white.withValues(alpha: palette.isDark ? 0.06 : 0.14),
                  width: 0.5,
                ),
                bottom: BorderSide(
                  color: palette.titleBarBorder,
                  width: 1.0,
                ),
              ),
            ),
            child: CustomPaint(
              painter: _LeatherGrainOverlayPainter(isDark: palette.isDark),
              child: SizedBox(
                height: SmartisanMetrics.titleBarHeight,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (leading != null)
                        Align(alignment: Alignment.centerLeft, child: leading!),
                      if (trailing != null)
                        Align(alignment: Alignment.centerRight, child: trailing!),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 92),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: onTitleTap == null
                              ? null
                              : () {
                                  HapticFeedback.selectionClick();
                                  onTitleTap!();
                                },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: palette.titleBarText,
                                          fontSize: 17.5,
                                          fontWeight: FontWeight.w600,
                                          letterSpacing: 0.4,
                                          shadows: [
                                            Shadow(
                                              color: palette.titleBarShadow.withValues(alpha: 0.7),
                                              offset: const Offset(0, -0.8),
                                              blurRadius: 1.0,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    if (showDropdownArrow) ...[
                                      const SizedBox(width: 4),
                                      AnimatedRotation(
                                        turns: dropdownExpanded ? 0.5 : 0.0,
                                        duration: SmartisanMotion.navTransit,
                                        curve: SmartisanMotion.decelerateExpo,
                                        child: Icon(
                                          Icons.keyboard_arrow_down_rounded,
                                          size: 20,
                                          color: palette.titleBarText.withValues(alpha: 0.9),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                if (subtitle != null && subtitle!.isNotEmpty)
                                  Text(
                                    subtitle!,
                                    style: TextStyle(
                                      color: palette.titleBarText.withValues(alpha: 0.65),
                                      fontSize: 10,
                                      height: 1.1,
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
              ),
            ),
          ),
          Container(
            height: 5,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: palette.isDark ? 0.38 : 0.16),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SmartisanBarButton extends StatefulWidget {
  const SmartisanBarButton({
    super.key,
    required this.palette,
    required this.onTap,
    this.icon,
    this.label,
    this.tooltip,
    this.active = false,
  });

  final SmartisanPalette palette;
  final VoidCallback onTap;
  final IconData? icon;
  final String? label;
  final String? tooltip;
  final bool active;

  @override
  State<SmartisanBarButton> createState() => _SmartisanBarButtonState();
}

class _SmartisanBarButtonState extends State<SmartisanBarButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final child = GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) {
        setState(() => _pressed = false);
        HapticFeedback.lightImpact();
        widget.onTap();
      },
      child: AnimatedScale(
        scale: _pressed ? 0.94 : 1.0,
        duration: SmartisanMotion.quickTap,
        child: AnimatedContainer(
          duration: SmartisanMotion.quickTap,
          height: 33,
          constraints: const BoxConstraints(minWidth: 36),
          padding: EdgeInsets.symmetric(horizontal: widget.label != null ? 11 : 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: _pressed || widget.active
                  ? [
                      Colors.black.withValues(alpha: 0.28),
                      Colors.black.withValues(alpha: 0.14),
                    ]
                  : [
                      Colors.white.withValues(alpha: p.isDark ? 0.10 : 0.14),
                      Colors.black.withValues(alpha: p.isDark ? 0.22 : 0.16),
                    ],
            ),
            border: Border.all(
              color: Colors.black.withValues(alpha: p.isDark ? 0.45 : 0.28),
              width: 0.8,
            ),
            boxShadow: _pressed
                ? null
                : [
                    BoxShadow(
                      color: Colors.white.withValues(alpha: p.isDark ? 0.06 : 0.14),
                      offset: const Offset(0, 0.8),
                      blurRadius: 0,
                    ),
                  ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (widget.icon != null)
                Icon(
                  widget.icon,
                  size: 18,
                  color: widget.active
                      ? p.favStar
                      : p.titleBarText.withValues(alpha: 0.94),
                ),
              if (widget.icon != null && widget.label != null) const SizedBox(width: 4),
              if (widget.label != null)
                Text(
                  widget.label!,
                  style: TextStyle(
                    color: p.titleBarText.withValues(alpha: 0.95),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    shadows: [
                      Shadow(
                        color: p.titleBarShadow.withValues(alpha: 0.6),
                        offset: const Offset(0, -0.6),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    if (widget.tooltip != null) {
      return Tooltip(message: widget.tooltip!, child: child);
    }
    return child;
  }
}

class _LeatherGrainOverlayPainter extends CustomPainter {
  const _LeatherGrainOverlayPainter({required this.isDark});

  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = (isDark ? Colors.white : Colors.black).withValues(alpha: 0.03)
      ..strokeWidth = 0.7;
    for (double y = 3; y < size.height; y += 4.5) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _LeatherGrainOverlayPainter old) => old.isDark != isDark;
}
