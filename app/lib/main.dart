import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'l10n/strings.dart';

import 'animations/smartisan_transitions.dart';

import 'features/ai_assistant/ai_dialogue.dart';
import 'features/ai_assistant/ai_sources.dart';
import 'features/editor/note_editor_page.dart';
import 'features/folders/folder_name_dialog.dart';
import 'features/folders/folder_popover.dart';
import 'features/notes_list/notes_list_page.dart';
import 'features/settings/settings_page.dart';
import 'models/models.dart';
import 'state/app_controller.dart';
import 'theme/smartisan_assets.dart';
import 'theme/smartisan_theme.dart';
import 'widgets/smartisan_app_bar.dart';
import 'widgets/smartisan_dialogs.dart';
import 'widgets/smartisan_pin_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SmartisanNotesNeoApp());
}

class SmartisanNotesNeoApp extends StatefulWidget {
  const SmartisanNotesNeoApp({super.key, this.dataDirectory});

  final String? dataDirectory;

  @override
  State<SmartisanNotesNeoApp> createState() => _SmartisanNotesNeoAppState();
}

class _SmartisanNotesNeoAppState extends State<SmartisanNotesNeoApp> with WidgetsBindingObserver {
  final AppController _controller = AppController();
  String? _bootError;
  bool _precached = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _boot();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused) {
      _controller.lockAppIfEnabled();
    }
    if (state == AppLifecycleState.resumed) _controller.syncOnResume();
  }

  Future<void> _boot() async {
    if (_bootError != null) setState(() => _bootError = null);
    try {
      await _controller.init(overrideDataDir: widget.dataDirectory);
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
    WidgetsBinding.instance.removeObserver(this);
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
          onGenerateTitle: (context) => context.tr('锤子便签'),
          locale: _controller.locale,
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: const [NotesLanguage(), ...GlobalMaterialLocalizations.delegates],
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
                return Scaffold(backgroundColor: palette.windowBg, body: const SizedBox.expand());
              }
              return _WorkspaceShell(controller: _controller);
            },
          ),
          builder: (context, navigator) => ValueListenableBuilder<bool>(
            valueListenable: _controller.appLockedNotifier,
            child: navigator,
            builder: (ctx, locked, content) {
              final dark = Theme.of(ctx).brightness == Brightness.dark;
              return AnnotatedRegion<SystemUiOverlayStyle>(
                value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
                  statusBarColor: Colors.transparent,
                  systemNavigationBarColor: Colors.transparent,
                  systemNavigationBarDividerColor: Colors.transparent,
                  systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
                  systemNavigationBarContrastEnforced: false,
                  systemStatusBarContrastEnforced: false,
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ExcludeFocus(
                      excluding: locked,
                      child: Offstage(offstage: locked, child: content),
                    ),
                    if (locked)
                      Navigator(
                        onGenerateRoute: (_) => MaterialPageRoute<void>(
                          builder: (_) => SmartisanPinPage(
                            key: const ValueKey('app_startup_lock'),
                            controller: _controller,
                            mode: SmartisanPinMode.verify,
                            title: '输入密码',
                            allowBack: false,
                            onVerify: _controller.unlockApp,
                            onUnlocked: (_) {},
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _BootErrorView extends StatelessWidget {
  const _BootErrorView({required this.error, required this.palette, required this.onRetry});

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
              Text(
                context.tr('核心引擎启动失败'),
                style: TextStyle(color: palette.listTitle, fontSize: 17),
              ),
              const SizedBox(height: 8),
              Text(
                error,
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.timeText),
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: onRetry, child: Text(context.tr('重试'))),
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
  bool _deletingDetail = false;
  bool _detailOpen = false;
  bool _closingDetail = false;
  bool _creatingNote = false;
  bool _draggingDetailBack = false;
  bool _folderPopoverOpen = false;
  bool? _previousWide;
  final _editorKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _detailTransitCtrl = AnimationController(
      vsync: this,
      duration: SmartisanMotion.pageTransit,
      reverseDuration: SmartisanMotion.pageTransit,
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

  void _openNoteMobile(String noteId, {bool isNewNote = false, NoteDetailModel? preloadedNote}) {
    FocusScope.of(context).unfocus();
    widget.controller.selectedNoteIdNotifier.value = noteId;
    _editorHandle.barState.value = const NoteEditorBarState();
    if (_folderPopoverOpen) {
      _popoverAnim.reverse();
      _folderPopoverOpen = false;
    }
    setState(() {
      _activeDetailNoteId = noteId;
      _activeDetailPrefetch = preloadedNote != null
          ? Future.value(preloadedNote)
          : widget.controller.core.getNote(noteId);
      _activeDetailIsNew = isNewNote;
      _deletingDetail = false;
      _detailOpen = true;
    });
    _detailTransitCtrl.value = 0;
    _revealDetail();
  }

  void _cancelBackGesture() {
    if (!_draggingDetailBack) return;
    _draggingDetailBack = false;
    _revealDetail();
  }

  void _revealDetail() {
    _detailTransitCtrl.animateTo(1, curve: Curves.easeInOut);
  }

  void _startDelete() {
    setState(() => _deletingDetail = true);
    _editorHandle.startDeleteAnim();
  }

  Future<void> _confirmDelete() async {
    try {
      await _editorHandle.softDelete();
    } finally {
      if (mounted && _deletingDetail) setState(() => _deletingDetail = false);
    }
  }

  Future<void> _closeNoteMobile({bool afterDelete = false}) async {
    if (!_detailOpen || _closingDetail || (_deletingDetail && !afterDelete)) return;
    if (afterDelete) {
      // The editor has saved and removed the note. Its paper has already
      // folded into the trash, so there is no page left to slide away.
      _detailTransitCtrl.value = 0;
      setState(() {
        _deletingDetail = false;
        _detailOpen = false;
        _activeDetailNoteId = null;
        _activeDetailPrefetch = null;
        _activeDetailIsNew = false;
      });
      return;
    }
    _closingDetail = true;
    try {
      if (!await _editorHandle.prepareClose()) {
        if (mounted) _revealDetail();
        return;
      }
      if (!mounted) return;
      setState(() => _detailOpen = false);
      await _detailTransitCtrl.animateBack(0, curve: Curves.easeInOut).orCancel;
      if (mounted && !_detailOpen) {
        setState(() {
          _activeDetailNoteId = null;
          _activeDetailPrefetch = null;
          _activeDetailIsNew = false;
        });
      }
    } on TickerCanceled {
      return;
    } finally {
      _closingDetail = false;
    }
  }

  Future<void> _createAndOpen({required bool isWide}) async {
    if (_creatingNote || _closingDetail || _deletingDetail) return;
    _creatingNote = true;
    try {
      if ((isWide || _detailOpen) && !await _editorHandle.prepareClose()) return;
      if (!mounted) return;
      final created = await widget.controller.createNewNote();
      if (!mounted) return;
      if (isWide) {
        widget.controller.selectedNoteIdNotifier.value = created.id;
      } else {
        _openNoteMobile(created.id, isNewNote: true, preloadedNote: created);
      }
    } finally {
      _creatingNote = false;
    }
  }

  Future<void> _switchNote(String id, {bool wide = true}) async {
    if (_creatingNote ||
        _closingDetail ||
        id == (wide ? widget.controller.selectedNoteIdNotifier.value : _activeDetailNoteId)) {
      return;
    }
    if (!await _editorHandle.prepareClose() || !mounted) return;
    if (wide) {
      widget.controller.selectedNoteIdNotifier.value = id;
    } else {
      _openNoteMobile(id);
    }
  }

  Future<void> _openDialogue() async {
    final c = widget.controller;
    FocusScope.of(context).unfocus();
    if (_creatingNote || _closingDetail || _detailOpen) return;
    if (_previousWide == true && !await _editorHandle.prepareClose()) return;
    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (!c.hasAiConfigured) {
      await navigator.push(SmartisanPaperRoute<void>(builder: (_) => AiConfigPage(controller: c)));
      if (!mounted || !c.hasAiConfigured) return;
    }
    final docs = await navigator.push(
      SmartisanPaperRoute<List<NoteDetailModel>>(builder: (_) => AiSourcesPage(controller: c)),
    );
    if (!mounted || docs == null || c.appLockedNotifier.value) return;
    final answer = await navigator.push(
      SmartisanPaperRoute<String>(
        builder: (_) => AiDialoguePage(
          controller: c,
          source: '',
          references: docs,
          onEdited: _editorHandle.reloadIfSelected,
          applyLabel: '存为新便签',
          isSelection: false,
          canSend: () async {
            for (final doc in docs) {
              final current = await c.core.getNote(doc.id);
              if (current == null ||
                  current.isLocked ||
                  current.deletedAt != null ||
                  current.rev != doc.rev ||
                  current.content != doc.content) {
                return false;
              }
            }
            return mounted;
          },
        ),
      ),
    );
    if (!mounted || answer == null || answer.isEmpty) return;
    try {
      final created = await c.createNewNote(initialContent: answer);
      if (mounted && _previousWide != true) {
        _openNoteMobile(created.id, preloadedNote: created);
      }
    } catch (_) {
      if (mounted) showSmartisanToast(context, '保存失败，请检查本机存储空间');
    }
  }

  void _openSettings() {
    FocusScope.of(context).unfocus();
    if (_folderPopoverOpen) {
      _popoverAnim.reverse();
      setState(() => _folderPopoverOpen = false);
    }
    Navigator.of(context).push(
      SmartisanSettingsRoute<void>(builder: (_) => SettingsPage(controller: widget.controller)),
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

  Future<void> _confirmDeleteFolders(List<FolderModel> targets) async {
    if (targets.isEmpty) return;
    final isDark = widget.controller.paletteFor(context).isDark;
    final title = context.english
        ? (targets.length == 1
              ? 'Delete “${targets.first.name}”?'
              : 'Delete ${targets.length} folders?')
        : targets.length == 1
        ? '删除「${targets.first.name}」？'
        : '删除选中的 ${targets.length} 个文件夹？';
    final ok = await showSmartisanDialog(
      context: context,
      isDark: isDark,
      title: title,
      message: context.tr('文件夹内的便签将保留在「全部便签」中。'),
      confirmText: '删除',
      destructive: true,
    );
    if (ok == true) {
      await widget.controller.deleteFolders(targets.map((e) => e.id));
    }
  }

  Future<void> _confirmEmptyTrash() async {
    final isDark = widget.controller.paletteFor(context).isDark;
    final ok = await showSmartisanDialog(
      context: context,
      isDark: isDark,
      title: '清空回收站？',
      message: context.tr('回收站中的所有便签将被永久删除，无法恢复。'),
      confirmText: '清空',
      destructive: true,
    );
    if (ok == true) {
      await widget.controller.emptyTrash();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.paletteFor(context);
    final isWide = MediaQuery.sizeOf(context).width >= 820;
    if (_previousWide == true && !isWide) {
      _activeDetailNoteId = widget.controller.selectedNoteIdNotifier.value;
      _activeDetailPrefetch = null;
      _activeDetailIsNew = widget.controller.newNoteId == _activeDetailNoteId;
      _detailOpen = _activeDetailNoteId != null;
      _detailTransitCtrl.value = _detailOpen ? 1 : 0;
    }
    _previousWide = isWide;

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
              showBarShadow: !_deletingDetail,
              child: Column(
                children: [
                  IgnorePointer(ignoring: _deletingDetail, child: _buildSharedTitleBar(c, p)),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (ctx, box) {
                        final w = box.maxWidth;
                        final listView = NotesListView(
                          controller: c,
                          palette: p,
                          externalTitleBar: true,
                          onOpenNote: (NoteSummaryModel n) => _openNoteMobile(n.id),
                          onCreateNote: () => _createAndOpen(isWide: false),
                          onOpenSettings: _openSettings,
                        );
                        final editor = _activeDetailNoteId == null
                            ? null
                            : NoteEditorPage(
                                key: _editorKey,
                                controller: c,
                                noteId: _activeDetailNoteId!,
                                prefetchedNote: _activeDetailPrefetch,
                                pageEntrance: _detailTransitCtrl,
                                externalTitleBar: true,
                                isNewNote: _activeDetailIsNew,
                                handle: _editorHandle,
                                onRequestClose: () =>
                                    _closeNoteMobile(afterDelete: _deletingDetail),
                                onOpenLinkedNote: (id) => _switchNote(id, wide: false),
                              );
                        return AnimatedBuilder(
                          animation: _detailTransitCtrl,
                          builder: (ctx, _) {
                            final v = _detailTransitCtrl.value;
                            // SlidePushAnimation translates two full-width frames together.
                            return Stack(
                              clipBehavior: Clip.hardEdge,
                              children: [
                                Offstage(
                                  key: const ValueKey('mobile_list_pane'),
                                  offstage: v == 1 && editor != null,
                                  child: Transform.translate(
                                    offset: Offset(-v * w, 0),
                                    child: IgnorePointer(
                                      ignoring: _detailOpen || _closingDetail,
                                      child: RepaintBoundary(child: listView),
                                    ),
                                  ),
                                ),
                                if (editor != null)
                                  Transform.translate(
                                    key: ValueKey('mobile_detail_pane_$_activeDetailNoteId'),
                                    offset: Offset((1.0 - v) * w, 0),
                                    child: IgnorePointer(
                                      ignoring: _deletingDetail || _closingDetail,
                                      child: RepaintBoundary(child: editor),
                                    ),
                                  ),
                                if (_detailOpen)
                                  Positioned(
                                    key: const ValueKey('mobile_edge_back_gesture'),
                                    left: 0,
                                    top: 0,
                                    bottom: 0,
                                    width: 22,
                                    child: Listener(
                                      behavior: HitTestBehavior.translucent,
                                      onPointerCancel: (_) => _cancelBackGesture(),
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.translucent,
                                        onHorizontalDragStart: (_) {
                                          if (_closingDetail ||
                                              _deletingDetail ||
                                              _editorHandle.barState.value.editing) {
                                            return;
                                          }
                                          _detailTransitCtrl.stop();
                                          _draggingDetailBack = true;
                                        },
                                        onHorizontalDragUpdate: (details) {
                                          if (!_draggingDetailBack || w <= 0) return;
                                          _detailTransitCtrl.value =
                                              (_detailTransitCtrl.value - details.delta.dx / w)
                                                  .clamp(0.0, 1.0);
                                        },
                                        onHorizontalDragEnd: (details) {
                                          if (!_draggingDetailBack) return;
                                          final shouldClose = _detailTransitCtrl.value < 0.5;
                                          _draggingDetailBack = false;
                                          if (shouldClose) {
                                            _closeNoteMobile();
                                          } else {
                                            _revealDetail();
                                          }
                                        },
                                        onHorizontalDragCancel: _cancelBackGesture,
                                      ),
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
                onCreateFolder: () => showFolderNameDialog(context, c),
                onRenameFolder: (folder) => showFolderNameDialog(context, c, folder: folder),
                onDeleteFolders: _confirmDeleteFolders,
              ),
          ],
        ),
      ),
    );
  }

  static Widget _navTransition(Widget child, Animation<double> progress) {
    return FadeTransition(
      opacity: progress,
      child: SlideTransition(
        position: Tween<Offset>(begin: const Offset(0, -0.10), end: Offset.zero).animate(progress),
        child: child,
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
              title: c.scopeKind == ActiveScopeKind.folder
                  ? c.currentScopeTitle
                  : context.tr(c.currentScopeTitle),
              detailProgress: _activeDetailNoteId == null ? null : _detailTransitCtrl,
              showDropdownArrow: true,
              dropdownExpanded: _folderPopoverOpen,
              onTitleTap: _detailOpen ? null : _toggleFolderPopover,
              detailLeading: AnimatedSwitcher(
                duration: SmartisanMotion.navTransit,
                transitionBuilder: _navTransition,
                child: Row(
                  key: ValueKey('detail_lead_${ed.editing}'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SmartisanTitleBarIconButton(
                      isDark: isDark,
                      assetKey: 'btn_back',
                      tooltip: context.tr('返回'),
                      onTap: _closeNoteMobile,
                    ),
                    if (ed.editing) ...[
                      const SizedBox(width: 6),
                      SmartisanUndoRedoButton(
                        isDark: isDark,
                        isRedo: false,
                        enabled: ed.canUndo,
                        tooltip: context.tr('撤销'),
                        onTap: _editorHandle.undo,
                      ),
                      const SizedBox(width: 6),
                      SmartisanUndoRedoButton(
                        isDark: isDark,
                        isRedo: true,
                        enabled: ed.canRedo,
                        tooltip: context.tr('重做'),
                        onTap: _editorHandle.redo,
                      ),
                    ],
                  ],
                ),
              ),
              leading: ListLeadingActions(
                key: const ValueKey('list_settings'),
                controller: c,
                isDark: isDark,
                onSettings: _openSettings,
              ),
              detailTrailing: AnimatedSwitcher(
                duration: SmartisanMotion.navTransit,
                transitionBuilder: _navTransition,
                child: (!ed.ready || ed.isLocked
                    ? const SizedBox(key: ValueKey('detail_empty'), width: 1)
                    : ed.isTrash
                    ? Row(
                        key: const ValueKey('detail_trash'),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SmartisanTitleBarIconButton(
                            isDark: isDark,
                            assetKey: 'btn_delete',
                            tooltip: context.tr('彻底删除'),
                            onTap: _editorHandle.purge,
                          ),
                          const SizedBox(width: 8),
                          SmartisanTitleBarIconButton(
                            isDark: isDark,
                            assetKey: 'btn_restore',
                            tooltip: context.tr('恢复便签'),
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
                            tooltip: context.tr('AI 写作助手'),
                            onTap: _editorHandle.openAi,
                          ),
                          const SizedBox(width: 6),
                          SmartisanTitleBarIconButton(
                            isDark: isDark,
                            assetKey: 'btn_pic',
                            tooltip: context.tr('插入图片'),
                            onTap: _editorHandle.pickImage,
                          ),
                          const SizedBox(width: 6),
                          SmartisanTitleBarIconButton(
                            isDark: isDark,
                            assetKey: 'btn_save',
                            tooltip: context.tr('完成'),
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
                            tooltip: context.tr('AI 写作助手'),
                            onTap: _editorHandle.openAi,
                          ),
                          const SizedBox(width: 6),
                          SmartisanTrashAnimButton(
                            isDark: isDark,
                            onDeleteStart: _startDelete,
                            onDeleteConfirmed: _confirmDelete,
                          ),
                          const SizedBox(width: 6),
                          SmartisanTitleBarIconButton(
                            isDark: isDark,
                            assetKey: 'btn_share',
                            tooltip: context.tr('分享'),
                            onTap: _editorHandle.openShare,
                          ),
                        ],
                      )),
              ),
              trailing: (c.scopeKind == ActiveScopeKind.trash
                  ? SmartisanTitleBarIconButton(
                      key: const ValueKey('list_clear_trash'),
                      isDark: isDark,
                      assetKey: 'btn_delete',
                      enabled: c.notes.isNotEmpty,
                      tooltip: context.tr('清空回收站'),
                      onTap: _confirmEmptyTrash,
                    )
                  : Row(
                      key: const ValueKey('list_actions'),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SmartisanTitleBarIconButton(
                          isDark: isDark,
                          assetKey: 'note_list_knowledge',
                          tooltip: context.tr('AI 对话'),
                          onTap: _openDialogue,
                        ),
                        const SizedBox(width: 6),
                        SmartisanTitleBarIconButton(
                          isDark: isDark,
                          assetKey: 'btn_create',
                          tooltip: context.tr('新建便签'),
                          onTap: () => _createAndOpen(isWide: false),
                        ),
                      ],
                    )),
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
              isSplitPane: true,
              onOpenDialogue: _openDialogue,
              onBeforeChange: _editorHandle.prepareClose,
              onOpenNote: (NoteSummaryModel n) => _switchNote(n.id),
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
                  return Center(
                    child: Text(context.tr('选择或新建一篇便签'), style: TextStyle(color: p.timeText)),
                  );
                }
                return NoteEditorPage(
                  key: _editorKey,
                  controller: c,
                  noteId: noteId,
                  embedded: true,
                  handle: _editorHandle,
                  isNewNote: c.newNoteId == noteId,
                  onOpenLinkedNote: _switchNote,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
