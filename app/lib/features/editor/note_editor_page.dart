import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:local_auth/local_auth.dart';

import '../../bridge/rust_bridge.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/paper_surface.dart';
import '../../widgets/smartisan_app_bar.dart';
import '../../widgets/smartisan_icons.dart';
import '../ai_assistant/ai_write_sheet.dart';
import '../share_studio/share_studio_page.dart';
import 'markdown_text_controller.dart';
import 'version_history_sheet.dart';

class NoteEditorPage extends StatefulWidget {
  const NoteEditorPage({
    super.key,
    required this.controller,
    required this.noteId,
    required this.onOpenLinkedNote,
    this.embedded = false,
  });

  final AppController controller;
  final String noteId;
  final ValueChanged<String> onOpenLinkedNote;
  final bool embedded;

  @override
  State<NoteEditorPage> createState() => _NoteEditorPageState();
}

class _NoteEditorPageState extends State<NoteEditorPage> {
  final RustCore _core = RustCore.instance;
  final ScrollController _scrollCtrl = ScrollController();
  final FocusNode _focusNode = FocusNode();
  final ImagePicker _picker = ImagePicker();

  NoteDetailModel? _note;
  SmartisanMarkdownController? _textCtrl;
  List<NoteSummaryModel> _backlinks = const [];
  bool _loading = true;
  bool _previewMode = false;
  bool _dirty = false;
  bool _saving = false;
  bool _unlockedForSession = false;
  String? _activePassphrase;
  double _scrollOffset = 0;
  Timer? _saveDebounce;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(() {
      if (mounted) setState(() => _scrollOffset = _scrollCtrl.offset);
    });
    _loadNote();
  }

  @override
  void didUpdateWidget(covariant NoteEditorPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.noteId != widget.noteId) {
      _flushSave();
      _loadNote();
    }
  }

  @override
  void dispose() {
    _saveDebounce?.cancel();
    _flushSave();
    _textCtrl?.dispose();
    _scrollCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  SmartisanPalette get _notePalette {
    final style = _note?.paperStyle ?? widget.controller.appPaperStyle;
    return SmartisanPalette.forPaper(style);
  }

  Future<void> _loadNote() async {
    setState(() {
      _loading = true;
      _unlockedForSession = false;
      _activePassphrase = null;
    });

    final note = await _core.getNote(widget.noteId);
    if (!mounted) return;
    if (note == null) {
      setState(() {
        _note = null;
        _loading = false;
      });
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

    final palette = SmartisanPalette.forPaper(note.paperStyle);
    _textCtrl?.dispose();
    _textCtrl = SmartisanMarkdownController(
      text: content,
      palette: palette,
      fontScale: widget.controller.fontScale,
    );

    final backlinks = note.isLocked ? <NoteSummaryModel>[] : await _core.getBacklinks(note.title);
    if (!mounted) return;
    setState(() {
      _note = note;
      _backlinks = backlinks;
      _loading = false;
      _dirty = false;
    });
  }

  void _onContentChanged(String value) {
    if (!_dirty) {
      setState(() => _dirty = true);
    }
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 550), _flushSave);
  }

  Future<void> _flushSave() async {
    final note = _note;
    final ctrl = _textCtrl;
    if (!_dirty || note == null || ctrl == null) return;
    _dirty = false;
    if (mounted) setState(() => _saving = true);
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
        final links = updated.isLocked
            ? <NoteSummaryModel>[]
            : await _core.getBacklinks(updated.title);
        if (mounted) {
          setState(() {
            _note = updated;
            _backlinks = links;
            _saving = false;
          });
        }
      }
      unawaited(widget.controller.refreshAll());
      widget.controller.scheduleAutoSync();
    } catch (_) {
      if (mounted) setState(() => _saving = false);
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

  void _insertLinePrefix(String prefix) {
    final ctrl = _textCtrl;
    if (ctrl == null) return;
    HapticFeedback.selectionClick();
    final text = ctrl.text;
    final pos = ctrl.selection.isValid ? ctrl.selection.start : text.length;
    final lineStart = pos == 0 ? 0 : (text.lastIndexOf('\n', pos - 1) + 1);
    final nextText = text.replaceRange(lineStart, lineStart, prefix);
    ctrl.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: pos + prefix.length),
    );
    _onContentChanged(nextText);
  }

  Future<void> _pickAndInsertImage() async {
    final file = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 84);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    final saved = await _core.saveAttachmentBytes(bytes, mimeType: 'image/jpeg');
    final meta = saved['meta'] as Map<String, dynamic>;
    final hash = meta['sha256'] as String;
    _insertFormatting('\n![点击补充图注](attachment://$hash)\n');
    await _flushSave();
  }

  Future<void> _openAiAssistant() async {
    final ctrl = _textCtrl;
    final note = _note;
    if (ctrl == null || note == null) return;
    final sel = ctrl.selection;
    final hasSelection = sel.isValid && !sel.isCollapsed;
    final targetText = hasSelection
        ? ctrl.text.substring(sel.start, sel.end)
        : ctrl.text;

    if (targetText.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先输入或选中需要 AI 处理的文字')),
      );
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => AiWriteSheet(
        palette: _notePalette,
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
      MaterialPageRoute(
        builder: (_) => ShareStudioPage(
          controller: widget.controller,
          note: note.copyWith(content: ctrl.text),
        ),
      ),
    );
  }

  Future<void> _toggleLockFlow() async {
    final note = _note;
    if (note == null) return;
    await _flushSave();

    final hasMaster = await _core.hasVaultPassphrase();
    if (!mounted) return;
    final pass = await _promptPassphrase(
      title: note.isLocked
          ? '永久解除此便签加密'
          : (hasMaster ? '输入保险箱密码加密此便签' : '设置端到端加密主密码'),
      creating: !hasMaster,
    );
    if (pass == null || pass.isEmpty) return;

    if (!hasMaster) {
      await _core.setVaultPassphrase(pass);
    } else {
      final valid = await _core.verifyVaultPassphrase(pass);
      if (!valid) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('密码不正确')),
        );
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
        final canBio = await auth.canCheckBiometrics;
        if (canBio) {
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

    final pass = await _promptPassphrase(title: '输入密码解锁私密便签', creating: false);
    if (pass == null || pass.isEmpty) return;
    try {
      final plain = await _core.decryptLockedNote(note.id, pass);
      widget.controller.setSessionVaultPassphrase(pass);
      _applyUnlockedContent(plain, pass);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('密码错误或密文已损坏')),
      );
    }
  }

  void _applyUnlockedContent(String plain, String pass) {
    _textCtrl?.dispose();
    _textCtrl = SmartisanMarkdownController(
      text: plain,
      palette: _notePalette,
      fontScale: widget.controller.fontScale,
    );
    setState(() {
      _unlockedForSession = true;
      _activePassphrase = pass;
    });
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
              decoration: const InputDecoration(labelText: '密码（Argon2id + XChaCha20 加密）'),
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
            child: const Text('确认'),
          ),
        ],
      ),
    );
  }

  Future<void> _showMoreSheet() async {
    final note = _note;
    if (note == null) return;
    final p = _notePalette;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: p.surfaceElevated,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
        ),
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: p.dividerDark,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              '本篇信纸皮肤',
              style: TextStyle(color: p.timeText, fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            PaperStyleSelector(
              selected: note.paperStyle,
              onSelect: (style) async {
                Navigator.pop(ctx);
                final updated = await _core.updateNote(note.id, paperStyle: style);
                _textCtrl?.palette = SmartisanPalette.forPaper(style);
                setState(() => _note = updated);
                await widget.controller.refreshAll();
                widget.controller.scheduleAutoSync();
              },
            ),
            const SizedBox(height: 16),
            SmartisanDivider(palette: p),
            ListTile(
              leading: Icon(Icons.push_pin_outlined, color: p.listTitle),
              title: Text(note.isPinned ? '取消回形针置顶' : '回形针置顶'),
              onTap: () async {
                Navigator.pop(ctx);
                final updated = await _core.updateNote(note.id, isPinned: !note.isPinned);
                setState(() => _note = updated);
                await widget.controller.refreshAll();
              },
            ),
            ListTile(
              leading: Icon(Icons.folder_open_outlined, color: p.listTitle),
              title: const Text('移动到文件夹'),
              onTap: () {
                Navigator.pop(ctx);
                _showMoveFolderSheet();
              },
            ),
            if (!note.isLocked)
              ListTile(
                leading: Icon(Icons.history_rounded, color: p.listTitle),
                title: const Text('时光机历史版本'),
                onTap: () {
                  Navigator.pop(ctx);
                  showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (_) => VersionHistorySheet(
                      noteId: note.id,
                      currentContent: _textCtrl?.text ?? note.content,
                      palette: _notePalette,
                      onRestored: (restored) {
                        _textCtrl?.text = restored.content;
                        setState(() => _note = restored);
                        widget.controller.refreshAll();
                      },
                    ),
                  );
                },
              ),
            ListTile(
              leading: Icon(
                note.isLocked ? Icons.lock_open_rounded : Icons.enhanced_encryption_outlined,
                color: p.listTitle,
              ),
              title: Text(note.isLocked ? '永久解除端到端加密' : '端到端加密此便签'),
              onTap: () {
                Navigator.pop(ctx);
                _toggleLockFlow();
              },
            ),
            ListTile(
              leading: Icon(Icons.delete_outline_rounded, color: p.warningRed),
              title: Text('移入回收站', style: TextStyle(color: p.warningRed)),
              onTap: () async {
                Navigator.pop(ctx);
                await widget.controller.softDeleteNote(note.id);
                if (!widget.embedded && mounted) {
                  Navigator.pop(context);
                }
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
    final p = _notePalette;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.surfaceElevated,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.all_inbox_outlined),
              title: const Text('未分类'),
              trailing: note.folderId == null ? const Icon(Icons.check_rounded) : null,
              onTap: () async {
                Navigator.pop(ctx);
                final updated = await _core.updateNote(note.id, folderId: null, updateFolder: true);
                setState(() => _note = updated);
                await widget.controller.refreshAll();
              },
            ),
            for (final f in widget.controller.folders)
              ListTile(
                leading: const Icon(Icons.folder_outlined),
                title: Text(f.name),
                trailing: note.folderId == f.id ? const Icon(Icons.check_rounded) : null,
                onTap: () async {
                  Navigator.pop(ctx);
                  final updated = await _core.updateNote(
                    note.id,
                    folderId: f.id,
                    updateFolder: true,
                  );
                  setState(() => _note = updated);
                  await widget.controller.refreshAll();
                },
              ),
          ],
        ),
      ),
    );
  }

  void _toggleChecklistInPreview(int lineIndex) {
    final ctrl = _textCtrl;
    if (ctrl == null) return;
    HapticFeedback.lightImpact();
    final lines = ctrl.text.split('\n');
    if (lineIndex < 0 || lineIndex >= lines.length) return;
    final line = lines[lineIndex];
    if (line.startsWith('- [ ] ')) {
      lines[lineIndex] = '- [x] ${line.substring(6)}';
    } else if (line.startsWith('- [x] ') || line.startsWith('- [X] ')) {
      lines[lineIndex] = '- [ ] ${line.substring(6)}';
    }
    final next = lines.join('\n');
    ctrl.text = next;
    _onContentChanged(next);
    _flushSave();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final p = _notePalette;
    final note = _note;

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _flushSave();
      },
      child: Scaffold(
        backgroundColor: p.paperBg,
        body: PaperSurface(
          palette: p,
          showLines: widget.controller.showPaperLines,
          lineSpacing: 30.0 * widget.controller.fontScale,
          scrollOffset: _scrollOffset,
          child: Column(
            children: [
              SmartisanTitleBar(
                palette: p,
                title: _saving
                    ? '保存中…'
                    : (note == null
                        ? '便签'
                        : '${note.wordCount} 字${_dirty ? ' · 编辑中' : ''}'),
                subtitle: note == null
                    ? null
                    : DateFormat('yyyy/MM/dd HH:mm').format(note.updatedAt.toLocal()),
                leading: widget.embedded
                    ? SmartisanBarButton(
                        palette: p,
                        icon: _previewMode ? Icons.edit_outlined : Icons.chrome_reader_mode_outlined,
                        label: _previewMode ? '编辑' : '阅读',
                        onTap: () => setState(() => _previewMode = !_previewMode),
                      )
                    : SmartisanBarButton(
                        palette: p,
                        icon: Icons.arrow_back_ios_new_rounded,
                        label: '便签',
                        onTap: () async {
                          await _flushSave();
                          if (context.mounted) Navigator.pop(context);
                        },
                      ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!widget.embedded) ...[
                      SmartisanBarButton(
                        palette: p,
                        icon: _previewMode ? Icons.edit_rounded : Icons.visibility_outlined,
                        tooltip: _previewMode ? '切回编辑' : '沉浸阅读/勾选清单',
                        onTap: () => setState(() => _previewMode = !_previewMode),
                      ),
                      const SizedBox(width: 5),
                    ],
                    if (note != null && (!note.isLocked || _unlockedForSession)) ...[
                      SmartisanBarButton(
                        palette: p,
                        icon: Icons.auto_awesome_rounded,
                        tooltip: 'AI 写作助手',
                        onTap: _openAiAssistant,
                      ),
                      const SizedBox(width: 5),
                      SmartisanBarButton(
                        palette: p,
                        icon: Icons.ios_share_rounded,
                        tooltip: '生成经典长图 / 导出',
                        onTap: _openShareStudio,
                      ),
                      const SizedBox(width: 5),
                    ],
                    SmartisanBarButton(
                      palette: p,
                      icon: Icons.more_horiz_rounded,
                      tooltip: '信纸与更多',
                      onTap: _showMoreSheet,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _loading
                    ? Center(child: CircularProgressIndicator(color: p.listTitle))
                    : note == null
                        ? Center(child: Text('未选择便签', style: TextStyle(color: p.timeText)))
                        : (note.isLocked && !_unlockedForSession)
                            ? _buildLockedGate(p)
                            : _buildEditorWorkspace(p, note),
              ),
              if (note != null && (!note.isLocked || _unlockedForSession) && !_previewMode)
                _SmartisanKeyboardToolbar(
                  palette: p,
                  onHeading: () => _insertLinePrefix('# '),
                  onBold: () => _insertFormatting('**', '**'),
                  onQuote: () => _insertLinePrefix('> '),
                  onChecklist: () => _insertLinePrefix('- [ ] '),
                  onBullet: () => _insertLinePrefix('- '),
                  onCode: () => _insertFormatting('`', '`'),
                  onWikiLink: () => _insertFormatting('[[', ']]'),
                  onTag: () => _insertFormatting('#'),
                  onImage: _pickAndInsertImage,
                  onAi: _openAiAssistant,
                  onDismissKeyboard: () => _focusNode.unfocus(),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLockedGate(SmartisanPalette p) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: p.surfaceElevated,
                border: Border.all(color: p.dividerDark),
              ),
              child: Icon(Icons.lock_rounded, size: 32, color: p.listTitle),
            ),
            const SizedBox(height: 18),
            Text(
              '此便签已端到端加密',
              style: TextStyle(color: p.listTitle, fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              '使用 Argon2id + XChaCha20-Poly1305 保护，云端仅存密文',
              textAlign: TextAlign.center,
              style: TextStyle(color: p.timeText, fontSize: 13),
            ),
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: _unlockSessionFlow,
              icon: const Icon(Icons.fingerprint_rounded),
              label: const Text('解锁查看与编辑'),
              style: FilledButton.styleFrom(
                backgroundColor: p.titleBarBottom,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEditorWorkspace(SmartisanPalette p, NoteDetailModel note) {
    final ctrl = _textCtrl!;
    final folderName = widget.controller.folders
            .where((f) => f.id == note.folderId)
            .firstOrNull
            ?.name ??
        '未分类';

    return Stack(
      children: [
        SingleChildScrollView(
          controller: _scrollCtrl,
          padding: const EdgeInsets.fromLTRB(
            SmartisanMetrics.detailPaddingLeft,
            14,
            SmartisanMetrics.detailPaddingRight,
            64,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  GestureDetector(
                    onTap: _showMoveFolderSheet,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                      decoration: BoxDecoration(
                        color: p.selectionBg.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.folder_outlined, size: 13, color: p.folderText),
                          const SizedBox(width: 4),
                          Text(
                            folderName,
                            style: TextStyle(fontSize: 12, color: p.folderText),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (note.isLocked)
                    Icon(Icons.verified_user_outlined, size: 15, color: p.markdownAccent),
                  const Spacer(),
                  StarBounceButton(
                    starred: note.isStarred,
                    palette: p,
                    size: 21,
                    onTap: () async {
                      final updated = await _core.updateNote(note.id, isStarred: !note.isStarred);
                      setState(() => _note = updated);
                      await widget.controller.refreshAll();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SmartisanDivider(palette: p),
              const SizedBox(height: 12),
              if (_previewMode)
                _InteractiveReaderView(
                  content: ctrl.text,
                  palette: p,
                  fontScale: widget.controller.fontScale,
                  onToggleChecklist: _toggleChecklistInPreview,
                  onWikiLinkTap: (title) => _navigateWikiLink(title),
                )
              else
                TextField(
                  controller: ctrl,
                  focusNode: _focusNode,
                  maxLines: null,
                  keyboardType: TextInputType.multiline,
                  cursorColor: p.cursorColor,
                  cursorWidth: 2.2,
                  onChanged: _onContentChanged,
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    hintText: '写下此刻的想法…\n\n支持 Markdown、- [ ] 清单、[[双链]]、#标签',
                    hintStyle: TextStyle(
                      color: p.timeText.withValues(alpha: 0.6),
                      fontSize: SmartisanMetrics.detailBodySize * widget.controller.fontScale,
                      height: 1.7,
                    ),
                  ),
                ),
              if (!_previewMode && note.attachmentHashes.isNotEmpty) ...[
                const SizedBox(height: 16),
                _InlineAttachmentGallery(hashes: note.attachmentHashes, palette: p),
              ],
              if (_backlinks.isNotEmpty) ...[
                const SizedBox(height: 28),
                SmartisanDivider(palette: p),
                const SizedBox(height: 12),
                Text(
                  '反向链接（${_backlinks.length} 篇提及此便签）',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: p.timeText,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _backlinks.map((b) {
                    return ActionChip(
                      avatar: Icon(Icons.link_rounded, size: 15, color: p.linkBlue),
                      label: Text(b.title, style: TextStyle(color: p.listTitle, fontSize: 12.5)),
                      backgroundColor: p.cardBg,
                      side: BorderSide(color: p.dividerDark),
                      onPressed: () => widget.onOpenLinkedNote(b.id),
                    );
                  }).toList(),
                ),
              ],
            ],
          ),
        ),
        if (note.isPinned)
          Positioned(
            left: 14,
            top: -2,
            child: PaperclipPinBadge(isDark: p.isDark, size: 28),
          ),
      ],
    );
  }

  Future<void> _navigateWikiLink(String targetTitle) async {
    final hits = await _core.searchNotes(targetTitle);
    final exact = hits
        .where((h) => h.note.title.toLowerCase() == targetTitle.toLowerCase())
        .firstOrNull;
    if (exact != null) {
      widget.onOpenLinkedNote(exact.note.id);
    } else if (hits.isNotEmpty) {
      widget.onOpenLinkedNote(hits.first.note.id);
    } else if (mounted) {
      final created = await widget.controller.createNewNote(initialContent: '# $targetTitle\n\n');
      widget.onOpenLinkedNote(created.id);
    }
  }
}

class _SmartisanKeyboardToolbar extends StatelessWidget {
  const _SmartisanKeyboardToolbar({
    required this.palette,
    required this.onHeading,
    required this.onBold,
    required this.onQuote,
    required this.onChecklist,
    required this.onBullet,
    required this.onCode,
    required this.onWikiLink,
    required this.onTag,
    required this.onImage,
    required this.onAi,
    required this.onDismissKeyboard,
  });

  final SmartisanPalette palette;
  final VoidCallback onHeading;
  final VoidCallback onBold;
  final VoidCallback onQuote;
  final VoidCallback onChecklist;
  final VoidCallback onBullet;
  final VoidCallback onCode;
  final VoidCallback onWikiLink;
  final VoidCallback onTag;
  final VoidCallback onImage;
  final VoidCallback onAi;
  final VoidCallback onDismissKeyboard;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final p = palette;
    return Container(
      padding: EdgeInsets.only(bottom: bottomInset > 0 ? bottomInset : 4, top: 4),
      decoration: BoxDecoration(
        color: p.surfaceElevated,
        border: Border(top: BorderSide(color: p.dividerDark, width: 0.9)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: p.isDark ? 0.35 : 0.08),
            blurRadius: 8,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SizedBox(
        height: 40,
        child: Row(
          children: [
            Expanded(
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                children: [
                  _ToolBtn(label: 'H', palette: p, onTap: onHeading),
                  _ToolBtn(label: 'B', bold: true, palette: p, onTap: onBold),
                  _ToolBtn(icon: Icons.check_box_outlined, palette: p, onTap: onChecklist),
                  _ToolBtn(icon: Icons.format_quote_rounded, palette: p, onTap: onQuote),
                  _ToolBtn(icon: Icons.format_list_bulleted_rounded, palette: p, onTap: onBullet),
                  _ToolBtn(icon: Icons.code_rounded, palette: p, onTap: onCode),
                  _ToolBtn(label: '[[ ]]', palette: p, onTap: onWikiLink),
                  _ToolBtn(label: '#标签', palette: p, onTap: onTag),
                  _ToolBtn(icon: Icons.image_outlined, palette: p, onTap: onImage),
                  _ToolBtn(
                    icon: Icons.auto_awesome_rounded,
                    accent: true,
                    palette: p,
                    onTap: onAi,
                  ),
                ],
              ),
            ),
            Container(width: 0.8, height: 22, color: p.dividerDark),
            IconButton(
              onPressed: onDismissKeyboard,
              icon: Icon(Icons.keyboard_hide_outlined, size: 19, color: p.folderText),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
      ),
    );
  }
}

class _ToolBtn extends StatelessWidget {
  const _ToolBtn({
    required this.palette,
    required this.onTap,
    this.label,
    this.icon,
    this.bold = false,
    this.accent = false,
  });

  final SmartisanPalette palette;
  final VoidCallback onTap;
  final String? label;
  final IconData? icon;
  final bool bold;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final fg = accent ? palette.markdownAccent : palette.listTitle;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 3),
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minWidth: 36),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: accent
                ? palette.markdownAccent.withValues(alpha: 0.14)
                : palette.paperBg.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: accent
                  ? palette.markdownAccent.withValues(alpha: 0.45)
                  : palette.dividerDark,
            ),
          ),
          child: icon != null
              ? Icon(icon, size: 18, color: fg)
              : Text(
                  label!,
                  style: TextStyle(
                    color: fg,
                    fontSize: 13.5,
                    fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
        ),
      ),
    );
  }
}

class _InlineAttachmentGallery extends StatelessWidget {
  const _InlineAttachmentGallery({
    required this.hashes,
    required this.palette,
  });

  final List<String> hashes;
  final SmartisanPalette palette;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: hashes.map((h) {
        return FutureBuilder<String?>(
          future: RustCore.instance.getAttachmentPath(h),
          builder: (ctx, snap) {
            final path = snap.data;
            if (path == null) return const SizedBox.shrink();
            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: palette.dividerDark),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.file(File(path), fit: BoxFit.cover),
              ),
            );
          },
        );
      }).toList(),
    );
  }
}

class _InteractiveReaderView extends StatelessWidget {
  const _InteractiveReaderView({
    required this.content,
    required this.palette,
    required this.fontScale,
    required this.onToggleChecklist,
    required this.onWikiLinkTap,
  });

  final String content;
  final SmartisanPalette palette;
  final double fontScale;
  final ValueChanged<int> onToggleChecklist;
  final ValueChanged<String> onWikiLinkTap;

  static final RegExp _imgRe = RegExp(r'^!\[([^\]]*)\]\(attachment://([a-fA-F0-9]{64})\)$');
  static final RegExp _linkRe = RegExp(r'\[\[([^\[\]\n]+)\]\]');

  @override
  Widget build(BuildContext context) {
    final lines = content.split('\n');
    final widgets = <Widget>[];
    var inCode = false;
    final codeBuf = <String>[];

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.trim().startsWith('```')) {
        if (inCode) {
          widgets.add(_buildCodeBlock(codeBuf.join('\n')));
          codeBuf.clear();
          inCode = false;
        } else {
          inCode = true;
        }
        continue;
      }
      if (inCode) {
        codeBuf.add(line);
        continue;
      }

      final imgMatch = _imgRe.firstMatch(line.trim());
      if (imgMatch != null) {
        widgets.add(_buildImageBlock(imgMatch.group(2)!, imgMatch.group(1)!));
        continue;
      }

      if (line.startsWith('# ')) {
        widgets.add(Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 8),
          child: Text(
            line.substring(2),
            style: TextStyle(
              color: palette.listTitle,
              fontSize: 22 * fontScale,
              fontWeight: FontWeight.w700,
              height: 1.38,
            ),
          ),
        ));
      } else if (line.startsWith('## ')) {
        widgets.add(Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 6),
          child: Text(
            line.substring(3),
            style: TextStyle(
              color: palette.listTitle,
              fontSize: 18.5 * fontScale,
              fontWeight: FontWeight.w700,
              height: 1.42,
            ),
          ),
        ));
      } else if (line.startsWith('> ')) {
        widgets.add(Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: palette.cursorColor, width: 3)),
            color: palette.selectionBg.withValues(alpha: 0.25),
          ),
          child: Text(
            line.substring(2),
            style: TextStyle(
              color: palette.quoteText,
              fontSize: 14.5 * fontScale,
              fontStyle: FontStyle.italic,
              height: 1.65,
            ),
          ),
        ));
      } else if (line.startsWith('- [ ] ') || line.startsWith('- [x] ') || line.startsWith('- [X] ')) {
        final checked = !line.startsWith('- [ ] ');
        final idx = i;
        widgets.add(InkWell(
          onTap: () => onToggleChecklist(idx),
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  checked ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                  size: 20,
                  color: checked ? palette.markdownAccent : palette.cursorColor,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    line.substring(6),
                    style: TextStyle(
                      color: checked ? palette.timeText : palette.bodyText,
                      fontSize: 15.5 * fontScale,
                      height: 1.55,
                      decoration: checked ? TextDecoration.lineThrough : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ));
      } else if (line.trim().isEmpty) {
        widgets.add(const SizedBox(height: 10));
      } else {
        final links = _linkRe.allMatches(line).map((m) => m.group(1)!).toList();
        widgets.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                line.replaceAll('**', ''),
                style: TextStyle(
                  color: palette.bodyText,
                  fontSize: 16 * fontScale,
                  height: 1.75,
                ),
              ),
              if (links.isNotEmpty)
                Wrap(
                  spacing: 6,
                  children: links
                      .map((t) => TextButton.icon(
                            onPressed: () => onWikiLinkTap(t),
                            icon: Icon(Icons.north_east_rounded, size: 14, color: palette.linkBlue),
                            label: Text(t, style: TextStyle(color: palette.linkBlue, fontSize: 12.5)),
                            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                          ))
                      .toList(),
                ),
            ],
          ),
        ));
      }
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: widgets);
  }

  Widget _buildCodeBlock(String code) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.isDark
            ? Colors.black.withValues(alpha: 0.4)
            : const Color(0xFFEEE6D8),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: palette.dividerDark),
      ),
      child: SelectableText(
        code,
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: 13 * fontScale,
          color: palette.listTitle,
          height: 1.5,
        ),
      ),
    );
  }

  Widget _buildImageBlock(String hash, String caption) {
    return FutureBuilder<String?>(
      future: RustCore.instance.getAttachmentPath(hash),
      builder: (ctx, snap) {
        final path = snap.data;
        if (path == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.file(File(path), fit: BoxFit.cover),
              ),
              if (caption.trim().isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  caption,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: palette.quoteText,
                    fontSize: SmartisanMetrics.detailCaptionSize * fontScale,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
