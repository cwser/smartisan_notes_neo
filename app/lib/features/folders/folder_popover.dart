import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_icons.dart';

class FolderPopoverPanel extends StatelessWidget {
  const FolderPopoverPanel({
    super.key,
    required this.controller,
    required this.onClose,
    required this.onCreateFolder,
    required this.onRenameFolder,
  });

  final AppController controller;
  final VoidCallback onClose;
  final VoidCallback onCreateFolder;
  final ValueChanged<FolderModel> onRenameFolder;

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    final topOffset = MediaQuery.paddingOf(context).top + SmartisanMetrics.titleBarHeight + 2;

    return Stack(
      children: [
        GestureDetector(
          onTap: onClose,
          child: Container(
            color: Colors.black.withValues(alpha: p.isDark ? 0.54 : 0.28),
          ),
        ),
        Positioned(
          top: topOffset,
          left: 20,
          right: 20,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360, maxHeight: 520),
              child: Material(
                color: Colors.transparent,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CustomPaint(
                      size: const Size(20, 10),
                      painter: _TrianglePainter(
                        fill: p.surfaceElevated,
                        stroke: p.dividerDark,
                      ),
                    ),
                    Flexible(
                      child: Container(
                        decoration: BoxDecoration(
                          color: p.surfaceElevated,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: p.dividerDark, width: 1),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: p.isDark ? 0.55 : 0.22),
                              blurRadius: 24,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: SingleChildScrollView(
                                  padding: const EdgeInsets.symmetric(vertical: 6),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      _FolderRow(
                                        palette: p,
                                        icon: Icons.article_outlined,
                                        title: '全部便签',
                                        count: controller.stats.all,
                                        selected: controller.scopeKind == ActiveScopeKind.all,
                                        onTap: () {
                                          controller.selectScope(ActiveScopeKind.all);
                                          onClose();
                                        },
                                      ),
                                      _FolderRow(
                                        palette: p,
                                        icon: Icons.star_rounded,
                                        iconColor: p.favStar,
                                        title: '星标便签',
                                        count: controller.stats.starred,
                                        selected: controller.scopeKind == ActiveScopeKind.starred,
                                        onTap: () {
                                          controller.selectScope(ActiveScopeKind.starred);
                                          onClose();
                                        },
                                      ),
                                      _FolderRow(
                                        palette: p,
                                        icon: Icons.lock_outline_rounded,
                                        title: '加密保险箱',
                                        count: controller.stats.locked,
                                        selected: controller.scopeKind == ActiveScopeKind.locked,
                                        onTap: () {
                                          controller.selectScope(ActiveScopeKind.locked);
                                          onClose();
                                        },
                                      ),
                                      _FolderRow(
                                        palette: p,
                                        icon: Icons.delete_outline_rounded,
                                        title: '回收站',
                                        count: controller.stats.trash,
                                        selected: controller.scopeKind == ActiveScopeKind.trash,
                                        onTap: () {
                                          controller.selectScope(ActiveScopeKind.trash);
                                          onClose();
                                        },
                                      ),
                                      SmartisanDivider(palette: p, indent: 14, endIndent: 14),
                                      Padding(
                                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                                        child: Text(
                                          '文件夹',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: p.timeText,
                                          ),
                                        ),
                                      ),
                                      for (final f in controller.folders)
                                        _FolderRow(
                                          palette: p,
                                          icon: Icons.folder_outlined,
                                          title: f.name,
                                          count: f.noteCount,
                                          selected: controller.scopeKind == ActiveScopeKind.folder &&
                                              controller.activeFolderId == f.id,
                                          onTap: () {
                                            controller.selectScope(
                                              ActiveScopeKind.folder,
                                              folderId: f.id,
                                            );
                                            onClose();
                                          },
                                          onLongPress: () {
                                            HapticFeedback.mediumImpact();
                                            onClose();
                                            onRenameFolder(f);
                                          },
                                        ),
                                      if (controller.tags.isNotEmpty) ...[
                                        SmartisanDivider(palette: p, indent: 14, endIndent: 14),
                                        Padding(
                                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                                          child: Text(
                                            '标签',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                              color: p.timeText,
                                            ),
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                                          child: Wrap(
                                            spacing: 6,
                                            runSpacing: 6,
                                            children: controller.tags.take(18).map((t) {
                                              final isSel = controller.scopeKind ==
                                                      ActiveScopeKind.tag &&
                                                  controller.activeTag == t.tag;
                                              return GestureDetector(
                                                onTap: () {
                                                  HapticFeedback.selectionClick();
                                                  controller.selectScope(
                                                    ActiveScopeKind.tag,
                                                    tag: t.tag,
                                                  );
                                                  onClose();
                                                },
                                                child: Container(
                                                  padding: const EdgeInsets.symmetric(
                                                    horizontal: 10,
                                                    vertical: 5,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: isSel
                                                        ? p.markdownAccent.withValues(alpha: 0.22)
                                                        : p.paperBg,
                                                    borderRadius: BorderRadius.circular(14),
                                                    border: Border.all(
                                                      color: isSel
                                                          ? p.markdownAccent
                                                          : p.dividerDark,
                                                    ),
                                                  ),
                                                  child: Text(
                                                    '#${t.tag} (${t.count})',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      color: isSel ? p.listTitle : p.folderText,
                                                      fontWeight: isSel
                                                          ? FontWeight.w600
                                                          : FontWeight.w400,
                                                    ),
                                                  ),
                                                ),
                                              );
                                            }).toList(),
                                          ),
                                        ),
                                      ],
                                      SmartisanDivider(palette: p, indent: 14, endIndent: 14),
                                      Padding(
                                        padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                                        child: Row(
                                          children: [
                                            Text(
                                              '排序：',
                                              style: TextStyle(fontSize: 12, color: p.timeText),
                                            ),
                                            const SizedBox(width: 4),
                                            Expanded(
                                              child: Wrap(
                                                spacing: 6,
                                                children: [
                                                  _SortChip(
                                                    label: '手动拖拽',
                                                    active: controller.sortBy == 'manual',
                                                    palette: p,
                                                    onTap: () => controller.setSortBy('manual'),
                                                  ),
                                                  _SortChip(
                                                    label: '修改时间',
                                                    active: controller.sortBy == 'updated_desc',
                                                    palette: p,
                                                    onTap: () =>
                                                        controller.setSortBy('updated_desc'),
                                                  ),
                                                  _SortChip(
                                                    label: '创建时间',
                                                    active: controller.sortBy == 'created_desc',
                                                    palette: p,
                                                    onTap: () =>
                                                        controller.setSortBy('created_desc'),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              SmartisanDivider(palette: p),
                              InkWell(
                                onTap: () {
                                  HapticFeedback.lightImpact();
                                  onClose();
                                  onCreateFolder();
                                },
                                child: Container(
                                  height: 46,
                                  color: p.paperBg.withValues(alpha: 0.7),
                                  alignment: Alignment.center,
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.create_new_folder_outlined,
                                        size: 18,
                                        color: p.listTitle,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        '新建文件夹',
                                        style: TextStyle(
                                          color: p.listTitle,
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FolderRow extends StatelessWidget {
  const _FolderRow({
    required this.palette,
    required this.icon,
    required this.title,
    required this.count,
    required this.selected,
    required this.onTap,
    this.iconColor,
    this.onLongPress,
  });

  final SmartisanPalette palette;
  final IconData icon;
  final Color? iconColor;
  final String title;
  final int count;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      onLongPress: onLongPress,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        color: selected ? palette.selectionBg : Colors.transparent,
        child: Row(
          children: [
            Icon(
              icon,
              size: 19,
              color: iconColor ?? (selected ? palette.listTitle : palette.folderText),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  color: selected ? palette.listTitle : palette.bodyText,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            Text(
              '$count',
              style: TextStyle(
                fontSize: 12.5,
                color: palette.timeText,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (selected) ...[
              const SizedBox(width: 8),
              Icon(Icons.check_rounded, size: 17, color: palette.markdownAccent),
            ],
          ],
        ),
      ),
    );
  }
}

class _SortChip extends StatelessWidget {
  const _SortChip({
    required this.label,
    required this.active,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final bool active;
  final SmartisanPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          color: active ? palette.markdownAccent.withValues(alpha: 0.22) : Colors.transparent,
          border: Border.all(
            color: active ? palette.markdownAccent : palette.dividerDark,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            color: active ? palette.listTitle : palette.timeText,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}

class _TrianglePainter extends CustomPainter {
  const _TrianglePainter({required this.fill, required this.stroke});

  final Color fill;
  final Color stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, size.height)
      ..lineTo(size.width / 2, 0)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = fill);
    canvas.drawPath(
      path,
      Paint()
        ..color = stroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );
  }

  @override
  bool shouldRepaint(covariant _TrianglePainter old) =>
      old.fill != fill || old.stroke != stroke;
}
