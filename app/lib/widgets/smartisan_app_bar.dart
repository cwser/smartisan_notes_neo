import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/smartisan_assets.dart';
import '../theme/smartisan_theme.dart';

class SmartisanWoodBackground extends StatelessWidget {
  const SmartisanWoodBackground({
    super.key,
    required this.isDark,
    required this.child,
  });

  final bool isDark;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF121112) : const Color(0xFFF3E2C1),
              image: DecorationImage(
                image: AssetImage(SmartisanAssets.path('note_bg', isDark: isDark)),
                fit: BoxFit.cover,
                repeat: ImageRepeat.repeatY,
                filterQuality: FilterQuality.low,
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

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
  });

  final SmartisanPalette palette;
  final String title;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTitleTap;
  final bool showDropdownArrow;
  final bool dropdownExpanded;

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    final isDark = palette.isDark;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: RepaintBoundary(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              padding: EdgeInsets.only(top: topInset),
              decoration: BoxDecoration(
                color: palette.titleBarColor,
                image: DecorationImage(
                  image: AssetImage(SmartisanAssets.path('status_bar_bg', isDark: isDark)),
                  fit: BoxFit.cover,
                  repeat: ImageRepeat.repeatX,
                  filterQuality: FilterQuality.low,
                ),
                border: Border(
                  bottom: BorderSide(
                    color: isDark ? const Color(0xFF0E0D0E) : const Color(0xFF4F3E33),
                    width: 0.9,
                  ),
                ),
              ),
              child: SizedBox(
                height: SmartisanMetrics.titleBarHeight,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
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
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: palette.titleBarText,
                                    fontSize: 18.5,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0.3,
                                    shadows: [
                                      Shadow(
                                        color: palette.titleBarShadow.withValues(alpha: 0.72),
                                        offset: const Offset(0, -0.8),
                                        blurRadius: 0.6,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              if (showDropdownArrow) ...[
                                const SizedBox(width: 2),
                                AnimatedRotation(
                                  turns: dropdownExpanded ? 0.5 : 0.0,
                                  duration: SmartisanMotion.navTransit,
                                  curve: SmartisanMotion.decelerateExpo,
                                  child: Image(
                                    image: SmartisanAssets.imageProvider(
                                      'folder_arrow',
                                      isDark: isDark,
                                      scale: 3.0,
                                    ),
                                    width: 22,
                                    height: 22,
                                    color: palette.titleBarText.withValues(alpha: 0.92),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: -6,
              height: 6,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: isDark ? 0.42 : 0.20),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SmartisanTitleBarIconButton extends StatefulWidget {
  const SmartisanTitleBarIconButton({
    super.key,
    required this.isDark,
    required this.assetKey,
    required this.onTap,
    this.tooltip,
    this.enabled = true,
    this.iconSize = 36,
  });

  final bool isDark;
  final String assetKey;
  final VoidCallback onTap;
  final String? tooltip;
  final bool enabled;
  final double iconSize;

  @override
  State<SmartisanTitleBarIconButton> createState() => _SmartisanTitleBarIconButtonState();
}

class _SmartisanTitleBarIconButtonState extends State<SmartisanTitleBarIconButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final btn = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.enabled ? (_) => setState(() => _pressed = true) : null,
      onTapCancel: widget.enabled ? () => setState(() => _pressed = false) : null,
      onTapUp: widget.enabled
          ? (_) {
              setState(() => _pressed = false);
              HapticFeedback.lightImpact();
              widget.onTap();
            }
          : null,
      child: Container(
        width: 44,
        height: 50,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          image: SmartisanAssets.ninePatchDecoration(
            _pressed ? 'header_btn_press' : 'header_btn',
            isDark: false,
            scale: 3.0,
          ),
        ),
        child: Opacity(
          opacity: widget.enabled ? 1.0 : 0.35,
          child: Image(
            image: SmartisanAssets.imageProvider(widget.assetKey, isDark: widget.isDark, scale: 3.0),
            width: widget.iconSize,
            height: widget.iconSize,
            fit: BoxFit.contain,
          ),
        ),
      ),
    );
    return widget.tooltip != null ? Tooltip(message: widget.tooltip!, child: btn) : btn;
  }
}

class SmartisanUndoRedoButton extends StatefulWidget {
  const SmartisanUndoRedoButton({
    super.key,
    required this.isDark,
    required this.isRedo,
    required this.onTap,
    this.tooltip,
    this.enabled = true,
  });

  final bool isDark;
  final bool isRedo;
  final VoidCallback onTap;
  final String? tooltip;
  final bool enabled;

  @override
  State<SmartisanUndoRedoButton> createState() => _SmartisanUndoRedoButtonState();
}

class _SmartisanUndoRedoButtonState extends State<SmartisanUndoRedoButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final color = (widget.isDark ? const Color(0xFFCFCFCF) : Colors.white)
        .withValues(alpha: widget.enabled ? 0.96 : 0.34);
    final btn = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.enabled ? (_) => setState(() => _pressed = true) : null,
      onTapCancel: widget.enabled ? () => setState(() => _pressed = false) : null,
      onTapUp: widget.enabled
          ? (_) {
              setState(() => _pressed = false);
              HapticFeedback.lightImpact();
              widget.onTap();
            }
          : null,
      child: Container(
        width: 44,
        height: 50,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          image: SmartisanAssets.ninePatchDecoration(
            _pressed ? 'header_btn_press' : 'header_btn',
            isDark: false,
            scale: 3.0,
          ),
        ),
        child: CustomPaint(
          size: const Size(36, 36),
          painter: _SmartisanUndoRedoPainter(color: color, isRedo: widget.isRedo),
        ),
      ),
    );
    return widget.tooltip != null ? Tooltip(message: widget.tooltip!, child: btn) : btn;
  }
}

class _SmartisanUndoRedoPainter extends CustomPainter {
  const _SmartisanUndoRedoPainter({required this.color, required this.isRedo});

  final Color color;
  final bool isRedo;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    canvas.save();
    canvas.scale(size.width / 36.0, size.height / 36.0);
    if (isRedo) {
      canvas.translate(36.0, 0);
      canvas.scale(-1.0, 1.0);
    }

    final path = Path()
      ..moveTo(15.572, 11.233)
      ..cubicTo(15.572, 10.849, 15.132, 10.633, 14.828, 10.867)
      ..lineTo(10.798, 13.967)
      ..cubicTo(10.558, 14.152, 10.558, 14.514, 10.798, 14.699)
      ..lineTo(14.828, 17.799)
      ..cubicTo(15.132, 18.033, 15.572, 17.817, 15.572, 17.433)
      ..lineTo(15.572, 15.226)
      ..lineTo(19.5, 15.226)
      ..cubicTo(21.712, 15.226, 23.505, 17.019, 23.505, 19.231)
      ..cubicTo(23.505, 21.443, 21.712, 23.236, 19.5, 23.236)
      ..lineTo(14.498, 23.236)
      ..cubicTo(14.361, 23.236, 14.25, 23.347, 14.25, 23.483)
      ..lineTo(14.25, 24.983)
      ..cubicTo(14.25, 25.12, 14.361, 25.231, 14.498, 25.231)
      ..lineTo(19.5, 25.231)
      ..cubicTo(22.814, 25.231, 25.5, 22.545, 25.5, 19.231)
      ..cubicTo(25.5, 15.917, 22.814, 13.231, 19.5, 13.231)
      ..lineTo(15.572, 13.231)
      ..close();

    canvas.drawPath(path, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SmartisanUndoRedoPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.isRedo != isRedo;
  }
}

class SmartisanTrashAnimButton extends StatefulWidget {
  const SmartisanTrashAnimButton({
    super.key,
    required this.isDark,
    required this.onDeleteConfirmed,
  });

  final bool isDark;
  final Future<void> Function() onDeleteConfirmed;

  @override
  State<SmartisanTrashAnimButton> createState() => _SmartisanTrashAnimButtonState();
}

class _SmartisanTrashAnimButtonState extends State<SmartisanTrashAnimButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _playing = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _trigger() async {
    if (_playing) return;
    HapticFeedback.mediumImpact();
    setState(() => _playing = true);
    await _ctrl.forward(from: 0);
    await widget.onDeleteConfirmed();
    if (mounted) {
      _ctrl.reset();
      setState(() => _playing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final frames = SmartisanAssets.trashAnimFrames;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _trigger,
      child: Container(
        width: 44,
        height: 50,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          image: SmartisanAssets.ninePatchDecoration(
            _playing ? 'header_btn_press' : 'header_btn',
            isDark: false,
            scale: 3.0,
          ),
        ),
        child: _playing && frames.isNotEmpty
            ? AnimatedBuilder(
                animation: _ctrl,
                builder: (ctx, _) {
                  final idx = (_ctrl.value * (frames.length - 1))
                      .round()
                      .clamp(0, frames.length - 1);
                  return Image.asset(
                    frames[idx],
                    width: 36,
                    height: 36,
                    gaplessPlayback: true,
                    fit: BoxFit.contain,
                  );
                },
              )
            : Image(
                image: SmartisanAssets.imageProvider(
                  'btn_delete',
                  isDark: widget.isDark,
                  scale: 3.0,
                ),
                width: 36,
                height: 36,
                fit: BoxFit.contain,
              ),
      ),
    );
  }
}

class SmartisanSettingsTitleBar extends StatefulWidget {
  const SmartisanSettingsTitleBar({
    super.key,
    required this.palette,
    required this.title,
    this.onBack,
    this.trailing,
  });

  final SmartisanPalette palette;
  final String title;
  final VoidCallback? onBack;
  final Widget? trailing;

  @override
  State<SmartisanSettingsTitleBar> createState() => _SmartisanSettingsTitleBarState();
}

class _SmartisanSettingsTitleBarState extends State<SmartisanSettingsTitleBar> {
  bool _backPressed = false;

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    final isDark = widget.palette.isDark;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: EdgeInsets.only(top: topInset),
            color: isDark ? const Color(0xFF1C1A1C) : Colors.white,
            child: SizedBox(
              height: 51,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (widget.onBack != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Tooltip(
                          message: '返回',
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTapDown: (_) => setState(() => _backPressed = true),
                            onTapCancel: () => setState(() => _backPressed = false),
                            onTapUp: (_) {
                              setState(() => _backPressed = false);
                              if (ModalRoute.of(context)?.isCurrent != true) return;
                              HapticFeedback.lightImpact();
                              widget.onBack!();
                            },
                            child: Opacity(
                              opacity: _backPressed ? 0.55 : 1.0,
                              child: SizedBox(
                                width: 44,
                                height: 48,
                                child: Center(
                                  child: Image(
                                    image: SmartisanAssets.imageProvider(
                                      'setting_btn_back',
                                      isDark: isDark,
                                      scale: 3.0,
                                    ),
                                    width: 36,
                                    height: 36,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 64),
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: isDark ? const Color(0xFFE0E0E0) : const Color(0xFF454A5C),
                      ),
                    ),
                  ),
                  if (widget.trailing != null)
                    Align(alignment: Alignment.centerRight, child: widget.trailing!),
                ],
              ),
            ),
          ),
          if (isDark)
            Container(height: 0.7, color: const Color(0xFF2B292B))
          else
            SizedBox(
              width: double.infinity,
              height: 4,
              child: Image(
                image: AssetImage(SmartisanAssets.path('setting_titlebar_shadow', isDark: false)),
                fit: BoxFit.fill,
              ),
            ),
        ],
      ),
    );
  }
}
