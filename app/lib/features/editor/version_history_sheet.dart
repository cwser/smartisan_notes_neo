import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../bridge/rust_bridge.dart';
import '../../models/models.dart';
import '../../theme/smartisan_assets.dart';
import '../../theme/smartisan_theme.dart';

class VersionHistorySheet extends StatefulWidget {
  const VersionHistorySheet({
    super.key,
    required this.noteId,
    required this.currentContent,
    required this.palette,
    required this.onRestored,
  });

  final String noteId;
  final String currentContent;
  final SmartisanPalette palette;
  final ValueChanged<NoteDetailModel> onRestored;

  @override
  State<VersionHistorySheet> createState() => _VersionHistorySheetState();
}

class _VersionHistorySheetState extends State<VersionHistorySheet> {
  List<NoteVersionModel> _versions = const [];
  NoteVersionModel? _selected;
  DiffHunkModel? _diff;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await RustCore.instance.listVersions(widget.noteId);
    if (!mounted) return;
    setState(() {
      _versions = list;
      _loading = false;
    });
    if (list.isNotEmpty) {
      await _selectVersion(list.first);
    }
  }

  Future<void> _selectVersion(NoteVersionModel version) async {
    setState(() => _selected = version);
    final diff = await RustCore.instance.computeDiff(version.content, widget.currentContent);
    if (!mounted) return;
    setState(() => _diff = diff);
  }

  Future<void> _restoreSelected() async {
    final sel = _selected;
    if (sel == null) return;
    HapticFeedback.lightImpact();
    final restored = await RustCore.instance.restoreVersion(widget.noteId, sel.id);
    if (!mounted) return;
    widget.onRestored(restored);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final isDark = p.isDark;
    final sheetBg = isDark ? const Color(0xFF1C1A1C) : const Color(0xFFF7F7F7);
    final divider = isDark ? const Color(0xFF2E2C2E) : const Color(0x14000000);
    final titleColor = isDark ? const Color(0xFFA8A8A8) : const Color(0xFF666666);

    return Container(
      height: MediaQuery.sizeOf(context).height * 0.78,
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
      ),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Container(
              height: 48,
              decoration: BoxDecoration(
                image: DecorationImage(
                  image: AssetImage(SmartisanAssets.path('dialog_title_bg', isDark: isDark)),
                  fit: BoxFit.fill,
                ),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (_selected != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _restoreSelected,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          child: Text(
                            '恢复此版本',
                            style: TextStyle(
                              color: isDark ? const Color(0xFF7CA7FF) : const Color(0xFF3965CC),
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  Text(
                    '时光机历史版本（${_versions.length}）',
                    style: TextStyle(
                      color: titleColor,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => Navigator.of(context).pop(),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        child: Image(
                          image: SmartisanAssets.imageProvider(
                            'dialog_close',
                            isDark: isDark,
                            scale: 3.0,
                          ),
                          width: 24,
                          height: 24,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(height: 0.7, color: divider),
            Expanded(
              child: _loading
                  ? Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.0,
                          color: p.cursorColor,
                        ),
                      ),
                    )
                  : _versions.isEmpty
                      ? Center(
                          child: Text(
                            '暂无历史快照',
                            style: TextStyle(color: p.timeText, fontSize: 14),
                          ),
                        )
                      : Row(
                          children: [
                            Container(
                              width: 136,
                              color: isDark ? const Color(0xFF211F21) : const Color(0xFFF3F3F3),
                              child: ListView.builder(
                                itemCount: _versions.length,
                                itemBuilder: (ctx, idx) {
                                  final v = _versions[idx];
                                  final active = _selected?.id == v.id;
                                  return GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      _selectVersion(v);
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 11,
                                      ),
                                      decoration: BoxDecoration(
                                        color: active
                                            ? (isDark ? const Color(0xFF2E2C2E) : Colors.white)
                                            : Colors.transparent,
                                        border: Border(
                                          bottom: BorderSide(color: divider, width: 0.6),
                                        ),
                                      ),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            DateFormat('MM-dd HH:mm').format(v.createdAt.toLocal()),
                                            style: TextStyle(
                                              color: active ? p.listTitle : p.bodyText,
                                              fontSize: 12.5,
                                              fontWeight:
                                                  active ? FontWeight.w600 : FontWeight.w400,
                                              fontFeatures: const [FontFeature.tabularFigures()],
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${v.wordCount} 字',
                                            style: TextStyle(color: p.timeText, fontSize: 11),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                            Container(width: 0.7, color: divider),
                            Expanded(
                              child: Container(
                                color: p.paperBg,
                                child: _diff == null
                                    ? Center(
                                        child: SizedBox(
                                          width: 20,
                                          height: 20,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.0,
                                            color: p.cursorColor,
                                          ),
                                        ),
                                      )
                                    : ListView.builder(
                                        padding: const EdgeInsets.all(14),
                                        itemCount: _diff!.lines.length,
                                        itemBuilder: (ctx, idx) {
                                          final line = _diff!.lines[idx];
                                          final Color bg = switch (line.tag) {
                                            'insert' => p.successGreen.withValues(alpha: 0.16),
                                            'delete' => p.warningRed.withValues(alpha: 0.16),
                                            _ => Colors.transparent,
                                          };
                                          final String prefix = switch (line.tag) {
                                            'insert' => '+ ',
                                            'delete' => '- ',
                                            _ => '  ',
                                          };
                                          return Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 2,
                                            ),
                                            color: bg,
                                            child: Text(
                                              '$prefix${line.content}',
                                              style: TextStyle(
                                                fontSize: 13,
                                                color: p.bodyText,
                                                height: 1.55,
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                              ),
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
