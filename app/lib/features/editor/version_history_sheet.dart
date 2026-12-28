import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../bridge/rust_bridge.dart';
import '../../models/models.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_icons.dart';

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
    final restored = await RustCore.instance.restoreVersion(widget.noteId, sel.id);
    if (!mounted) return;
    widget.onRestored(restored);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Container(
      height: MediaQuery.sizeOf(context).height * 0.78,
      decoration: BoxDecoration(
        color: p.surfaceElevated,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
        border: Border.all(color: p.dividerDark),
      ),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 38,
            height: 4,
            decoration: BoxDecoration(
              color: p.dividerDark,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 14, 10),
            child: Row(
              children: [
                Icon(Icons.history_rounded, color: p.listTitle, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '时光机历史版本（${_versions.length}）',
                    style: TextStyle(
                      color: p.listTitle,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (_selected != null)
                  FilledButton(
                    onPressed: _restoreSelected,
                    style: FilledButton.styleFrom(
                      backgroundColor: p.markdownAccent,
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('恢复此版本'),
                  ),
              ],
            ),
          ),
          SmartisanDivider(palette: p),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _versions.isEmpty
                    ? Center(
                        child: Text('暂无历史快照', style: TextStyle(color: p.timeText)),
                      )
                    : Row(
                        children: [
                          SizedBox(
                            width: 140,
                            child: ListView.builder(
                              itemCount: _versions.length,
                              itemBuilder: (ctx, idx) {
                                final v = _versions[idx];
                                final active = _selected?.id == v.id;
                                return InkWell(
                                  onTap: () => _selectVersion(v),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 10,
                                    ),
                                    color: active ? p.selectionBg : Colors.transparent,
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          DateFormat('MM-dd HH:mm').format(v.createdAt.toLocal()),
                                          style: TextStyle(
                                            color: active ? p.listTitle : p.bodyText,
                                            fontSize: 12.5,
                                            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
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
                          VerticalDivider(width: 1, color: p.dividerDark),
                          Expanded(
                            child: _diff == null
                                ? const Center(child: CircularProgressIndicator())
                                : ListView.builder(
                                    padding: const EdgeInsets.all(12),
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
                                            fontFamily: 'monospace',
                                            fontSize: 12.5,
                                            color: p.bodyText,
                                            height: 1.45,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                          ),
                        ],
                      ),
          ),
        ],
      ),
    );
  }
}
