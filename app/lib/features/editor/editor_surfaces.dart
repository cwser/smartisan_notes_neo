import '../../l10n/strings.dart';
import 'package:flutter/material.dart';

import '../../theme/smartisan_theme.dart';

ExactAssetImage editorImage(String name, bool dark) =>
    ExactAssetImage('assets/ios_editor/${dark ? 'dark_' : ''}$name.png', scale: 3);

double editorLineHeight(double scale) => scale >= 1.09 ? 46 : 38;

class EditorPaper extends Decoration {
  const EditorPaper({
    required this.style,
    required this.dark,
    required this.lineHeight,
    this.ruled = true,
  });

  final PaperStyle style;
  final bool dark;
  final double lineHeight;
  final bool ruled;

  String get _paper {
    if (dark) return 'note_paper';
    return switch (style) {
      PaperStyle.light => 'note_paper_light',
      PaperStyle.warm => 'note_paper_dark',
      PaperStyle.vintage => 'note_paper_darkest',
      _ => 'note_paper',
    };
  }

  DecorationImage _strip(String section) => DecorationImage(
    image: editorImage('${_paper}_$section', dark),
    fit: BoxFit.fill,
    centerSlice: const Rect.fromLTRB(22, 2, 318, 34),
  );

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _PaperPainter(_strip('middle'), _strip('bottom'), lineHeight, ruled, onChanged!);

  @override
  bool operator ==(Object other) =>
      other is EditorPaper &&
      other._paper == _paper &&
      other.dark == dark &&
      other.lineHeight == lineHeight &&
      other.ruled == ruled;

  @override
  int get hashCode => Object.hash(_paper, dark, lineHeight, ruled);
}

class _PaperPainter extends BoxPainter {
  _PaperPainter(
    DecorationImage strip,
    DecorationImage footer,
    this.lineHeight,
    this.ruled,
    VoidCallback onChanged,
  ) : middle = strip.createPainter(onChanged),
      bottom = footer.createPainter(onChanged),
      super(onChanged);

  final DecorationImagePainter middle;
  final DecorationImagePainter bottom;
  final double lineHeight;
  final bool ruled;
  static const _header = SmartisanMetrics.detailHeaderHeight;
  static const _footer = 49.0;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size!;
    final visible = canvas.getLocalClipBounds().shift(-offset);
    final end = size.height - _footer;
    void draw(DecorationImagePainter image, double y, double height) {
      final rect = Rect.fromLTWH(offset.dx, offset.dy + y, size.width, height);
      image.paint(canvas, rect, null, configuration);
    }

    if (visible.top < _header) draw(middle, 0, _header);
    if (!ruled) {
      draw(middle, _header, size.height - _header);
      if (visible.bottom >= end) draw(bottom, end, _footer);
      return;
    }
    final rows = ((end - _header) / lineHeight).ceil();
    if (rows > 0) {
      final first = ((visible.top - _header) / lineHeight).floor().clamp(0, rows);
      final last = ((visible.bottom - _header) / lineHeight).ceil().clamp(0, rows);
      for (int row = first; row < last; row++) {
        draw(middle, _header + row * lineHeight, lineHeight);
      }
    }
    if (visible.bottom >= end) draw(bottom, end, _footer);
  }

  @override
  void dispose() {
    middle.dispose();
    bottom.dispose();
    super.dispose();
  }
}

class StructuredToolbarItem {
  const StructuredToolbarItem({
    required this.icon,
    required this.title,
    this.active = false,
    this.onPressed,
  });

  final IconData icon;
  final String title;
  final bool active;
  final VoidCallback? onPressed;
}

class FormatToolbar extends StatelessWidget {
  const FormatToolbar({
    super.key,
    required this.isDark,
    required this.mode,
    required this.active,
    required this.onHeading,
    required this.onCenter,
    required this.onBullet,
    required this.onBold,
    required this.onQuote,
    required this.onTodo,
    this.onTogglePreview,
    this.previewVisible = false,
    this.compactPreview = false,
    this.structuredItems,
    required this.enabled,
  });

  final bool isDark;
  final bool enabled;
  final EditorFormatMode mode;
  final Set<String> active;
  final VoidCallback onHeading;
  final VoidCallback onCenter;
  final VoidCallback onBullet;
  final VoidCallback onBold;
  final VoidCallback onQuote;
  final VoidCallback onTodo;
  final VoidCallback? onTogglePreview;
  final bool previewVisible;
  final bool compactPreview;
  final List<StructuredToolbarItem>? structuredItems;

  @override
  Widget build(BuildContext context) {
    final structured = structuredItems != null && structuredItems!.isNotEmpty;
    final rich = mode == EditorFormatMode.richText || structured;
    final bottom = MediaQuery.viewInsetsOf(context).bottom > 0
        ? 0.0
        : MediaQuery.paddingOf(context).bottom;
    final actions = [
      ('header', '标题', '# 标题', onHeading),
      ('center', '居中', '[居中]', onCenter),
      ('list', '列表', '- 列表', onBullet),
      ('bold', '粗体', '**粗体**', onBold),
      ('quote', '引用', '> 引用', onQuote),
      ('gtask', '待办事项', '待办', onTodo),
    ];
    return ColoredBox(
      color: isDark
          ? const Color(0xff252325)
          : (rich ? const Color(0xfffaecca) : const Color(0xfff5fad7)),
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.only(bottom: bottom),
        child: DecoratedBox(
          decoration: BoxDecoration(
            image: DecorationImage(
              image: editorImage(rich ? 'rtf_bg' : 'md_bg', isDark),
              fit: BoxFit.fill,
            ),
          ),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeInOutCubic,
            height: rich
                ? SmartisanMetrics.rtfInputBarHeight
                : SmartisanMetrics.quickInputBarHeight,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (structured)
                  for (final (index, item) in structuredItems!.indexed)
                    Expanded(
                      child: _FormatButton(
                        dark: isDark,
                        rich: true,
                        iconData: item.icon,
                        title: item.title,
                        active: item.active,
                        onPressed: enabled ? item.onPressed : null,
                        divider: index != structuredItems!.length - 1,
                      ),
                    )
                else ...[
                  for (final (index, action) in actions.indexed)
                    Expanded(
                      child: _FormatButton(
                        dark: isDark,
                        rich: rich,
                        icon: action.$1,
                        title: rich ? action.$2 : action.$3,
                        active: active.contains(action.$1),
                        onPressed: enabled ? action.$4 : null,
                        divider: index != actions.length - 1 || onTogglePreview != null,
                      ),
                    ),
                  if (onTogglePreview != null)
                    _PreviewToggleButton(
                      dark: isDark,
                      previewVisible: previewVisible,
                      compactPreview: compactPreview,
                      onPressed: onTogglePreview!,
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PreviewToggleButton extends StatefulWidget {
  const _PreviewToggleButton({
    required this.dark,
    required this.previewVisible,
    required this.compactPreview,
    required this.onPressed,
  });

  final bool dark;
  final bool previewVisible;
  final bool compactPreview;
  final VoidCallback onPressed;

  @override
  State<_PreviewToggleButton> createState() => _PreviewToggleButtonState();
}

class _PreviewToggleButtonState extends State<_PreviewToggleButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final highlighted = _pressed || widget.previewVisible;
    final fg = widget.dark ? const Color(0xffaacc79) : const Color(0xff77882a);
    final tooltip = context.english
        ? (widget.previewVisible ? 'Hide live preview' : 'Live preview')
        : (widget.previewVisible ? '关闭实时预览' : '实时预览');
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        selected: widget.previewVisible,
        label: tooltip,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          child: SizedBox(
            width: 44,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  top: 1,
                  child: AnimatedOpacity(
                    duration: Duration(milliseconds: _pressed ? 0 : 100),
                    opacity: highlighted ? 1 : 0,
                    child: Image(
                      image: editorImage('md_down', widget.dark),
                      fit: BoxFit.fill,
                    ),
                  ),
                ),
                Icon(
                  widget.compactPreview
                      ? Icons.edit_outlined
                      : (widget.previewVisible
                            ? Icons.visibility_rounded
                            : Icons.visibility_outlined),
                  size: 19,
                  color: fg,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FormatButton extends StatefulWidget {
  const _FormatButton({
    this.icon,
    this.iconData,
    required this.title,
    required this.rich,
    required this.dark,
    required this.active,
    required this.onPressed,
    required this.divider,
  });
  final String? icon;
  final IconData? iconData;
  final String title;
  final bool rich;
  final bool dark;
  final bool active;
  final VoidCallback? onPressed;
  final bool divider;
  @override
  State<_FormatButton> createState() => _FormatButtonState();
}

class _FormatButtonState extends State<_FormatButton> {
  bool pressed = false;

  @override
  Widget build(BuildContext context) {
    final rich = widget.rich;
    final dark = widget.dark;
    final enabled = widget.onPressed != null;
    final highlighted = enabled && (pressed || widget.active);
    final state = !enabled
        ? 'disabled'
        : highlighted
        ? 'highlight'
        : 'normal';
    final labelColor = rich
        ? dark
              ? const Color(0xffe5b077)
              : const Color(0xffcc8739)
        : dark
        ? const Color(0xffaacc79)
        : const Color(0xff899d31);
    final iconColor = labelColor.withValues(
      alpha: !enabled ? .28 : (highlighted ? 1.0 : .78),
    );
    return Semantics(
      button: true,
      enabled: enabled,
      selected: widget.active,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onPressed,
        onTapDown: enabled ? (_) => setState(() => pressed = true) : null,
        onTapUp: (_) => setState(() => pressed = false),
        onTapCancel: () => setState(() => pressed = false),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              top: 1,
              child: AnimatedOpacity(
                duration: Duration(milliseconds: pressed ? 0 : 100),
                opacity: highlighted ? 1 : 0,
                child: Image(
                  image: editorImage(rich ? 'rtf_pressed' : 'md_down', dark),
                  fit: BoxFit.fill,
                  centerSlice: rich ? const Rect.fromLTRB(6, 6, 9, 40) : null,
                ),
              ),
            ),
            if (rich && widget.icon != null)
              Positioned(
                top: 5,
                child: Image(
                  image: editorImage('rtf_icon_${widget.icon}_$state', dark),
                  width: 24,
                  height: 24,
                  gaplessPlayback: true,
                ),
              )
            else if (rich && widget.iconData != null)
              Positioned(
                top: 7,
                child: Icon(widget.iconData, size: 19.5, color: iconColor),
              ),
            Positioned(
              top: rich ? 29 : 0,
              bottom: rich ? 5 : 0,
              left: 2,
              right: 2,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  context.tr(widget.title),
                  style: TextStyle(
                    fontSize: rich ? 9 : 12.5,
                    color: labelColor.withValues(
                      alpha: !enabled ? .25 : (rich && !highlighted ? .7 : 1),
                    ),
                  ),
                ),
              ),
            ),
            if (widget.divider)
              Positioned(
                top: rich ? 13 : 0,
                right: 0,
                child: Image(
                  image: editorImage(rich ? 'rtf_line_bg' : 'md_separator', dark),
                  height: rich ? 23 : 40,
                  width: .67,
                  fit: BoxFit.fill,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
