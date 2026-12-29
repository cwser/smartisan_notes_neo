import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'animations/smartisan_transitions.dart';
import 'features/editor/note_editor_page.dart';
import 'features/notes_list/notes_list_page.dart';
import 'features/settings/settings_page.dart';
import 'models/models.dart';
import 'state/app_controller.dart';
import 'theme/smartisan_assets.dart';
import 'theme/smartisan_theme.dart';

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

class _WorkspaceShellState extends State<_WorkspaceShell> {
  Future<void> _openNoteMobile(String noteId, {bool isNewNote = false}) async {
    widget.controller.selectedNoteIdNotifier.value = noteId;
    await Navigator.of(context).push(
      SmartisanPaperRoute<void>(
        builder: (_) => NoteEditorPage(
          controller: widget.controller,
          noteId: noteId,
          isNewNote: isNewNote,
          onOpenLinkedNote: (id) => _openNoteMobile(id),
        ),
      ),
    );
  }

  Future<void> _createAndOpen({required bool isWide}) async {
    final created = await widget.controller.createNewNote();
    if (!mounted) return;
    if (isWide) {
      widget.controller.selectedNoteIdNotifier.value = created.id;
    } else {
      await _openNoteMobile(created.id, isNewNote: true);
    }
  }

  void _openSettings() {
    Navigator.of(context).push(
      SmartisanPaperRoute<void>(
        builder: (_) => SettingsPage(controller: widget.controller),
      ),
    );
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
        child: isWide ? _buildDesktopSplit(p) : _buildMobile(p),
      ),
    );
  }

  Widget _buildMobile(SmartisanPalette p) {
    return Scaffold(
      body: NotesListView(
        controller: widget.controller,
        palette: p,
        onOpenNote: (NoteSummaryModel n) => _openNoteMobile(n.id),
        onCreateNote: () => _createAndOpen(isWide: false),
        onOpenSettings: _openSettings,
      ),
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
