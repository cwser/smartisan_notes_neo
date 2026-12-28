import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'animations/smartisan_transitions.dart';
import 'features/ai_assistant/rag_chat_page.dart';
import 'features/command_palette/command_palette_dialog.dart';
import 'features/editor/note_editor_page.dart';
import 'features/notes_list/notes_list_page.dart';
import 'features/settings/settings_page.dart';
import 'models/models.dart';
import 'state/app_controller.dart';
import 'theme/smartisan_theme.dart';
import 'widgets/paper_surface.dart';
import 'widgets/smartisan_icons.dart';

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

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onStateChanged);
    _boot();
  }

  Future<void> _boot() async {
    try {
      await _controller.init();
    } catch (e) {
      if (mounted) {
        setState(() => _bootError = e.toString());
      }
    }
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_onStateChanged);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = _controller.palette;
    return MaterialApp(
      title: '锤子便签 Neo',
      debugShowCheckedModeBanner: false,
      theme: buildSmartisanThemeData(palette, fontScale: _controller.fontScale),
      home: _bootError != null
          ? _BootErrorView(error: _bootError!, palette: palette, onRetry: _boot)
          : !_controller.ready
              ? _SplashParchmentView(palette: palette)
              : _ResponsiveWorkspaceShell(controller: _controller),
    );
  }
}

class _SplashParchmentView extends StatelessWidget {
  const _SplashParchmentView({required this.palette});

  final SmartisanPalette palette;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: palette.paperBg,
      body: PaperSurface(
        palette: palette,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.edit_note_rounded, size: 54, color: palette.listTitle),
              const SizedBox(height: 12),
              Text(
                '锤子便签 Neo',
                style: TextStyle(
                  color: palette.listTitle,
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.5,
                ),
              ),
            ],
          ),
        ),
      ),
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
      backgroundColor: palette.paperBg,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline_rounded, size: 48, color: palette.warningRed),
              const SizedBox(height: 12),
              Text('Rust 核心引擎启动失败', style: TextStyle(color: palette.listTitle, fontSize: 18)),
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

class _ResponsiveWorkspaceShell extends StatefulWidget {
  const _ResponsiveWorkspaceShell({required this.controller});

  final AppController controller;

  @override
  State<_ResponsiveWorkspaceShell> createState() => _ResponsiveWorkspaceShellState();
}

class _ResponsiveWorkspaceShellState extends State<_ResponsiveWorkspaceShell> {
  Future<void> _openNoteMobile(String noteId) async {
    widget.controller.selectedNoteId = noteId;
    await Navigator.of(context).push(
      SmartisanPaperRoute<void>(
        builder: (_) => NoteEditorPage(
          controller: widget.controller,
          noteId: noteId,
          onOpenLinkedNote: (linkedId) => _openNoteMobile(linkedId),
        ),
      ),
    );
  }

  Future<void> _createAndOpen({required bool isWide}) async {
    final created = await widget.controller.createNewNote();
    if (!mounted) return;
    if (isWide) {
      setState(() => widget.controller.selectedNoteId = created.id);
    } else {
      await _openNoteMobile(created.id);
    }
  }

  void _openSettings() {
    Navigator.of(context).push(
      SmartisanPaperRoute<void>(
        builder: (_) => SettingsPage(controller: widget.controller),
      ),
    );
  }

  void _openRagChat({required bool isWide}) {
    Navigator.of(context).push(
      SmartisanPaperRoute<void>(
        builder: (_) => RagChatPage(
          controller: widget.controller,
          onOpenNoteById: (id) {
            if (isWide) {
              setState(() => widget.controller.selectedNoteId = id);
            } else {
              _openNoteMobile(id);
            }
          },
        ),
      ),
    );
  }

  void _openCommandPalette({required bool isWide}) {
    showDialog<void>(
      context: context,
      builder: (_) => CommandPaletteDialog(
        controller: widget.controller,
        onSelectNote: (id) {
          if (isWide) {
            setState(() => widget.controller.selectedNoteId = id);
          } else {
            _openNoteMobile(id);
          }
        },
        onCreateNote: () => _createAndOpen(isWide: isWide),
        onOpenRag: () => _openRagChat(isWide: isWide),
        onOpenSettings: _openSettings,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 820;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyN, meta: true): () =>
            _createAndOpen(isWide: isWide),
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () =>
            _createAndOpen(isWide: isWide),
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
            _openCommandPalette(isWide: isWide),
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
            _openCommandPalette(isWide: isWide),
        const SingleActivator(LogicalKeyboardKey.keyA, meta: true, shift: true): () =>
            _openRagChat(isWide: isWide),
      },
      child: Focus(
        autofocus: true,
        child: isWide ? _buildThreePaneDesktop() : _buildMobilePhone(),
      ),
    );
  }

  Widget _buildMobilePhone() {
    return Scaffold(
      body: NotesListView(
        controller: widget.controller,
        onOpenNote: (NoteSummaryModel n) => _openNoteMobile(n.id),
        onCreateNote: () => _createAndOpen(isWide: false),
        onOpenSettings: _openSettings,
        onOpenRagChat: () => _openRagChat(isWide: false),
      ),
    );
  }

  Widget _buildThreePaneDesktop() {
    final c = widget.controller;
    final p = c.palette;
    final selectedId = c.selectedNoteId;

    return Scaffold(
      body: Row(
        children: [
          Container(
            width: 215,
            decoration: BoxDecoration(
              color: p.isDark ? const Color(0xFF171517) : const Color(0xFFF0E8DA),
              border: Border(right: BorderSide(color: p.dividerDark)),
            ),
            child: _DesktopFolderSidebar(controller: c),
          ),
          SizedBox(
            width: 340,
            child: NotesListView(
              controller: c,
              isSplitPane: true,
              onOpenNote: (n) => setState(() => c.selectedNoteId = n.id),
              onCreateNote: () => _createAndOpen(isWide: true),
              onOpenSettings: _openSettings,
              onOpenRagChat: () => _openRagChat(isWide: true),
            ),
          ),
          VerticalDivider(width: 1, color: p.dividerDark),
          Expanded(
            child: selectedId == null
                ? PaperSurface(
                    palette: p,
                    child: Center(
                      child: Text('选择或新建一篇便签开始书写', style: TextStyle(color: p.timeText)),
                    ),
                  )
                : NoteEditorPage(
                    key: ValueKey(selectedId),
                    controller: c,
                    noteId: selectedId,
                    embedded: true,
                    onOpenLinkedNote: (id) => setState(() => c.selectedNoteId = id),
                  ),
          ),
        ],
      ),
    );
  }
}

class _DesktopFolderSidebar extends StatelessWidget {
  const _DesktopFolderSidebar({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                Icon(Icons.edit_note_rounded, size: 22, color: p.listTitle),
                const SizedBox(width: 8),
                Text(
                  '锤子便签 Neo',
                  style: TextStyle(
                    color: p.listTitle,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          SmartisanDivider(palette: p),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                _SideItem(
                  palette: p,
                  icon: Icons.article_outlined,
                  label: '全部便签',
                  count: controller.stats.all,
                  selected: controller.scopeKind == ActiveScopeKind.all,
                  onTap: () => controller.selectScope(ActiveScopeKind.all),
                ),
                _SideItem(
                  palette: p,
                  icon: Icons.star_rounded,
                  iconColor: p.favStar,
                  label: '星标便签',
                  count: controller.stats.starred,
                  selected: controller.scopeKind == ActiveScopeKind.starred,
                  onTap: () => controller.selectScope(ActiveScopeKind.starred),
                ),
                _SideItem(
                  palette: p,
                  icon: Icons.lock_outline_rounded,
                  label: '加密保险箱',
                  count: controller.stats.locked,
                  selected: controller.scopeKind == ActiveScopeKind.locked,
                  onTap: () => controller.selectScope(ActiveScopeKind.locked),
                ),
                _SideItem(
                  palette: p,
                  icon: Icons.delete_outline_rounded,
                  label: '回收站',
                  count: controller.stats.trash,
                  selected: controller.scopeKind == ActiveScopeKind.trash,
                  onTap: () => controller.selectScope(ActiveScopeKind.trash),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                  child: Text('文件夹', style: TextStyle(fontSize: 11.5, color: p.timeText)),
                ),
                for (final f in controller.folders)
                  _SideItem(
                    palette: p,
                    icon: Icons.folder_outlined,
                    label: f.name,
                    count: f.noteCount,
                    selected: controller.scopeKind == ActiveScopeKind.folder &&
                        controller.activeFolderId == f.id,
                    onTap: () => controller.selectScope(
                      ActiveScopeKind.folder,
                      folderId: f.id,
                    ),
                  ),
                if (controller.tags.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                    child: Text('标签', style: TextStyle(fontSize: 11.5, color: p.timeText)),
                  ),
                  for (final t in controller.tags.take(16))
                    _SideItem(
                      palette: p,
                      icon: Icons.tag_rounded,
                      label: t.tag,
                      count: t.count,
                      selected: controller.scopeKind == ActiveScopeKind.tag &&
                          controller.activeTag == t.tag,
                      onTap: () => controller.selectScope(ActiveScopeKind.tag, tag: t.tag),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SideItem extends StatelessWidget {
  const _SideItem({
    required this.palette,
    required this.icon,
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
    this.iconColor,
  });

  final SmartisanPalette palette;
  final IconData icon;
  final Color? iconColor;
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 1.5),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          color: selected ? palette.selectionBg : Colors.transparent,
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 17,
              color: iconColor ?? (selected ? palette.listTitle : palette.folderText),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  color: selected ? palette.listTitle : palette.bodyText,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            Text('$count', style: TextStyle(fontSize: 11.5, color: palette.timeText)),
          ],
        ),
      ),
    );
  }
}
