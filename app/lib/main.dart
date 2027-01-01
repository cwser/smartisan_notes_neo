import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'l10n/strings.dart';

import 'animations/smartisan_transitions.dart';

import 'features/ai_assistant/ai_dialogue.dart';
import 'features/ai_assistant/ai_sources.dart';
import 'features/editor/editor_overlays.dart';
import 'features/editor/note_editor_page.dart';
import 'features/folders/folder_name_dialog.dart';
import 'features/folders/folder_popover.dart';
import 'features/notes_list/notes_list_page.dart';
import 'features/settings/settings_page.dart';
import 'features/views/calendar_view_page.dart';
import 'features/views/tags_sheet.dart';
import 'features/views/todos_hub_page.dart';
import 'features/workspace/command_palette.dart';
import 'features/workspace/quick_capture_overlay.dart';
import 'features/workspace/sticky_note_overlay.dart';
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
              return WorkspaceShell(controller: _controller);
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
              SizedBox(
                width: 160,
                child: SmartisanLongButton(
                  isDark: palette.isDark,
                  primary: true,
                  label: '重试',
                  onTap: onRetry,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class WorkspaceShell extends StatefulWidget {
  const WorkspaceShell({super.key, required this.controller});

  final AppController controller;

  @override
  State<WorkspaceShell> createState() => _WorkspaceShellState();
}

class _WorkspaceShellState extends State<WorkspaceShell> with TickerProviderStateMixin {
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
  final FocusNode _listSearchFocus = FocusNode();
  bool _sidebarCollapsed = false;
  NoteDetailModel? _stickyNote;
  String? _initialEditorSearchQuery;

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
    _listSearchFocus.dispose();
    super.dispose();
  }

  void _openNoteMobile(
    String noteId, {
    bool isNewNote = false,
    NoteDetailModel? preloadedNote,
    String? searchQuery,
  }) {
    final switching = _detailOpen;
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
      _initialEditorSearchQuery = searchQuery;
      _deletingDetail = false;
      _detailOpen = true;
    });
    if (!switching) _detailTransitCtrl.value = 0;
    _revealDetail();
  }

  bool _canDragBack() =>
      !_closingDetail &&
      !_creatingNote &&
      !_deletingDetail &&
      _detailOpen &&
      _detailTransitCtrl.isCompleted &&
      ModalRoute.isCurrentOf(context) == true &&
      _editorHandle.canSwipeBack;

  void _releaseBackGesture(bool commit, Duration settle) {
    if (!_draggingDetailBack) return;
    _draggingDetailBack = false;
    if (commit && _editorHandle.canSwipeBack && ModalRoute.isCurrentOf(context) == true) {
      _closeNoteMobile(settle: settle);
    } else {
      _revealDetail(settle: settle);
    }
  }

  void _revealDetail({Duration? settle}) {
    _detailTransitCtrl.animateTo(
      1,
      duration: settle,
      curve: settle == null ? Curves.easeInOut : SmartisanMotion.pageCurve,
    );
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

  Future<void> _closeNoteMobile({bool afterDelete = false, Duration? settle}) async {
    if (!_detailOpen ||
        _closingDetail ||
        _draggingDetailBack ||
        (_deletingDetail && !afterDelete)) {
      return;
    }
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
        if (mounted) _revealDetail(settle: settle);
        return;
      }
      if (!mounted) return;
      setState(() => _detailOpen = false);
      await _detailTransitCtrl
          .animateBack(
            0,
            duration: settle,
            curve: settle == null ? Curves.easeInOut : SmartisanMotion.pageCurve,
          )
          .orCancel;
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
    if (_creatingNote || _closingDetail || _deletingDetail || _draggingDetailBack) return;
    _creatingNote = true;
    try {
      if ((isWide || _detailOpen) && !await _editorHandle.prepareClose()) return;
      if (!mounted) return;
      final created = await widget.controller.createNewNote(deferEmptyDraft: !isWide);
      if (!mounted) return;
      if (_previousWide == true) {
        widget.controller.selectedNoteIdNotifier.value = created.id;
        if (!isWide) await widget.controller.refreshAll();
      } else {
        _openNoteMobile(created.id, isNewNote: true, preloadedNote: created);
      }
    } catch (_) {
      if (mounted) showSmartisanToast(context, '保存失败，请检查本机存储空间');
    } finally {
      _creatingNote = false;
    }
  }

  Future<void> _switchNote(String id, {bool wide = true, String? searchQuery}) async {
    if (_creatingNote || _closingDetail) return;
    final same = id == (wide ? widget.controller.selectedNoteIdNotifier.value : _activeDetailNoteId);
    if (same && searchQuery == null) return;
    if (!same && (!await _editorHandle.prepareClose() || !mounted)) return;
    if (wide) {
      setState(() => _initialEditorSearchQuery = searchQuery);
      widget.controller.selectedNoteIdNotifier.value = id;
    } else {
      _openNoteMobile(id, searchQuery: searchQuery);
    }
  }

  Future<void> _openTodosHub() async {
    final wide = _previousWide == true;
    if (wide && !await _editorHandle.prepareClose()) return;
    if (!mounted) return;
    await Navigator.of(context).push(
      SmartisanPaperRoute<void>(
        builder: (_) => TodosHubPage(
          controller: widget.controller,
          onOpenNote: (id) => _switchNote(id, wide: _previousWide == true),
        ),
      ),
    );
  }

  Future<void> _openCalendarView() async {
    final wide = _previousWide == true;
    if (wide && !await _editorHandle.prepareClose()) return;
    if (!mounted) return;
    await Navigator.of(context).push(
      SmartisanPaperRoute<void>(
        builder: (_) => CalendarViewPage(
          controller: widget.controller,
          onOpenNote: (id) => _switchNote(id, wide: _previousWide == true),
        ),
      ),
    );
  }

  Future<void> _openTemplatesFlow() async {
    final c = widget.controller;
    final p = c.paletteFor(context);
    final tpl = await showNoteTemplatesSheet(context, c, p);
    if (tpl == null || !mounted) return;
    if ((_previousWide == true || _detailOpen) && !await _editorHandle.prepareClose()) return;
    if (!mounted) return;
    final created = await c.createNewNote(initialContent: tpl.content);
    await c.core.setSetting('editor.format.${created.id}', tpl.mode.name);
    if (!mounted) return;
    if (_previousWide == true) {
      c.selectedNoteIdNotifier.value = created.id;
    } else {
      _openNoteMobile(created.id, preloadedNote: created);
    }
  }

  Future<void> _openDailyNoteFlow() async {
    final c = widget.controller;
    if ((_previousWide == true || _detailOpen) && !await _editorHandle.prepareClose()) return;
    if (!mounted) return;
    final note = await openOrCreateDailyNote(c);
    if (!mounted) return;
    if (_previousWide == true) {
      c.selectedNoteIdNotifier.value = note.id;
    } else {
      _openNoteMobile(note.id, preloadedNote: note);
    }
  }

  Future<void> _openQuickCapture() async {
    final c = widget.controller;
    final p = c.paletteFor(context);
    final created = await showQuickCaptureDialog(context, controller: c, palette: p);
    if (created != null && mounted) {
      showSmartisanToast(context, '已存入新便签');
    }
  }

  Future<void> _openCommandPalette() async {
    final c = widget.controller;
    final p = c.paletteFor(context);
    final isWide = _previousWide == true;
    await showCommandPalette(
      context,
      controller: c,
      palette: p,
      onOpenNote: (id) => _switchNote(id, wide: isWide),
      commands: [
        PaletteCommand(
          id: 'new',
          title: '新建便签',
          subtitle: '创建一篇空白便签',
          icon: Icons.note_add_outlined,
          keywords: 'new create xj 新建',
          shortcut: '⌘N',
          onRun: () => _createAndOpen(isWide: isWide),
        ),
        PaletteCommand(
          id: 'capture',
          title: '快速捕获灵感',
          subtitle: '浮窗快速记一条便签，不离开当前页面',
          icon: Icons.bolt_rounded,
          keywords: 'quick capture inbox ks 快速 捕获',
          shortcut: '⌘⇧N',
          onRun: _openQuickCapture,
        ),
        PaletteCommand(
          id: 'daily',
          title: '今日日记',
          subtitle: '打开或自动创建今天的日记便签',
          icon: Icons.edit_calendar_rounded,
          keywords: 'daily today journal rj 今日 日记',
          shortcut: '⌘D',
          onRun: _openDailyNoteFlow,
        ),
        PaletteCommand(
          id: 'template',
          title: '从模板新建便签',
          subtitle: '会议纪要、读书笔记、清单、大纲及自定义模板',
          icon: Icons.auto_stories_outlined,
          keywords: 'template mb 模板',
          onRun: _openTemplatesFlow,
        ),
        PaletteCommand(
          id: 'todos',
          title: '全部待办中心',
          subtitle: '跨便签集中管理并勾选所有待办任务',
          icon: Icons.task_alt_rounded,
          keywords: 'todo task checklist db 待办',
          onRun: _openTodosHub,
        ),
        PaletteCommand(
          id: 'calendar',
          title: '日历与时间轴',
          subtitle: '按日期回看记录轨迹或补记日记',
          icon: Icons.calendar_month_outlined,
          keywords: 'calendar timeline rl 日历 时间轴',
          onRun: _openCalendarView,
        ),
        PaletteCommand(
          id: 'tags',
          title: '按标签筛选便签',
          subtitle: '浏览全部 #标签 并一键筛选',
          icon: Icons.tag_rounded,
          keywords: 'tag label bq 标签',
          onRun: () async {
            final tag = await showTagsBrowserSheet(context, c, p);
            if (tag != null && mounted) await c.selectScope(ActiveScopeKind.tag, tag: tag);
          },
        ),
        PaletteCommand(
          id: 'ai',
          title: 'AI 对话',
          subtitle: '支持深度思考、联网搜索与引用便签提问',
          icon: Icons.auto_awesome_outlined,
          keywords: 'ai chat dh 对话',
          onRun: _openDialogue,
        ),
        PaletteCommand(
          id: 'find',
          title: '页内查找与替换',
          subtitle: '在当前便签正文中查找并替换文字',
          icon: Icons.find_replace_rounded,
          keywords: 'find replace cz 查找 替换',
          shortcut: '⌘F',
          onRun: _editorHandle.toggleFind,
        ),
        PaletteCommand(
          id: 'toc',
          title: '查看文档目录',
          subtitle: '按 H1–H3 标题快速跳转章节',
          icon: Icons.toc_rounded,
          keywords: 'toc outline ml 目录',
          onRun: _editorHandle.openToc,
        ),
        PaletteCommand(
          id: 'focus',
          title: '切换专注写作模式',
          subtitle: '收起干扰并展示实时阅读时长统计',
          icon: Icons.center_focus_strong_outlined,
          keywords: 'focus typewriter zz 专注',
          shortcut: '⌘⇧↵',
          onRun: _editorHandle.toggleFocusMode,
        ),
        PaletteCommand(
          id: 'sync',
          title: '立即同步 WebDAV',
          subtitle: '手动触发一次多端云同步',
          icon: Icons.sync_rounded,
          keywords: 'sync webdav tb 同步',
          shortcut: '⌘⇧S',
          onRun: () => c.triggerSync(),
        ),
        PaletteCommand(
          id: 'batch',
          title: '批量管理便签',
          subtitle: '多选便签以批量移动、置顶、标星、合并或删除',
          icon: Icons.checklist_rtl_rounded,
          keywords: 'batch select multi pl 批量 多选 合并',
          onRun: () => c.batchSelectNotifier.value = !c.batchSelectNotifier.value,
        ),
        PaletteCommand(
          id: 'density',
          title: '切换列表视图密度',
          subtitle: '在经典双行、紧凑单行、网格卡片间切换',
          icon: Icons.view_agenda_outlined,
          keywords: 'density compact grid md 密度 网格 紧凑',
          onRun: () async {
            final next = await c.cycleListDensity();
            if (mounted) showSmartisanToast(context, '已切换为${next.label}');
          },
        ),
        PaletteCommand(
          id: 'theme',
          title: '切换浅色 / 深色主题',
          subtitle: '立即在浅色信纸与深色模式间切换',
          icon: Icons.brightness_6_outlined,
          keywords: 'theme dark light zt 主题 深色 浅色',
          onRun: () => c.setThemePreference(
            p.isDark ? AppThemePreference.light : AppThemePreference.dark,
          ),
        ),
        PaletteCommand(
          id: 'shortcuts',
          title: '查看快捷键一览',
          subtitle: '查看全部桌面快捷键与效率操作',
          icon: Icons.keyboard_outlined,
          keywords: 'shortcut keymap kjj 快捷键',
          onRun: () => showShortcutsGuideSheet(context, p),
        ),
        PaletteCommand(
          id: 'settings',
          title: '打开设置',
          subtitle: '外观、同步、AI 配置与备份快照',
          icon: Icons.settings_outlined,
          keywords: 'settings sz 设置',
          shortcut: '⌘,',
          onRun: _openSettings,
        ),
      ],
    );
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
          onOpenNote: (id) => _switchNote(id, wide: _previousWide == true),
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
    if (isWide && _draggingDetailBack) {
      _draggingDetailBack = false;
      _detailTransitCtrl.value = 1;
    }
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
        const SingleActivator(LogicalKeyboardKey.keyN, meta: true, shift: true): _openQuickCapture,
        const SingleActivator(LogicalKeyboardKey.keyN, control: true, shift: true):
            _openQuickCapture,
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): _openCommandPalette,
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): _openCommandPalette,
        const SingleActivator(LogicalKeyboardKey.keyD, meta: true): _openDailyNoteFlow,
        const SingleActivator(LogicalKeyboardKey.keyD, control: true): _openDailyNoteFlow,
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true): _editorHandle.toggleFind,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): _editorHandle.toggleFind,
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true, shift: true): () {
          if (_sidebarCollapsed) setState(() => _sidebarCollapsed = false);
          _listSearchFocus.requestFocus();
        },
        const SingleActivator(LogicalKeyboardKey.keyF, control: true, shift: true): () {
          if (_sidebarCollapsed) setState(() => _sidebarCollapsed = false);
          _listSearchFocus.requestFocus();
        },
        const SingleActivator(LogicalKeyboardKey.keyP, meta: true): _editorHandle.togglePreview,
        const SingleActivator(LogicalKeyboardKey.keyP, control: true): _editorHandle.togglePreview,
        const SingleActivator(LogicalKeyboardKey.enter, meta: true, shift: true):
            _editorHandle.toggleFocusMode,
        const SingleActivator(LogicalKeyboardKey.enter, control: true, shift: true):
            _editorHandle.toggleFocusMode,
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true, shift: true): () =>
            widget.controller.triggerSync(),
        const SingleActivator(LogicalKeyboardKey.keyS, control: true, shift: true): () =>
            widget.controller.triggerSync(),
        const SingleActivator(LogicalKeyboardKey.comma, meta: true): _openSettings,
        const SingleActivator(LogicalKeyboardKey.comma, control: true): _openSettings,
        const SingleActivator(LogicalKeyboardKey.keyB, meta: true): () =>
            _editorHandle.applyFormatShortcut('bold'),
        const SingleActivator(LogicalKeyboardKey.keyB, control: true): () =>
            _editorHandle.applyFormatShortcut('bold'),
        const SingleActivator(LogicalKeyboardKey.keyI, meta: true): () =>
            _editorHandle.applyFormatShortcut('italic'),
        const SingleActivator(LogicalKeyboardKey.keyI, control: true): () =>
            _editorHandle.applyFormatShortcut('italic'),
        const SingleActivator(LogicalKeyboardKey.keyE, meta: true): () =>
            _editorHandle.applyFormatShortcut('code'),
        const SingleActivator(LogicalKeyboardKey.keyE, control: true): () =>
            _editorHandle.applyFormatShortcut('code'),
        const SingleActivator(LogicalKeyboardKey.digit1, meta: true): () =>
            _editorHandle.applyFormatShortcut('h1'),
        const SingleActivator(LogicalKeyboardKey.digit1, control: true): () =>
            _editorHandle.applyFormatShortcut('h1'),
        const SingleActivator(LogicalKeyboardKey.digit2, meta: true): () =>
            _editorHandle.applyFormatShortcut('h2'),
        const SingleActivator(LogicalKeyboardKey.digit2, control: true): () =>
            _editorHandle.applyFormatShortcut('h2'),
        const SingleActivator(LogicalKeyboardKey.digit3, meta: true): () =>
            _editorHandle.applyFormatShortcut('h3'),
        const SingleActivator(LogicalKeyboardKey.digit3, control: true): () =>
            _editorHandle.applyFormatShortcut('h3'),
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
                          searchFocusNode: _listSearchFocus,
                          onOpenNote: (NoteSummaryModel n) => _openNoteMobile(n.id),
                          onOpenNoteFromSearch: (n, q) =>
                              _openNoteMobile(n.id, searchQuery: q),
                          onCreateNote: () => _createAndOpen(isWide: false),
                          onOpenSettings: _openSettings,
                          onOpenTodos: _openTodosHub,
                          onOpenCalendar: _openCalendarView,
                          onOpenTemplates: _openTemplatesFlow,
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
                                initialSearchQuery: _initialEditorSearchQuery,
                                handle: _editorHandle,
                                onRequestClose: () =>
                                    _closeNoteMobile(afterDelete: _deletingDetail),
                                onOpenLinkedNote: (id) => _switchNote(id, wide: false),
                              );
                        return AnimatedBuilder(
                          animation: _detailTransitCtrl,
                          child: _detailOpen
                              ? SmartisanEdgeBack(
                                  key: const ValueKey('mobile_edge_back_gesture'),
                                  enabled: _canDragBack,
                                  onStart: () {
                                    if (!_canDragBack()) return false;
                                    _draggingDetailBack = true;
                                    return true;
                                  },
                                  onProgress: (progress) {
                                    if (_draggingDetailBack) {
                                      _detailTransitCtrl.value = 1 - progress;
                                    }
                                  },
                                  onRelease: _releaseBackGesture,
                                )
                              : null,
                          builder: (ctx, edge) {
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
                                if (edge != null) edge,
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
                onOpenTodos: _openTodosHub,
                onOpenCalendar: _openCalendarView,
                onOpenTags: () async {
                  final tag = await showTagsBrowserSheet(context, c, p);
                  if (tag != null && mounted) {
                    await c.selectScope(ActiveScopeKind.tag, tag: tag);
                  }
                },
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
      body: Stack(
        children: [
          Row(
            children: [
              if (!_sidebarCollapsed) ...[
                SizedBox(
                  width: c.splitPaneWidth,
                  child: NotesListView(
                    controller: c,
                    palette: p,
                    isSplitPane: true,
                    searchFocusNode: _listSearchFocus,
                    onOpenDialogue: _openDialogue,
                    onBeforeChange: _editorHandle.prepareClose,
                    onOpenNote: (NoteSummaryModel n) => _switchNote(n.id),
                    onOpenNoteFromSearch: (n, q) => _switchNote(n.id, searchQuery: q),
                    onCreateNote: () => _createAndOpen(isWide: true),
                    onOpenSettings: _openSettings,
                    onOpenTodos: _openTodosHub,
                    onOpenCalendar: _openCalendarView,
                    onOpenTemplates: _openTemplatesFlow,
                  ),
                ),
                MouseRegion(
                  cursor: SystemMouseCursors.resizeColumn,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onHorizontalDragUpdate: (details) {
                      setState(() {
                        c.setSplitPaneWidth(c.splitPaneWidth + details.delta.dx);
                      });
                    },
                    onHorizontalDragEnd: (_) => c.setSplitPaneWidth(c.splitPaneWidth, persist: true),
                    child: SizedBox(
                      width: 5,
                      child: Center(child: VerticalDivider(width: 1, color: p.dividerDark)),
                    ),
                  ),
                ),
              ],
              Expanded(
                child: ValueListenableBuilder<String?>(
                  valueListenable: c.selectedNoteIdNotifier,
                  builder: (ctx, noteId, _) {
                    if (noteId == null) {
                      return Center(
                        child: Text(
                          context.tr('选择或新建一篇便签'),
                          style: TextStyle(color: p.timeText),
                        ),
                      );
                    }
                    return NoteEditorPage(
                      key: _editorKey,
                      controller: c,
                      noteId: noteId,
                      embedded: true,
                      handle: _editorHandle,
                      isNewNote: c.newNoteId == noteId,
                      initialSearchQuery: _initialEditorSearchQuery,
                      sidebarCollapsed: _sidebarCollapsed,
                      onToggleSidebar: () => setState(() => _sidebarCollapsed = !_sidebarCollapsed),
                      onPinStickyNote: (detail) => setState(() => _stickyNote = detail),
                      onOpenLinkedNote: _switchNote,
                    );
                  },
                ),
              ),
            ],
          ),
          if (_sidebarCollapsed)
            Positioned(
              left: 10,
              top: 6,
              child: Tooltip(
                message: context.tr('展开左侧便签列表'),
                child: IconButton(
                  icon: Icon(Icons.view_sidebar_outlined, size: 20, color: p.titleBarText),
                  onPressed: () => setState(() => _sidebarCollapsed = false),
                ),
              ),
            ),
          if (_stickyNote != null)
            StickyNoteFloatingCard(
              note: _stickyNote!,
              palette: p,
              onJumpToNote: () {
                final targetId = _stickyNote!.id;
                setState(() => _stickyNote = null);
                _switchNote(targetId, wide: true);
              },
              onClose: () => setState(() => _stickyNote = null),
            ),
        ],
      ),
    );
  }
}
