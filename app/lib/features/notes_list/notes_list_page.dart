import '../../widgets/smartisan_resize.dart';
import '../../l10n/strings.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../widgets/smartisan_search_field.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_app_bar.dart';
import '../../widgets/smartisan_dialogs.dart';
import '../../widgets/notes_empty_state.dart';
import '../folders/folder_name_dialog.dart';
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
    this.onOpenDialogue,
    this.onBeforeChange,
    this.externalTitleBar = false,
  });

  final AppController controller;
  final SmartisanPalette palette;
  final ValueChanged<NoteSummaryModel> onOpenNote;
  final VoidCallback onCreateNote;
  final VoidCallback onOpenSettings;
  final bool isSplitPane;
  final VoidCallback? onOpenDialogue;
  final Future<bool> Function()? onBeforeChange;
  final bool externalTitleBar;

  @override
  State<NotesListView> createState() => _NotesListViewState();
}

class _NotesListViewState extends State<NotesListView> with TickerProviderStateMixin {
  final TextEditingController _searchCtrl = TextEditingController();
  late final AnimationController _popoverAnim;
  late final AnimationController _syncAnim;
  bool _folderPopoverOpen = false;
  String? _slidOpenNoteId;
  (ActiveScopeKind, String?)? _scope;
  final Set<String> _collapsingIds = {};

  final _pullExtent = ValueNotifier(0.0);
  late final AnimationController _holdHeader;
  bool get _canSync =>
      widget.controller.syncConfig.enabled && widget.controller.syncConfig.username.isNotEmpty;

  bool _pullArmed = false;
  bool _pullRefreshing = false;

  @override
  void initState() {
    super.initState();
    _syncSearchField();
    widget.controller.listRevision.addListener(_syncSearchField);
    _popoverAnim = AnimationController(
      vsync: this,
      duration: SmartisanMotion.popupEnter,
      reverseDuration: SmartisanMotion.popupExit,
    );
    _syncAnim = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));
    _holdHeader = AnimationController(vsync: this, duration: const Duration(milliseconds: 100));
  }

  @override
  void didUpdateWidget(covariant NotesListView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;
    oldWidget.controller.listRevision.removeListener(_syncSearchField);
    widget.controller.listRevision.addListener(_syncSearchField);
    _syncSearchField();
  }

  void _syncSearchField() {
    final scope = (widget.controller.scopeKind, widget.controller.activeFolderId);
    if (scope != _scope) {
      _slidOpenNoteId = null;
      _scope = scope;
    }
    final query = widget.controller.searchQuery;
    if (_searchCtrl.text == query) return;
    _searchCtrl.value = TextEditingValue(
      text: query,
      selection: TextSelection.collapsed(offset: query.length),
    );
    _slidOpenNoteId = null;
  }

  @override
  void dispose() {
    widget.controller.listRevision.removeListener(_syncSearchField);
    _pullExtent.dispose();
    _holdHeader.dispose();
    _searchCtrl.dispose();
    _popoverAnim.dispose();
    _syncAnim.dispose();
    super.dispose();
  }

  Future<void> _toggleFolderPopover() async {
    FocusScope.of(context).unfocus();
    if (_slidOpenNoteId != null) {
      setState(() => _slidOpenNoteId = null);
    }
    if (_folderPopoverOpen) {
      _popoverAnim.reverse().then((_) {
        if (mounted) setState(() => _folderPopoverOpen = false);
      });
    } else {
      if (await widget.onBeforeChange?.call() == false || !mounted || _folderPopoverOpen) return;
      setState(() => _folderPopoverOpen = true);
      _popoverAnim.forward(from: 0);
    }
  }

  Future<void> _confirmDeleteFolders(List<FolderModel> targets) async {
    if (targets.isEmpty) return;
    final title = context.english
        ? (targets.length == 1
              ? 'Delete “${targets.first.name}”?'
              : 'Delete ${targets.length} folders?')
        : targets.length == 1
        ? '删除「${targets.first.name}」？'
        : '删除选中的 ${targets.length} 个文件夹？';
    final ok = await showSmartisanDialog(
      context: context,
      isDark: widget.palette.isDark,
      title: title,
      message: context.tr('文件夹内的便签将保留在「全部便签」中。'),
      confirmText: '删除',
      destructive: true,
    );
    if (ok == true) {
      await widget.controller.deleteFolders(targets.map((e) => e.id));
    }
  }

  Future<void> _handleDelete(NoteSummaryModel note, {required bool permanent}) async {
    final controller = widget.controller;
    setState(() {
      _slidOpenNoteId = null;
      _collapsingIds.add(note.id);
    });
    try {
      await Future<void>.delayed(kDeleteGapDuration);
      if (permanent) {
        await controller.purgeNote(note.id);
      } else {
        await controller.softDeleteNote(note.id);
        if (!mounted) return;
        showSmartisanToast(
          context,
          '已移入回收站',
          actionLabel: '撤销',
          onAction: () => controller.restoreNote(note.id),
          duration: const Duration(seconds: 3),
        );
      }
    } catch (_) {
      if (mounted) showSmartisanToast(context, '删除失败，请重试');
    } finally {
      if (mounted) setState(() => _collapsingIds.remove(note.id));
    }
  }

  Future<void> _confirmEmptyTrash() async {
    final ok = await showSmartisanDialog(
      context: context,
      isDark: widget.palette.isDark,
      title: '清空回收站？',
      message: context.tr('回收站中的所有便签将被永久删除，无法恢复。'),
      confirmText: '清空',
      destructive: true,
    );
    if (ok == true) {
      await widget.controller.emptyTrash();
    }
  }

  bool _onScrollNotification(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    if (n is ScrollStartNotification && _slidOpenNoteId != null) {
      setState(() => _slidOpenNoteId = null);
    }
    if (n is ScrollUpdateNotification || n is ScrollEndNotification) {
      final over = (n.metrics.minScrollExtent - n.metrics.pixels).clamp(0.0, double.infinity);
      if (!_pullRefreshing) {
        if (n is ScrollUpdateNotification && n.dragDetails != null) {
          final armed = over >= SmartisanMetrics.pullSyncHeaderHeight;
          if (armed && !_pullArmed) HapticFeedback.selectionClick();
          _pullArmed = armed;
        } else if (_pullArmed) {
          _pullArmed = false;
          _runPullSync();
        }
      }
      _pullExtent.value = over;
    }
    return false;
  }

  Future<void> _runPullSync() async {
    _syncAnim.repeat();
    _holdHeader.value = 1;
    setState(() => _pullRefreshing = true);
    try {
      await Future.wait<void>([
        if (_canSync) widget.controller.triggerSync() else widget.controller.refreshAll(),
        Future<void>.delayed(const Duration(milliseconds: 500)),
      ]);
    } catch (_) {
      if (mounted && widget.controller.syncBannerNotifier.value == null) {
        showSmartisanToast(context, _canSync ? '同步失败，请重试' : '刷新失败，请重试');
      }
    } finally {
      if (mounted) {
        await _holdHeader.reverse();
        if (mounted) {
          _syncAnim.stop();
          setState(() => _pullRefreshing = false);
        }
      }
    }
  }

  Widget _buildPullArea(BuildContext context, Widget? list) {
    const height = SmartisanMetrics.pullSyncHeaderHeight;
    final over = _pullExtent.value;
    final held = _holdHeader.value * height;
    final offset = (held - over).clamp(0.0, height);
    final extent = over + offset;
    final progress = (extent / height).clamp(0.0, 1.0);
    return ClipRect(
      child: Stack(
        children: [
          if (progress > 0)
            Positioned(
              top: (extent - height) / 2,
              left: 0,
              right: 0,
              child: _SmartisanPullSyncHeader(
                palette: widget.palette,
                progress: progress,
                refreshing: _pullRefreshing,
                canSync: _canSync,
                armed: _pullArmed,
                syncAnim: _syncAnim,
              ),
            ),
          Transform.translate(offset: Offset(0, offset), child: list),
        ],
      ),
    );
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
                title: c.scopeKind == ActiveScopeKind.folder
                    ? c.currentScopeTitle
                    : context.tr(c.currentScopeTitle),
                showDropdownArrow: true,
                dropdownExpanded: _folderPopoverOpen,
                onTitleTap: _toggleFolderPopover,
                leading: ListLeadingActions(
                  controller: c,
                  isDark: isDark,
                  onSettings: widget.onOpenSettings,
                ),
                trailing: c.scopeKind == ActiveScopeKind.trash
                    ? SmartisanTitleBarIconButton(
                        isDark: isDark,
                        assetKey: 'btn_delete',
                        enabled: c.notes.isNotEmpty,
                        tooltip: context.tr('清空回收站'),
                        onTap: _confirmEmptyTrash,
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.onOpenDialogue != null)
                            SmartisanTitleBarIconButton(
                              isDark: isDark,
                              assetKey: 'note_list_knowledge',
                              tooltip: context.tr('AI 对话'),
                              onTap: widget.onOpenDialogue!,
                            ),
                          const SizedBox(width: 6),
                          SmartisanTitleBarIconButton(
                            isDark: isDark,
                            assetKey: 'btn_create',
                            tooltip: context.tr('新建便签'),
                            onTap: widget.onCreateNote,
                          ),
                        ],
                      ),
              );
            },
          ),
        SmartisanResize(
          child: ValueListenableBuilder<String?>(
            valueListenable: c.syncBannerNotifier,
            builder: (ctx, banner, _) {
              if (banner == null || (_pullRefreshing && banner == '正在同步…')) {
                return const SizedBox.shrink();
              }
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
        ),
        Expanded(
          child: ListenableBuilder(
            listenable: Listenable.merge([_pullExtent, _holdHeader]),
            builder: _buildPullArea,
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScrollNotification,
              child: ListenableBuilder(
                listenable: Listenable.merge([
                  c.listRevision,
                  if (widget.isSplitPane) c.selectedNoteIdNotifier,
                ]),
                builder: (ctx, _) {
                  final searchHeader = SmartisanSearchField(
                    isDark: isDark,
                    hintText: context.tr('搜索便签'),
                    controller: _searchCtrl,
                    onChanged: c.updateSearchQuery,
                  );
                  return _buildNotesList(c, p, searchHeader);
                },
              ),
            ),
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
        SmartisanWoodBackground(isDark: isDark, child: _buildContentColumn(c, p)),
        if (_folderPopoverOpen)
          FolderPopoverPanel(
            controller: c,
            palette: p,
            animation: _popoverAnim,
            onClose: _toggleFolderPopover,
            onCreateFolder: () => showFolderNameDialog(context, c),
            onRenameFolder: (folder) => showFolderNameDialog(context, c, folder: folder),
            onDeleteFolders: _confirmDeleteFolders,
          ),
      ],
    );
  }

  Widget _buildNotesList(AppController c, SmartisanPalette p, Widget searchHeader) {
    final isTrash = c.scopeKind == ActiveScopeKind.trash;
    final isSearching = !isTrash && c.searchQuery.trim().isNotEmpty;
    if (c.notes.isEmpty && !isSearching) {
      return LayoutBuilder(
        builder: (ctx, box) {
          return SingleChildScrollView(
            physics: const SmartisanListPhysics(parent: AlwaysScrollableScrollPhysics()),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: NotesEmptyState(
                isDark: p.isDark,
                title: context.tr(isTrash ? '回收站没有任何便签' : '没有任何便签'),
                subtitle: isTrash ? null : context.tr('点击右上角按钮新建便签'),
              ),
            ),
          );
        },
      );
    }

    return SmartisanDragSwipeList(
      key: ValueKey((c.scopeKind, c.activeFolderId)),
      compact: widget.isSplitPane,
      header: isTrash || c.scopeKind == ActiveScopeKind.locked ? const SizedBox.shrink() : searchHeader,
      selectedNoteId: widget.isSplitPane && !isTrash ? c.selectedNoteIdNotifier.value : null,
      onBeforeChange: widget.onBeforeChange,
      notes: isSearching ? c.searchHits.map((hit) => hit.note).toList() : c.notes,
      searchSnippets: isSearching ? {for (final hit in c.searchHits) hit.note.id: hit.snippet} : null,
      emptyResult: isSearching && c.searchHits.isEmpty
          ? Padding(
              padding: const EdgeInsets.fromLTRB(16, 110, 16, 0),
              child: Text(
                context.english ? 'No notes matching “${c.searchQuery}”' : '未找到包含「${c.searchQuery}」的便签',
                textAlign: TextAlign.center,
                style: TextStyle(color: p.pullRefreshText, fontSize: 14),
              ),
            )
          : null,
      onRestore: isTrash
          ? (note) async {
              setState(() => _slidOpenNoteId = null);
              await c.restoreNote(note.id);
            }
          : null,
      palette: p,
      slidOpenNoteId: _slidOpenNoteId,
      collapsingIds: _collapsingIds,
      onSlideChanged: (id) {
        if (_slidOpenNoteId != id) {
          setState(() => _slidOpenNoteId = id);
        }
      },
      onTapNote: (note) {
        FocusScope.of(context).unfocus();
        if (isTrash) {
          setState(() => _slidOpenNoteId = _slidOpenNoteId == note.id ? null : note.id);
        } else if (_slidOpenNoteId != null) {
          setState(() => _slidOpenNoteId = null);
        } else {
          widget.onOpenNote(note);
        }
      },
      onToggleStar: (note) async {
        if (c.scopeKind == ActiveScopeKind.starred &&
            c.selectedNoteIdNotifier.value == note.id &&
            await widget.onBeforeChange?.call() == false) {
          return;
        }
        if (mounted) await c.toggleStar(note);
      },
      onTogglePin: c.togglePin,
      onDeleteNote: (note) => _handleDelete(note, permanent: isTrash),
      onReorderNotes: (oldIndex, newIndex) => c.reorderNotes(oldIndex, newIndex),
    );
  }
}

class _SmartisanPullSyncHeader extends StatelessWidget {
  const _SmartisanPullSyncHeader({
    required this.palette,
    required this.progress,
    required this.refreshing,
    required this.syncAnim,
    required this.canSync,
    required this.armed,
  });

  final SmartisanPalette palette;
  final double progress;
  final bool refreshing;
  final bool canSync;
  final bool armed;
  final Animation<double> syncAnim;

  @override
  Widget build(BuildContext context) {
    final action = canSync ? '同步' : '刷新';
    final label = refreshing
        ? (canSync ? '正在同步便签…' : '正在刷新…')
        : (armed ? '松开即可$action' : '下拉即可$action');
    return SizedBox(
      height: SmartisanMetrics.pullSyncHeaderHeight,
      child: Opacity(
        opacity: progress,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            RotationTransition(
              turns: refreshing ? syncAnim : const AlwaysStoppedAnimation(0.0),
              child: CustomPaint(
                size: const Size(30, 60),
                painter: _RefreshArrows(refreshing ? 1 : progress, palette.pullRefreshText),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: context.english ? 145 : 112,
              child: Text(
                context.tr(label),
                style: TextStyle(fontSize: 15, color: palette.pullRefreshText),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// CurveLayer.drawInContext: bends two straight arrows into paired 144° arcs.
class _RefreshArrows extends CustomPainter {
  const _RefreshArrows(this.progress, this.color);
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final bend = (2 * progress - 1).clamp(0.0, 1.0);
    final sweep = bend * math.pi * .8;
    final tip = Offset(-8 * math.cos(sweep), -8 * math.sin(sweep));
    final head = Offset.fromDirection(sweep + math.pi - 1.20830487, 3);
    canvas.translate(size.width / 2, size.height / 2);
    for (var i = 0; i < 2; i++) {
      final path = Path()
        ..moveTo(-8, 20 * (1 - bend))
        ..lineTo(-8, 0)
        ..arcTo(const Rect.fromLTWH(-8, -8, 16, 16), math.pi, sweep, false)
        ..lineTo(tip.dx + head.dx, tip.dy + head.dy);
      canvas.drawPath(path, stroke);
      canvas.rotate(math.pi);
    }
  }

  @override
  bool shouldRepaint(_RefreshArrows oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

class ListLeadingActions extends StatelessWidget {
  const ListLeadingActions({
    super.key,
    required this.controller,
    required this.isDark,
    required this.onSettings,
  });

  final AppController controller;
  final bool isDark;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SmartisanTitleBarIconButton(
          isDark: isDark,
          assetKey: 'btn_settings',
          tooltip: context.tr('设置'),
          onTap: () {
            FocusScope.of(context).unfocus();
            onSettings();
          },
        ),
        if (controller.scopeKind != ActiveScopeKind.trash)
          SmartisanTitleBarIconButton(
            isDark: isDark,
            icon: Semantics(
              value: context.tr(controller.sortOrderLabel),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 150),
                child: CustomPaint(
                  key: ValueKey('sort_${controller.sortBy}'),
                  size: const Size.square(22),
                  painter: _SortGlyph(controller.sortBy, isDark),
                ),
              ),
            ),
            tooltip: context.tr('切换排序'),
            onTap: () async {
              await controller.toggleSortOrder();
              if (context.mounted) showSmartisanToast(context, controller.sortOrderLabel);
            },
          ),
      ],
    );
  }
}

class _SortGlyph extends CustomPainter {
  const _SortGlyph(this.order, this.isDark);

  final String order;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..color = isDark ? const Color(0xFFD8D8D8) : const Color(0xFFF9F9F9)
      ..strokeWidth = 1.65
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    void line(double x, double y, double endX, double endY) =>
        canvas.drawLine(Offset(x, y), Offset(endX, endY), pen);
    if (order.startsWith('created_')) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTRB(1, 6, 11.5, 17), const Radius.circular(1.5)),
        pen,
      );
      line(1, 9.5, 11.5, 9.5);
      line(4, 4.5, 4, 7);
      line(8.5, 4.5, 8.5, 7);
    } else if (order.startsWith('updated_')) {
      canvas.drawCircle(const Offset(6.5, 11), 5.6, pen);
      line(6.5, 8, 6.5, 11);
      line(6.5, 11, 8.5, 12.5);
    } else {
      for (final y in [6.0, 11.0, 16.0]) {
        line(1, y, 10, y);
      }
    }
    line(17.5, 4, 17.5, 18);
    if (order == 'manual' || order.endsWith('_asc')) {
      line(14.5, 7, 17.5, 4);
      line(20.5, 7, 17.5, 4);
    }
    if (order == 'manual' || order.endsWith('_desc')) {
      line(14.5, 15, 17.5, 18);
      line(20.5, 15, 17.5, 18);
    }
  }

  @override
  bool shouldRepaint(_SortGlyph oldDelegate) =>
      oldDelegate.order != order || oldDelegate.isDark != isDark;
}
