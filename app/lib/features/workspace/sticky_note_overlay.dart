import 'package:flutter/material.dart';

import '../../l10n/strings.dart';
import '../../models/models.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_resize.dart';

class StickyNoteFloatingCard extends StatefulWidget {
  const StickyNoteFloatingCard({
    super.key,
    required this.note,
    required this.palette,
    required this.onJumpToNote,
    required this.onClose,
  });

  final NoteDetailModel note;
  final SmartisanPalette palette;
  final VoidCallback onJumpToNote;
  final VoidCallback onClose;

  @override
  State<StickyNoteFloatingCard> createState() => _StickyNoteFloatingCardState();
}

class _StickyNoteFloatingCardState extends State<StickyNoteFloatingCard> {
  Offset _offset = const Offset(24, 64);
  bool _collapsed = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final size = MediaQuery.sizeOf(context);
    final width = 290.0;
    final left = _offset.dx.clamp(12.0, (size.width - width - 12).clamp(12.0, double.infinity));
    final top = _offset.dy.clamp(48.0, (size.height - 120).clamp(48.0, double.infinity));
    final accent = p.isDark ? const Color(0xFFD1AF85) : p.titleBarColor;
    final bg = p.isDark ? const Color(0xF22B2825) : const Color(0xFAFFF9E8);

    return Positioned(
      left: left,
      top: top,
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: width,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: accent.withValues(alpha: .45), width: .9),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: p.isDark ? .52 : .20),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GestureDetector(
                onPanUpdate: (details) {
                  setState(() {
                    _offset = Offset(left + details.delta.dx, top + details.delta.dy);
                  });
                },
                child: Container(
                  padding: const EdgeInsets.fromLTRB(11, 7, 6, 7),
                  color: accent.withValues(alpha: p.isDark ? .22 : .12),
                  child: Row(
                    children: [
                      Icon(Icons.push_pin_rounded, size: 14, color: accent),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          widget.note.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: p.listTitle,
                          ),
                        ),
                      ),
                      Tooltip(
                        message: context.tr('跳到正文编辑'),
                        child: InkWell(
                          onTap: widget.onJumpToNote,
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(Icons.open_in_new_rounded, size: 14, color: p.quoteText),
                          ),
                        ),
                      ),
                      Tooltip(
                        message: context.tr(_collapsed ? '展开' : '折叠'),
                        child: InkWell(
                          onTap: () => setState(() => _collapsed = !_collapsed),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(
                              _collapsed ? Icons.expand_more_rounded : Icons.expand_less_rounded,
                              size: 16,
                              color: p.quoteText,
                            ),
                          ),
                        ),
                      ),
                      Tooltip(
                        message: context.tr('关闭悬浮便签'),
                        child: InkWell(
                          onTap: widget.onClose,
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(Icons.close_rounded, size: 15, color: p.timeText),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SmartisanResize(
                child: _collapsed
                    ? const SizedBox.shrink()
                    : ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 240),
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                          child: SelectableText(
                            widget.note.content.trim().isEmpty
                                ? context.tr('（空白便签）')
                                : widget.note.content,
                            style: TextStyle(
                              color: p.bodyText,
                              fontSize: 13.5,
                              height: 1.55,
                            ),
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
