import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'animations/smartisan_transitions.dart';
import 'bridge/rust_bridge.dart';
import 'features/editor/note_editor_page.dart';
import 'features/folders/folder_popover.dart';
import 'features/notes_list/notes_list_page.dart';
import 'features/settings/settings_page.dart';
import 'models/models.dart';
import 'state/app_controller.dart';
import 'theme/smartisan_assets.dart';
import 'theme/smartisan_theme.dart';
import 'widgets/smartisan_app_bar.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SmartisanNotesNeoApp());
}

class SmartisanNotesNeoApp extends StatefulWidget {
  const SmartisanNotesNeoApp({super.key});

  @override
  State<SmartisanNotesNeoApp> createState() => _SmartisanNotesNeoAppState();
}

class _SmartisanNotesNeoAppState extends State<SmartisanNotesNeoApp> {
  final AppController _controller = AppController();
  String? _bootError;
  bool _precached = false;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    try {
      await _controller.init();
    } catch (e) {
      if (mounted) setState(() => _bootError = e.toString());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_precached) {
      _precached = true;
      for (final provider in SmartisanAssets.preloadProviders(false)) {
        precacheImage(provider, context);
      }
      for (final provider in SmartisanAssets.preloadProviders(true)) {
        precacheImage(provider, context);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: _controller.themeRevision,
      builder: (ctx, _, __) {
        final lightPalette = SmartisanPalette.resolve(
          isDark: false,
          paperStyle: _controller.lightPaperStyle,
        );
        final darkPalette = SmartisanPalette.resolve(isDark: true);
        final mode = switch (_controller.themePref) {
          AppThemePreference.light => ThemeMode.light,
          AppThemePreference.dark => ThemeMode.dark,
          AppThemePreference.system => ThemeMode.system,
        };

        return MaterialApp(
          title: '锤子便签',
          debugShowCheckedModeBanner: false,
          themeMode: mode,
          theme: buildSmartisanThemeData(lightPalette, fontScale: _controller.fontScale),
          darkTheme: buildSmartisanThemeData(darkPalette, fontScale: _controller.fontScale),
          home: ValueListenableBuilder<bool>(
            valueListenable: _controller.readyNotifier,
            builder: (ctx, ready, _) {
              final palette = _controller.paletteFor(ctx);
              if (_bootError != null) {
                return _BootErrorView(error: _bootError!, palette: palette, onRetry: _boot);
              }
              if (!ready) {
                return Scaffold(
                  backgroundColor: palette.windowBg,
                  body: const SizedBox.expand(),
                );
              }
              return _WorkspaceShell(controller: _controller);
            },
          ),
        );
      },
    );
  }
}

class _BootErrorView extends StatelessWidget {
  const _BootErrorView({
    required this.error,
    required this.palette,
    required this.onRetry,
  });

  final String error;
  final SmartisanPalette palette;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: palette.windowBg,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline_rounded, size: 44, color: palette.warningRed),
              const SizedBox(height: 12),
              Text('核心引擎启动失败', style: TextStyle(color: palette.listTitle, fontSize: 17)),
              const SizedBox(height: 8),
              Text(error, textAlign: TextAlign.center, style: TextStyle(color: palette.timeText)),
              const SizedBox(height: 16),
              FilledButton(onPressed: onRetry, child: const Text('重试')),
            ],
          ),
        ),
      ),
    );
  }
}

class _WorkspaceShell extends StatefulWidget {
  const _WorkspaceShell({required this.controller});

  final AppController controller;

  @override
  State<_WorkspaceShell> createState() => _WorkspaceShellState();
}

class _WorkspaceShellState extends State<_WorkspaceShell> with TickerProviderStateMixin {
  late final AnimationController _detailTransitCtrl;
  late final AnimationController _popoverAnim;
  final NoteEditorHandle _editorHandle = NoteEditorHandle();

  String? _activeDetailNoteId;
  Future<NoteDetailModel?>? _activeDetailPrefetch;
  bool _activeDetailIsNew = false;
  bool _detailOpen = false;
  bool _draggingDetailBack = false;
  bool _folderPopoverOpen = false;

  @override
  void initState() {
    super.initState();
    _detailTransitCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 450),
      reverseDuration: const Duration(milliseconds: 300),
    );
    _popoverAnim = AnimationController(
      vsync: this,
      duration: SmartisanMotion.popupEnter,
      reverseDuration: SmartisanMotion.popupExit,
    );
  }

  @override
  void dispose() {
    _detailTransitCtrl.dispose();
    _popoverAnim.dispose();
    _editorHandle.dispose();
    super.dispose();
  }

  void _openNoteMobile(String noteId, {bool isNewNote = false}) {
    FocusScope.of(context).unfocus();
    widget.controller.selectedNoteIdNotifier.value = noteId;
    _editorHandle.barState.value = const NoteEditorBarState();
    if (_folderPopoverOpen) {
      _popoverAnim.reverse();
      _folderPopoverOpen = false;
    }
    setState(() {
      _activeDetailNoteId = noteId;
      _activeDetailPrefetch = RustCore.instance.getNote(noteId);
      _activeDetailIsNew = isNewNote;
      _detailOpen = true;
    });
    _detailTransitCtrl.forward(from: 0);
  }

  Future<void> _closeNoteMobile() async {
    if (!_detailOpen) return;
    await _editorHandle.prepareClose();
    if (!mounted) return;
    setState(() => _detailOpen = false);
    await _detailTransitCtrl.reverse();
    if (mounted && !_detailOpen) {
      setState(() {
        _activeDetailNoteId = null;
        _activeDetailPrefetch = null;
        _activeDetailIsNew = false;
      });
    }
  }

  Future<void> _createAndOpen({required bool isWide}) async {
    final created = await widget.controller.createNewNote();
    if (!mounted) return;
    if (isWide) {
      widget.controller.selectedNoteIdNotifier.value = created.id;
    } else {
      _openNoteMobile(created.id, isNewNote: true);
    }
  }

  void _openSettings() {
    FocusScope.of(context).unfocus();
    if (_folderPopoverOpen) {
      _popoverAnim.reverse();
      setState(() => _folderPopoverOpen = false);
    }
    Navigator.of(context).push(
      SmartisanPaperRoute<void>(
        builder: (_) => SettingsPage(controller: widget.controller),
      ),
    );
  }

  void _toggleFolderPopover() {
    FocusScope.of(context).unfocus();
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
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (name != null && name.isNotEmpty) {
      await widget.controller.createFolder(name);
    }
  }

  Future<void> _showRenameFolderDialog(FolderModel folder) async {
    final textCtrl = TextEditingController(text: folder.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重命名文件夹'),
        content: TextField(
          controller: textCtrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '输入新名称'),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, textCtrl.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (name != null && name.isNotEmpty) {
      await widget.controller.renameFolder(folder.id, name);
    }
  }

  Future<void> _confirmDeleteFolder(FolderModel folder) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('删除「${folder.name}」？'),
        content: const Text('文件夹内的便签将保留在「全部便签」中。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.controller.deleteFolder(folder.id);
    }
  }

  Future<void> _confirmEmptyTrash() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空回收站？'),
        content: const Text('回收站中的所有便签将被永久删除，无法恢复。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.controller.emptyTrash();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.paletteFor(context);
    final isWide = MediaQuery.sizeOf(context).width >= 820;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyN, meta: true): () =>
            _createAndOpen(isWide: isWide),
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () =>
            _createAndOpen(isWide: isWide),
      },
      child: Focus(
        autofocus: true,
        child: isWide ? _buildDesktopSplit(p) : _buildMobileAuthentic(p),
      ),
    );
  }

  Widget _buildMobileAuthentic(SmartisanPalette p) {
    final c = widget.controller;
    final isDark = p.isDark;

    return PopScope(
      canPop: !_detailOpen && !_folderPopoverOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_folderPopoverOpen) {
          _toggleFolderPopover();
        } else if (_detailOpen) {
          _closeNoteMobile();
        }
      },
      child: Scaffold(
        backgroundColor: p.windowBg,
        body: Stack(
          children: [
            SmartisanWoodBackground(
              isDark: isDark,
              child: Column(
                children: [
                  _buildSharedTitleBar(c, p),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (ctx, box) {
                        final w = box.maxWidth;
                        return AnimatedBuilder(
                          animation: _detailTransitCtrl,
                          builder: (ctx, _) {
                            final v = _detailTransitCtrl.value;
                            final isReversing =
                                _detailTransitCtrl.status == AnimationStatus.reverse;

                            double slideT;
                            double detailScale;
                            if (_draggingDetailBack) {
                              slideT = v;
                              detailScale = 0.96 + 0.04 * slideT;
                            } else if (isReversing) {
                              slideT = 1.0 - SmartisanMotion.decelerateQuint.transform(1.0 - v);
                              detailScale = 0.96 + 0.04 * slideT;
                            } else {
                              final rawSlide = (v / 0.67).clamp(0.0, 1.0);
                              slideT = Curves.easeInOutCubic.transform(rawSlide);
                              final rawScale = ((v - 0.67) / 0.33).clamp(0.0, 1.0);
                              detailScale =
                                  0.933 + 0.067 * SmartisanMotion.decelerateQuint.transform(rawScale);
                            }

                            final showList = slideT < 0.999 || _activeDetailNoteId == null;
                            final showDetail =
                                _activeDetailNoteId != null && (_detailOpen || v > 0.001);

                            return Stack(
                              clipBehavior: Clip.hardEdge,
                              children: [
                                if (showList)
                                  Transform.translate(
                                    offset: Offset(-slideT * w, 0),
                                    child: IgnorePointer(
                                      ignoring: _detailOpen,
                                      child: NotesListView(
                                        controller: c,
                                        palette: p,
                                        externalTitleBar: true,
                                        onOpenNote: (NoteSummaryModel n) => _openNoteMobile(n.id),
                                        onCreateNote: () => _createAndOpen(isWide: false),
                                        onOpenSettings: _openSettings,
                                      ),
                                    ),
                                  ),
                                if (showDetail)
                                  Transform.translate(
                                    offset: Offset((1.0 - slideT) * w, 0),
                                    child: Transform.scale(
                                      scale: detailScale,
                                      alignment: Alignment.center,
                                      child: NoteEditorPage(
                                        key: ValueKey(_activeDetailNoteId),
                                        controller: c,
                                        noteId: _activeDetailNoteId!,
                                        prefetchedNote: _activeDetailPrefetch,
                                        externalTitleBar: true,
                                        isNewNote: _activeDetailIsNew,
                                        handle: _editorHandle,
                                        onRequestClose: _closeNoteMobile,
                                        onOpenLinkedNote: (id) => _openNoteMobile(id),
                                      ),
                                    ),
                                  ),
                                if (_detailOpen)
                                  Positioned(
                                    left: 0,
                                    top: 0,
                                    bottom: 0,
                                    width: 22,
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.translucent,
                                      onHorizontalDragStart: (_) {
                                        if (_editorHandle.barState.value.editing) return;
                                        setState(() => _draggingDetailBack = true);
                                      },
                                      onHorizontalDragUpdate: (details) {
                                        if (!_draggingDetailBack || w <= 0) return;
                                        _detailTransitCtrl.value =
                                            (_detailTransitCtrl.value - details.delta.dx / w)
                                                .clamp(0.0, 1.0);
                                      },
                                      onHorizontalDragEnd: (details) {
                                        if (!_draggingDetailBack) return;
                                        final shouldClose = _detailTransitCtrl.value < 0.68 ||
                                            (details.primaryVelocity ?? 0) > 360;
                                        setState(() => _draggingDetailBack = false);
                                        if (shouldClose) {
                                          _closeNoteMobile();
                                        } else {
                                          _detailTransitCtrl.forward();
                                        }
                                      },
                                      onHorizontalDragCancel: () {
                                        if (!_draggingDetailBack) return;
                                        setState(() => _draggingDetailBack = false);
                                        _detailTransitCtrl.forward();
                                      },
                                    ),
                                  ),
                              ],
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            if (_folderPopoverOpen && !_detailOpen)
              FolderPopoverPanel(
                controller: c,
                palette: p,
                animation: _popoverAnim,
                onClose: _toggleFolderPopover,
                onCreateFolder: _showCreateFolderDialog,
                onRenameFolder: _showRenameFolderDialog,
                onDeleteFolder: _confirmDeleteFolder,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSharedTitleBar(AppController c, SmartisanPalette p) {
    final isDark = p.isDark;
    return ValueListenableBuilder<int>(
      valueListenable: c.listRevision,
      builder: (ctx, _, __) {
        return ValueListenableBuilder<NoteEditorBarState>(
          valueListenable: _editorHandle.barState,
          builder: (ctx, ed, _) {
            return SmartisanTitleBar(
              palette: p,
              title: _detailOpen ? '' : c.currentScopeTitle,
              showDropdownArrow: !_detailOpen,
              dropdownExpanded: _folderPopoverOpen,
              onTitleTap: _detailOpen ? null : _toggleFolderPopover,
              leading: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: _detailOpen
                    ? Row(
                        key: ValueKey('detail_lead_${ed.editing}'),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SmartisanTitleBarIconButton(
                            isDark: isDark,
                            assetKey: 'btn_back',
                            tooltip: '返回',
                            onTap: _closeNoteMobile,
                          ),
                          if (ed.editing) ...[
                            const SizedBox(width: 8),
                            SmartisanUndoRedoButton(
                              isDark: isDark,
                              isRedo: false,
                              enabled: ed.canUndo,
                              tooltip: '撤销',
                              onTap: _editorHandle.undo,
                            ),
                            const SizedBox(width: 8),
                            SmartisanUndoRedoButton(
                              isDark: isDark,
                              isRedo: true,
                              enabled: ed.canRedo,
                              tooltip: '重做',
                              onTap: _editorHandle.redo,
                            ),
                          ],
                        ],
                      )
                    : SmartisanTitleBarIconButton(
                        key: const ValueKey('list_settings'),
                        isDark: isDark,
                        assetKey: 'btn_settings',
                        tooltip: '设置',
                        onTap: _openSettings,
                      ),
              ),
              trailing: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: _detailOpen
                    ? (!ed.ready || ed.isLocked
                        ? const SizedBox(key: ValueKey('detail_empty'), width: 1)
                        : ed.isTrash
                            ? Row(
                                key: const ValueKey('detail_trash'),
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SmartisanTitleBarIconButton(
                                    isDark: isDark,
                                    assetKey: 'btn_delete',
                                    tooltip: '彻底删除',
                                    onTap: _editorHandle.purge,
                                  ),
                                  const SizedBox(width: 8),
                                  SmartisanTitleBarIconButton(
                                    isDark: isDark,
                                    assetKey: 'btn_restore',
                                    tooltip: '恢复便签',
                                    onTap: _editorHandle.restore,
                                  ),
                                ],
                              )
                            : ed.editing
                                ? Row(
                                    key: const ValueKey('detail_edit'),
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      SmartisanTitleBarIconButton(
                                        isDark: isDark,
                                        assetKey: 'btn_ai',
                                        tooltip: 'AI 写作助手',
                                        onTap: _editorHandle.openAi,
                                      ),
                                      const SizedBox(width: 8),
                                      SmartisanTitleBarIconButton(
                                        isDark: isDark,
                                        assetKey: 'btn_pic',
                                        tooltip: '插入图片',
                                        onTap: _editorHandle.pickImage,
                                      ),
                                      const SizedBox(width: 8),
                                      SmartisanTitleBarIconButton(
                                        isDark: isDark,
                                        assetKey: 'btn_save',
                                        tooltip: '完成',
                                        onTap: _editorHandle.doneEdit,
                                      ),
                                    ],
                                  )
                                : Row(
                                    key: const ValueKey('detail_view'),
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      SmartisanTitleBarIconButton(
                                        isDark: isDark,
                                        assetKey: 'btn_ai',
                                        tooltip: 'AI 写作助手',
                                        onTap: _editorHandle.openAi,
                                      ),
                                      const SizedBox(width: 8),
                                      SmartisanTrashAnimButton(
                                        isDark: isDark,
                                        onDeleteConfirmed: _editorHandle.softDelete,
                                      ),
                                      const SizedBox(width: 8),
                                      SmartisanTitleBarIconButton(
                                        isDark: isDark,
                                        assetKey: 'btn_share',
                                        tooltip: '以图片形式分享',
                                        onTap: _editorHandle.openShare,
                                      ),
                                    ],
                                  ))
                    : (c.scopeKind == ActiveScopeKind.trash
                        ? SmartisanTitleBarIconButton(
                            key: const ValueKey('list_clear_trash'),
                            isDark: isDark,
                            assetKey: 'btn_delete',
                            enabled: c.notes.isNotEmpty,
                            tooltip: '清空回收站',
                            onTap: _confirmEmptyTrash,
                          )
                        : Row(
                            key: const ValueKey('list_actions'),
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SmartisanTitleBarIconButton(
                                isDark: isDark,
                                assetKey: c.sortBy == 'manual' ? 'btn_sort_down' : 'btn_sort_up',
                                tooltip: '切换排序',
                                onTap: () async {
                                  await c.toggleSortOrder();
                                  if (!ctx.mounted) return;
                                  final label = switch (c.sortBy) {
                                    'updated_desc' => '已按修改时间排序',
                                    'created_desc' => '已按创建时间排序',
                                    _ => '已切换为手动排序（长按拖拽）',
                                  };
                                  ScaffoldMessenger.of(ctx).clearSnackBars();
                                  ScaffoldMessenger.of(ctx).showSnackBar(
                                    SnackBar(
                                      content: Text(label),
                                      duration: const Duration(seconds: 1),
                                    ),
                                  );
                                },
                              ),
                              const SizedBox(width: 8),
                              SmartisanTitleBarIconButton(
                                isDark: isDark,
                                assetKey: 'btn_create',
                                tooltip: '新建便签',
                                onTap: () => _createAndOpen(isWide: false),
                              ),
                            ],
                          )),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildDesktopSplit(SmartisanPalette p) {
    final c = widget.controller;
    return Scaffold(
      body: Row(
        children: [
          SizedBox(
            width: 360,
            child: NotesListView(
              controller: c,
              palette: p,
              onOpenNote: (n) => c.selectedNoteIdNotifier.value = n.id,
              onCreateNote: () => _createAndOpen(isWide: true),
              onOpenSettings: _openSettings,
            ),
          ),
          VerticalDivider(width: 1, color: p.dividerDark),
          Expanded(
            child: ValueListenableBuilder<String?>(
              valueListenable: c.selectedNoteIdNotifier,
              builder: (ctx, noteId, _) {
                if (noteId == null) {
                  return Center(child: Text('选择或新建一篇便签', style: TextStyle(color: p.timeText)));
                }
                return NoteEditorPage(
                  key: ValueKey(noteId),
                  controller: c,
                  noteId: noteId,
                  embedded: true,
                  onOpenLinkedNote: (id) => c.selectedNoteIdNotifier.value = id,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
