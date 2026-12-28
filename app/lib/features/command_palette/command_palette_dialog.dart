import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../bridge/rust_bridge.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_icons.dart';

class CommandPaletteDialog extends StatefulWidget {
  const CommandPaletteDialog({
    super.key,
    required this.controller,
    required this.onSelectNote,
    required this.onCreateNote,
    required this.onOpenRag,
    required this.onOpenSettings,
  });

  final AppController controller;
  final ValueChanged<String> onSelectNote;
  final VoidCallback onCreateNote;
  final VoidCallback onOpenRag;
  final VoidCallback onOpenSettings;

  @override
  State<CommandPaletteDialog> createState() => _CommandPaletteDialogState();
}

class _CommandPaletteDialogState extends State<CommandPaletteDialog> {
  final TextEditingController _queryCtrl = TextEditingController();
  List<SearchHitModel> _hits = const [];
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _queryCtrl.dispose();
    super.dispose();
  }

  void _onChanged(String q) {
    _debounce?.cancel();
    if (q.trim().isEmpty) {
      setState(() => _hits = const []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 90), () async {
      final res = await RustCore.instance.searchNotes(q.trim());
      if (mounted) setState(() => _hits = res);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final q = _queryCtrl.text.trim();

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 64),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540, maxHeight: 500),
        child: Container(
          decoration: BoxDecoration(
            color: p.surfaceElevated,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.dividerDark),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 30,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
                child: Row(
                  children: [
                    Icon(Icons.search_rounded, color: p.cursorColor, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _queryCtrl,
                        autofocus: true,
                        onChanged: _onChanged,
                        style: TextStyle(color: p.listTitle, fontSize: 15.5),
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText: '搜索便签（支持拼音）或执行快捷命令…',
                          hintStyle: TextStyle(color: p.timeText, fontSize: 14.5),
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: Icon(Icons.close_rounded, size: 18, color: p.timeText),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ),
              SmartisanDivider(palette: p),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  children: [
                    if (q.isEmpty) ...[
                      _PaletteRow(
                        palette: p,
                        icon: Icons.add_circle_outline_rounded,
                        title: '新建便签',
                        shortcut: '⌘N',
                        onTap: () {
                          Navigator.pop(context);
                          widget.onCreateNote();
                        },
                      ),
                      _PaletteRow(
                        palette: p,
                        icon: Icons.auto_awesome_rounded,
                        title: '打开 AI 问笔记（本地私密 RAG）',
                        shortcut: '⌘⇧A',
                        onTap: () {
                          Navigator.pop(context);
                          widget.onOpenRag();
                        },
                      ),
                      _PaletteRow(
                        palette: p,
                        icon: Icons.cloud_sync_outlined,
                        title: '立即与坚果云增量同步',
                        onTap: () {
                          Navigator.pop(context);
                          c.triggerSync(silent: false);
                        },
                      ),
                      _PaletteRow(
                        palette: p,
                        icon: Icons.dark_mode_outlined,
                        title: p.isDark ? '切换为经典米黄信纸' : '切换为暗夜石墨皮肤',
                        onTap: () {
                          Navigator.pop(context);
                          c.setAppPaperStyle(
                            p.isDark ? PaperStyle.classic : PaperStyle.dark,
                          );
                        },
                      ),
                      _PaletteRow(
                        palette: p,
                        icon: Icons.tune_rounded,
                        title: '打开设置（WebDAV / AI 模型 / 加密锁）',
                        onTap: () {
                          Navigator.pop(context);
                          widget.onOpenSettings();
                        },
                      ),
                    ] else if (_hits.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Center(
                          child: Text(
                            '无匹配结果，可按回车直接以此标题新建便签',
                            style: TextStyle(color: p.timeText, fontSize: 13.5),
                          ),
                        ),
                      )
                    else
                      for (final hit in _hits)
                        _PaletteRow(
                          palette: p,
                          icon: hit.note.isPinned
                              ? Icons.push_pin_rounded
                              : Icons.article_outlined,
                          title: hit.note.title,
                          subtitle: hit.snippet.isEmpty ? hit.note.excerpt : hit.snippet,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            Navigator.pop(context);
                            widget.onSelectNote(hit.note.id);
                          },
                        ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PaletteRow extends StatelessWidget {
  const _PaletteRow({
    required this.palette,
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.shortcut,
  });

  final SmartisanPalette palette;
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? shortcut;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Icon(icon, size: 18, color: palette.folderText),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.listTitle,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty)
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: palette.timeText, fontSize: 12),
                    ),
                ],
              ),
            ),
            if (shortcut != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: palette.paperBg,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: palette.dividerDark),
                ),
                child: Text(
                  shortcut!,
                  style: TextStyle(fontSize: 11, color: palette.timeText),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
