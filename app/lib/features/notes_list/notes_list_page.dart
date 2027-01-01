import '../../widgets/smartisan_resize.dart';
import '../../l10n/strings.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../widgets/smartisan_search_field.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_app_bar.dart';
import '../../widgets/smartisan_dialogs.dart';
import '../../widgets/notes_empty_state.dart';
import '../folders/folder_name_dialog.dart';
import '../folders/folder_popover.dart';
import '../views/tags_sheet.dart';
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
    this.onOpenTodos,
    this.onOpenCalendar,
    this.onOpenTemplates,
    this.onOpenNoteFromSearch,
    this.searchFocusNode,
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
  final VoidCallback? onOpenTodos;
  final VoidCallback? onOpenCalendar;
  final VoidCallback? onOpenTemplates;
  final void Function(NoteSummaryModel note, String query)? onOpenNoteFromSearch;
  final FocusNode? searchFocusNode;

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
  bool _multiSelect = false;
  final Set<String> _selectedIds = {};
  bool _searchFocused = false;
  FocusNode? _ownedSearchFocus;
  FocusNode get _effectiveSearchFocus =>
      widget.searchFocusNode ?? (_ownedSearchFocus ??= FocusNode());

  final _pullExtent = ValueNotifier(0.0);
  late final AnimationController _holdHeader;
  late final Animation<double> _holdCurve;
  late final AnimationController _doneHoldAnim;
  bool get _canSync =>
      widget.controller.syncConfig.enabled && widget.controller.syncConfig.username.isNotEmpty;

  bool _pullArmed = false;
  bool _pullRefreshing = false;
  String? _pullDoneLabel;

  @override
  void initState() {
    super.initState();
    _syncSearchField();
    widget.controller.listRevision.addListener(_syncSearchField);
    widget.controller.batchSelectNotifier.addListener(_onBatchSelectRequested);
    _effectiveSearchFocus.addListener(_onSearchFocusChanged);
    _popoverAnim = AnimationController(
      vsync: this,
      duration: SmartisanMotion.popupEnter,
      reverseDuration: SmartisanMotion.popupExit,
    );
    _syncAnim = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));
    _holdHeader = AnimationController(vsync: this, duration: const Duration(milliseconds: 260));
    _holdCurve = CurvedAnimation(
      parent: _holdHeader,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInOutCubic,
    );
    _doneHoldAnim = AnimationController(vsync: this, duration: const Duration(milliseconds: 620));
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

  void _onBatchSelectRequested() {
    final active = widget.controller.batchSelectNotifier.value;
    if (active == _multiSelect) return;
    setState(() {
      _multiSelect = active;
      if (!active) _selectedIds.clear();
    });
  }

  void _onSearchFocusChanged() {
    final focused = _effectiveSearchFocus.hasFocus;
    if (focused != _searchFocused && mounted) {
      setState(() => _searchFocused = focused);
    }
  }

  @override
  void dispose() {
    widget.controller.listRevision.removeListener(_syncSearchField);
    widget.controller.batchSelectNotifier.removeListener(_onBatchSelectRequested);
    _effectiveSearchFocus.removeListener(_onSearchFocusChanged);
    _ownedSearchFocus?.dispose();
    _pullExtent.dispose();
    _holdHeader.dispose();
    _doneHoldAnim.dispose();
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
    _doneHoldAnim.stop();
    _holdHeader.value = 1;
    setState(() {
      _pullRefreshing = true;
      _pullDoneLabel = null;
    });
    var failed = false;
    try {
      await Future.wait<void>([
        if (_canSync) widget.controller.triggerSync() else widget.controller.refreshAll(),
        Future<void>.delayed(const Duration(milliseconds: 450)),
      ]);
    } catch (_) {
      failed = true;
      if (mounted && widget.controller.syncBannerNotifier.value == null) {
        showSmartisanToast(context, _canSync ? '同步失败，请重试' : '刷新失败，请重试');
      }
    } finally {
      if (mounted) {
        final banner = widget.controller.syncBannerNotifier.value;
        final showInlineDone =
            !failed &&
            _canSync &&
            banner != null &&
            !_isPersistentSyncBanner(banner) &&
            banner != '正在同步…';
        if (showInlineDone) {
          widget.controller.dismissSyncBanner();
          _syncAnim.stop();
          HapticFeedback.lightImpact();
          setState(() => _pullDoneLabel = banner);
          await _doneHoldAnim.forward(from: 0);
        }
        if (mounted) {
          await _holdHeader.reverse();
          if (mounted) {
            _syncAnim.stop();
            setState(() {
              _pullRefreshing = false;
              _pullDoneLabel = null;
            });
          }
        }
      }
    }
  }

  static bool _isPersistentSyncBanner(String banner) =>
      banner.startsWith('同步失败') || banner.startsWith('无法') || banner.contains('冲突');

  Widget _buildPullArea(BuildContext context, Widget? list) {
    const height = SmartisanMetrics.pullSyncHeaderHeight;
    final over = _pullExtent.value;
    final held = _holdCurve.value * height;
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
                doneLabel: _pullDoneLabel,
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
              final persistent = banner != null && !_pullRefreshing && _isPersistentSyncBanner(banner);
              if (!persistent) {
                return const SizedBox.shrink();
              }
              final isError = banner.startsWith('同步失败') || banner.startsWith('无法');
              final icon = isError ? Icons.error_outline_rounded : Icons.warning_amber_rounded;
              final accent = isError
                  ? p.warningRed
                  : (isDark ? const Color(0xFFE6B566) : const Color(0xFFB56E18));
              final bg = isError
                  ? (isDark ? const Color(0xFF332224) : const Color(0xFFFCECEC))
                  : (isDark ? const Color(0xFF322A1E) : const Color(0xFFFDF3E1));
              final borderColor = isError
                  ? p.warningRed.withValues(alpha: isDark ? .45 : .32)
                  : accent.withValues(alpha: isDark ? .45 : .35);
              return Container(
                margin: const EdgeInsets.fromLTRB(12, 6, 12, 2),
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: borderColor, width: 0.7),
                ),
                child: Row(
                  children: [
                    Icon(icon, size: 15, color: accent),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        banner,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.3,
                          color: isError ? accent : p.pullRefreshText,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: c.dismissSyncBanner,
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: Icon(Icons.close_rounded, size: 14, color: p.timeText),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              ListenableBuilder(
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
                  final showTools =
                      c.scopeKind != ActiveScopeKind.trash &&
                      c.scopeKind != ActiveScopeKind.locked;
                  final searchHeader = Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SmartisanSearchField(
                        isDark: isDark,
                        hintText: context.tr('搜索便签'),
                        controller: _searchCtrl,
                        focusNode: _effectiveSearchFocus,
                        onChanged: c.updateSearchQuery,
                      ),
                      if (showTools &&
                          !_multiSelect &&
                          _searchFocused &&
                          c.searchQuery.trim().isEmpty &&
                          c.recentSearches.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                for (final h in c.recentSearches.take(5))
                                  GestureDetector(
                                    onTap: () {
                                      _searchCtrl.text = h;
                                      c.updateSearchQuery(h);
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? const Color(0xFF2B282A)
                                            : const Color(0xFFF3E7D2),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(color: p.dividerDark, width: .5),
                                      ),
                                      child: Text(
                                        h,
                                        style: TextStyle(fontSize: 11.5, color: p.pullRefreshText),
                                      ),
                                    ),
                                  ),
                                GestureDetector(
                                  onTap: c.clearSearchHistory,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                    child: Text(
                                      context.tr('清空历史'),
                                      style: TextStyle(fontSize: 11, color: p.timeText),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  );
                  return _buildNotesList(c, p, searchHeader);
                },
              ),
            ),
          ),
              Positioned(
                bottom: 22 + MediaQuery.paddingOf(context).bottom,
                left: 16,
                right: 16,
                child: ValueListenableBuilder<String?>(
                  valueListenable: c.syncBannerNotifier,
                  builder: (ctx, banner, _) {
                    final showTransient =
                        banner != null && !_pullRefreshing && !_isPersistentSyncBanner(banner);
                    final isLocalHint = banner != null && banner.startsWith('当前仅保存');
                    final isWorking = banner == '正在同步…';
                    final accent = isLocalHint || isWorking
                        ? p.pullRefreshText
                        : (isDark ? const Color(0xFF9AC68E) : const Color(0xFF537B46));
                    return AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      reverseDuration: const Duration(milliseconds: 160),
                      switchInCurve: SmartisanMotion.decelerateQuint,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0, 0.22),
                            end: Offset.zero,
                          ).animate(anim),
                          child: child,
                        ),
                      ),
                      child: !showTransient
                          ? const SizedBox.shrink(key: ValueKey('sync_pill_none'))
                          : Center(
                              key: ValueKey('sync_pill_$banner'),
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: c.dismissSyncBanner,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? const Color(0xF22B292B)
                                        : const Color(0xF7FBF4E6),
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(color: p.dividerDark, width: 0.7),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.10),
                                        blurRadius: 10,
                                        offset: const Offset(0, 3),
                                      ),
                                    ],
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        isWorking
                                            ? Icons.sync_rounded
                                            : isLocalHint
                                            ? Icons.info_outline_rounded
                                            : Icons.check_circle_outline_rounded,
                                        size: 14.5,
                                        color: accent,
                                      ),
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: Text(
                                          banner,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            height: 1.25,
                                            color: p.pullRefreshText,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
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
            onOpenTodos: widget.onOpenTodos,
            onOpenCalendar: widget.onOpenCalendar,
            onOpenTags: () async {
              final tag = await showTagsBrowserSheet(context, c, p);
              if (tag != null && mounted) {
                await c.selectScope(ActiveScopeKind.tag, tag: tag);
              }
            },
          ),
      ],
    );
  }

  Future<void> _openNoteWithSearchContext(NoteSummaryModel note) async {
    final q = widget.controller.searchQuery.trim();
    if (q.isNotEmpty) {
      await widget.controller.recordSearchHistory(q);
      if (widget.onOpenNoteFromSearch != null) {
        widget.onOpenNoteFromSearch!(note, q);
        return;
      }
    }
    widget.onOpenNote(note);
  }

  void _exitMultiSelect() {
    if (widget.controller.batchSelectNotifier.value) {
      widget.controller.batchSelectNotifier.value = false;
    }
    if (mounted) {
      setState(() {
        _multiSelect = false;
        _selectedIds.clear();
      });
    }
  }

  Future<void> _runBatchMove(AppController c, SmartisanPalette p) async {
    if (_selectedIds.isEmpty) return;
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'batch_move_folder',
      barrierColor: Colors.black.withValues(alpha: p.isDark ? 0.50 : 0.28),
      transitionDuration: SmartisanMotion.popupEnter,
      pageBuilder: (ctx, _, _) => MoveFolderPopover(
        isDark: p.isDark,
        folders: c.folders,
        currentFolderId: null,
        onSelect: (targetFolderId) async {
          Navigator.pop(ctx);
          final ids = _selectedIds.toList();
          await c.batchUpdateNotes(ids, folderId: targetFolderId, updateFolder: true);
          if (mounted) {
            _exitMultiSelect();
            showSmartisanToast(context, '已移动 ${ids.length} 篇便签');
          }
        },
      ),
      transitionBuilder: (ctx, anim, _, child) {
        final curved = CurvedAnimation(parent: anim, curve: SmartisanMotion.decelerateQuint);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  Widget _buildBatchMultiSelectView(AppController c, SmartisanPalette p) {
    final isDark = p.isDark;
    final accent = isDark ? const Color(0xFFD1AF85) : p.titleBarColor;
    final items = c.notes;
    final allSelected = items.isNotEmpty && _selectedIds.length == items.length;
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF282628) : const Color(0xFFF6ECDA),
            border: Border(bottom: BorderSide(color: p.dividerDark, width: .6)),
          ),
          child: Row(
            children: [
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: accent,
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: () => setState(() {
                  if (allSelected) {
                    _selectedIds.clear();
                  } else {
                    _selectedIds.addAll(items.map((e) => e.id));
                  }
                }),
                child: Text(context.tr(allSelected ? '取消全选' : '全选')),
              ),
              Expanded(
                child: Text(
                  context.english
                      ? '${_selectedIds.length} selected'
                      : '已选 ${_selectedIds.length} 篇',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: p.listTitle, fontWeight: FontWeight.w600),
                ),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: p.quoteText,
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: _exitMultiSelect,
                child: Text(context.tr('完成')),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(10),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(height: 6),
            itemBuilder: (_, i) {
              final n = items[i];
              final checked = _selectedIds.contains(n.id);
              return Material(
                color: isDark ? const Color(0xFF232123) : const Color(0xFFFFFCF6),
                borderRadius: BorderRadius.circular(9),
                child: InkWell(
                  borderRadius: BorderRadius.circular(9),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      if (!checked) {
                        _selectedIds.add(n.id);
                      } else {
                        _selectedIds.remove(n.id);
                      }
                    });
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: checked ? accent : p.dividerDark,
                        width: checked ? 1.1 : .6,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          checked
                              ? Icons.check_circle_rounded
                              : Icons.radio_button_unchecked_rounded,
                          size: 20,
                          color: checked ? accent : p.timeText,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                n.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600,
                                  color: p.listTitle,
                                ),
                              ),
                              if (n.excerpt.isNotEmpty)
                                Text(
                                  n.excerpt,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 12, color: p.timeText),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        Container(
          padding: EdgeInsets.fromLTRB(8, 6, 8, 6 + MediaQuery.paddingOf(context).bottom),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF222022) : const Color(0xFFF6ECDA),
            border: Border(top: BorderSide(color: p.dividerDark, width: .7)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _BatchActionBtn(
                icon: Icons.drive_file_move_outlined,
                label: '移动',
                color: p.listTitle,
                enabled: _selectedIds.isNotEmpty,
                onTap: () => _runBatchMove(c, p),
              ),
              _BatchActionBtn(
                icon: Icons.push_pin_outlined,
                label: '置顶',
                color: p.listTitle,
                enabled: _selectedIds.isNotEmpty,
                onTap: () async {
                  final ids = _selectedIds.toList();
                  await c.batchUpdateNotes(ids, isPinned: true);
                  if (mounted) {
                    _exitMultiSelect();
                    showSmartisanToast(context, '已批量置顶 ${ids.length} 篇便签');
                  }
                },
              ),
              _BatchActionBtn(
                icon: Icons.star_outline_rounded,
                label: '标星',
                color: p.listTitle,
                enabled: _selectedIds.isNotEmpty,
                onTap: () async {
                  final ids = _selectedIds.toList();
                  await c.batchUpdateNotes(ids, isStarred: true);
                  if (mounted) {
                    _exitMultiSelect();
                    showSmartisanToast(context, '已批量标星 ${ids.length} 篇便签');
                  }
                },
              ),
              _BatchActionBtn(
                icon: Icons.merge_type_rounded,
                label: '合并',
                color: accent,
                enabled: _selectedIds.length >= 2,
                onTap: () async {
                  try {
                    final merged = await c.mergeSelectedNotes(_selectedIds.toList());
                    if (mounted) {
                      _exitMultiSelect();
                      showSmartisanToast(context, '已合并为新便签');
                      widget.onOpenNote(
                        c.notes.where((n) => n.id == merged.id).firstOrNull ??
                            NoteSummaryModel.fromJson({
                              'id': merged.id,
                              'title': merged.title,
                              'excerpt': merged.excerpt,
                            }),
                      );
                    }
                  } catch (e) {
                    if (mounted) {
                      showSmartisanToast(context, e is StateError ? e.message : '合并失败');
                    }
                  }
                },
              ),
              _BatchActionBtn(
                icon: Icons.delete_outline_rounded,
                label: '删除',
                color: p.warningRed,
                enabled: _selectedIds.isNotEmpty,
                onTap: () async {
                  final ids = _selectedIds.toList();
                  await c.batchUpdateNotes(ids, softDelete: true);
                  if (mounted) {
                    _exitMultiSelect();
                    showSmartisanToast(context, '已将 ${ids.length} 篇便签移入回收站');
                  }
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAlternateDensityList(
    AppController c,
    SmartisanPalette p,
    Widget searchHeader,
    List<NoteSummaryModel> items,
  ) {
    final isDark = p.isDark;
    final accent = isDark ? const Color(0xFFD1AF85) : p.titleBarColor;
    final selectedId = widget.isSplitPane ? c.selectedNoteIdNotifier.value : null;
    if (c.listDensity == NoteListDensity.grid) {
      return CustomScrollView(
        physics: const SmartisanListPhysics(parent: AlwaysScrollableScrollPhysics()),
        slivers: [
          SliverToBoxAdapter(child: searchHeader),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 24),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 0.92,
              ),
              delegate: SliverChildBuilderDelegate((_, i) {
                final n = items[i];
                final active = n.id == selectedId;
                return Material(
                  color: isDark ? const Color(0xFF232123) : const Color(0xFFFFFCF6),
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => _openNoteWithSearchContext(n),
                    child: Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: active ? accent : p.dividerDark,
                          width: active ? 1.2 : .7,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              if (n.isPinned)
                                Padding(
                                  padding: const EdgeInsets.only(right: 4),
                                  child: Icon(Icons.push_pin_rounded, size: 12, color: accent),
                                ),
                              Expanded(
                                child: Text(
                                  n.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: p.listTitle,
                                  ),
                                ),
                              ),
                              if (n.isStarred)
                                Icon(Icons.star_rounded, size: 13, color: p.favStar),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Expanded(
                            child: Text(
                              n.isLocked ? context.tr('正文已加密') : n.excerpt,
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: p.quoteText, height: 1.45),
                            ),
                          ),
                          Row(
                            children: [
                              Text(
                                DateFormat('M/d').format(n.updatedAt.toLocal()),
                                style: TextStyle(fontSize: 10.5, color: p.timeText),
                              ),
                              const Spacer(),
                              if (n.checklistTotal > 0)
                                Text(
                                  '✓ ${n.checklistDone}/${n.checklistTotal}',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: accent,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }, childCount: items.length),
            ),
          ),
        ],
      );
    }

    // Compact single-line list density
    return ListView.builder(
      physics: const SmartisanListPhysics(parent: AlwaysScrollableScrollPhysics()),
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: items.length + 1,
      itemBuilder: (_, idx) {
        if (idx == 0) return searchHeader;
        final n = items[idx - 1];
        final active = n.id == selectedId;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2.5),
          child: Material(
            color: active
                ? accent.withValues(alpha: isDark ? .18 : .11)
                : (isDark ? const Color(0xFF232123) : const Color(0xFFFFFCF6)),
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => _openNoteWithSearchContext(n),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: active ? accent : p.dividerDark,
                    width: active ? 1.0 : .6,
                  ),
                ),
                child: Row(
                  children: [
                    if (n.isPinned)
                      Padding(
                        padding: const EdgeInsets.only(right: 5),
                        child: Icon(Icons.push_pin_rounded, size: 13, color: accent),
                      ),
                    Expanded(
                      child: Text(
                        n.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: p.listTitle,
                        ),
                      ),
                    ),
                    if (n.checklistTotal > 0) ...[
                      const SizedBox(width: 6),
                      Text(
                        '${n.checklistDone}/${n.checklistTotal}',
                        style: TextStyle(
                          fontSize: 11,
                          color: accent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    if (n.hasImages) ...[
                      const SizedBox(width: 5),
                      Icon(Icons.image_outlined, size: 13, color: p.timeText),
                    ],
                    if (n.isStarred) ...[
                      const SizedBox(width: 5),
                      Icon(Icons.star_rounded, size: 13, color: p.favStar),
                    ],
                    const SizedBox(width: 8),
                    Text(
                      DateFormat('M/d').format(n.updatedAt.toLocal()),
                      style: TextStyle(fontSize: 11, color: p.timeText),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildNotesList(AppController c, SmartisanPalette p, Widget searchHeader) {
    final isTrash = c.scopeKind == ActiveScopeKind.trash;
    final isSearching = !isTrash && c.searchQuery.trim().isNotEmpty;
    if (_multiSelect && !isTrash && c.scopeKind != ActiveScopeKind.locked) {
      return _buildBatchMultiSelectView(c, p);
    }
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

    final displayNotes = isSearching ? c.searchHits.map((hit) => hit.note).toList() : c.notes;
    if (!isTrash &&
        c.scopeKind != ActiveScopeKind.locked &&
        c.listDensity != NoteListDensity.classic &&
        displayNotes.isNotEmpty) {
      return _buildAlternateDensityList(c, p, searchHeader, displayNotes);
    }

    return SmartisanDragSwipeList(
      key: ValueKey((c.scopeKind, c.activeFolderId, c.activeTag)),
      compact: widget.isSplitPane,
      header: isTrash || c.scopeKind == ActiveScopeKind.locked ? const SizedBox.shrink() : searchHeader,
      selectedNoteId: widget.isSplitPane && !isTrash ? c.selectedNoteIdNotifier.value : null,
      onBeforeChange: widget.onBeforeChange,
      notes: displayNotes,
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
          _openNoteWithSearchContext(note);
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

class _BatchActionBtn extends StatelessWidget {
  const _BatchActionBtn({
    required this.icon,
    required this.label,
    required this.color,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = enabled ? color : color.withValues(alpha: .35);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: enabled ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 19, color: fg),
            const SizedBox(height: 2),
            Text(context.tr(label), style: TextStyle(fontSize: 11, color: fg)),
          ],
        ),
      ),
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
    this.doneLabel,
  });

  final SmartisanPalette palette;
  final double progress;
  final bool refreshing;
  final bool canSync;
  final bool armed;
  final Animation<double> syncAnim;
  final String? doneLabel;

  @override
  Widget build(BuildContext context) {
    final action = canSync ? '同步' : '刷新';
    final label = refreshing
        ? (canSync ? '正在同步便签…' : '正在刷新…')
        : (armed ? '松开即可$action' : '下拉即可$action');
    final checkColor = palette.isDark ? const Color(0xFF9AC68E) : const Color(0xFF537B46);
    return SizedBox(
      height: SmartisanMetrics.pullSyncHeaderHeight,
      child: Opacity(
        opacity: progress,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          switchInCurve: SmartisanMotion.decelerateQuint,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.94, end: 1.0).animate(anim),
              child: child,
            ),
          ),
          child: doneLabel != null
              ? Padding(
                  key: ValueKey('pull_done_$doneLabel'),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.check_circle_outline_rounded, size: 17, color: checkColor),
                      const SizedBox(width: 7),
                      Flexible(
                        child: Text(
                          doneLabel!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14.5, color: palette.pullRefreshText),
                        ),
                      ),
                    ],
                  ),
                )
              : Row(
                  key: const ValueKey('pull_active'),
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    RotationTransition(
                      turns: refreshing ? syncAnim : const AlwaysStoppedAnimation(0.0),
                      child: CustomPaint(
                        size: const Size(30, 60),
                        painter: _RefreshArrows(
                          refreshing ? 1 : progress,
                          palette.pullRefreshText,
                        ),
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
