import '../../l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_assets.dart';
import '../../theme/smartisan_theme.dart';

class FolderPopoverPanel extends StatefulWidget {
  const FolderPopoverPanel({
    super.key,
    required this.controller,
    required this.palette,
    required this.animation,
    required this.onClose,
    required this.onCreateFolder,
    required this.onRenameFolder,
    required this.onDeleteFolders,
    this.onOpenTodos,
    this.onOpenCalendar,
    this.onOpenTags,
  });

  final AppController controller;
  final SmartisanPalette palette;
  final Animation<double> animation;
  final VoidCallback onClose;
  final VoidCallback onCreateFolder;
  final ValueChanged<FolderModel> onRenameFolder;
  final ValueChanged<List<FolderModel>> onDeleteFolders;
  final VoidCallback? onOpenTodos;
  final VoidCallback? onOpenCalendar;
  final VoidCallback? onOpenTags;

  @override
  State<FolderPopoverPanel> createState() => _FolderPopoverPanelState();
}

class _FolderPopoverPanelState extends State<FolderPopoverPanel> {
  bool _editMode = false;
  final Set<String> _checkedIds = {};

  void _toggleEditMode() {
    setState(() {
      _editMode = !_editMode;
      if (!_editMode) _checkedIds.clear();
    });
  }

  void _toggleFolderCheck(String id) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_checkedIds.contains(id)) {
        _checkedIds.remove(id);
      } else {
        _checkedIds.add(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final isDark = widget.palette.isDark;
    final top = MediaQuery.paddingOf(context).top + SmartisanMetrics.titleBarHeight - 6;
    final progress = widget.animation.drive(CurveTween(curve: Curves.easeOut));
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = (constraints.maxHeight - top - 10).clamp(0.0, 368.0);
        return Stack(
          children: [
            FadeTransition(
              opacity: progress,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onClose,
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: isDark ? .38 : .2),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
            Positioned(
              top: top,
              left: 31,
              right: 31,
              child: Center(
                child: FadeTransition(
                  opacity: progress,
                  child: ScaleTransition(
                    scale: Tween<double>(begin: .95, end: 1).animate(progress),
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: 420, maxHeight: available),
                      child: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Stack(
                          clipBehavior: Clip.none,
                          alignment: Alignment.topCenter,
                          children: [
                            Positioned.fill(
                              left: -31,
                              right: -31,
                              top: -46,
                              bottom: -46,
                              child: Image(
                                image: ExactAssetImage(
                                  'assets/ios/${isDark ? "dark_" : ""}bg_pop_layer.png',
                                  scale: 3,
                                ),
                                centerSlice: const Rect.fromLTRB(146 / 3, 181 / 3, 49, 182 / 3),
                                fit: BoxFit.fill,
                              ),
                            ),
                            Material(
                              color: Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                              clipBehavior: Clip.antiAlias,
                              child: ListenableBuilder(
                                listenable: Listenable.merge([c.listRevision, c.syncingNotifier]),
                                builder: (_, _) => _buildPopoverInnerColumn(c, isDark),
                              ),
                            ),
                            Positioned(
                              top: -5.5,
                              child: Image(
                                image: SmartisanAssets.imageProvider(
                                  'bg_pop_layer_arrow',
                                  isDark: isDark,
                                ),
                                width: 15,
                                height: 6,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  String _syncLabel(AppController c) {
    if (!c.syncConfig.enabled) return '仅保存在本机';
    if (c.syncingNotifier.value) return '正在同步便签…';
    final date = c.syncStatus.lastSyncedAt?.toLocal();
    return date == null
        ? '尚未同步'
        : context.english
        ? 'Last sync ${DateFormat("M/d HH:mm").format(date)}'
        : '上次同步：${DateFormat("M/d HH:mm").format(date)}';
  }

  Widget _buildPopoverInnerColumn(AppController c, bool isDark) {
    final folders = [...c.folders];
    if (c.foldersByName) {
      folders.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }
    final validChecked = c.folders.where((f) => _checkedIds.contains(f.id)).toList();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            children: [
              _FolderItemRow(
                isDark: isDark,
                iconKey: 'folder_all',
                name: '全部便签',
                count: c.stats.all,
                selected: c.scopeKind == ActiveScopeKind.all,
                editMode: _editMode,
                onTap: () {
                  if (_editMode) return;
                  c.selectScope(ActiveScopeKind.all);
                  widget.onClose();
                },
              ),
              _FolderItemRow(
                isDark: isDark,
                iconKey: 'folder_fav',
                name: '星标便签',
                count: c.stats.starred,
                selected: c.scopeKind == ActiveScopeKind.starred,
                editMode: _editMode,
                onTap: () {
                  if (_editMode) return;
                  c.selectScope(ActiveScopeKind.starred);
                  widget.onClose();
                },
              ),
              for (final f in folders)
                _FolderItemRow(
                  isDark: isDark,
                  iconKey: 'folder_doc',
                  name: f.name,
                  count: f.noteCount,
                  selected: c.scopeKind == ActiveScopeKind.folder && c.activeFolderId == f.id,
                  editMode: _editMode,
                  checked: _checkedIds.contains(f.id),
                  onTap: () {
                    if (_editMode) {
                      _toggleFolderCheck(f.id);
                    } else {
                      c.selectScope(ActiveScopeKind.folder, folderId: f.id);
                      widget.onClose();
                    }
                  },
                  onRename: () {
                    widget.onClose();
                    widget.onRenameFolder(f);
                  },
                ),
              _FolderItemRow(
                isDark: isDark,
                iconKey: 'folder_doc',
                name: '私密便签',
                count: c.stats.locked,
                selected: c.scopeKind == ActiveScopeKind.locked,
                editMode: _editMode,
                leadingOverride: Icon(
                  Icons.lock_outline_rounded,
                  size: 18,
                  color: isDark ? const Color(0xFF9A9A9A) : const Color(0xFF7A7A7A),
                ),
                onTap: () {
                  if (_editMode) return;
                  c.selectScope(ActiveScopeKind.locked);
                  widget.onClose();
                },
              ),
              _FolderItemRow(
                isDark: isDark,
                iconKey: 'folder_trash',
                name: '回收站',
                count: c.stats.trash,
                selected: c.scopeKind == ActiveScopeKind.trash,
                editMode: _editMode,
                showDivider: false,
                onTap: () {
                  if (_editMode) return;
                  c.selectScope(ActiveScopeKind.trash);
                  widget.onClose();
                },
              ),
            ],
          ),
        ),
        if (!_editMode)
          Container(
            padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(
                  color: isDark ? const Color(0xFF333133) : const Color(0xFFE7E2D8),
                  width: .6,
                ),
                bottom: BorderSide(
                  color: isDark ? const Color(0xFF333133) : const Color(0xFFE7E2D8),
                  width: .6,
                ),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _SmartViewChip(
                  isDark: isDark,
                  icon: Icons.task_alt_rounded,
                  label: '待办',
                  active: c.scopeKind == ActiveScopeKind.todos,
                  onTap: () {
                    widget.onClose();
                    if (widget.onOpenTodos != null) {
                      widget.onOpenTodos!();
                    } else {
                      c.selectScope(ActiveScopeKind.todos);
                    }
                  },
                ),
                _SmartViewChip(
                  isDark: isDark,
                  icon: Icons.tag_rounded,
                  label: '标签',
                  active: c.scopeKind == ActiveScopeKind.tag,
                  onTap: () {
                    widget.onClose();
                    widget.onOpenTags?.call();
                  },
                ),
                _SmartViewChip(
                  isDark: isDark,
                  icon: Icons.image_outlined,
                  label: '带图',
                  active: c.scopeKind == ActiveScopeKind.images,
                  onTap: () {
                    widget.onClose();
                    c.selectScope(ActiveScopeKind.images);
                  },
                ),
                _SmartViewChip(
                  isDark: isDark,
                  icon: Icons.wb_sunny_outlined,
                  label: '今日',
                  active: c.scopeKind == ActiveScopeKind.today,
                  onTap: () {
                    widget.onClose();
                    c.selectScope(ActiveScopeKind.today);
                  },
                ),
                if (widget.onOpenCalendar != null)
                  _SmartViewChip(
                    isDark: isDark,
                    icon: Icons.calendar_month_outlined,
                    label: '日历',
                    active: false,
                    onTap: () {
                      widget.onClose();
                      widget.onOpenCalendar!();
                    },
                  ),
              ],
            ),
          ),
        Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Row(
            children: [
              _PopupBottomBtn(
                isDark: isDark,
                label: _editMode ? '完成' : '编辑',
                icon: _editMode ? 'folder_edit_cancel' : 'folder_edit_mutiple',
                onTap: _toggleEditMode,
              ),
              Expanded(
                child: Text(
                  _editMode
                      ? (context.english
                            ? '${validChecked.length} selected'
                            : '已选 ${validChecked.length} 个文件夹')
                      : context.tr(_syncLabel(c)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 10,
                    color: isDark ? const Color(0xFF8E8E8E) : const Color(0x66000000),
                  ),
                ),
              ),
              if (folders.length > 1 && !_editMode)
                _PopupBottomBtn(
                  isDark: isDark,
                  label: c.foldersByName ? '按时间排列文件夹' : '按名称排列文件夹',
                  icon: c.foldersByName ? 'sort_by_alphabet' : 'sort_by_time',
                  onTap: c.toggleFolderSort,
                ),
              if (_editMode)
                _PopupBottomBtn(
                  isDark: isDark,
                  label: '${context.tr("删除")} (${validChecked.length})',
                  icon: 'folder_delete',
                  onTap: validChecked.isEmpty
                      ? null
                      : () {
                          widget.onClose();
                          widget.onDeleteFolders(validChecked);
                        },
                )
              else
                _PopupBottomBtn(
                  isDark: isDark,
                  label: '新建文件夹',
                  icon: 'folder_new',
                  onTap: () {
                    widget.onClose();
                    widget.onCreateFolder();
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SmartViewChip extends StatelessWidget {
  const _SmartViewChip({
    required this.isDark,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final bool isDark;
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = isDark ? const Color(0xFFD1AF85) : const Color(0xFF6B4C35);
    final fg = active ? accent : (isDark ? const Color(0xFFB5B5B5) : const Color(0xFF6A5B4E));
    return InkWell(
      borderRadius: BorderRadius.circular(7),
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: active
            ? BoxDecoration(
                color: accent.withValues(alpha: isDark ? .18 : .12),
                borderRadius: BorderRadius.circular(7),
              )
            : null,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: fg),
            const SizedBox(height: 1.5),
            Text(
              context.tr(label),
              style: TextStyle(
                fontSize: 10,
                color: fg,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class MoveFolderPopover extends StatelessWidget {
  const MoveFolderPopover({
    super.key,
    required this.isDark,
    required this.folders,
    required this.currentFolderId,
    required this.onSelect,
  });

  final bool isDark;
  final List<FolderModel> folders;
  final String? currentFolderId;
  final ValueChanged<String?> onSelect;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: 220,
          minHeight: 150,
          maxWidth: 332,
          maxHeight: 420,
        ),
        child: Material(
          color: Colors.transparent,
          child: Container(
            padding: isDark ? EdgeInsets.zero : const EdgeInsets.fromLTRB(24, 17, 24, 27),
            decoration: BoxDecoration(
              image: isDark
                  ? null
                  : SmartisanAssets.ninePatchDecoration(
                      'popup_window_bg',
                      isDark: false,
                      scale: 3.0,
                    ),
              color: isDark ? const Color(0xFF262426) : null,
              borderRadius: isDark ? BorderRadius.circular(10) : null,
              border: isDark ? Border.all(color: const Color(0xFF3A373A)) : null,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(isDark ? 10 : 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                    child: Text(
                      context.tr('移动到其他文件夹'),
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? const Color(0xFF888888) : const Color(0x4C000000),
                      ),
                    ),
                  ),
                  Container(
                    height: 0.7,
                    color: isDark ? const Color(0xFF3A373A) : const Color(0xFFE9E9E9),
                  ),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      padding: EdgeInsets.zero,
                      children: [
                        _FolderItemRow(
                          isDark: isDark,
                          iconKey: 'folder_all',
                          name: '全部便签（未分类）',
                          count: -1,
                          selected: currentFolderId == null,
                          showDivider: folders.isNotEmpty,
                          onTap: () => onSelect(null),
                        ),
                        for (var i = 0; i < folders.length; i++)
                          _FolderItemRow(
                            isDark: isDark,
                            iconKey: 'folder_doc',
                            name: folders[i].name,
                            count: folders[i].noteCount,
                            selected: currentFolderId == folders[i].id,
                            showDivider: i < folders.length - 1,
                            onTap: () => onSelect(folders[i].id),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FolderItemRow extends StatelessWidget {
  const _FolderItemRow({
    required this.isDark,
    required this.iconKey,
    required this.name,
    required this.count,
    required this.selected,
    required this.onTap,
    this.editMode = false,
    this.checked = false,
    this.onRename,
    this.leadingOverride,
    this.showDivider = true,
  });

  final bool isDark;
  final String iconKey;
  final String name;
  final int count;
  final bool selected;
  final VoidCallback onTap;
  final bool editMode;
  final bool checked;
  final VoidCallback? onRename;
  final Widget? leadingOverride;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final textColor = isDark ? const Color(0xFFBCBCBC) : const Color(0x99000000);
    final countColor = isDark ? const Color(0xFF727272) : const Color(0x66000000);
    final isEditableUserFolder = editMode && onRename != null;

    return Stack(
      children: [
        InkWell(
          highlightColor: isDark ? const Color(0x14FFFFFF) : const Color(0xFFF5F5F5),
          onLongPress: !editMode ? onRename : null,
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: SizedBox(
            height: 44,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  SizedBox(
                    width: 30,
                    child: Center(
                      child: isEditableUserFolder
                          ? Image(
                              image: SmartisanAssets.imageProvider(
                                checked ? 'folder_checked' : 'folder_unchecked',
                                isDark: isDark,
                                scale: 3.0,
                              ),
                              width: 26,
                              height: 26,
                              fit: BoxFit.contain,
                            )
                          : (leadingOverride ??
                                Image(
                                  image: SmartisanAssets.imageProvider(
                                    iconKey,
                                    isDark: isDark,
                                    scale: 3.0,
                                  ),
                                  width: 20,
                                  height: 20,
                                  fit: BoxFit.contain,
                                )),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: iconKey == 'folder_doc' && leadingOverride == null
                                ? name
                                : context.tr(name),
                            style: TextStyle(
                              fontSize: 15,
                              color: textColor,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                          if (count >= 0)
                            TextSpan(
                              text: '  $count',
                              style: TextStyle(fontSize: 15, color: countColor),
                            ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (isEditableUserFolder)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        HapticFeedback.lightImpact();
                        onRename!();
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                        child: Image(
                          image: SmartisanAssets.imageProvider(
                            'folder_rename',
                            isDark: isDark,
                            scale: 3.0,
                          ),
                          width: 28,
                          height: 28,
                        ),
                      ),
                    )
                  else if (selected && !editMode)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Image(
                        image: SmartisanAssets.imageProvider(
                          'folder_selected',
                          isDark: false,
                          scale: 3.0,
                        ),
                        width: 26,
                        height: 26,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (showDivider)
          Positioned(
            bottom: 0,
            left: 10,
            right: 10,
            height: 0.7,
            child: ColoredBox(color: isDark ? const Color(0xFF333133) : const Color(0xFFE9E9E9)),
          ),
      ],
    );
  }
}

class _PopupBottomBtn extends StatefulWidget {
  const _PopupBottomBtn({
    required this.isDark,
    required this.label,
    required this.onTap,
    required this.icon,
  });

  final bool isDark;
  final String label;
  final VoidCallback? onTap;
  final String icon;

  @override
  State<_PopupBottomBtn> createState() => _PopupBottomBtnState();
}

class _PopupBottomBtnState extends State<_PopupBottomBtn> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap == null ? null : (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: widget.onTap == null
          ? null
          : (_) {
              setState(() => _pressed = false);
              HapticFeedback.lightImpact();
              widget.onTap?.call();
            },
      child: Tooltip(
        message: context.tr(widget.label),
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 80),
              opacity: widget.onTap == null ? .35 : (_pressed ? .5 : 1),
              child: Image(
                image: SmartisanAssets.imageProvider(widget.icon, isDark: widget.isDark),
                width: 36,
                height: 28,
                gaplessPlayback: true,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
