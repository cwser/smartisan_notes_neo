import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../bridge/rust_bridge.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/paper_surface.dart';
import '../../widgets/smartisan_app_bar.dart';
import '../../widgets/smartisan_icons.dart';
import '../folders/folder_popover.dart';

class NotesListView extends StatefulWidget {
  const NotesListView({
    super.key,
    required this.controller,
    required this.onOpenNote,
    required this.onCreateNote,
    required this.onOpenSettings,
    required this.onOpenRagChat,
    this.isSplitPane = false,
  });

  final AppController controller;
  final ValueChanged<NoteSummaryModel> onOpenNote;
  final VoidCallback onCreateNote;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenRagChat;
  final bool isSplitPane;

  @override
  State<NotesListView> createState() => _NotesListViewState();
}

class _NotesListViewState extends State<NotesListView>
    with SingleTickerProviderStateMixin {
  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  late final AnimationController _popoverAnim;
  bool _folderPopoverOpen = false;
  double _scrollOffset = 0;

  @override
  void initState() {
    super.initState();
    _popoverAnim = AnimationController(
      vsync: this,
      duration: SmartisanMotion.navTransit,
    );
    _scrollCtrl.addListener(() {
      if (mounted) {
        setState(() => _scrollOffset = _scrollCtrl.offset);
      }
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _scrollCtrl.dispose();
    _popoverAnim.dispose();
    super.dispose();
  }

  void _toggleFolderPopover() {
    if (_folderPopoverOpen) {
      _popoverAnim.reverse().then((_) {
        if (mounted) setState(() => _folderPopoverOpen = false);
      });
    } else {
      setState(() => _folderPopoverOpen = true);
      _popoverAnim.forward(from: 0);
    }
  }

  Future<void> _showCreateFolderDialog() async {
    final textCtrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('新建文件夹'),
        content: TextField(
          controller: textCtrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '输入文件夹名称'),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, textCtrl.text.trim()),
            child: const Text('创建'),
          ),
        ],
      ),
    );
    if (name != null && name.isNotEmpty) {
      await widget.controller.createFolder(name);
    }
  }

  Future<void> _showFolderOptionsDialog(FolderModel folder) async {
    final textCtrl = TextEditingController(text: folder.name);
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('管理「${folder.name}」'),
        content: TextField(
          controller: textCtrl,
          decoration: const InputDecoration(labelText: '重命名'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'delete'),
            style: TextButton.styleFrom(foregroundColor: widget.controller.palette.warningRed),
            child: const Text('删除文件夹'),
          ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'rename'),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (action == 'rename' && textCtrl.text.trim().isNotEmpty) {
      await widget.controller.renameFolder(folder.id, textCtrl.text.trim());
    } else if (action == 'delete') {
      await widget.controller.deleteFolder(folder.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;
    final isSearching = c.searchQuery.trim().isNotEmpty;

    return Stack(
      children: [
        PaperSurface(
          palette: p,
          showLines: false,
          scrollOffset: _scrollOffset,
          child: Column(
            children: [
              SmartisanTitleBar(
                palette: p,
                title: c.currentScopeTitle,
                subtitle: c.syncing
                    ? '坚果云同步中…'
                    : (c.syncStatus.pendingChanges > 0 && c.syncConfig.enabled
                        ? '待同步 ${c.syncStatus.pendingChanges} 篇'
                        : null),
                showDropdownArrow: !widget.isSplitPane,
                dropdownExpanded: _folderPopoverOpen,
                onTitleTap: widget.isSplitPane ? null : _toggleFolderPopover,
                leading: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SmartisanBarButton(
                      palette: p,
                      icon: Icons.tune_rounded,
                      tooltip: '设置与同步',
                      onTap: widget.onOpenSettings,
                    ),
                    const SizedBox(width: 6),
                    SmartisanBarButton(
                      palette: p,
                      icon: Icons.auto_awesome_rounded,
                      tooltip: 'AI 问笔记（本地 RAG）',
                      onTap: widget.onOpenRagChat,
                    ),
                  ],
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (c.syncConfig.enabled) ...[
                      SmartisanBarButton(
                        palette: p,
                        icon: c.syncing ? Icons.sync_rounded : Icons.cloud_done_outlined,
                        tooltip: '立即同步坚果云',
                        onTap: () => c.triggerSync(silent: false),
                      ),
                      const SizedBox(width: 6),
                    ],
                    SmartisanBarButton(
                      palette: p,
                      icon: Icons.add_rounded,
                      tooltip: '新建便签',
                      onTap: widget.onCreateNote,
                    ),
                  ],
                ),
              ),
              _SmartisanSearchBar(
                palette: p,
                controller: _searchCtrl,
                onChanged: c.updateSearchQuery,
                onClear: () {
                  _searchCtrl.clear();
                  c.updateSearchQuery('');
                },
              ),
              if (c.lastSyncBanner != null && !isSearching)
                _SyncBanner(
                  palette: p,
                  text: c.lastSyncBanner!,
                  onDismiss: () {
                    c.lastSyncBanner = null;
                    setState(() {});
                  },
                ),
              Expanded(
                child: RefreshIndicator(
                  color: p.listTitle,
                  backgroundColor: p.surfaceElevated,
                  onRefresh: () async {
                    if (c.syncConfig.enabled) {
                      await c.triggerSync(silent: false);
                    } else {
                      await c.refreshAll();
                    }
                  },
                  child: isSearching
                      ? _buildSearchResults(c, p)
                      : _buildNoteList(c, p),
                ),
              ),
            ],
          ),
        ),
        if (_folderPopoverOpen)
          FadeTransition(
            opacity: _popoverAnim,
            child: FolderPopoverPanel(
              controller: c,
              onClose: _toggleFolderPopover,
              onCreateFolder: _showCreateFolderDialog,
              onRenameFolder: _showFolderOptionsDialog,
            ),
          ),
      ],
    );
  }

  Widget _buildSearchResults(AppController c, SmartisanPalette p) {
    if (c.searchHits.isEmpty) {
      return ListView(
        children: [
          const SizedBox(height: 110),
          Center(
            child: Column(
              children: [
                Icon(Icons.search_off_rounded, size: 42, color: p.timeText),
                const SizedBox(height: 12),
                Text(
                  '未找到匹配「${c.searchQuery}」的便签',
                  style: TextStyle(color: p.timeText, fontSize: 14),
                ),
                const SizedBox(height: 4),
                Text(
                  '支持中文分词、英文与拼音首字母（如 czbq）',
                  style: TextStyle(color: p.timeText.withValues(alpha: 0.7), fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return ListView.builder(
      controller: _scrollCtrl,
      padding: const EdgeInsets.only(bottom: 40),
      itemCount: c.searchHits.length,
      itemBuilder: (context, idx) {
        final hit = c.searchHits[idx];
        return _NoteListTile(
          key: ValueKey('search_${hit.note.id}'),
          note: hit.note,
          palette: p,
          selected: widget.isSplitPane && c.selectedNoteId == hit.note.id,
          highlightSnippet: hit.snippet,
          onTap: () => widget.onOpenNote(hit.note),
          onToggleStar: () => c.toggleStar(hit.note),
          onTogglePin: () => c.togglePin(hit.note),
          onDelete: () => _handleDelete(c, hit.note),
        );
      },
    );
  }

  Widget _buildNoteList(AppController c, SmartisanPalette p) {
    if (c.notes.isEmpty) {
      return ListView(
        children: [
          const SizedBox(height: 120),
          Center(
            child: Column(
              children: [
                Icon(Icons.edit_note_rounded, size: 52, color: p.timeText.withValues(alpha: 0.6)),
                const SizedBox(height: 12),
                Text(
                  c.scopeKind == ActiveScopeKind.trash ? '回收站空空如也' : '此处尚无便签',
                  style: TextStyle(color: p.timeText, fontSize: 15),
                ),
                if (c.scopeKind != ActiveScopeKind.trash) ...[
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: widget.onCreateNote,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('写下第一条闪念'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.listTitle,
                      side: BorderSide(color: p.dividerDark),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    }

    if (c.scopeKind == ActiveScopeKind.trash) {
      return ListView.builder(
        controller: _scrollCtrl,
        padding: const EdgeInsets.only(bottom: 40),
        itemCount: c.notes.length,
        itemBuilder: (context, index) {
          final note = c.notes[index];
          return _TrashNoteTile(
            note: note,
            palette: p,
            onRestore: () => c.restoreNote(note.id),
            onPurge: () => c.purgeNote(note.id),
          );
        },
      );
    }

    return ReorderableListView.builder(
      scrollController: _scrollCtrl,
      padding: const EdgeInsets.only(bottom: 48),
      buildDefaultDragHandles: false,
      onReorderStart: (_) => HapticFeedback.mediumImpact(),
      onReorderItem: (oldIndex, newIndex) => c.reorderNotes(oldIndex, newIndex),
      proxyDecorator: (child, index, animation) {
        return AnimatedBuilder(
          animation: animation,
          builder: (ctx, _) {
            final t = Curves.easeOutCubic.transform(animation.value);
            return Transform.scale(
              scale: 1.0 + 0.025 * t,
              child: Transform.rotate(
                angle: 0.008 * t,
                child: Material(
                  color: Colors.transparent,
                  elevation: 10 * t,
                  shadowColor: Colors.black.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(8),
                  child: child,
                ),
              ),
            );
          },
        );
      },
      itemCount: c.notes.length,
      itemBuilder: (context, index) {
        final note = c.notes[index];
        return ReorderableDelayedDragStartListener(
          key: ValueKey(note.id),
          index: index,
          child: _NoteListTile(
            note: note,
            palette: p,
            selected: widget.isSplitPane && c.selectedNoteId == note.id,
            onTap: () => widget.onOpenNote(note),
            onToggleStar: () => c.toggleStar(note),
            onTogglePin: () => c.togglePin(note),
            onDelete: () => _handleDelete(c, note),
          ),
        );
      },
    );
  }

  Future<void> _handleDelete(AppController c, NoteSummaryModel note) async {
    HapticFeedback.mediumImpact();
    await c.softDeleteNote(note.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('已将「${note.title}」移入回收站'),
        duration: const Duration(seconds: 4),
        action: SnackBarAction(
          label: '撤销',
          onPressed: () => c.restoreNote(note.id),
        ),
      ),
    );
  }
}

class _SmartisanSearchBar extends StatelessWidget {
  const _SmartisanSearchBar({
    required this.palette,
    required this.controller,
    required this.onChanged,
    required this.onClear,
  });

  final SmartisanPalette palette;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
      child: Container(
        height: 36,
        decoration: BoxDecoration(
          color: palette.isDark
              ? Colors.white.withValues(alpha: 0.06)
              : Colors.black.withValues(alpha: 0.045),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: palette.dividerDark,
            width: 0.8,
          ),
        ),
        child: Row(
          children: [
            const SizedBox(width: 12),
            Icon(Icons.search_rounded, size: 17, color: palette.timeText),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: controller,
                onChanged: onChanged,
                style: TextStyle(color: palette.bodyText, fontSize: 14),
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: '搜索便签（支持中文、拼音如 czbq）',
                  hintStyle: TextStyle(color: palette.timeText, fontSize: 13.5),
                ),
              ),
            ),
            if (controller.text.isNotEmpty)
              GestureDetector(
                onTap: onClear,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Icon(Icons.cancel_rounded, size: 16, color: palette.timeText),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SyncBanner extends StatelessWidget {
  const _SyncBanner({
    required this.palette,
    required this.text,
    required this.onDismiss,
  });

  final SmartisanPalette palette;
  final String text;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 0, 14, 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: palette.markdownAccent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: palette.markdownAccent.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_sync_rounded, size: 15, color: palette.markdownAccent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: palette.listTitle),
            ),
          ),
          GestureDetector(
            onTap: onDismiss,
            child: Icon(Icons.close_rounded, size: 15, color: palette.timeText),
          ),
        ],
      ),
    );
  }
}

class _NoteListTile extends StatelessWidget {
  const _NoteListTile({
    super.key,
    required this.note,
    required this.palette,
    required this.selected,
    required this.onTap,
    required this.onToggleStar,
    required this.onTogglePin,
    required this.onDelete,
    this.highlightSnippet,
  });

  final NoteSummaryModel note;
  final SmartisanPalette palette;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onToggleStar;
  final VoidCallback onTogglePin;
  final VoidCallback onDelete;
  final String? highlightSnippet;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final timeStr = _formatSmartisanTime(note.updatedAt.toLocal());

    return Dismissible(
      key: ValueKey('dismiss_${note.id}'),
      background: Container(
        color: p.titleBarBottom,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: 24),
        child: Row(
          children: [
            Icon(
              note.isPinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
              color: Colors.white,
              size: 20,
            ),
            const SizedBox(width: 8),
            Text(
              note.isPinned ? '取消回形针置顶' : '回形针置顶',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
      secondaryBackground: Container(
        color: p.deleteWoodBg,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('移入回收站', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w500)),
            SizedBox(width: 8),
            Icon(Icons.delete_outline_rounded, color: Colors.white, size: 22),
          ],
        ),
      ),
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.startToEnd) {
          onTogglePin();
          return false;
        }
        return true;
      },
      onDismissed: (_) => onDelete(),
      child: Material(
        color: selected ? p.selectionBg : Colors.transparent,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          splashColor: p.selectionBg,
          highlightColor: p.selectionBg.withValues(alpha: 0.4),
          child: Column(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 13, 10, 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  if (note.isPinned) const SizedBox(width: 22),
                                  if (note.isLocked) ...[
                                    Icon(
                                      Icons.lock_rounded,
                                      size: 14,
                                      color: p.cursorColor,
                                    ),
                                    const SizedBox(width: 5),
                                  ],
                                  Expanded(
                                    child: Text(
                                      note.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: p.listTitle,
                                        fontSize: SmartisanMetrics.listTitleSize,
                                        fontWeight: FontWeight.w600,
                                        height: 1.25,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if ((highlightSnippet ?? note.excerpt).isNotEmpty) ...[
                                const SizedBox(height: 4),
                                _HighlightedExcerpt(
                                  text: highlightSnippet ?? note.excerpt,
                                  palette: p,
                                ),
                              ],
                              const SizedBox(height: 7),
                              Row(
                                children: [
                                  Text(
                                    timeStr,
                                    style: TextStyle(
                                      color: p.timeText,
                                      fontSize: 11.5,
                                      fontFeatures: const [FontFeature.tabularFigures()],
                                    ),
                                  ),
                                  if (note.checklistTotal > 0) ...[
                                    const SizedBox(width: 10),
                                    Icon(
                                      Icons.check_box_outlined,
                                      size: 13,
                                      color: note.checklistDone == note.checklistTotal
                                          ? p.markdownAccent
                                          : p.timeText,
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      '${note.checklistDone}/${note.checklistTotal}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: note.checklistDone == note.checklistTotal
                                            ? p.markdownAccent
                                            : p.timeText,
                                      ),
                                    ),
                                  ],
                                  if (note.tags.isNotEmpty) ...[
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        note.tags.take(3).map((t) => '#$t').join(' '),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: p.folderText,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                        if (note.firstImageHash != null) ...[
                          const SizedBox(width: 10),
                          _AttachmentThumbnail(hash: note.firstImageHash!, palette: p),
                        ],
                        StarBounceButton(
                          starred: note.isStarred,
                          palette: p,
                          onTap: onToggleStar,
                        ),
                      ],
                    ),
                  ),
                  if (note.isPinned)
                    Positioned(
                      left: 15,
                      top: -1,
                      child: PaperclipPinBadge(isDark: p.isDark, size: 25),
                    ),
                ],
              ),
              SmartisanDivider(palette: p, indent: 18, endIndent: 18),
            ],
          ),
        ),
      ),
    );
  }

  String _formatSmartisanTime(DateTime dt) {
    final now = DateTime.now();
    if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
      return '今天 ${DateFormat('HH:mm').format(dt)}';
    }
    if (dt.year == now.year) {
      return DateFormat('M月d日 HH:mm').format(dt);
    }
    return DateFormat('yyyy年M月d日').format(dt);
  }
}

class _HighlightedExcerpt extends StatelessWidget {
  const _HighlightedExcerpt({required this.text, required this.palette});

  final String text;
  final SmartisanPalette palette;

  @override
  Widget build(BuildContext context) {
    if (!text.contains('【')) {
      return Text(
        text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: palette.quoteText, fontSize: 13.5, height: 1.38),
      );
    }

    final spans = <TextSpan>[];
    var rest = text;
    while (true) {
      final start = rest.indexOf('【');
      if (start == -1) {
        if (rest.isNotEmpty) spans.add(TextSpan(text: rest));
        break;
      }
      if (start > 0) spans.add(TextSpan(text: rest.substring(0, start)));
      final end = rest.indexOf('】', start + 1);
      if (end == -1) {
        spans.add(TextSpan(text: rest.substring(start)));
        break;
      }
      spans.add(
        TextSpan(
          text: rest.substring(start + 1, end),
          style: TextStyle(
            color: palette.searchMatch,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
      rest = rest.substring(end + 1);
    }

    return Text.rich(
      TextSpan(
        style: TextStyle(color: palette.quoteText, fontSize: 13.5, height: 1.38),
        children: spans,
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class _AttachmentThumbnail extends StatelessWidget {
  const _AttachmentThumbnail({required this.hash, required this.palette});

  final String hash;
  final SmartisanPalette palette;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String?>(
      future: RustCore.instance.getAttachmentPath(hash),
      builder: (context, snap) {
        final path = snap.data;
        if (path == null) return const SizedBox.shrink();
        return Container(
          width: 48,
          height: 48,
          margin: const EdgeInsets.only(top: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: palette.dividerDark),
            image: DecorationImage(
              image: FileImage(File(path)),
              fit: BoxFit.cover,
            ),
          ),
        );
      },
    );
  }
}

class _TrashNoteTile extends StatelessWidget {
  const _TrashNoteTile({
    required this.note,
    required this.palette,
    required this.onRestore,
    required this.onPurge,
  });

  final NoteSummaryModel note;
  final SmartisanPalette palette;
  final VoidCallback onRestore;
  final VoidCallback onPurge;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      note.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.listTitle,
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      note.excerpt,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: palette.timeText, fontSize: 13),
                    ),
                  ],
                ),
              ),
              TextButton(onPressed: onRestore, child: const Text('恢复')),
              TextButton(
                onPressed: onPurge,
                style: TextButton.styleFrom(foregroundColor: palette.warningRed),
                child: const Text('彻底删除'),
              ),
            ],
          ),
        ),
        SmartisanDivider(palette: palette, indent: 18, endIndent: 18),
      ],
    );
  }
}
