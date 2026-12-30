import '../l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/smartisan_assets.dart';
import '../theme/smartisan_theme.dart';
import 'smartisan_dialogs.dart';

class SmartisanWoodBackground extends StatelessWidget {
  const SmartisanWoodBackground({
    super.key,
    required this.isDark,
    required this.child,
    this.showBarShadow = true,
  });

  final bool showBarShadow;

  final bool isDark;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // The keyboard resizes the viewport, not the wood grain underneath it.
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: MediaQuery.sizeOf(context).height,
          child: RepaintBoundary(
            child: DecoratedBox(
              key: const ValueKey('wood_grain'),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF121112) : const Color(0xFFF3E2C1),
                image: DecorationImage(
                  image: AssetImage(SmartisanAssets.path('note_bg', isDark: isDark)),
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.low,
                ),
              ),
            ),
          ),
        ),
        child,
        Positioned(
          top: MediaQuery.paddingOf(context).top + SmartisanMetrics.titleBarHeight,
          left: 0,
          right: 0,
          height: 62,
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: showBarShadow ? 1 : 0,
              duration: const Duration(milliseconds: 100),
              child: Image(
                image: SmartisanAssets.imageProvider('pd_titlebar_shadow', isDark: isDark),
                fit: BoxFit.fill,
              ),
            ),
          ),
        ),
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
    this.detailProgress,
    this.detailLeading,
    this.detailTrailing,
  });

  final SmartisanPalette palette;
  final String title;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTitleTap;
  final bool showDropdownArrow;
  final bool dropdownExpanded;
  final Animation<double>? detailProgress;
  final Widget? detailLeading;
  final Widget? detailTrailing;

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
                  image: SmartisanAssets.imageProvider('status_bar_bg', isDark: isDark),
                  fit: BoxFit.fill,
                  // With no status bar, leave one stretchable point above the 43pt toolbar.
                  centerSlice: topInset <= 1
                      ? const Rect.fromLTRB(1, 0, 374, 45)
                      : const Rect.fromLTRB(1, 1, 374, 44),
                  filterQuality: FilterQuality.low,
                ),
              ),
              child: SizedBox(
                height: SmartisanMetrics.titleBarHeight,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: _barContents(
                    Stack(
                      alignment: Alignment.center,
                      children: [
                        if (leading != null)
                          Align(alignment: Alignment.centerLeft, child: leading!),
                        if (trailing != null)
                          Align(alignment: Alignment.centerRight, child: trailing!),
                        if (title.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 100),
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
                                        fontSize: 19,
                                        fontWeight: FontWeight.w600,
                                        shadows: [
                                          Shadow(
                                            color: palette.titleBarShadow.withValues(alpha: 0.85),
                                            offset: const Offset(0, -0.6),
                                            blurRadius: 0.6,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (showDropdownArrow) ...[
                                    const SizedBox(width: 7),
                                    AnimatedRotation(
                                      turns: dropdownExpanded ? 0.5 : 0.0,
                                      duration: SmartisanMotion.navTransit,
                                      curve: SmartisanMotion.decelerateExpo,
                                      child: Image(
                                        image: SmartisanAssets.imageProvider(
                                          dropdownExpanded
                                              ? 'folder_title_arrow_press'
                                              : 'folder_arrow',
                                          isDark: isDark,
                                          scale: 3.0,
                                        ),
                                        width: 8,
                                        height: 6,
                                        gaplessPlayback: true,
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
            ),
          ],
        ),
      ),
    );
  }

  Widget _barContents(Widget listControls) {
    final animation = detailProgress;
    if (animation == null) return listControls;
    final listLayer = RepaintBoundary(child: listControls);
    final detailControls = Stack(
      children: [
        if (detailLeading != null) Align(alignment: Alignment.centerLeft, child: detailLeading),
        if (detailTrailing != null) Align(alignment: Alignment.centerRight, child: detailTrailing),
      ],
    );
    final detailLayer = RepaintBoundary(child: detailControls);
    return AnimatedBuilder(
      animation: animation,
      builder: (_, _) {
        final t = animation.value;
        // Keep the textured bar fixed. The old and new controls follow the
        // same interactive transition as the pages, including a cancelled pop.
        Widget controls(Widget child, double opacity, double dx) => Offstage(
          offstage: opacity <= 0,
          child: IgnorePointer(
            ignoring: opacity < 1,
            child: Opacity(
              opacity: opacity.clamp(0, 1),
              child: Transform.translate(offset: Offset(dx, 0), child: child),
            ),
          ),
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            controls(listLayer, 1 - 1.5 * t, -60 * t),
            controls(detailLayer, 1 - 1.5 * (1 - t), 60 * (1 - t)),
          ],
        );
      },
    );
  }
}

class SmartisanTitleBarIconButton extends StatefulWidget {
  const SmartisanTitleBarIconButton({
    super.key,
    required this.isDark,
    this.assetKey,
    this.icon,
    required this.onTap,
    this.tooltip,
    this.enabled = true,
    this.iconSize = 36,
  }) : assert((assetKey == null) != (icon == null));

  final bool isDark;
  final Widget? icon;
  final String? assetKey;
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
      child: SizedBox(
        width: 44,
        height: 44,
        child: Center(
          child: AnimatedOpacity(
            duration: Duration(milliseconds: _pressed ? 0 : 130),
            opacity: !widget.enabled ? 0.35 : (_pressed ? 0.48 : 1.0),
            child:
                widget.icon ??
                Image(
                  image: SmartisanAssets.imageProvider(
                    widget.assetKey!,
                    isDark: widget.isDark,
                    scale: 3.0,
                  ),
                  width: widget.iconSize,
                  height: widget.iconSize,
                  fit: BoxFit.contain,
                ),
          ),
        ),
      ),
    );
    return widget.tooltip != null ? Tooltip(message: context.tr(widget.tooltip!), child: btn) : btn;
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
    final key =
        'edit_navigation_bar_${widget.isRedo ? "redo" : "undo"}${widget.enabled ? "" : "_disable"}';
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
      child: SizedBox(
        width: 44,
        height: 44,
        child: Center(
          child: Opacity(
            opacity: _pressed ? 0.58 : 1.0,
            child: Image(
              image: SmartisanAssets.imageProvider(key, isDark: widget.isDark),
              width: 36,
              height: 36,
              gaplessPlayback: true,
            ),
          ),
        ),
      ),
    );
    return widget.tooltip != null ? Tooltip(message: context.tr(widget.tooltip!), child: btn) : btn;
  }
}

class SmartisanTrashAnimButton extends StatefulWidget {
  const SmartisanTrashAnimButton({
    super.key,
    required this.isDark,
    required this.onDeleteConfirmed,
    this.onDeleteStart,
  });

  final bool isDark;
  final Future<void> Function() onDeleteConfirmed;
  final VoidCallback? onDeleteStart;

  @override
  State<SmartisanTrashAnimButton> createState() => _SmartisanTrashAnimButtonState();
}

class _SmartisanTrashAnimButtonState extends State<SmartisanTrashAnimButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _playing = false;
  bool _confirming = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 660));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _trigger() async {
    if (_playing || _confirming) return;
    _confirming = true;
    try {
      final confirmed = await confirmNoteDeletion(context, isDark: widget.isDark);
      if (!mounted || !confirmed) return;
    } finally {
      _confirming = false;
    }
    HapticFeedback.mediumImpact();
    setState(() => _playing = true);
    widget.onDeleteStart?.call();
    try {
      await _ctrl.forward(from: 0);
      if (mounted) await widget.onDeleteConfirmed();
    } finally {
      if (mounted) {
        _ctrl.reset();
        setState(() => _playing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final frames = SmartisanAssets.trashAnimFrames;
    return Tooltip(
      message: context.tr('删除便签'),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _trigger,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: _playing && frames.isNotEmpty
                ? AnimatedBuilder(
                    animation: _ctrl,
                    builder: (ctx, _) {
                      final frameTime = 1 + Curves.easeInOut.transform(_ctrl.value) * 30;
                      final idx = SmartisanAssets.trashFrameNumbers.lastIndexWhere(
                        (number) => number <= frameTime,
                      );
                      return OverflowBox(
                        minWidth: 48,
                        maxWidth: 48,
                        minHeight: 110 / 3,
                        maxHeight: 110 / 3,
                        child: Image(
                          image: frames[idx],
                          gaplessPlayback: true,
                          fit: BoxFit.contain,
                        ),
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
            decoration: BoxDecoration(
              image: DecorationImage(
                image: SmartisanAssets.imageProvider('title_bar', isDark: isDark),
                fit: BoxFit.fill,
              ),
            ),
            child: SizedBox(
              height: 44,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (widget.onBack != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Tooltip(
                          message: context.tr('返回'),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTapDown: (_) => setState(() => _backPressed = true),
                            onTapCancel: () => setState(() => _backPressed = false),
                            onTapUp: (_) {
                              setState(() => _backPressed = false);
                              if (ModalRoute.of(context)?.isCurrent != true) {
                                return;
                              }
                              HapticFeedback.lightImpact();
                              widget.onBack!();
                            },
                            child: Opacity(
                              opacity: _backPressed ? 0.55 : 1.0,
                              child: SizedBox(
                                width: 44,
                                height: 44,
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
                      context.tr(widget.title),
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
              height: 8,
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
