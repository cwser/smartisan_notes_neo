import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../bridge/rust_bridge.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_assets.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_app_bar.dart';
import '../../widgets/smartisan_dialogs.dart';
import '../../widgets/smartisan_icons.dart';
import '../folders/folder_popover.dart';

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
  int? _draggingIndex;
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
    HapticFeedback.mediumImpact();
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
                          const SizedBox(width: 4),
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
        return RepaintBoundary(
          child: _SmartisanNoteCard(
            key: ValueKey('search_${hit.note.id}'),
            note: hit.note,
            palette: p,
            isTrash: false,
            slidOpen: _slidOpenNoteId == hit.note.id,
            highlightSnippet: hit.snippet,
            onSlideChanged: (open) => setState(() => _slidOpenNoteId = open ? hit.note.id : null),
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
        );
      },
    );
  }

  Widget _buildNotesList(AppController c, SmartisanPalette p, Widget searchHeader) {
    if (c.notes.isEmpty) {
      final isTrash = c.scopeKind == ActiveScopeKind.trash;
      final emptyColor = p.isDark ? const Color(0x52FFFFFF) : const Color(0x36000000);
      final subColor = p.isDark ? const Color(0x40FFFFFF) : const Color(0x2E000000);
      return LayoutBuilder(
        builder: (ctx, box) {
          return SingleChildScrollView(
            physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 48),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Image(
                        image: SmartisanAssets.imageProvider(
                          'note_empty',
                          isDark: p.isDark,
                          scale: 3.0,
                        ),
                        width: 118,
                        height: 122,
                        color: p.isDark ? const Color(0x40FFFFFF) : const Color(0x385C3C2A),
                        colorBlendMode: BlendMode.srcIn,
                      ),
                      const SizedBox(height: 12),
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
          return RepaintBoundary(
            child: _SmartisanNoteCard(
              key: ValueKey('trash_${note.id}'),
              note: note,
              palette: p,
              isTrash: true,
              slidOpen: _slidOpenNoteId == note.id,
              onSlideChanged: (open) => setState(() => _slidOpenNoteId = open ? note.id : null),
              onTap: (_) =>
                  setState(() => _slidOpenNoteId = _slidOpenNoteId == note.id ? null : note.id),
              onToggleStar: () {},
              onTogglePin: () {},
              onDelete: () async {
                setState(() => _slidOpenNoteId = null);
                await c.purgeNote(note.id);
              },
              onRestore: () async {
                setState(() => _slidOpenNoteId = null);
                await c.restoreNote(note.id);
              },
            ),
          );
        },
      );
    }

    return ReorderableListView.builder(
      header: searchHeader,
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      cacheExtent: 600,
      padding: const EdgeInsets.fromLTRB(0, 0, 0, 44),
      buildDefaultDragHandles: false,
      onReorderStart: (index) {
        HapticFeedback.mediumImpact();
        setState(() {
          _draggingIndex = index;
          _slidOpenNoteId = null;
        });
      },
      onReorderEnd: (_) {
        if (_draggingIndex != null) {
          setState(() => _draggingIndex = null);
        }
      },
      onReorderItem: (oldIndex, newIndex) => c.reorderNotes(oldIndex, newIndex),
      proxyDecorator: (child, index, animation) {
        final note = index < c.notes.length ? c.notes[index] : null;
        return AnimatedBuilder(
          animation: animation,
          builder: (ctx, _) {
            final t = SmartisanMotion.decelerateQuint.transform(animation.value);
            return Transform.scale(
              scale: 1.0 + 0.02 * t,
              child: Material(
                color: Colors.transparent,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    if (t > 0.01)
                      Positioned(
                        left: -6,
                        right: -6,
                        top: -5,
                        bottom: -10,
                        child: IgnorePointer(
                          child: Opacity(
                            opacity: t,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                image: SmartisanAssets.ninePatchDecoration(
                                  'dslv_item_shadow',
                                  isDark: p.isDark,
                                  scale: 3.0,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    note == null
                        ? child
                        : _SmartisanNoteCard(
                            note: note,
                            palette: p,
                            isTrash: false,
                            slidOpen: false,
                            lifted: true,
                            onSlideChanged: (_) {},
                            onTap: (_) {},
                            onToggleStar: () {},
                            onTogglePin: () {},
                            onDelete: () {},
                          ),
                  ],
                ),
              ),
            );
          },
        );
      },
      itemCount: c.notes.length,
      itemBuilder: (ctx, index) {
        final note = c.notes[index];
        final collapsing = _collapsingIds.contains(note.id);
        return ReorderableDelayedDragStartListener(
          key: ValueKey(note.id),
          index: index,
          child: AnimatedSize(
            duration: SmartisanMotion.listAdjust,
            curve: SmartisanMotion.decelerateQuint,
            child: collapsing
                ? const SizedBox(width: double.infinity, height: 0)
                : RepaintBoundary(
                    child: _SmartisanNoteCard(
                      note: note,
                      palette: p,
                      isTrash: false,
                      slidOpen: _slidOpenNoteId == note.id,
                      lifted: _draggingIndex == index,
                      onSlideChanged: (open) =>
                          setState(() => _slidOpenNoteId = open ? note.id : null),
                      onTap: (double tapY) {
                        FocusScope.of(context).unfocus();
                        if (_slidOpenNoteId != null) {
                          setState(() => _slidOpenNoteId = null);
                        } else {
                          widget.onOpenNote(note, cardCenterY: tapY);
                        }
                      },
                      onToggleStar: () => c.toggleStar(note),
                      onTogglePin: () => c.togglePin(note),
                      onDelete: () => _handleDelete(note),
                    ),
                  ),
          ),
        );
      },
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

class _SmartisanNoteCard extends StatefulWidget {
  const _SmartisanNoteCard({
    super.key,
    required this.note,
    required this.palette,
    required this.isTrash,
    required this.slidOpen,
    required this.onSlideChanged,
    required this.onTap,
    required this.onToggleStar,
    required this.onTogglePin,
    required this.onDelete,
    this.lifted = false,
    this.onRestore,
    this.highlightSnippet,
  });

  final NoteSummaryModel note;
  final SmartisanPalette palette;
  final bool isTrash;
  final bool slidOpen;
  final bool lifted;
  final ValueChanged<bool> onSlideChanged;
  final ValueChanged<double> onTap;
  final VoidCallback onToggleStar;
  final VoidCallback onTogglePin;
  final VoidCallback onDelete;
  final VoidCallback? onRestore;
  final String? highlightSnippet;

  @override
  State<_SmartisanNoteCard> createState() => _SmartisanNoteCardState();
}

class _SmartisanNoteCardState extends State<_SmartisanNoteCard> {
  double _dragDx = 0;
  bool _pressed = false;
  bool _deletePressed = false;
  bool _dragging = false;

  double get _revealWidth => widget.isTrash ? 142.0 : 104.0;

  @override
  void didUpdateWidget(covariant _SmartisanNoteCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.slidOpen != widget.slidOpen && !_dragging) {
      _dragDx = widget.slidOpen ? _revealWidth : 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final isDark = p.isDark;
    final note = widget.note;
    final targetDx = _dragging ? _dragDx : (widget.slidOpen ? _revealWidth : 0.0);
    final revealFrac = (targetDx / _revealWidth).clamp(0.0, 1.0);
    final cachedThumbPath = note.firstImageHash != null
        ? RustCore.instance.cachedAttachmentPath(note.firstImageHash!)
        : null;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 0.5),
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          if (targetDx > 0.5)
            Positioned(
              left: 22,
              child: Opacity(
                opacity: revealFrac,
                child: Transform.scale(
                  scale: 0.82 + 0.18 * revealFrac,
                  child: widget.isTrash
                      ? Container(
                          width: 116,
                          height: 36,
                          decoration: BoxDecoration(
                            image: DecorationImage(
                              image: SmartisanAssets.imageProvider(
                                'bg_slide_recycle',
                                isDark: isDark,
                                scale: 3.0,
                              ),
                              fit: BoxFit.fill,
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              GestureDetector(
                                onTap: widget.onRestore,
                                child: Image(
                                  image: SmartisanAssets.imageProvider(
                                    'btn_slide_restore',
                                    isDark: isDark,
                                    scale: 3.0,
                                  ),
                                  width: 30,
                                  height: 30,
                                ),
                              ),
                              Image(
                                image: SmartisanAssets.imageProvider(
                                  'slide_sep',
                                  isDark: false,
                                  scale: 3.0,
                                ),
                                width: 1,
                                height: 16,
                              ),
                              GestureDetector(
                                onTap: widget.onDelete,
                                child: Image(
                                  image: SmartisanAssets.imageProvider(
                                    'btn_slide_delete_complete',
                                    isDark: isDark,
                                    scale: 3.0,
                                  ),
                                  width: 30,
                                  height: 30,
                                ),
                              ),
                            ],
                          ),
                        )
                      : GestureDetector(
                          onTapDown: (_) => setState(() => _deletePressed = true),
                          onTapCancel: () => setState(() => _deletePressed = false),
                          onTapUp: (_) {
                            setState(() => _deletePressed = false);
                            widget.onDelete();
                          },
                          child: Image(
                            image: SmartisanAssets.imageProvider(
                              _deletePressed ? 'btn_slide_delete_press' : 'btn_slide_delete',
                              isDark: isDark,
                              scale: 3.0,
                            ),
                            width: 74,
                            height: 36,
                          ),
                        ),
                ),
              ),
            ),
          GestureDetector(
            onHorizontalDragStart: (_) {
              _dragging = true;
              _dragDx = widget.slidOpen ? _revealWidth : 0;
            },
            onHorizontalDragUpdate: (details) {
              setState(() {
                _dragDx = (_dragDx + details.delta.dx).clamp(0.0, _revealWidth + 16);
              });
            },
            onHorizontalDragEnd: (details) {
              _dragging = false;
              final open = _dragDx > _revealWidth * 0.45 ||
                  (details.primaryVelocity ?? 0) > 260;
              setState(() => _dragDx = open ? _revealWidth : 0);
              widget.onSlideChanged(open);
            },
            onTapDown: (_) => setState(() => _pressed = true),
            onTapCancel: () => setState(() => _pressed = false),
            onTapUp: (details) {
              setState(() => _pressed = false);
              widget.onTap(details.globalPosition.dy);
            },
            child: AnimatedContainer(
              duration: _dragging ? Duration.zero : SmartisanMotion.slideReveal,
              curve: SmartisanMotion.decelerateQuint,
              transform: Matrix4.translationValues(targetDx, 0, 0),
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.centerLeft,
                children: [
                  Container(
                    constraints: const BoxConstraints(minHeight: 78),
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(
                      image: SmartisanAssets.ninePatchDecoration(
                        _pressed ? 'list_item_bg_down' : 'list_item_bg',
                        isDark: isDark,
                        scale: 3.0,
                      ),
                    ),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        52,
                        5,
                        (cachedThumbPath != null || note.hasImages) ? 54 : 16,
                        13,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            height: 24,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Padding(
                                padding: const EdgeInsets.only(right: 68),
                                child: Text(
                                  _formatSmartisanTime(note.updatedAt.toLocal()),
                                  style: TextStyle(
                                    color: p.timeText,
                                    fontSize: 12.0,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 9.5),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              if (note.isLocked) ...[
                                Icon(Icons.lock_outline_rounded, size: 15, color: p.quoteText),
                                const SizedBox(width: 5),
                              ],
                              Expanded(
                                child: widget.highlightSnippet != null &&
                                        widget.highlightSnippet!.isNotEmpty
                                    ? _SearchHighlightText(
                                        title: note.title,
                                        snippet: widget.highlightSnippet!,
                                        palette: p,
                                      )
                                    : Text(
                                        note.isLocked ? '${note.title}（已加密）' : note.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: p.listTitle,
                                          fontSize: SmartisanMetrics.listTitleSize,
                                          fontWeight: FontWeight.w500,
                                          height: 1.35,
                                        ),
                                      ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (cachedThumbPath != null)
                    Positioned(
                      right: 14,
                      bottom: 9,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: Image.file(
                          File(cachedThumbPath),
                          width: 34,
                          height: 34,
                          cacheWidth: 102,
                          fit: BoxFit.cover,
                        ),
                      ),
                    )
                  else if (note.hasImages)
                    Positioned(
                      right: 14,
                      bottom: 8,
                      child: Image(
                        image: SmartisanAssets.imageProvider(
                          'list_img_icon',
                          isDark: isDark,
                          scale: 3.0,
                        ),
                        width: 28,
                        height: 32,
                      ),
                    ),
                  if (!widget.isTrash) ...[
                    Positioned(
                      top: 0,
                      right: 41,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticFeedback.lightImpact();
                          widget.onTogglePin();
                        },
                        child: Image(
                          image: SmartisanAssets.imageProvider(
                            note.isPinned ? 'icon_top_checked' : 'icon_top_normal',
                            isDark: isDark,
                            scale: 3.0,
                          ),
                          width: 39,
                          height: 47,
                        ),
                      ),
                    ),
                    Positioned(
                      top: 0,
                      right: 2,
                      child: StarBounceButton(
                        starred: note.isStarred,
                        isDark: isDark,
                        onTap: widget.onToggleStar,
                      ),
                    ),
                  ],
                  Positioned(
                    left: 0,
                    child: IgnorePointer(
                      child: Image(
                        image: SmartisanAssets.imageProvider(
                          widget.lifted ? 'clip_up' : 'clip_normal',
                          isDark: isDark,
                          scale: 3.0,
                        ),
                        width: 28.7,
                        height: 75.3,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatSmartisanTime(DateTime dt) {
    final now = DateTime.now();
    if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
      return '今天 ${DateFormat('HH:mm').format(dt)}';
    }
    final yesterday = now.subtract(const Duration(days: 1));
    if (dt.year == yesterday.year &&
        dt.month == yesterday.month &&
        dt.day == yesterday.day) {
      return '昨天 ${DateFormat('HH:mm').format(dt)}';
    }
    if (dt.year == now.year) {
      return DateFormat('M月d日 HH:mm').format(dt);
    }
    return DateFormat('yyyy年M月d日').format(dt);
  }
}

class _SearchHighlightText extends StatelessWidget {
  const _SearchHighlightText({
    required this.title,
    required this.snippet,
    required this.palette,
  });

  final String title;
  final String snippet;
  final SmartisanPalette palette;

  @override
  Widget build(BuildContext context) {
    final spans = <TextSpan>[];
    var rest = snippet;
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
          style: TextStyle(color: palette.searchMatch, fontWeight: FontWeight.w600),
        ),
      );
      rest = rest.substring(end + 1);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: palette.listTitle,
            fontSize: 16,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 2),
        Text.rich(
          TextSpan(
            style: TextStyle(color: palette.quoteText, fontSize: 12.5, height: 1.3),
            children: spans,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}
