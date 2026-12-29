import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:local_auth/local_auth.dart';

import '../../animations/smartisan_transitions.dart';
import '../../bridge/rust_bridge.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_assets.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_app_bar.dart';
import '../../widgets/smartisan_icons.dart';
import '../ai_assistant/ai_write_sheet.dart';
import '../folders/folder_popover.dart';
import '../settings/settings_page.dart';
import '../share_studio/share_studio_page.dart';
import 'markdown_text_controller.dart';
import 'version_history_sheet.dart';

class NoteEditorBarState {
  const NoteEditorBarState({
    this.ready = false,
    this.editing = false,
    this.canUndo = false,
    this.canRedo = false,
    this.isLocked = false,
    this.isTrash = false,
  });

  final bool ready;
  final bool editing;
  final bool canUndo;
  final bool canRedo;
  final bool isLocked;
  final bool isTrash;
}

class NoteEditorHandle {
  final ValueNotifier<NoteEditorBarState> barState = ValueNotifier(const NoteEditorBarState());

  Future<void> Function()? _onPrepareClose;
  VoidCallback? _onUndo;
  VoidCallback? _onRedo;
  VoidCallback? _onAi;
  VoidCallback? _onPickImage;
  Future<void> Function()? _onDoneEdit;
  Future<void> Function()? _onSoftDelete;
  Future<void> Function()? _onPurge;
  Future<void> Function()? _onRestore;
  VoidCallback? _onShare;

  Future<void> prepareClose() async => _onPrepareClose?.call();
  void undo() => _onUndo?.call();
  void redo() => _onRedo?.call();
  void openAi() => _onAi?.call();
  void pickImage() => _onPickImage?.call();
  Future<void> doneEdit() async => _onDoneEdit?.call();
  Future<void> softDelete() async => _onSoftDelete?.call();
  Future<void> purge() async => _onPurge?.call();
  Future<void> restore() async => _onRestore?.call();
  void openShare() => _onShare?.call();

  void dispose() {
    barState.dispose();
  }
}

class NoteEditorPage extends StatefulWidget {
  const NoteEditorPage({
    super.key,
    required this.controller,
    required this.noteId,
    required this.onOpenLinkedNote,
    this.prefetchedNote,
    this.embedded = false,
    this.externalTitleBar = false,
    this.isNewNote = false,
    this.handle,
    this.onRequestClose,
  });

  final AppController controller;
  final String noteId;
  final ValueChanged<String> onOpenLinkedNote;
  final Future<NoteDetailModel?>? prefetchedNote;
  final bool embedded;
  final bool externalTitleBar;
  final bool isNewNote;
  final NoteEditorHandle? handle;
  final VoidCallback? onRequestClose;

  @override
  State<NoteEditorPage> createState() => _NoteEditorPageState();
}

class _NoteEditorPageState extends State<NoteEditorPage> {
  final RustCore _core = RustCore.instance;
  final FocusNode _focusNode = FocusNode();
  final ImagePicker _picker = ImagePicker();

  NoteDetailModel? _note;
  SmartisanMarkdownController? _textCtrl;
  late EditorFormatMode _formatMode;
  final List<String> _undoStack = [];
  final List<String> _redoStack = [];
  String _lastSnapshot = '';
  String _prevText = '';
  DateTime _lastUndoPushAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _purgedEmpty = false;

  bool _loading = true;
  bool _editing = false;
  bool _dirty = false;
  bool _unlockedForSession = false;
  String? _activePassphrase;
  Timer? _saveDebounce;

  bool _lineIsHeading = false;
  bool _lineIsCenter = false;
  bool _lineIsBullet = false;
  bool _lineIsQuote = false;
  bool _lineIsTodo = false;

  @override
  void initState() {
    super.initState();
    _formatMode = widget.controller.defaultFormatMode;
    _focusNode.addListener(_onFocusChanged);
    _bindHandle(syncState: false);
    _loadNote(initial: true);
  }

  @override
  void didUpdateWidget(covariant NoteEditorPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.handle != widget.handle) {
      _bindHandle(syncState: false);
    }
    if (oldWidget.noteId != widget.noteId) {
      _flushSave();
      _loadNote();
    }
  }

  void _bindHandle({bool syncState = true}) {
    final h = widget.handle;
    if (h == null) return;
    h._onPrepareClose = _prepareClose;
    h._onUndo = _undo;
    h._onRedo = _redo;
    h._onAi = _openAiAssistant;
    h._onPickImage = _pickAndInsertImage;
    h._onDoneEdit = () async {
      _focusNode.unfocus();
      await _flushSave();
    };
    h._onSoftDelete = () async {
      final note = _note;
      if (note == null) return;
      await widget.controller.softDeleteNote(note.id);
      _closeSelf();
    };
    h._onPurge = () async {
      final note = _note;
      if (note == null) return;
      await widget.controller.purgeNote(note.id);
      _closeSelf();
    };
    h._onRestore = () async {
      final note = _note;
      if (note == null) return;
      await widget.controller.restoreNote(note.id);
      _closeSelf();
    };
    h._onShare = _openShareStudio;
    if (syncState) _syncHandleBarState();
  }

  void _syncHandleBarState() {
    final h = widget.handle;
    if (h == null) return;
    final note = _note;
    final next = NoteEditorBarState(
      ready: note != null && !_loading,
      editing: _editing,
      canUndo: _undoStack.isNotEmpty,
      canRedo: _redoStack.isNotEmpty,
      isLocked: note != null && note.isLocked && !_unlockedForSession,
      isTrash: note?.deletedAt != null,
    );
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) h.barState.value = next;
      });
    } else {
      h.barState.value = next;
    }
  }

  void _closeSelf() {
    if (widget.onRequestClose != null) {
      widget.onRequestClose!();
    } else if (!widget.embedded && mounted) {
      Navigator.pop(context);
    }
  }

  Future<void> _prepareClose() async {
    _focusNode.unfocus();
    if (widget.isNewNote &&
        (_textCtrl?.text.trim().isEmpty ?? true) &&
        (_note?.attachmentHashes.isEmpty ?? true)) {
      await _discardIfEmptyNewNote();
    } else {
      await _flushSave();
    }
  }

  @override
  void dispose() {
    _saveDebounce?.cancel();
    if (widget.isNewNote &&
        (_textCtrl?.text.trim().isEmpty ?? true) &&
        (_note?.attachmentHashes.isEmpty ?? true)) {
      _discardIfEmptyNewNote();
    } else {
      _flushSave();
    }
    _focusNode.removeListener(_onFocusChanged);
    _textCtrl?.removeListener(_syncCursorLineStyle);
    _textCtrl?.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (mounted && _editing != _focusNode.hasFocus) {
      setState(() => _editing = _focusNode.hasFocus);
      _syncHandleBarState();
    }
  }

  void _syncCursorLineStyle() {
    final ctrl = _textCtrl;
    if (ctrl == null || !mounted) return;
    final text = ctrl.text;
    final pos = ctrl.selection.isValid ? ctrl.selection.start.clamp(0, text.length) : text.length;
    final lineStart = pos == 0 ? 0 : (text.lastIndexOf('\n', pos - 1) + 1);
    final endIdx = text.indexOf('\n', lineStart);
    final line = text.substring(lineStart, endIdx == -1 ? text.length : endIdx);

    final h = line.startsWith('# ') || line.startsWith('## ') || line.startsWith('### ');
    final c = line.startsWith('[居中] ');
    final t = line.startsWith('- [ ] ') || line.startsWith('- [x] ') || line.startsWith('- [X] ');
    final b = !t && line.startsWith('- ');
    final q = line.startsWith('> ');

    if (h != _lineIsHeading ||
        c != _lineIsCenter ||
        b != _lineIsBullet ||
        q != _lineIsQuote ||
        t != _lineIsTodo) {
      setState(() {
        _lineIsHeading = h;
        _lineIsCenter = c;
        _lineIsBullet = b;
        _lineIsQuote = q;
        _lineIsTodo = t;
      });
    }
  }

  PaperStyle get _effectivePaper {
    final global = widget.controller.lightPaperStyle;
    return global.isDark ? PaperStyle.classic : global;
  }

  SmartisanPalette _resolvePalette(BuildContext context) {
    final dark = widget.controller.isDarkForBrightness(MediaQuery.platformBrightnessOf(context));
    return SmartisanPalette.resolve(isDark: dark, paperStyle: _effectivePaper);
  }

  Future<void> _loadNote({bool initial = false}) async {
    if (!initial) {
      setState(() {
        _loading = true;
        _unlockedForSession = false;
        _activePassphrase = null;
        _undoStack.clear();
        _redoStack.clear();
      });
      _syncHandleBarState();
    }

    final note = await (initial && widget.prefetchedNote != null
        ? widget.prefetchedNote!
        : _core.getNote(widget.noteId));
    if (!mounted) return;
    if (note == null) {
      setState(() {
        _note = null;
        _loading = false;
      });
      _syncHandleBarState();
      return;
    }

    var content = note.content;
    if (note.isLocked) {
      final cachedPass = widget.controller.sessionVaultPassphrase;
      if (cachedPass != null) {
        try {
          content = await _core.decryptLockedNote(note.id, cachedPass);
          _unlockedForSession = true;
          _activePassphrase = cachedPass;
        } catch (_) {}
      }
    }

    for (final h in note.attachmentHashes) {
      await _core.getAttachmentPath(h);
    }
    if (!mounted) return;

    final palette = _resolvePalette(context);
    _textCtrl?.removeListener(_syncCursorLineStyle);
    _textCtrl?.dispose();
    _textCtrl = SmartisanMarkdownController(
      text: content,
      palette: palette,
      fontScale: widget.controller.fontScale,
    )..addListener(_syncCursorLineStyle);
    _lastSnapshot = content;
    _prevText = content;

    setState(() {
      _note = note;
      _loading = false;
      _dirty = false;
    });
    _syncHandleBarState();

    if (widget.isNewNote && content.isEmpty && !note.isLocked) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _enterEditMode();
      });
    }
  }

  void _enterEditMode({int? cursorOffset}) {
    if (_note == null || _note!.deletedAt != null) return;
    final ctrl = _textCtrl;
    if (ctrl != null && cursorOffset != null) {
      ctrl.selection = TextSelection.collapsed(
        offset: cursorOffset.clamp(0, ctrl.text.length),
      );
    }
    setState(() => _editing = true);
    _syncHandleBarState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  void _onContentChanged(String value) {
    final ctrl = _textCtrl;
    if (ctrl != null && value.length == _prevText.length + 1) {
      final pos = ctrl.selection.baseOffset;
      if (pos > 0 && pos <= value.length && value[pos - 1] == '\n') {
        final prevLineEnd = pos - 1;
        final prevLineStart =
            prevLineEnd == 0 ? 0 : (value.lastIndexOf('\n', prevLineEnd - 1) + 1);
        final prevLine = value.substring(prevLineStart, prevLineEnd);
        if (prevLine == '- [ ] ' || prevLine == '- [x] ' || prevLine == '- ') {
          final cleaned = value.replaceRange(prevLineStart, pos, '');
          ctrl.value = TextEditingValue(
            text: cleaned,
            selection: TextSelection.collapsed(offset: prevLineStart),
          );
          value = cleaned;
        } else if (prevLine.startsWith('- [ ] ') ||
            prevLine.startsWith('- [x] ') ||
            prevLine.startsWith('- [X] ')) {
          final next = value.replaceRange(pos, pos, '- [ ] ');
          ctrl.value = TextEditingValue(
            text: next,
            selection: TextSelection.collapsed(offset: pos + 6),
          );
          value = next;
        } else if (prevLine.startsWith('- ')) {
          final next = value.replaceRange(pos, pos, '- ');
          ctrl.value = TextEditingValue(
            text: next,
            selection: TextSelection.collapsed(offset: pos + 2),
          );
          value = next;
        }
      }
    }
    _prevText = value;

    final now = DateTime.now();
    final shouldBreakSnapshot = (value.length - _lastSnapshot.length).abs() >= 6 ||
        now.difference(_lastUndoPushAt).inMilliseconds >= 450 ||
        value.endsWith('\n');
    if (value != _lastSnapshot && shouldBreakSnapshot) {
      _undoStack.add(_lastSnapshot);
      if (_undoStack.length > 60) _undoStack.removeAt(0);
      _redoStack.clear();
      _lastSnapshot = value;
      _lastUndoPushAt = now;
    }
    _dirty = true;
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 500), _flushSave);
    setState(() {});
    _syncHandleBarState();
  }

  void _undo() {
    final ctrl = _textCtrl;
    if (ctrl == null || _undoStack.isEmpty) return;
    _redoStack.add(ctrl.text);
    final prev = _undoStack.removeLast();
    _lastSnapshot = prev;
    _prevText = prev;
    ctrl.value = TextEditingValue(
      text: prev,
      selection: TextSelection.collapsed(offset: prev.length),
    );
    _dirty = true;
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 500), _flushSave);
    setState(() {});
    _syncHandleBarState();
  }

  void _redo() {
    final ctrl = _textCtrl;
    if (ctrl == null || _redoStack.isEmpty) return;
    _undoStack.add(ctrl.text);
    final next = _redoStack.removeLast();
    _lastSnapshot = next;
    _prevText = next;
    ctrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    _dirty = true;
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 500), _flushSave);
    setState(() {});
    _syncHandleBarState();
  }

  Future<void> _flushSave() async {
    final note = _note;
    final ctrl = _textCtrl;
    if (!_dirty || note == null || ctrl == null) return;
    _dirty = false;
    try {
      NoteDetailModel updated;
      if (note.isLocked && _activePassphrase != null) {
        updated = await _core.updateLockedNote(note.id, _activePassphrase!, ctrl.text);
      } else if (!note.isLocked) {
        updated = await _core.updateNote(note.id, content: ctrl.text);
      } else {
        return;
      }
      if (mounted) {
        setState(() => _note = updated);
      }
      unawaited(widget.controller.refreshAll());
      widget.controller.scheduleAutoSync();
    } catch (_) {}
  }

  Future<void> _discardIfEmptyNewNote() async {
    if (_purgedEmpty || !widget.isNewNote) return;
    final note = _note;
    final ctrl = _textCtrl;
    if (note != null &&
        ctrl != null &&
        ctrl.text.trim().isEmpty &&
        note.attachmentHashes.isEmpty) {
      _purgedEmpty = true;
      _dirty = false;
      await widget.controller.purgeNote(note.id);
    }
  }

  void _insertFormatting(String prefix, [String suffix = '']) {
    final ctrl = _textCtrl;
    if (ctrl == null) return;
    HapticFeedback.selectionClick();
    final sel = ctrl.selection;
    final text = ctrl.text;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    final selected = text.substring(start, end);
    final replacement = '$prefix$selected$suffix';
    final nextText = text.replaceRange(start, end, replacement);
    final cursor = selected.isEmpty ? start + prefix.length : start + replacement.length;
    ctrl.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: cursor),
    );
    _onContentChanged(nextText);
  }

  void _toggleLinePrefix(String prefix) {
    final ctrl = _textCtrl;
    if (ctrl == null) return;
    HapticFeedback.selectionClick();
    final text = ctrl.text;
    final pos = ctrl.selection.isValid ? ctrl.selection.start.clamp(0, text.length) : text.length;
    final lineStart = pos == 0 ? 0 : (text.lastIndexOf('\n', pos - 1) + 1);
    final lineEndIdx = text.indexOf('\n', lineStart);
    final lineEnd = lineEndIdx == -1 ? text.length : lineEndIdx;
    final line = text.substring(lineStart, lineEnd);

    String nextText;
    int nextCursor;
    if (line.startsWith(prefix)) {
      nextText = text.replaceRange(lineStart, lineStart + prefix.length, '');
      nextCursor = (pos - prefix.length).clamp(lineStart, nextText.length);
    } else {
      nextText = text.replaceRange(lineStart, lineStart, prefix);
      nextCursor = pos + prefix.length;
    }
    ctrl.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: nextCursor),
    );
    _onContentChanged(nextText);
  }

  void _toggleCurrentLineTodo() {
    final ctrl = _textCtrl;
    if (ctrl == null) return;
    HapticFeedback.selectionClick();
    final text = ctrl.text;
    final pos = ctrl.selection.isValid ? ctrl.selection.start.clamp(0, text.length) : text.length;
    final lineStart = pos == 0 ? 0 : (text.lastIndexOf('\n', pos - 1) + 1);
    final lineEndIdx = text.indexOf('\n', lineStart);
    final lineEnd = lineEndIdx == -1 ? text.length : lineEndIdx;
    final line = text.substring(lineStart, lineEnd);

    String nextText;
    int nextCursor;
    if (line.startsWith('- [ ] ')) {
      nextText = text.replaceRange(lineStart, lineStart + 6, '- [x] ');
      nextCursor = pos;
    } else if (line.startsWith('- [x] ') || line.startsWith('- [X] ')) {
      nextText = text.replaceRange(lineStart, lineStart + 6, '');
      nextCursor = (pos - 6).clamp(lineStart, nextText.length);
    } else {
      nextText = text.replaceRange(lineStart, lineStart, '- [ ] ');
      nextCursor = pos + 6;
    }
    ctrl.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: nextCursor),
    );
    _onContentChanged(nextText);
  }

  void _toggleChecklistLineAtIndex(int lineIndex) {
    final ctrl = _textCtrl;
    if (ctrl == null) return;
    final lines = ctrl.text.split('\n');
    if (lineIndex < 0 || lineIndex >= lines.length) return;
    final line = lines[lineIndex];
    if (line.startsWith('- [ ] ')) {
      lines[lineIndex] = '- [x] ${line.substring(6)}';
    } else if (line.startsWith('- [x] ') || line.startsWith('- [X] ')) {
      lines[lineIndex] = '- [ ] ${line.substring(6)}';
    } else {
      return;
    }
    HapticFeedback.lightImpact();
    final nextText = lines.join('\n');
    ctrl.text = nextText;
    _prevText = nextText;
    _lastSnapshot = nextText;
    _dirty = true;
    setState(() {});
    unawaited(_flushSave());
  }

  Future<void> _pickAndInsertImage() async {
    final file = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 85);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    final saved = await _core.saveAttachmentBytes(bytes, mimeType: 'image/jpeg');
    final meta = saved['meta'] as Map<String, dynamic>;
    final hash = meta['sha256'] as String;
    _insertFormatting('\n![](attachment://$hash)\n');
    await _flushSave();
  }

  Future<void> _openAiAssistant() async {
    final ctrl = _textCtrl;
    if (ctrl == null) return;
    final palette = _resolvePalette(context);

    if (!widget.controller.hasAiConfigured) {
      final goSettings = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('尚未配置 AI 模型接口'),
          content: const Text(
            '您可以在「设置 → AI 写作接口」中填入自己的 OpenAI / DeepSeek / Claude / Gemini 或本地 Ollama 地址后使用。',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('暂不配置')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('去配置')),
          ],
        ),
      );
      if (goSettings == true && mounted) {
        await Navigator.of(context).push(
          SmartisanPaperRoute<void>(builder: (_) => SettingsPage(controller: widget.controller)),
        );
      }
      return;
    }

    final sel = ctrl.selection;
    final hasSelection = sel.isValid && !sel.isCollapsed;
    final targetText = hasSelection ? ctrl.text.substring(sel.start, sel.end) : ctrl.text;
    if (targetText.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先输入需要 AI 协助处理的内容')),
      );
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => AiWriteSheet(
        palette: palette,
        selectedText: targetText,
        fullContext: ctrl.text,
        onApply: (result, replace) {
          final text = ctrl.text;
          String nextText;
          if (replace && hasSelection) {
            nextText = text.replaceRange(sel.start, sel.end, result);
          } else if (replace) {
            nextText = result;
          } else {
            final insertAt = hasSelection ? sel.end : text.length;
            nextText = text.replaceRange(insertAt, insertAt, '\n\n$result');
          }
          ctrl.text = nextText;
          _onContentChanged(nextText);
          _flushSave();
        },
      ),
    );
  }

  Future<void> _openShareStudio() async {
    await _flushSave();
    final note = _note;
    final ctrl = _textCtrl;
    if (note == null || ctrl == null || !mounted) return;
    await Navigator.of(context).push(
      SmartisanPaperRoute<void>(
        builder: (_) => ShareStudioPage(
          controller: widget.controller,
          note: note.copyWith(content: ctrl.text),
        ),
      ),
    );
  }

  Future<void> _showFormatAndMoreMenu() async {
    final note = _note;
    if (note == null) return;
    final p = _resolvePalette(context);

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            for (final mode in EditorFormatMode.values)
              ListTile(
                dense: true,
                title: Text('${mode.displayName}模式', style: TextStyle(color: p.listTitle)),
                trailing: _formatMode == mode
                    ? Image(
                        image: SmartisanAssets.imageProvider(
                          'folder_selected',
                          isDark: false,
                          scale: 3.0,
                        ),
                        width: 24,
                        height: 24,
                      )
                    : null,
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _formatMode = mode);
                },
              ),
            SmartisanDivider(palette: p),
            ListTile(
              dense: true,
              leading: Icon(
                note.isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                color: note.isPinned ? p.favStar : p.folderText,
                size: 20,
              ),
              title: Text(
                note.isPinned ? '取消置顶' : '置顶此便签',
                style: TextStyle(color: p.listTitle),
              ),
              onTap: () async {
                Navigator.pop(ctx);
                final updated = await _core.updateNote(note.id, isPinned: !note.isPinned);
                if (mounted) setState(() => _note = updated);
                await widget.controller.refreshAll();
              },
            ),
            if (!note.isLocked)
              ListTile(
                dense: true,
                leading: Icon(Icons.history_rounded, color: p.folderText, size: 20),
                title: Text('时光机历史版本', style: TextStyle(color: p.listTitle)),
                onTap: () {
                  Navigator.pop(ctx);
                  showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (_) => VersionHistorySheet(
                      noteId: note.id,
                      currentContent: _textCtrl?.text ?? note.content,
                      palette: p,
                      onRestored: (restored) {
                        _textCtrl?.text = restored.content;
                        _prevText = restored.content;
                        _lastSnapshot = restored.content;
                        setState(() => _note = restored);
                        widget.controller.refreshAll();
                      },
                    ),
                  );
                },
              ),
            ListTile(
              dense: true,
              leading: Icon(
                note.isLocked ? Icons.lock_open_rounded : Icons.lock_outline_rounded,
                color: p.folderText,
                size: 20,
              ),
              title: Text(
                note.isLocked ? '解除此便签加密' : '端到端加密此便签',
                style: TextStyle(color: p.listTitle),
              ),
              onTap: () {
                Navigator.pop(ctx);
                _toggleLockFlow();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showMoveFolderSheet() async {
    final note = _note;
    if (note == null) return;
    final p = _resolvePalette(context);

    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'move_folder',
      barrierColor: Colors.black.withValues(alpha: p.isDark ? 0.50 : 0.28),
      transitionDuration: SmartisanMotion.popupEnter,
      pageBuilder: (ctx, anim, _) => MoveFolderPopover(
        isDark: p.isDark,
        folders: widget.controller.folders,
        currentFolderId: note.folderId,
        onSelect: (targetFolderId) async {
          Navigator.pop(ctx);
          final updated = await _core.updateNote(
            note.id,
            folderId: targetFolderId,
            updateFolder: true,
          );
          if (mounted) setState(() => _note = updated);
          await widget.controller.refreshAll();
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

  Future<void> _toggleLockFlow() async {
    final note = _note;
    if (note == null) return;
    await _flushSave();

    final hasMaster = await _core.hasVaultPassphrase();
    if (!mounted) return;
    final pass = await _promptPassphrase(
      title: note.isLocked ? '永久解除加密' : (hasMaster ? '输入私密密码' : '设置私密加密主密码'),
      creating: !hasMaster,
    );
    if (pass == null || pass.isEmpty) return;

    if (!hasMaster) {
      await _core.setVaultPassphrase(pass);
    } else {
      final valid = await _core.verifyVaultPassphrase(pass);
      if (!valid) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('密码不正确')));
        return;
      }
    }

    widget.controller.setSessionVaultPassphrase(pass);
    if (note.isLocked) {
      await _core.unlockNotePermanently(note.id, pass);
    } else {
      await _core.lockNote(note.id, pass);
    }
    await widget.controller.refreshAll();
    widget.controller.scheduleAutoSync();
    await _loadNote();
  }

  Future<void> _unlockSessionFlow() async {
    final note = _note;
    if (note == null) return;
    final auth = LocalAuthentication();
    if (widget.controller.sessionVaultPassphrase != null) {
      try {
        if (await auth.canCheckBiometrics) {
          final ok = await auth.authenticate(localizedReason: '解锁私密便签');
          if (ok) {
            final plain = await _core.decryptLockedNote(
              note.id,
              widget.controller.sessionVaultPassphrase!,
            );
            _applyUnlockedContent(plain, widget.controller.sessionVaultPassphrase!);
            return;
          }
        }
      } catch (_) {}
    }

    final pass = await _promptPassphrase(title: '输入密码解锁', creating: false);
    if (pass == null || pass.isEmpty) return;
    try {
      final plain = await _core.decryptLockedNote(note.id, pass);
      widget.controller.setSessionVaultPassphrase(pass);
      _applyUnlockedContent(plain, pass);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('密码不正确')));
    }
  }

  void _applyUnlockedContent(String plain, String pass) {
    final p = _resolvePalette(context);
    _textCtrl?.removeListener(_syncCursorLineStyle);
    _textCtrl?.dispose();
    _textCtrl = SmartisanMarkdownController(
      text: plain,
      palette: p,
      fontScale: widget.controller.fontScale,
    )..addListener(_syncCursorLineStyle);
    _lastSnapshot = plain;
    _prevText = plain;
    setState(() {
      _unlockedForSession = true;
      _activePassphrase = pass;
    });
    _syncHandleBarState();
  }

  Future<String?> _promptPassphrase({
    required String title,
    required bool creating,
  }) async {
    final c1 = TextEditingController();
    final c2 = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: c1,
              obscureText: true,
              autofocus: true,
              decoration: const InputDecoration(labelText: '密码'),
            ),
            if (creating)
              TextField(
                controller: c2,
                obscureText: true,
                decoration: const InputDecoration(labelText: '确认密码'),
              ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            onPressed: () {
              if (creating && c1.text != c2.text) return;
              Navigator.pop(ctx, c1.text);
            },
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  void _removeAttachmentFromText(String hash) {
    final ctrl = _textCtrl;
    if (ctrl == null) return;
    final re = RegExp(r'\n?!\[[^\]]*\]\(attachment://' + RegExp.escape(hash) + r'\)\n?');
    final next = ctrl.text.replaceFirst(re, '\n').trim();
    ctrl.text = next;
    _onContentChanged(next);
    _flushSave();
  }

  Widget _buildBodyColumn(SmartisanPalette p) {
    final isDark = p.isDark;
    final note = _note;

    return Column(
      children: [
        if (!widget.externalTitleBar)
          SmartisanTitleBar(
            palette: p,
            title: '',
            leading: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!widget.embedded)
                  SmartisanTitleBarIconButton(
                    isDark: isDark,
                    assetKey: 'btn_back',
                    tooltip: '返回',
                    onTap: () async {
                      await _prepareClose();
                      _closeSelf();
                    },
                  ),
                if (_editing) ...[
                  const SizedBox(width: 8),
                  SmartisanUndoRedoButton(
                    isDark: isDark,
                    isRedo: false,
                    enabled: _undoStack.isNotEmpty,
                    tooltip: '撤销',
                    onTap: _undo,
                  ),
                  const SizedBox(width: 8),
                  SmartisanUndoRedoButton(
                    isDark: isDark,
                    isRedo: true,
                    enabled: _redoStack.isNotEmpty,
                    tooltip: '重做',
                    onTap: _redo,
                  ),
                ],
              ],
            ),
            trailing: note == null || (note.isLocked && !_unlockedForSession)
                ? null
                : AnimatedSwitcher(
                    duration: SmartisanMotion.navTransit,
                    child: note.deletedAt != null
                        ? Row(
                            key: const ValueKey('trash_actions'),
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SmartisanTitleBarIconButton(
                                isDark: isDark,
                                assetKey: 'btn_delete',
                                tooltip: '彻底删除',
                                onTap: () async {
                                  await widget.controller.purgeNote(note.id);
                                  _closeSelf();
                                },
                              ),
                              const SizedBox(width: 8),
                              SmartisanTitleBarIconButton(
                                isDark: isDark,
                                assetKey: 'btn_restore',
                                tooltip: '恢复便签',
                                onTap: () async {
                                  await widget.controller.restoreNote(note.id);
                                  _closeSelf();
                                },
                              ),
                            ],
                          )
                        : _editing
                            ? Row(
                                key: const ValueKey('edit_actions'),
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SmartisanTitleBarIconButton(
                                    isDark: isDark,
                                    assetKey: 'btn_ai',
                                    tooltip: 'AI 写作助手',
                                    onTap: _openAiAssistant,
                                  ),
                                  const SizedBox(width: 8),
                                  SmartisanTitleBarIconButton(
                                    isDark: isDark,
                                    assetKey: 'btn_pic',
                                    tooltip: '插入图片',
                                    onTap: _pickAndInsertImage,
                                  ),
                                  const SizedBox(width: 8),
                                  SmartisanTitleBarIconButton(
                                    isDark: isDark,
                                    assetKey: 'btn_save',
                                    tooltip: '完成',
                                    onTap: () async {
                                      _focusNode.unfocus();
                                      await _flushSave();
                                    },
                                  ),
                                ],
                              )
                            : Row(
                                key: const ValueKey('view_actions'),
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SmartisanTitleBarIconButton(
                                    isDark: isDark,
                                    assetKey: 'btn_ai',
                                    tooltip: 'AI 写作助手',
                                    onTap: _openAiAssistant,
                                  ),
                                  const SizedBox(width: 8),
                                  SmartisanTrashAnimButton(
                                    isDark: isDark,
                                    onDeleteConfirmed: () async {
                                      await widget.controller.softDeleteNote(note.id);
                                      _closeSelf();
                                    },
                                  ),
                                  const SizedBox(width: 8),
                                  SmartisanTitleBarIconButton(
                                    isDark: isDark,
                                    assetKey: 'btn_share',
                                    tooltip: '以图片形式分享',
                                    onTap: _openShareStudio,
                                  ),
                                ],
                              ),
                  ),
          ),
        Expanded(
          child: _loading
              ? _buildEmptyPaperPlaceholder(p)
              : note == null
                  ? Center(child: Text('未选择便签', style: TextStyle(color: p.timeText)))
                  : (note.isLocked && !_unlockedForSession)
                      ? _buildLockedGate(p)
                      : _buildAuthenticPaperSheet(p, note),
        ),
        if (note != null &&
            (!note.isLocked || _unlockedForSession) &&
            _editing &&
            _formatMode != EditorFormatMode.plain)
          _SmartisanQuickInputBar(
            isDark: isDark,
            mode: _formatMode,
            headingActive: _lineIsHeading,
            centerActive: _lineIsCenter,
            bulletActive: _lineIsBullet,
            quoteActive: _lineIsQuote,
            todoActive: _lineIsTodo,
            onHeading: () => _toggleLinePrefix('# '),
            onCenter: () => _toggleLinePrefix('[居中] '),
            onBullet: () => _toggleLinePrefix('- '),
            onBold: () => _insertFormatting('**', '**'),
            onQuote: () => _toggleLinePrefix('> '),
            onTodo: _toggleCurrentLineTodo,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: widget.controller.themeRevision,
      builder: (ctx, _, __) {
        final p = _resolvePalette(ctx);
        if (_textCtrl != null) {
          _textCtrl!.palette = p;
          _textCtrl!.fontScale = widget.controller.fontScale;
        }

        if (widget.externalTitleBar) {
          return _buildBodyColumn(p);
        }

        return PopScope(
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) _prepareClose();
          },
          child: Scaffold(
            backgroundColor: p.windowBg,
            body: SmartisanWoodBackground(
              isDark: p.isDark,
              child: _buildBodyColumn(p),
            ),
          ),
        );
      },
    );
  }

  Widget _buildLockedGate(SmartisanPalette p) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lock_outline_rounded, size: 48, color: p.listTitle),
            const SizedBox(height: 14),
            Text('此便签已端到端加密', style: TextStyle(color: p.listTitle, fontSize: 17)),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: _unlockSessionFlow,
              icon: const Icon(Icons.fingerprint_rounded),
              label: const Text('解锁查看'),
              style: FilledButton.styleFrom(
                backgroundColor: p.titleBarColor,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyPaperPlaceholder(SmartisanPalette p) {
    final isDark = p.isDark;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final bottomGap = bottomInset > 0 ? (bottomInset * 0.45).clamp(4.0, 14.0) : 6.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(0, 1, 0, bottomGap),
      child: Column(
        children: [
          Container(
            height: 50,
            decoration: BoxDecoration(
              image: SmartisanAssets.ninePatchDecoration(
                _effectivePaper.headerAssetKey,
                isDark: isDark,
                scale: 3.0,
              ),
            ),
          ),
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                image: SmartisanAssets.ninePatchDecoration(
                  _effectivePaper.footerAssetKey,
                  isDark: isDark,
                  scale: 3.0,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAuthenticPaperSheet(SmartisanPalette p, NoteDetailModel note) {
    final isDark = p.isDark;
    final ctrl = _textCtrl!;
    final folderName = widget.controller.folders
            .where((f) => f.id == note.folderId)
            .firstOrNull
            ?.name ??
        '全部便签';

    final timeStr = DateFormat('M月d日 HH:mm').format(note.updatedAt.toLocal());
    final wordCount = ctrl.text.replaceAll(RegExp(r'\s+'), '').length;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final bottomGap = _editing ? 0.0 : (bottomInset > 0 ? (bottomInset * 0.45).clamp(4.0, 14.0) : 6.0);

    final showRichReading = !_editing && _formatMode != EditorFormatMode.markdown;

    return Padding(
      padding: EdgeInsets.fromLTRB(0, 1, 0, bottomGap),
      child: Column(
        children: [
          Container(
            height: 50,
            decoration: BoxDecoration(
              image: SmartisanAssets.ninePatchDecoration(
                _effectivePaper.headerAssetKey,
                isDark: isDark,
                scale: 3.0,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(40, 2, 11, 2),
              child: Row(
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 78),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _showMoveFolderSheet,
                      child: Text(
                        folderName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: p.folderText,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '$timeStr | $wordCount 字',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: p.timeText,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  StarBounceButton(
                    starred: note.isStarred,
                    isDark: isDark,
                    useDetailIcon: true,
                    size: 30,
                    onTap: () async {
                      final updated =
                          await _core.updateNote(note.id, isStarred: !note.isStarred);
                      if (mounted) setState(() => _note = updated);
                      await widget.controller.refreshAll();
                    },
                  ),
                  const SizedBox(width: 2),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _showFormatAndMoreMenu,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Image(
                          image: SmartisanAssets.imageProvider(
                            _formatMode == EditorFormatMode.markdown
                                ? 'icon_mode_md'
                                : 'icon_mode_rtf',
                            isDark: isDark,
                            scale: 3.0,
                          ),
                          width: 30,
                          height: 30,
                        ),
                        Image(
                          image: SmartisanAssets.imageProvider(
                            'mode_arrow',
                            isDark: false,
                            scale: 3.0,
                          ),
                          width: 16,
                          height: 16,
                          color: p.folderText,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                image: SmartisanAssets.ninePatchDecoration(
                  _effectivePaper.footerAssetKey,
                  isDark: isDark,
                  scale: 3.0,
                ),
              ),
              child: LayoutBuilder(
                builder: (ctx, box) {
                  return GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: showRichReading
                        ? () => _enterEditMode(cursorOffset: ctrl.text.length)
                        : () => _focusNode.requestFocus(),
                    child: SingleChildScrollView(
                      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                      padding: const EdgeInsets.fromLTRB(0, 14, 0, 36),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: (box.maxHeight - 50).clamp(160.0, 2000.0),
                        ),
                        child: showRichReading
                            ? _RichReadingView(
                                content: ctrl.text,
                                palette: p,
                                fontScale: widget.controller.fontScale,
                                onToggleTodo: _toggleChecklistLineAtIndex,
                                onTapToEdit: (offset) => _enterEditMode(cursorOffset: offset),
                                onDeleteImage: _removeAttachmentFromText,
                              )
                            : Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  SmartisanMetrics.detailPaddingLeft,
                                  0,
                                  SmartisanMetrics.detailPaddingRight,
                                  0,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    TextField(
                                      controller: ctrl,
                                      focusNode: _focusNode,
                                      maxLines: null,
                                      keyboardType: TextInputType.multiline,
                                      cursorColor: p.cursorColor,
                                      cursorWidth: 2.0,
                                      onChanged: _onContentChanged,
                                      decoration: InputDecoration(
                                        border: InputBorder.none,
                                        isCollapsed: true,
                                        hintText: '写点什么…',
                                        hintStyle: TextStyle(
                                          color: p.timeText.withValues(alpha: 0.55),
                                          fontSize: SmartisanMetrics.detailBodySize *
                                              widget.controller.fontScale,
                                          height: 1.75,
                                        ),
                                      ),
                                    ),
                                    if (note.attachmentHashes.isNotEmpty) ...[
                                      const SizedBox(height: 16),
                                      for (final hash in note.attachmentHashes)
                                        _SmartisanImageCard(
                                          hash: hash,
                                          isDark: isDark,
                                          onDelete: () => _removeAttachmentFromText(hash),
                                        ),
                                    ],
                                  ],
                                ),
                              ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RichReadingView extends StatelessWidget {
  const _RichReadingView({
    required this.content,
    required this.palette,
    required this.fontScale,
    required this.onToggleTodo,
    required this.onTapToEdit,
    required this.onDeleteImage,
  });

  final String content;
  final SmartisanPalette palette;
  final double fontScale;
  final ValueChanged<int> onToggleTodo;
  final ValueChanged<int> onTapToEdit;
  final ValueChanged<String> onDeleteImage;

  static final RegExp _imgRe = RegExp(r'^!\[([^\]]*)\]\(attachment://([a-fA-F0-9]{64})\)$');
  static final RegExp _inlineRe = RegExp(r'(\*\*[^*\n]+\*\*)|(\*[^*\n]+\*)|(`[^`\n]+`)|(~~[^~\n]+~~)');

  @override
  Widget build(BuildContext context) {
    if (content.trim().isEmpty) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onTapToEdit(0),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            SmartisanMetrics.detailPaddingLeft,
            0,
            SmartisanMetrics.detailPaddingRight,
            180,
          ),
          child: Text(
            '写点什么…',
            style: TextStyle(
              color: palette.timeText.withValues(alpha: 0.55),
              fontSize: SmartisanMetrics.detailBodySize * fontScale,
              height: 1.75,
            ),
          ),
        ),
      );
    }

    final lines = content.split('\n');
    final widgets = <Widget>[];
    var charOffset = 0;

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final lineEndOffset = charOffset + line.length;
      final trimmed = line.trim();
      final imgMatch = _imgRe.firstMatch(trimmed);

      if (imgMatch != null) {
        widgets.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(34, 8, 14, 8),
            child: _SmartisanImageCard(
              hash: imgMatch.group(2)!,
              isDark: palette.isDark,
              onDelete: () => onDeleteImage(imgMatch.group(2)!),
            ),
          ),
        );
      } else if (line.startsWith('- [ ] ') || line.startsWith('- [x] ') || line.startsWith('- [X] ')) {
        final checked = !line.startsWith('- [ ] ');
        final body = line.substring(6);
        final baseStyle = TextStyle(
          color: checked ? palette.timeText : palette.bodyText,
          fontSize: SmartisanMetrics.detailBodySize * fontScale,
          height: 1.65,
          decoration: checked ? TextDecoration.lineThrough : null,
          decorationColor: palette.timeText,
        );
        widgets.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(33, 2, SmartisanMetrics.detailPaddingRight, 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onToggleTodo(i),
                  child: Image(
                    image: SmartisanAssets.imageProvider(
                      checked ? 'todo_checked' : 'todo_unchecked',
                      isDark: false,
                      scale: 3.0,
                    ),
                    width: 28,
                    height: 28,
                    color: (!checked && palette.isDark) ? const Color(0xFF7B7670) : null,
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onTapToEdit(lineEndOffset),
                    child: Padding(
                      padding: const EdgeInsets.only(top: 1.5),
                      child: _buildRichText(body, baseStyle),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      } else if (line.startsWith('- ')) {
        final body = line.substring(2);
        final baseStyle = TextStyle(
          color: palette.bodyText,
          fontSize: SmartisanMetrics.detailBodySize * fontScale,
          height: 1.72,
        );
        widgets.add(
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onTapToEdit(lineEndOffset),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(40, 2, SmartisanMetrics.detailPaddingRight, 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 11, right: 10),
                    child: Container(
                      width: 4.8,
                      height: 4.8,
                      decoration: BoxDecoration(
                        color: palette.isDark ? const Color(0xFF8A827A) : const Color(0x4C724F2D),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  Expanded(child: _buildRichText(body, baseStyle)),
                ],
              ),
            ),
          ),
        );
      } else if (line.startsWith('> ')) {
        final body = line.substring(2);
        final qStyle = TextStyle(
          color: palette.quoteText,
          fontSize: SmartisanMetrics.detailQuoteSize * fontScale,
          height: 1.7,
        );
        widgets.add(
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onTapToEdit(lineEndOffset),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(39, 4, SmartisanMetrics.detailPaddingRight, 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 5, right: 8),
                    child: Image(
                      image: SmartisanAssets.imageProvider(
                        palette.isDark ? 'quote_sign_dark' : 'quote_sign',
                        isDark: false,
                        scale: 3.0,
                      ),
                      width: 14,
                      height: 11,
                      color: palette.isDark
                          ? const Color(0xFF77716A)
                          : const Color(0x55724F2D),
                    ),
                  ),
                  Expanded(child: _buildRichText(body, qStyle)),
                ],
              ),
            ),
          ),
        );
      } else if (line.startsWith('# ') || line.startsWith('## ') || line.startsWith('### ')) {
        final level = line.startsWith('### ') ? 3 : (line.startsWith('## ') ? 2 : 1);
        final body = line.substring(level + 1);
        final size = (level == 1 ? 19.0 : (level == 2 ? 17.5 : 16.5)) * fontScale;
        final hStyle = TextStyle(
          color: palette.listTitle,
          fontSize: size,
          fontWeight: FontWeight.w700,
          height: 1.5,
        );
        widgets.add(
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onTapToEdit(lineEndOffset),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                SmartisanMetrics.detailPaddingLeft,
                4,
                SmartisanMetrics.detailPaddingRight,
                4,
              ),
              child: _buildRichText(body, hStyle),
            ),
          ),
        );
      } else if (line.startsWith('[居中] ')) {
        final body = line.substring(5);
        final cStyle = TextStyle(
          color: palette.bodyText,
          fontSize: SmartisanMetrics.detailBodySize * fontScale,
          height: 1.72,
        );
        widgets.add(
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onTapToEdit(lineEndOffset),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                SmartisanMetrics.detailPaddingLeft,
                2,
                SmartisanMetrics.detailPaddingRight,
                2,
              ),
              child: _buildRichText(body, cStyle, align: TextAlign.center),
            ),
          ),
        );
      } else if (trimmed == '---' || trimmed == '***') {
        widgets.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(
              SmartisanMetrics.detailPaddingLeft,
              10,
              SmartisanMetrics.detailPaddingRight,
              10,
            ),
            child: Container(height: 0.8, color: palette.dividerDark),
          ),
        );
      } else if (trimmed.isEmpty) {
        widgets.add(
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onTapToEdit(lineEndOffset),
            child: const SizedBox(height: 14, width: double.infinity),
          ),
        );
      } else {
        final pStyle = TextStyle(
          color: palette.bodyText,
          fontSize: SmartisanMetrics.detailBodySize * fontScale,
          height: 1.75,
        );
        widgets.add(
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onTapToEdit(lineEndOffset),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                SmartisanMetrics.detailPaddingLeft,
                1,
                SmartisanMetrics.detailPaddingRight,
                2,
              ),
              child: _buildRichText(line, pStyle),
            ),
          ),
        );
      }
      charOffset += line.length + 1;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: widgets,
    );
  }

  Widget _buildRichText(String text, TextStyle base, {TextAlign align = TextAlign.start}) {
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final m in _inlineRe.allMatches(text)) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, m.start), style: base));
      }
      final tok = m.group(0)!;
      if (tok.startsWith('**') && tok.endsWith('**') && tok.length > 4) {
        spans.add(
          TextSpan(
            text: tok.substring(2, tok.length - 2),
            style: base.copyWith(fontWeight: FontWeight.w700, color: palette.listTitle),
          ),
        );
      } else if (tok.startsWith('*') && tok.endsWith('*') && tok.length > 2) {
        spans.add(
          TextSpan(
            text: tok.substring(1, tok.length - 1),
            style: base.copyWith(fontStyle: FontStyle.italic),
          ),
        );
      } else if (tok.startsWith('`') && tok.endsWith('`') && tok.length > 2) {
        spans.add(
          TextSpan(
            text: tok.substring(1, tok.length - 1),
            style: base.copyWith(
              fontFamily: 'monospace',
              fontSize: (base.fontSize ?? 16) * 0.88,
              backgroundColor: palette.selectionBg.withValues(alpha: 0.45),
            ),
          ),
        );
      } else if (tok.startsWith('~~') && tok.endsWith('~~') && tok.length > 4) {
        spans.add(
          TextSpan(
            text: tok.substring(2, tok.length - 2),
            style: base.copyWith(
              color: palette.timeText,
              decoration: TextDecoration.lineThrough,
            ),
          ),
        );
      } else {
        spans.add(TextSpan(text: tok, style: base));
      }
      cursor = m.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor), style: base));
    }
    return Text.rich(TextSpan(children: spans), textAlign: align);
  }
}

class _SmartisanImageCard extends StatelessWidget {
  const _SmartisanImageCard({
    required this.hash,
    required this.isDark,
    required this.onDelete,
  });

  final String hash;
  final bool isDark;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final path = RustCore.instance.cachedAttachmentPath(hash);
    if (path == null) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
      decoration: BoxDecoration(
        image: SmartisanAssets.ninePatchDecoration(
          'detail_img_bg',
          isDark: isDark,
          scale: 3.0,
        ),
      ),
      child: Stack(
        children: [
          GestureDetector(
            onTap: () {
              showDialog<void>(
                context: context,
                barrierColor: Colors.black.withValues(alpha: 0.90),
                builder: (ctx) => GestureDetector(
                  onTap: () => Navigator.pop(ctx),
                  child: InteractiveViewer(
                    child: Center(child: Image.file(File(path), fit: BoxFit.contain)),
                  ),
                ),
              );
            },
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: Image.file(File(path), fit: BoxFit.cover, width: double.infinity),
            ),
          ),
          Positioned(
            top: 6,
            left: 6,
            child: GestureDetector(
              onTap: onDelete,
              child: Image(
                image: SmartisanAssets.imageProvider('img_btn_delete', isDark: false, scale: 3.0),
                width: 44,
                height: 44,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SmartisanQuickInputBar extends StatelessWidget {
  const _SmartisanQuickInputBar({
    required this.isDark,
    required this.mode,
    required this.headingActive,
    required this.centerActive,
    required this.bulletActive,
    required this.quoteActive,
    required this.todoActive,
    required this.onHeading,
    required this.onCenter,
    required this.onBullet,
    required this.onBold,
    required this.onQuote,
    required this.onTodo,
  });

  final bool isDark;
  final EditorFormatMode mode;
  final bool headingActive;
  final bool centerActive;
  final bool bulletActive;
  final bool quoteActive;
  final bool todoActive;
  final VoidCallback onHeading;
  final VoidCallback onCenter;
  final VoidCallback onBullet;
  final VoidCallback onBold;
  final VoidCallback onQuote;
  final VoidCallback onTodo;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    if (mode == EditorFormatMode.markdown) {
      return Container(
        color: isDark ? const Color(0xFF1F1D1F) : const Color(0xFFF6EBD5),
        padding: EdgeInsets.only(bottom: bottom),
        child: SizedBox(
          height: SmartisanMetrics.quickInputBarHeight,
          child: Row(
            children: [
              _MdBarBtn(isDark: isDark, bgKey: 'md_btn_left', label: '# 标题', onTap: onHeading),
              _MdBarBtn(isDark: isDark, bgKey: 'md_btn_center', label: '[居中]', onTap: onCenter),
              _MdBarBtn(isDark: isDark, bgKey: 'md_btn_center', label: '- 列表', onTap: onBullet),
              _MdBarBtn(isDark: isDark, bgKey: 'md_btn_center', label: '**加粗**', onTap: onBold),
              _MdBarBtn(isDark: isDark, bgKey: 'md_btn_center', label: '> 引用', onTap: onQuote),
              _MdBarBtn(isDark: isDark, bgKey: 'md_btn_right', label: '待办', onTap: onTodo),
            ],
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF38332A) : const Color(0xFFF9E9C3),
        border: Border(
          top: BorderSide(
            color: isDark ? const Color(0xFF5F503C) : const Color(0xFFE6B972),
            width: 0.8,
          ),
        ),
      ),
      padding: EdgeInsets.only(bottom: bottom),
      child: SizedBox(
        height: SmartisanMetrics.quickInputBarHeight,
        child: Row(
          children: [
            _RtfBarBtn(
              isDark: isDark,
              assetKey: 'rtf_h',
              label: '标题',
              active: headingActive,
              onTap: onHeading,
            ),
            _RtfBarBtn(
              isDark: isDark,
              assetKey: 'rtf_center',
              label: '居中',
              active: centerActive,
              onTap: onCenter,
            ),
            _RtfBarBtn(
              isDark: isDark,
              assetKey: 'rtf_list',
              label: '列表',
              active: bulletActive,
              onTap: onBullet,
            ),
            _RtfBarBtn(
              isDark: isDark,
              assetKey: 'rtf_b',
              label: '加粗',
              active: false,
              onTap: onBold,
            ),
            _RtfBarBtn(
              isDark: isDark,
              assetKey: 'rtf_quote',
              label: '引用',
              active: quoteActive,
              onTap: onQuote,
            ),
            _RtfBarBtn(
              isDark: isDark,
              assetKey: 'rtf_todo',
              label: '待办',
              active: todoActive,
              showRightDivider: false,
              onTap: onTodo,
            ),
          ],
        ),
      ),
    );
  }
}

class _RtfBarBtn extends StatefulWidget {
  const _RtfBarBtn({
    required this.isDark,
    required this.assetKey,
    required this.label,
    required this.active,
    required this.onTap,
    this.showRightDivider = true,
  });

  final bool isDark;
  final String assetKey;
  final String label;
  final bool active;
  final VoidCallback onTap;
  final bool showRightDivider;

  @override
  State<_RtfBarBtn> createState() => _RtfBarBtnState();
}

class _RtfBarBtnState extends State<_RtfBarBtn> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final highlighted = _down || widget.active;
    final bgColor = widget.isDark
        ? (highlighted ? const Color(0xFF2E2921) : const Color(0xFF38332A))
        : (highlighted ? const Color(0xFFF7E2B4) : const Color(0xFFF9E9C3));
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) {
          setState(() => _down = false);
          widget.onTap();
        },
        child: Container(
          height: SmartisanMetrics.quickInputBarHeight,
          decoration: BoxDecoration(
            color: bgColor,
            border: widget.showRightDivider
                ? Border(
                    right: BorderSide(
                      color: widget.isDark ? const Color(0xFF4D4436) : const Color(0xFFEFCE92),
                      width: 0.7,
                    ),
                  )
                : null,
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              ClipRect(
                child: Align(
                  alignment: Alignment.centerLeft,
                  widthFactor: 0.90,
                  child: Image(
                    image: SmartisanAssets.imageProvider(
                      highlighted ? '${widget.assetKey}_active' : widget.assetKey,
                      isDark: widget.isDark,
                      scale: 3.0,
                    ),
                    height: 41,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
              Positioned(
                bottom: 3,
                child: Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: 9,
                    height: 1.0,
                    color: highlighted
                        ? (widget.isDark ? const Color(0xFFE0AB6E) : const Color(0xFFC57B27))
                        : (widget.isDark ? const Color(0xFFC9A678) : const Color(0xFFB38B59)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MdBarBtn extends StatefulWidget {
  const _MdBarBtn({
    required this.isDark,
    required this.bgKey,
    required this.label,
    required this.onTap,
  });

  final bool isDark;
  final String bgKey;
  final String label;
  final VoidCallback onTap;

  @override
  State<_MdBarBtn> createState() => _MdBarBtnState();
}

class _MdBarBtnState extends State<_MdBarBtn> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) {
          setState(() => _down = false);
          widget.onTap();
        },
        child: Container(
          height: SmartisanMetrics.quickInputBarHeight,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            image: SmartisanAssets.ninePatchDecoration(
              _down ? 'md_btn_pressed' : widget.bgKey,
              isDark: widget.isDark,
              scale: 3.0,
            ),
          ),
          child: Text(
            widget.label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: widget.isDark ? const Color(0xFF98BF6F) : const Color(0xFF95AC3E),
            ),
          ),
        ),
      ),
    );
  }
}
