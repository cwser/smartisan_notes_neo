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
    required this.onDeleteFolder,
  });

  final AppController controller;
  final SmartisanPalette palette;
  final Animation<double> animation;
  final VoidCallback onClose;
  final VoidCallback onCreateFolder;
  final ValueChanged<FolderModel> onRenameFolder;
  final ValueChanged<FolderModel> onDeleteFolder;

  @override
  State<FolderPopoverPanel> createState() => _FolderPopoverPanelState();
}

class _FolderPopoverPanelState extends State<FolderPopoverPanel> {
  bool _editMode = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = widget.palette;
    final isDark = p.isDark;
    final topOffset = MediaQuery.paddingOf(context).top + SmartisanMetrics.titleBarHeight - 8;

    final syncText = c.syncStatus.lastSyncedAt == null
        ? '纯本地存储'
        : '上次同步 ${DateFormat('MM-dd HH:mm').format(c.syncStatus.lastSyncedAt!.toLocal())}';

    final curved = CurvedAnimation(
      parent: widget.animation,
      curve: SmartisanMotion.decelerateQuint,
      reverseCurve: Curves.easeInCubic,
    );

    return Stack(
      children: [
        FadeTransition(
          opacity: curved,
          child: GestureDetector(
            onTap: widget.onClose,
            child: ColoredBox(
              color: Colors.black.withValues(alpha: isDark ? 0.50 : 0.28),
              child: const SizedBox.expand(),
            ),
          ),
        ),
        Positioned(
          top: topOffset,
          left: 16,
          right: 16,
          child: FadeTransition(
            opacity: Tween<double>(begin: 0.35, end: 1.0).animate(curved),
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, -0.06),
                end: Offset.zero,
              ).animate(curved),
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
                alignment: Alignment.topCenter,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 220,
                      minHeight: 150,
                      maxWidth: 344,
                      maxHeight: 456,
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: Container(
                        padding: isDark
                            ? EdgeInsets.zero
                            : const EdgeInsets.fromLTRB(24, 17, 24, 27),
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
                                      onTap: () {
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
                                      onTap: () {
                                        c.selectScope(ActiveScopeKind.starred);
                                        widget.onClose();
                                      },
                                    ),
                                    for (final f in c.folders)
                                      _FolderItemRow(
                                        isDark: isDark,
                                        iconKey: 'folder_doc',
                                        name: f.name,
                                        count: f.noteCount,
                                        selected: c.scopeKind == ActiveScopeKind.folder &&
                                            c.activeFolderId == f.id,
                                        editMode: _editMode,
                                        onTap: () {
                                          if (_editMode) {
                                            widget.onClose();
                                            widget.onRenameFolder(f);
                                          } else {
                                            c.selectScope(ActiveScopeKind.folder, folderId: f.id);
                                            widget.onClose();
                                          }
                                        },
                                        onDelete: () {
                                          widget.onClose();
                                          widget.onDeleteFolder(f);
                                        },
                                      ),
                                    _FolderItemRow(
                                      isDark: isDark,
                                      iconKey: 'folder_doc',
                                      name: '私密便签',
                                      count: c.stats.locked,
                                      selected: c.scopeKind == ActiveScopeKind.locked,
                                      leadingOverride: Icon(
                                        Icons.lock_outline_rounded,
                                        size: 18,
                                        color: isDark
                                            ? const Color(0xFF9A9A9A)
                                            : const Color(0xFF7A7A7A),
                                      ),
                                      onTap: () {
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
                                      showDivider: false,
                                      onTap: () {
                                        c.selectScope(ActiveScopeKind.trash);
                                        widget.onClose();
                                      },
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                height: 0.7,
                                color: isDark ? const Color(0xFF3A373A) : const Color(0xFFE9E9E9),
                              ),
                              Container(
                                height: 48,
                                padding: const EdgeInsets.symmetric(horizontal: 6),
                                color: isDark ? const Color(0xFF2B292B) : const Color(0xFFF6F6F6),
                                child: Row(
                                  children: [
                                    _PopupBottomBtn(
                                      isDark: isDark,
                                      label: _editMode ? '完成' : '编辑',
                                      onTap: () => setState(() => _editMode = !_editMode),
                                    ),
                                    Expanded(
                                      child: Center(
                                        child: Text(
                                          syncText,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 9.5,
                                            color: isDark
                                                ? const Color(0xFF8E8E8E)
                                                : const Color(0xFF999999),
                                          ),
                                        ),
                                      ),
                                    ),
                                    _PopupBottomBtn(
                                      isDark: isDark,
                                      label: '新建文件夹',
                                      onTap: () {
                                        widget.onClose();
                                        widget.onCreateFolder();
                                      },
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
                ),
              ),
            ),
          ),
        ),
      ],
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
                      '移动到其他文件夹',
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
    this.onDelete,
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
  final VoidCallback? onDelete;
  final Widget? leadingOverride;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final textColor = isDark ? const Color(0xFFBCBCBC) : const Color(0x99000000);
    final countColor = isDark ? const Color(0xFF727272) : const Color(0x55000000);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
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
                      child: leadingOverride ??
                          Image(
                            image: SmartisanAssets.imageProvider(
                              iconKey,
                              isDark: isDark,
                              scale: 3.0,
                            ),
                            width: 30,
                            height: 30,
                            fit: BoxFit.contain,
                          ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: name,
                            style: TextStyle(
                              fontSize: 15,
                              color: textColor,
                              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                            ),
                          ),
                          if (count >= 0)
                            TextSpan(
                              text: '  $count',
                              style: TextStyle(fontSize: 12, color: countColor),
                            ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (editMode && onDelete != null) ...[
                    Image(
                      image: SmartisanAssets.imageProvider(
                        'folder_rename',
                        isDark: isDark,
                        scale: 3.0,
                      ),
                      width: 28,
                      height: 28,
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: onDelete,
                      child: const Icon(
                        Icons.remove_circle_outline_rounded,
                        size: 20,
                        color: Color(0xFFCC3E39),
                      ),
                    ),
                  ] else if (selected)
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
          Container(
            height: 0.7,
            margin: const EdgeInsets.symmetric(horizontal: 10),
            color: isDark ? const Color(0xFF333133) : const Color(0xFFE9E9E9),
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
  });

  final bool isDark;
  final String label;
  final VoidCallback onTap;

  @override
  State<_PopupBottomBtn> createState() => _PopupBottomBtnState();
}

class _PopupBottomBtnState extends State<_PopupBottomBtn> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) {
        setState(() => _pressed = false);
        HapticFeedback.lightImpact();
        widget.onTap();
      },
      child: Container(
        constraints: const BoxConstraints(minWidth: 66),
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 15),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          image: SmartisanAssets.ninePatchDecoration(
            _pressed ? 'folder_btn_press' : 'folder_btn',
            isDark: widget.isDark,
            scale: 3.0,
          ),
        ),
        child: Text(
          widget.label,
          style: TextStyle(
            fontSize: 12,
            color: widget.isDark ? const Color(0xFFBCBCBC) : const Color(0xFF555555),
          ),
        ),
      ),
    );
  }
}
