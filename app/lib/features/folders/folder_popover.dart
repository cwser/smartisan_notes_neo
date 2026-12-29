import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
  });

  final AppController controller;
  final SmartisanPalette palette;
  final Animation<double> animation;
  final VoidCallback onClose;
  final VoidCallback onCreateFolder;
  final ValueChanged<FolderModel> onRenameFolder;
  final ValueChanged<List<FolderModel>> onDeleteFolders;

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
    final p = widget.palette;
    final isDark = p.isDark;
    final topOffset = MediaQuery.paddingOf(context).top + SmartisanMetrics.titleBarHeight - 8;

    final curved = CurvedAnimation(
      parent: widget.animation,
      curve: SmartisanMotion.decelerateExpo,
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
            opacity: Tween<double>(begin: 0.5, end: 1.0).animate(curved),
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, -0.015),
                end: Offset.zero,
              ).animate(curved),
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
                    child: isDark
                        ? Stack(
                            clipBehavior: Clip.none,
                            alignment: Alignment.topCenter,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 8.5),
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF262426),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: const Color(0xFF3A373A),
                                      width: 0.8,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: 0.48),
                                        blurRadius: 18,
                                        offset: const Offset(0, 8),
                                      ),
                                    ],
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: _buildPopoverInnerColumn(c, isDark),
                                  ),
                                ),
                              ),
                              Positioned(
                                top: 0.8,
                                child: CustomPaint(
                                  size: const Size(18, 9),
                                  painter: const _DarkPopoverArrowPainter(
                                    fill: Color(0xFF262426),
                                    border: Color(0xFF3A373A),
                                  ),
                                ),
                              ),
                            ],
                          )
                        : Container(
                            padding: const EdgeInsets.fromLTRB(24, 17, 24, 27),
                            decoration: BoxDecoration(
                              image: SmartisanAssets.ninePatchDecoration(
                                'popup_window_bg',
                                isDark: false,
                                scale: 3.0,
                              ),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: _buildPopoverInnerColumn(c, isDark),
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

  Widget _buildPopoverInnerColumn(AppController c, bool isDark) {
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
              for (final f in c.folders)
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
                onTap: _toggleEditMode,
              ),
              const Spacer(),
              if (_editMode && validChecked.isNotEmpty)
                _PopupBottomBtn(
                  isDark: isDark,
                  label: '删除 (${validChecked.length})',
                  destructive: true,
                  onTap: () {
                    widget.onClose();
                    widget.onDeleteFolders(validChecked);
                  },
                )
              else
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
    );
  }
}

class _DarkPopoverArrowPainter extends CustomPainter {
  const _DarkPopoverArrowPainter({required this.fill, required this.border});

  final Color fill;
  final Color border;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, size.height)
      ..lineTo(size.width / 2, 0)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = fill);
    final stroke = Path()
      ..moveTo(0, size.height)
      ..lineTo(size.width / 2, 0)
      ..lineTo(size.width, size.height);
    canvas.drawPath(
      stroke,
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );
  }

  @override
  bool shouldRepaint(covariant _DarkPopoverArrowPainter oldDelegate) {
    return oldDelegate.fill != fill || oldDelegate.border != border;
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
    final countColor = isDark ? const Color(0xFF727272) : const Color(0x55000000);
    final isEditableUserFolder = editMode && onRename != null;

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
                                width: 30,
                                height: 30,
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
                            text: name,
                            style: TextStyle(
                              fontSize: 15,
                              color: textColor,
                              fontWeight: selected && !editMode ? FontWeight.w600 : FontWeight.w400,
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
    this.destructive = false,
  });

  final bool isDark;
  final String label;
  final VoidCallback onTap;
  final bool destructive;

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
      child: widget.destructive
          ? Container(
              constraints: const BoxConstraints(minWidth: 74),
              height: 32,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: _pressed
                      ? const [Color(0xFFC43934), Color(0xFFB3312C)]
                      : const [Color(0xFFDE4B45), Color(0xFFCB3B35)],
                ),
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: const Color(0xFFA82C28), width: 0.7),
              ),
              child: Text(
                widget.label,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            )
          : Container(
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
