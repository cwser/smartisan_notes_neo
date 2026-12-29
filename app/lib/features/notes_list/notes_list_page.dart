import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_assets.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_app_bar.dart';
import '../../widgets/smartisan_dialogs.dart';
import '../folders/folder_popover.dart';
import 'smartisan_drag_swipe_list.dart';

class NotesListView extends StatefulWidget {
  const NotesListView({
    super.key,
    required this.controller,
    required this.palette,
    required this.onOpenNote,
    required this.onCreateNote,
    required this.onOpenSettings,
    this.isSplitPane = false,
    this.externalTitleBar = false,
  });

  final AppController controller;
  final SmartisanPalette palette;
  final void Function(NoteSummaryModel note, {double? cardCenterY}) onOpenNote;
  final VoidCallback onCreateNote;
  final VoidCallback onOpenSettings;
  final bool isSplitPane;
  final bool externalTitleBar;

  @override
  State<NotesListView> createState() => _NotesListViewState();
}

class _NotesListViewState extends State<NotesListView> with TickerProviderStateMixin {
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  late final AnimationController _popoverAnim;
  late final AnimationController _syncAnim;
  bool _folderPopoverOpen = false;
  bool _searchFocused = false;
  String? _slidOpenNoteId;
  final Set<String> _collapsingIds = {};

  double _pullExtent = 0;
  bool _pullArmed = false;
  bool _pullRefreshing = false;

  @override
  void initState() {
    super.initState();
    _searchFocusNode.addListener(_onSearchFocusChanged);
    _popoverAnim = AnimationController(
      vsync: this,
      duration: SmartisanMotion.popupEnter,
      reverseDuration: SmartisanMotion.popupExit,
    );
    _syncAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
  }

  void _onSearchFocusChanged() {
    if (!mounted) return;
    if (_searchFocused != _searchFocusNode.hasFocus) {
      setState(() => _searchFocused = _searchFocusNode.hasFocus);
    }
  }

  @override
  void dispose() {
    _searchFocusNode.removeListener(_onSearchFocusChanged);
    _searchFocusNode.dispose();
    _searchCtrl.dispose();
    _popoverAnim.dispose();
    _syncAnim.dispose();
    super.dispose();
  }

  void _toggleFolderPopover() {
    FocusScope.of(context).unfocus();
    if (_slidOpenNoteId != null) {
      setState(() => _slidOpenNoteId = null);
    }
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
    final name = await showSmartisanInputDialog(
      context: context,
      isDark: widget.palette.isDark,
      title: '新建文件夹',
      hintText: '输入文件夹名称',
    );
    if (name != null && name.isNotEmpty) {
      await widget.controller.createFolder(name);
    }
  }

  Future<void> _showRenameFolderDialog(FolderModel folder) async {
    final name = await showSmartisanInputDialog(
      context: context,
      isDark: widget.palette.isDark,
      title: '重命名文件夹',
      initialValue: folder.name,
      hintText: '输入新名称',
      confirmText: '保存',
    );
    if (name != null && name.isNotEmpty) {
      await widget.controller.renameFolder(folder.id, name);
    }
  }

  Future<void> _confirmDeleteFolders(List<FolderModel> targets) async {
    if (targets.isEmpty) return;
    final title = targets.length == 1
        ? '删除「${targets.first.name}」？'
        : '删除选中的 ${targets.length} 个文件夹？';
    final ok = await showSmartisanDialog(
      context: context,
      isDark: widget.palette.isDark,
      title: title,
      message: '文件夹内的便签将保留在「全部便签」中。',
      confirmText: '删除',
      destructive: true,
    );
    if (ok == true) {
      await widget.controller.deleteFolders(targets.map((e) => e.id));
    }
  }

  Future<void> _handleDelete(NoteSummaryModel note) async {
    setState(() {
      _slidOpenNoteId = null;
      _collapsingIds.add(note.id);
    });
    await Future<void>.delayed(SmartisanMotion.listAdjust);
    await widget.controller.softDeleteNote(note.id);
    if (!mounted) return;
    setState(() => _collapsingIds.remove(note.id));
    showSmartisanToast(
      context,
      '已移入回收站',
      actionLabel: '撤销',
      onAction: () => widget.controller.restoreNote(note.id),
      duration: const Duration(seconds: 3),
    );
  }

  Future<void> _handlePurge(NoteSummaryModel note) async {
    setState(() {
      _slidOpenNoteId = null;
      _collapsingIds.add(note.id);
    });
    await Future<void>.delayed(SmartisanMotion.listAdjust);
    await widget.controller.purgeNote(note.id);
    if (!mounted) return;
    setState(() => _collapsingIds.remove(note.id));
  }

  Future<void> _confirmEmptyTrash() async {
    final ok = await showSmartisanDialog(
      context: context,
      isDark: widget.palette.isDark,
      title: '清空回收站？',
      message: '回收站中的所有便签将被永久删除，无法恢复。',
      confirmText: '清空',
      destructive: true,
    );
    if (ok == true) {
      await widget.controller.emptyTrash();
    }
  }

  bool _onScrollNotification(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    if (n is ScrollStartNotification && _slidOpenNoteId != null) {
      setState(() => _slidOpenNoteId = null);
    }
    if (n is ScrollUpdateNotification) {
      final over = -n.metrics.pixels;
      if (!_pullRefreshing) {
        if (n.dragDetails != null) {
          if (over > 0) {
            final next = over.clamp(0.0, 104.0);
            if (next >= 68) {
              _pullArmed = true;
            } else if (next < 52) {
              _pullArmed = false;
            }
            if ((next - _pullExtent).abs() > 1.2) {
              setState(() => _pullExtent = next);
            }
          } else if (_pullExtent > 0) {
            _pullArmed = false;
            setState(() => _pullExtent = 0);
          }
        } else if (_pullArmed) {
          _pullArmed = false;
          _runPullSync();
        } else if (over <= 0 && _pullExtent > 0) {
          setState(() => _pullExtent = 0);
        }
      }
    } else if (n is ScrollEndNotification) {
      if (_pullArmed && !_pullRefreshing) {
        _pullArmed = false;
        _runPullSync();
      } else if (!_pullRefreshing && _pullExtent > 0) {
        _pullArmed = false;
        setState(() => _pullExtent = 0);
      }
    }
    return false;
  }

  Future<void> _runPullSync() async {
    HapticFeedback.lightImpact();
    _syncAnim.repeat();
    setState(() {
      _pullRefreshing = true;
      _pullExtent = SmartisanMetrics.pullSyncHeaderHeight;
    });
    try {
      await widget.controller.triggerSync(silent: false);
    } finally {
      _syncAnim.stop();
      if (mounted) {
        setState(() {
          _pullRefreshing = false;
          _pullExtent = 0;
        });
      }
    }
  }

  Widget _buildContentColumn(AppController c, SmartisanPalette p) {
    final isDark = p.isDark;
    return Column(
      children: [
        if (!widget.externalTitleBar)
          ValueListenableBuilder<int>(
            valueListenable: c.listRevision,
            builder: (ctx, _, __) {
              return SmartisanTitleBar(
                palette: p,
                title: c.currentScopeTitle,
                showDropdownArrow: !widget.isSplitPane,
                dropdownExpanded: _folderPopoverOpen,
                onTitleTap: widget.isSplitPane ? null : _toggleFolderPopover,
                leading: SmartisanTitleBarIconButton(
                  isDark: isDark,
                  assetKey: 'btn_settings',
                  tooltip: '设置',
                  onTap: () {
                    FocusScope.of(context).unfocus();
                    widget.onOpenSettings();
                  },
                ),
                trailing: c.scopeKind == ActiveScopeKind.trash
                    ? SmartisanTitleBarIconButton(
                        isDark: isDark,
                        assetKey: 'btn_delete',
                        enabled: c.notes.isNotEmpty,
                        tooltip: '清空回收站',
                        onTap: _confirmEmptyTrash,
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SmartisanTitleBarIconButton(
                            isDark: isDark,
                            assetKey: (c.sortBy == 'updated_asc' || c.sortBy == 'created_asc')
                                ? 'btn_sort_up'
                                : 'btn_sort_down',
                            tooltip: '切换排序',
                            onTap: () async {
                              await c.toggleSortOrder();
                              if (!ctx.mounted) return;
                              showSmartisanToast(ctx, '已切换：${c.sortOrderLabel}');
                            },
                          ),
                          const SizedBox(width: 6),
                          SmartisanTitleBarIconButton(
                            isDark: isDark,
                            assetKey: 'btn_create',
                            tooltip: '新建便签',
                            onTap: widget.onCreateNote,
                          ),
                        ],
                      ),
              );
            },
          ),
        ValueListenableBuilder<String?>(
          valueListenable: c.syncBannerNotifier,
          builder: (ctx, banner, _) {
            if (banner == null) return const SizedBox.shrink();
            return Container(
              margin: const EdgeInsets.fromLTRB(12, 6, 12, 2),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF282628) : const Color(0xFFF6ECDA),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: p.dividerDark),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      banner,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: p.pullRefreshText),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => c.syncBannerNotifier.value = null,
                    child: Icon(Icons.close_rounded, size: 14, color: p.timeText),
                  ),
                ],
              ),
            );
          },
        ),
        Expanded(
          child: Stack(
            children: [
              if (_pullExtent > 4 || _pullRefreshing)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: _SmartisanPullSyncHeader(
                    isDark: isDark,
                    palette: p,
                    progress: (_pullExtent / SmartisanMetrics.pullSyncHeaderHeight).clamp(0.0, 1.0),
                    refreshing: _pullRefreshing,
                    syncAnim: _syncAnim,
                  ),
                ),
              NotificationListener<ScrollNotification>(
                onNotification: _onScrollNotification,
                child: ValueListenableBuilder<int>(
                  valueListenable: c.listRevision,
                  builder: (ctx, _, __) {
                    final isSearching = c.searchQuery.trim().isNotEmpty;
                    final searchHeader = _SmartisanSearchField(
                      isDark: isDark,
                      palette: p,
                      controller: _searchCtrl,
                      focusNode: _searchFocusNode,
                      showCancel: _searchFocused || isSearching,
                      onChanged: c.updateSearchQuery,
                      onClear: () {
                        _searchCtrl.clear();
                        c.updateSearchQuery('');
                      },
                      onCancel: () {
                        _searchCtrl.clear();
                        c.updateSearchQuery('');
                        _searchFocusNode.unfocus();
                      },
                    );
                    return isSearching
                        ? _buildSearchList(c, p, searchHeader)
                        : _buildNotesList(c, p, searchHeader);
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = widget.palette;
    final isDark = p.isDark;

    if (widget.externalTitleBar) {
      return _buildContentColumn(c, p);
    }

    return Stack(
      children: [
        SmartisanWoodBackground(
          isDark: isDark,
          child: _buildContentColumn(c, p),
        ),
        if (_folderPopoverOpen)
          FolderPopoverPanel(
            controller: c,
            palette: p,
            animation: _popoverAnim,
            onClose: _toggleFolderPopover,
            onCreateFolder: _showCreateFolderDialog,
            onRenameFolder: _showRenameFolderDialog,
            onDeleteFolders: _confirmDeleteFolders,
          ),
      ],
    );
  }

  Widget _buildSearchList(AppController c, SmartisanPalette p, Widget searchHeader) {
    if (c.searchHits.isEmpty) {
      return ListView(
        physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
        children: [
          searchHeader,
          const SizedBox(height: 110),
          Center(
            child: Text(
              '未找到包含「${c.searchQuery}」的便签',
              style: TextStyle(color: p.pullRefreshText, fontSize: 14),
            ),
          ),
        ],
      );
    }

    return ListView.builder(
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      cacheExtent: 600,
      padding: const EdgeInsets.fromLTRB(0, 0, 0, 36),
      itemCount: c.searchHits.length + 1,
      itemBuilder: (ctx, i) {
        if (i == 0) return searchHeader;
        final hit = c.searchHits[i - 1];
        final collapsing = _collapsingIds.contains(hit.note.id);
        return AnimatedSize(
          key: ValueKey('search_row_${hit.note.id}'),
          duration: SmartisanMotion.listAdjust,
          curve: SmartisanMotion.decelerateQuint,
          child: collapsing
              ? const SizedBox(width: double.infinity, height: 0)
              : RepaintBoundary(
                  child: SmartisanSwipeNoteCard(
                    key: ValueKey('search_${hit.note.id}'),
                    note: hit.note,
                    palette: p,
                    isTrash: false,
                    slidOpen: _slidOpenNoteId == hit.note.id,
                    highlightSnippet: hit.snippet,
                    onSlideChanged: (open) =>
                        setState(() => _slidOpenNoteId = open ? hit.note.id : null),
                    onTap: (double tapY) {
                      FocusScope.of(context).unfocus();
                      if (_slidOpenNoteId != null) {
                        setState(() => _slidOpenNoteId = null);
                      } else {
                        widget.onOpenNote(hit.note, cardCenterY: tapY);
                      }
                    },
                    onToggleStar: () => c.toggleStar(hit.note),
                    onTogglePin: () => c.togglePin(hit.note),
                    onDelete: () => _handleDelete(hit.note),
                  ),
                ),
        );
      },
    );
  }

  Widget _buildNotesList(AppController c, SmartisanPalette p, Widget searchHeader) {
    if (c.notes.isEmpty) {
      final isTrash = c.scopeKind == ActiveScopeKind.trash;
      final emptyColor = p.isDark ? const Color(0x52FFFFFF) : const Color(0x2E5C3C2A);
      final subColor = p.isDark ? const Color(0x40FFFFFF) : const Color(0x265C3C2A);
      return LayoutBuilder(
        builder: (ctx, box) {
          return SingleChildScrollView(
            physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 42),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Image(
                        image: SmartisanAssets.imageProvider(
                          'note_empty',
                          isDark: p.isDark,
                          scale: 3.0,
                        ),
                        width: 120,
                        height: 120,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        isTrash ? '回收站没有任何便签' : '没有任何便签',
                        style: TextStyle(
                          color: emptyColor,
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.4,
                        ),
                      ),
                      if (!isTrash) ...[
                        const SizedBox(height: 10),
                        Text(
                          '点击右上角按钮新建便签',
                          style: TextStyle(
                            color: subColor,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      );
    }

    final isTrash = c.scopeKind == ActiveScopeKind.trash;
    if (isTrash) {
      return ListView.builder(
        physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
        cacheExtent: 600,
        padding: const EdgeInsets.fromLTRB(0, 0, 0, 36),
        itemCount: c.notes.length + 1,
        itemBuilder: (ctx, idx) {
          if (idx == 0) return searchHeader;
          final note = c.notes[idx - 1];
          final collapsing = _collapsingIds.contains(note.id);
          return AnimatedSize(
            key: ValueKey('trash_row_${note.id}'),
            duration: SmartisanMotion.listAdjust,
            curve: SmartisanMotion.decelerateQuint,
            child: collapsing
                ? const SizedBox(width: double.infinity, height: 0)
                : RepaintBoundary(
                    child: SmartisanSwipeNoteCard(
                      key: ValueKey('trash_${note.id}'),
                      note: note,
                      palette: p,
                      isTrash: true,
                      slidOpen: _slidOpenNoteId == note.id,
                      onSlideChanged: (open) =>
                          setState(() => _slidOpenNoteId = open ? note.id : null),
                      onTap: (_) => setState(
                        () => _slidOpenNoteId = _slidOpenNoteId == note.id ? null : note.id,
                      ),
                      onToggleStar: () {},
                      onTogglePin: () {},
                      onDelete: () => _handlePurge(note),
                      onRestore: () async {
                        setState(() => _slidOpenNoteId = null);
                        await c.restoreNote(note.id);
                      },
                    ),
                  ),
          );
        },
      );
    }

    return SmartisanDragSwipeList(
      header: searchHeader,
      notes: c.notes,
      palette: p,
      slidOpenNoteId: _slidOpenNoteId,
      collapsingIds: _collapsingIds,
      onSlideChanged: (id) {
        if (_slidOpenNoteId != id) {
          setState(() => _slidOpenNoteId = id);
        }
      },
      onTapNote: (note, tapY) {
        FocusScope.of(context).unfocus();
        if (_slidOpenNoteId != null) {
          setState(() => _slidOpenNoteId = null);
        } else {
          widget.onOpenNote(note, cardCenterY: tapY);
        }
      },
      onToggleStar: c.toggleStar,
      onTogglePin: c.togglePin,
      onDeleteNote: _handleDelete,
      onReorderNotes: (oldIndex, newIndex) => c.reorderNotes(oldIndex, newIndex),
    );
  }
}

class _SmartisanPullSyncHeader extends StatelessWidget {
  const _SmartisanPullSyncHeader({
    required this.isDark,
    required this.palette,
    required this.progress,
    required this.refreshing,
    required this.syncAnim,
  });

  final bool isDark;
  final SmartisanPalette palette;
  final double progress;
  final bool refreshing;
  final Animation<double> syncAnim;

  @override
  Widget build(BuildContext context) {
    final frames = SmartisanAssets.pullSyncKeys;
    final label = refreshing ? '正在同步…' : (progress >= 0.85 ? '松开立即同步' : '下拉同步');

    return SizedBox(
      height: SmartisanMetrics.pullSyncHeaderHeight,
      child: AnimatedBuilder(
        animation: syncAnim,
        builder: (ctx, _) {
          final idx = refreshing
              ? (syncAnim.value * (frames.length - 1)).round().clamp(0, frames.length - 1)
              : (progress * (frames.length - 1)).round().clamp(0, frames.length - 1);
          return Opacity(
            opacity: refreshing ? 1.0 : progress.clamp(0.0, 1.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Image(
                  image: SmartisanAssets.imageProvider(frames[idx], isDark: isDark, scale: 3.0),
                  width: 26,
                  height: SmartisanMetrics.pullSyncHeaderHeight,
                  gaplessPlayback: true,
                  fit: BoxFit.contain,
                ),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: TextStyle(fontSize: 14, color: palette.pullRefreshText),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SmartisanSearchField extends StatelessWidget {
  const _SmartisanSearchField({
    required this.isDark,
    required this.palette,
    required this.controller,
    required this.focusNode,
    required this.showCancel,
    required this.onChanged,
    required this.onClear,
    required this.onCancel,
  });

  final bool isDark;
  final SmartisanPalette palette;
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool showCancel;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 5),
        child: Row(
          children: [
            Expanded(
              child: Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  image: SmartisanAssets.ninePatchDecoration(
                    'search_field',
                    isDark: isDark,
                    scale: 3.0,
                  ),
                ),
                child: Row(
                  children: [
                    Image(
                      image: SmartisanAssets.imageProvider('search_icon', isDark: isDark, scale: 3.0),
                      width: 24,
                      height: 30,
                    ),
                    const SizedBox(width: 2),
                    Expanded(
                      child: TextField(
                        controller: controller,
                        focusNode: focusNode,
                        onChanged: onChanged,
                        style: TextStyle(color: palette.listTitle, fontSize: 14),
                        decoration: InputDecoration(
                          isDense: true,
                          contentPadding: EdgeInsets.zero,
                          border: InputBorder.none,
                          hintText: '搜索便签',
                          hintStyle: TextStyle(
                            color: isDark ? const Color(0xFF555255) : const Color(0x4D7A2F01),
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                    ),
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: controller,
                      builder: (ctx, val, _) {
                        if (val.text.isEmpty) return const SizedBox.shrink();
                        return GestureDetector(
                          onTap: onClear,
                          child: Image(
                            image: SmartisanAssets.imageProvider(
                              'search_clear',
                              isDark: isDark,
                              scale: 3.0,
                            ),
                            width: 30,
                            height: 30,
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
            AnimatedSize(
              duration: SmartisanMotion.navTransit,
              curve: SmartisanMotion.decelerateQuint,
              alignment: Alignment.centerRight,
              child: showCancel
                  ? Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: _SearchCancelBtn(
                        isDark: isDark,
                        onTap: onCancel,
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchCancelBtn extends StatefulWidget {
  const _SearchCancelBtn({required this.isDark, required this.onTap});

  final bool isDark;
  final VoidCallback onTap;

  @override
  State<_SearchCancelBtn> createState() => _SearchCancelBtnState();
}

class _SearchCancelBtnState extends State<_SearchCancelBtn> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final grad = widget.isDark
        ? (_down
            ? const [Color(0xFF282628), Color(0xFF211F21)]
            : const [Color(0xFF333133), Color(0xFF2A282A)])
        : (_down
            ? const [Color(0xFFE5D4B7), Color(0xFFDDC8A6)]
            : const [Color(0xFFFAF3E3), Color(0xFFEEE0C7)]);
    final border = widget.isDark ? const Color(0xFF454245) : const Color(0xFFCBB696);
    final fg = widget.isDark ? const Color(0xFFCFCFCF) : const Color(0xFF6B4C35);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) {
        setState(() => _down = false);
        HapticFeedback.lightImpact();
        widget.onTap();
      },
      child: Container(
        width: 52,
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: grad,
          ),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: border, width: 0.7),
        ),
        child: Text(
          '取消',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: fg),
        ),
      ),
    );
  }
}
