import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../animations/smartisan_transitions.dart';
import '../../bridge/rust_bridge.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_assets.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_app_bar.dart';
import '../../widgets/smartisan_dialogs.dart';
import '../../widgets/smartisan_icons.dart';
import '../../widgets/smartisan_pin_page.dart';
import '../ai_assistant/ai_write_sheet.dart';
import '../folders/folder_popover.dart';
import '../share_studio/share_studio_page.dart';
import 'markdown_text_controller.dart';
import 'rich_block_document.dart';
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

class _NoteEditorPageState extends State<NoteEditorPage> with WidgetsBindingObserver {
  final RustCore _core = RustCore.instance;
  final FocusNode _mdFocusNode = FocusNode();
  final ImagePicker _picker = ImagePicker();
  final GlobalKey _modeBtnKey = GlobalKey();
  final ValueNotifier<int> _wordCountNotifier = ValueNotifier(0);

  NoteDetailModel? _note;
  SmartisanMarkdownController? _mdCtrl;
  final List<RichBlockNode> _blocks = [];
  int _nextBlockSeq = 1;
  String? _activeBlockId;
  bool _internalMutating = false;

  late EditorFormatMode _formatMode;
  final List<String> _undoStack = [];
  final List<String> _redoStack = [];
  String _lastSnapshot = '';
  String _prevMdText = '';
  String _lastPersistedContent = '';
  DateTime _lastUndoPushAt = DateTime.fromMillisecondsSinceEpoch(0);
  Future<void> _saveChain = Future<void>.value();
  bool _preparedClose = false;
  bool _purgedEmpty = false;

  bool _loading = true;
  bool _editing = false;
  bool _unlockedForSession = false;
  String? _activePassphrase;
  Timer? _saveDebounce;

  bool _barHeading = false;
  bool _barCenter = false;
  bool _barBullet = false;
  bool _barBold = false;
  bool _barQuote = false;
  bool _barTodo = false;

  double get _ruledLineHeight {
    final s = widget.controller.fontScale;
    return s <= 1.0 ? 42.0 : 42.0 * s;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _formatMode = widget.controller.defaultFormatMode;
    _mdFocusNode.addListener(_onMdFocusChanged);
    _bindHandle(syncState: false);
    _loadNote(initial: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _saveDebounce?.cancel();
      unawaited(_flushSave(awaitListRefresh: true));
    }
  }

  @override
  void didUpdateWidget(covariant NoteEditorPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.handle != widget.handle) {
      _bindHandle(syncState: false);
    }
    if (oldWidget.noteId != widget.noteId) {
      unawaited(_flushSave(awaitListRefresh: true));
      _preparedClose = false;
      _purgedEmpty = false;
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
    h._onDoneEdit = _onDoneEdit;
    h._onSoftDelete = () async {
      final note = _note;
      if (note == null) return;
      _saveDebounce?.cancel();
      _preparedClose = true;
      await widget.controller.softDeleteNote(note.id);
      _closeSelf();
    };
    h._onPurge = () async {
      final note = _note;
      if (note == null) return;
      _saveDebounce?.cancel();
      _preparedClose = true;
      await widget.controller.purgeNote(note.id);
      _closeSelf();
    };
    h._onRestore = () async {
      final note = _note;
      if (note == null) return;
      _saveDebounce?.cancel();
      _preparedClose = true;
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

  void _unfocusAll() {
    _mdFocusNode.unfocus();
    for (final b in _blocks) {
      b.focusNode?.unfocus();
      b.captionFocusNode?.unfocus();
    }
    FocusManager.instance.primaryFocus?.unfocus();
    if (mounted && _editing) {
      setState(() => _editing = false);
      _syncHandleBarState();
    }
  }

  void _closeSelf() {
    if (widget.onRequestClose != null) {
      widget.onRequestClose!();
    } else if (!widget.embedded && mounted) {
      Navigator.pop(context);
    }
  }

  String _currentMarkdown() {
    if (_formatMode == EditorFormatMode.richText) {
      return serializeBlocksToMarkdown(_blocks);
    }
    return _mdCtrl?.text ?? '';
  }

  bool _isDocumentEmpty() {
    final md = _currentMarkdown();
    return md.trim().isEmpty && (_note?.attachmentHashes.isEmpty ?? true);
  }

  void _updateWordCount() {
    final count = _computeWordCount();
    if (_wordCountNotifier.value != count) {
      _wordCountNotifier.value = count;
    }
  }

  Future<void> _onDoneEdit() async {
    final wasEditing = _editing;
    _unfocusAll();
    if (wasEditing) {
      await Future<void>.delayed(const Duration(milliseconds: 32));
    }
    _updateWordCount();
    await _flushSave(awaitListRefresh: true);
  }

  Future<void> _prepareClose() async {
    if (_preparedClose) {
      await _saveChain;
      return;
    }
    _preparedClose = true;
    _saveDebounce?.cancel();
    final wasEditing = _editing;
    _unfocusAll();
    if (wasEditing) {
      await Future<void>.delayed(const Duration(milliseconds: 32));
    }
    _updateWordCount();
    if (widget.isNewNote && _isDocumentEmpty() && _lastPersistedContent.trim().isEmpty) {
      await _discardIfEmptyNewNote();
    } else {
      await _flushSave(awaitListRefresh: true);
    }
  }

  void _disposeBlocks() {
    for (final b in _blocks) {
      b.dispose();
    }
    _blocks.clear();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _saveDebounce?.cancel();
    if (!_preparedClose) {
      final snapshotContent = _currentMarkdown();
      if (snapshotContent != _lastPersistedContent && snapshotContent.trim().isNotEmpty) {
        unawaited(_flushSave(awaitListRefresh: true, explicitContent: snapshotContent));
      }
    }
    _wordCountNotifier.dispose();
    _mdFocusNode.removeListener(_onMdFocusChanged);
    _mdCtrl?.removeListener(_syncMdBarState);
    _mdCtrl?.dispose();
    _mdFocusNode.dispose();
    _disposeBlocks();
    super.dispose();
  }

  void _onMdFocusChanged() {
    if (_formatMode == EditorFormatMode.richText || !mounted) return;
    final hasFocus = _mdFocusNode.hasFocus;
    if (_editing != hasFocus) {
      final lostFocus = _editing && !hasFocus;
      setState(() => _editing = hasFocus);
      _syncHandleBarState();
      if (lostFocus) {
        unawaited(_flushSave(awaitListRefresh: true));
      }
    }
  }

  void _recomputeRichEditingState() {
    if (_formatMode != EditorFormatMode.richText || !mounted) return;
    final anyFocused = _blocks.any(
      (b) => (b.focusNode?.hasFocus ?? false) || (b.captionFocusNode?.hasFocus ?? false),
    );
    if (_editing != anyFocused) {
      final lostFocus = _editing && !anyFocused;
      setState(() => _editing = anyFocused);
      _syncHandleBarState();
      if (lostFocus) {
        unawaited(_flushSave(awaitListRefresh: true));
      }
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

  RichBlockNode _createBlockNode(ParsedRichBlock parsed, SmartisanPalette palette) {
    final id = 'blk_${_nextBlockSeq++}';
    if (parsed.kind == RichBlockKind.image) {
      final capCtrl = TextEditingController(text: parsed.imageCaption);
      final capFocus = FocusNode();
      final node = RichBlockNode(
        id: id,
        kind: RichBlockKind.image,
        imageHash: parsed.imageHash,
        imageCaption: parsed.imageCaption,
        showCaptionField: parsed.imageCaption.isNotEmpty,
        captionCtrl: capCtrl,
        captionFocusNode: capFocus,
      );
      capFocus.addListener(() {
        if (capFocus.hasFocus) _activeBlockId = node.id;
        _recomputeRichEditingState();
      });
      return node;
    }

    if (parsed.kind == RichBlockKind.divider) {
      return RichBlockNode(id: id, kind: RichBlockKind.divider);
    }

    final ctrl = RichTextBlockController(
      text: parsed.text,
      palette: palette,
      fontScale: widget.controller.fontScale,
      kind: parsed.kind,
      checked: parsed.checked,
      headingLevel: parsed.headingLevel,
      boldSpans: parsed.boldSpans,
    );
    final focus = FocusNode(
      onKeyEvent: (fn, event) {
        if ((event is KeyDownEvent || event is KeyRepeatEvent) &&
            event.logicalKey == LogicalKeyboardKey.backspace) {
          final sel = ctrl.selection;
          final pos = sel.isValid ? sel.start : 0;
          if (sel.isCollapsed && pos == 0) {
            _handleBackspaceAtStart(id);
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
    );

    final node = RichBlockNode(
      id: id,
      kind: parsed.kind,
      centered: parsed.centered,
      checked: parsed.checked,
      headingLevel: parsed.headingLevel,
      textCtrl: ctrl,
      focusNode: focus,
      lastCleanText: parsed.text,
    );

    focus.addListener(() {
      if (focus.hasFocus) {
        _activeBlockId = node.id;
        _syncRichBarState();
      }
      _recomputeRichEditingState();
    });

    ctrl.addListener(() {
      if (_internalMutating) return;
      if (focus.hasFocus) {
        _activeBlockId = node.id;
        _syncRichBarState();
      }
    });

    return node;
  }

  void _rebuildBlocksFromMarkdown(String markdown, SmartisanPalette palette) {
    _disposeBlocks();
    final parsedList = parseMarkdownToBlocks(markdown);
    for (final p in parsedList) {
      _blocks.add(_createBlockNode(p, palette));
    }
    if (_blocks.isEmpty) {
      _blocks.add(_createBlockNode(const ParsedRichBlock(kind: RichBlockKind.paragraph), palette));
    }
    _activeBlockId = _blocks.first.id;
  }

  RichBlockNode? _findActiveTextBlock() {
    if (_activeBlockId != null) {
      for (final b in _blocks) {
        if (b.id == _activeBlockId && b.isTextBlock) return b;
      }
    }
    for (final b in _blocks) {
      if (b.isTextBlock && (b.focusNode?.hasFocus ?? false)) return b;
    }
    for (var i = _blocks.length - 1; i >= 0; i--) {
      if (_blocks[i].isTextBlock) return _blocks[i];
    }
    return null;
  }

  void _syncRichBarState() {
    if (!mounted) return;
    final b = _findActiveTextBlock();
    if (b == null || b.textCtrl == null) return;
    final ctrl = b.textCtrl!;
    final sel = ctrl.selection;
    final start = ctrl.cleanOffset(sel.isValid ? sel.start : ctrl.text.length);
    final end = ctrl.cleanOffset(sel.isValid ? sel.end : ctrl.text.length);

    final isHeading = b.kind == RichBlockKind.heading;
    final isCenter = b.centered;
    final isBullet = b.kind == RichBlockKind.bullet;
    final isQuote = b.kind == RichBlockKind.quote;
    final isTodo = b.kind == RichBlockKind.todo;
    final isBold = sel.isValid && !sel.isCollapsed
        ? isRangeBold(ctrl.boldSpans, start, end)
        : (b.pendingBold || isRangeBold(ctrl.boldSpans, start, start));

    if (isHeading != _barHeading ||
        isCenter != _barCenter ||
        isBullet != _barBullet ||
        isBold != _barBold ||
        isQuote != _barQuote ||
        isTodo != _barTodo) {
      setState(() {
        _barHeading = isHeading;
        _barCenter = isCenter;
        _barBullet = isBullet;
        _barBold = isBold;
        _barQuote = isQuote;
        _barTodo = isTodo;
      });
    }
  }

  void _syncMdBarState() {
    final ctrl = _mdCtrl;
    if (ctrl == null || !mounted || _formatMode == EditorFormatMode.richText) return;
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

    if (h != _barHeading ||
        c != _barCenter ||
        b != _barBullet ||
        q != _barQuote ||
        t != _barTodo ||
        _barBold) {
      setState(() {
        _barHeading = h;
        _barCenter = c;
        _barBullet = b;
        _barBold = false;
        _barQuote = q;
        _barTodo = t;
      });
    }
  }

  void _onBlockTextChanged(RichBlockNode node, String value) {
    if (_internalMutating) return;
    final ctrl = node.textCtrl;
    if (ctrl == null) return;

    _updateWordCount();

    final composing = ctrl.value.composing;
    if (composing.isValid && !composing.isCollapsed) {
      _scheduleSave();
      return;
    }

    if (value.contains('\n')) {
      final parts = value.split('\n');
      _splitBlockLines(node, parts);
      return;
    }

    ctrl.boldSpans = adjustBoldSpansForEdit(
      existing: ctrl.boldSpans,
      oldText: node.lastCleanText,
      newText: value,
      pendingBold: node.pendingBold,
    );
    node.lastCleanText = value;

    _markDirtyAndSnapshot(forceSnapshot: false);
    _syncRichBarState();
  }

  void _splitBlockLines(RichBlockNode node, List<String> parts) {
    final idx = _blocks.indexOf(node);
    if (idx < 0 || parts.length < 2) return;
    final ctrl = node.textCtrl!;
    final palette = _resolvePalette(context);

    final before = parts.first;
    final rest = parts.sublist(1);

    if (rest.length == 1 &&
        before.isEmpty &&
        rest.first.isEmpty &&
        (node.kind == RichBlockKind.todo ||
            node.kind == RichBlockKind.bullet ||
            node.kind == RichBlockKind.quote)) {
      _internalMutating = true;
      node.kind = RichBlockKind.paragraph;
      node.checked = false;
      ctrl.kind = RichBlockKind.paragraph;
      ctrl.checked = false;
      ctrl.boldSpans = [];
      node.lastCleanText = '';
      ctrl.value = const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
      );
      _internalMutating = false;
      _updateWordCount();
      _markDirtyAndSnapshot(forceSnapshot: true);
      setState(() {});
      _syncRichBarState();
      return;
    }

    final beforeSpans = <BoldSpanRange>[];
    final afterSpans = <BoldSpanRange>[];
    for (final s in ctrl.boldSpans) {
      if (s.end <= before.length) {
        beforeSpans.add(s);
      } else if (s.start >= before.length) {
        afterSpans.add(BoldSpanRange(s.start - before.length, s.end - before.length));
      } else {
        if (before.length > s.start) {
          beforeSpans.add(BoldSpanRange(s.start, before.length));
        }
        if (s.end > before.length) {
          afterSpans.add(BoldSpanRange(0, s.end - before.length));
        }
      }
    }

    _internalMutating = true;
    ctrl.boldSpans = normalizeBoldSpans(beforeSpans, before.length);
    node.lastCleanText = before;
    ctrl.value = TextEditingValue(
      text: before,
      selection: TextSelection.collapsed(offset: before.length),
    );
    _internalMutating = false;

    final singleEnter = rest.length == 1;
    final carryKind = singleEnter &&
            (node.kind == RichBlockKind.todo || node.kind == RichBlockKind.bullet)
        ? node.kind
        : RichBlockKind.paragraph;

    final inserted = <RichBlockNode>[];
    for (var i = 0; i < rest.length; i++) {
      final lineText = rest[i];
      final lineSpans =
          singleEnter ? normalizeBoldSpans(afterSpans, lineText.length) : const <BoldSpanRange>[];
      inserted.add(
        _createBlockNode(
          ParsedRichBlock(
            kind: i == 0 ? carryKind : RichBlockKind.paragraph,
            text: lineText,
            boldSpans: lineSpans,
            checked: false,
          ),
          palette,
        ),
      );
    }

    final focusTarget = inserted.last;
    final targetCursor = singleEnter ? 0 : rest.last.length;

    setState(() {
      _blocks.insertAll(idx + 1, inserted);
      _activeBlockId = focusTarget.id;
    });
    _updateWordCount();
    _markDirtyAndSnapshot(forceSnapshot: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      focusTarget.focusNode?.requestFocus();
      final nc = focusTarget.textCtrl;
      if (nc != null) {
        nc.selection = TextSelection.collapsed(offset: targetCursor.clamp(0, nc.text.length));
      }
      _syncRichBarState();
    });
  }

  void _handleBackspaceAtStart(String blockId) {
    final idx = _blocks.indexWhere((b) => b.id == blockId);
    if (idx < 0) return;
    final node = _blocks[idx];
    final ctrl = node.textCtrl;
    if (ctrl == null) return;

    if (node.kind != RichBlockKind.paragraph || node.centered) {
      HapticFeedback.selectionClick();
      _internalMutating = true;
      node.kind = RichBlockKind.paragraph;
      node.centered = false;
      node.checked = false;
      ctrl.kind = RichBlockKind.paragraph;
      ctrl.checked = false;
      _internalMutating = false;
      _markDirtyAndSnapshot(forceSnapshot: true);
      setState(() {});
      _syncRichBarState();
      return;
    }

    if (idx == 0) return;
    final prev = _blocks[idx - 1];

    if (prev.kind == RichBlockKind.divider) {
      setState(() {
        final removed = _blocks.removeAt(idx - 1);
        removed.dispose();
      });
      _updateWordCount();
      _markDirtyAndSnapshot(forceSnapshot: true);
      return;
    }

    if (prev.kind == RichBlockKind.image) {
      if (ctrl.text.isEmpty && _blocks.length > 1) {
        setState(() {
          final removed = _blocks.removeAt(idx);
          removed.dispose();
          _activeBlockId = prev.id;
        });
        _updateWordCount();
        _markDirtyAndSnapshot(forceSnapshot: true);
      }
      return;
    }

    final prevCtrl = prev.textCtrl;
    if (prevCtrl == null) return;
    final prevClean = prevCtrl.text;
    final curClean = ctrl.text;
    final joinOffset = prevClean.length;
    final mergedText = prevClean + curClean;
    final mergedSpans = normalizeBoldSpans(
      [
        ...prevCtrl.boldSpans,
        ...ctrl.boldSpans.map((s) => BoldSpanRange(s.start + joinOffset, s.end + joinOffset)),
      ],
      mergedText.length,
    );

    _internalMutating = true;
    prevCtrl.boldSpans = mergedSpans;
    prev.lastCleanText = mergedText;
    prevCtrl.value = TextEditingValue(
      text: mergedText,
      selection: TextSelection.collapsed(offset: joinOffset),
    );
    _internalMutating = false;

    setState(() {
      final removed = _blocks.removeAt(idx);
      removed.dispose();
      _activeBlockId = prev.id;
    });
    _updateWordCount();
    _markDirtyAndSnapshot(forceSnapshot: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      prev.focusNode?.requestFocus();
      prevCtrl.selection = TextSelection.collapsed(offset: joinOffset.clamp(0, prevCtrl.text.length));
      _syncRichBarState();
    });
  }

  void _toggleRichBlockKind(RichBlockKind target) {
    final node = _findActiveTextBlock();
    if (node == null || node.textCtrl == null) return;
    HapticFeedback.selectionClick();
    final ctrl = node.textCtrl!;
    final nextKind = node.kind == target ? RichBlockKind.paragraph : target;

    _internalMutating = true;
    node.kind = nextKind;
    if (nextKind != RichBlockKind.todo) node.checked = false;
    ctrl.kind = nextKind;
    ctrl.checked = node.checked;
    _internalMutating = false;

    _markDirtyAndSnapshot(forceSnapshot: true);
    setState(() {});
    _syncRichBarState();
    node.focusNode?.requestFocus();
  }

  void _toggleRichCenter() {
    final node = _findActiveTextBlock();
    if (node == null) return;
    HapticFeedback.selectionClick();
    node.centered = !node.centered;
    _markDirtyAndSnapshot(forceSnapshot: true);
    setState(() {});
    _syncRichBarState();
    node.focusNode?.requestFocus();
  }

  void _toggleRichBold() {
    final node = _findActiveTextBlock();
    if (node == null || node.textCtrl == null) return;
    HapticFeedback.selectionClick();
    final ctrl = node.textCtrl!;
    final sel = ctrl.selection;
    final clean = ctrl.text;

    if (sel.isValid && !sel.isCollapsed) {
      final start = ctrl.cleanOffset(sel.start);
      final end = ctrl.cleanOffset(sel.end);
      ctrl.boldSpans = toggleBoldRange(ctrl.boldSpans, start, end, clean.length);
      _markDirtyAndSnapshot(forceSnapshot: true);
    } else {
      node.pendingBold = !_barBold;
      if (clean.isNotEmpty) {
        final pos = ctrl.cleanOffset(sel.isValid ? sel.start : ctrl.text.length);
        final inBold = isRangeBold(ctrl.boldSpans, pos, pos);
        if (inBold && !node.pendingBold) {
          node.pendingBold = false;
        }
      }
    }
    setState(() {});
    _syncRichBarState();
    node.focusNode?.requestFocus();
  }

  void _toggleRichTodoChecked(RichBlockNode node) {
    final ctrl = node.textCtrl;
    if (ctrl == null) return;
    HapticFeedback.lightImpact();
    node.checked = !node.checked;
    ctrl.checked = node.checked;
    _markDirtyAndSnapshot(forceSnapshot: true);
    setState(() {});
    unawaited(_flushSave(awaitListRefresh: false));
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
    _mdCtrl?.removeListener(_syncMdBarState);
    _mdCtrl?.dispose();
    _mdCtrl = SmartisanMarkdownController(
      text: content,
      palette: palette,
      fontScale: widget.controller.fontScale,
    )..addListener(_syncMdBarState);
    _rebuildBlocksFromMarkdown(content, palette);
    _lastSnapshot = content;
    _prevMdText = content;
    _lastPersistedContent = content;
    _updateWordCount();

    setState(() {
      _note = note;
      _loading = false;
    });
    _syncHandleBarState();

    if (widget.isNewNote && content.isEmpty && !note.isLocked) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusEndOfDocument();
      });
    }
  }

  void _focusEndOfDocument() {
    if (_note == null || _note!.deletedAt != null) return;
    if (_formatMode == EditorFormatMode.richText) {
      RichBlockNode? target;
      if (_blocks.isNotEmpty && _blocks.last.isTextBlock) {
        target = _blocks.last;
      } else {
        final palette = _resolvePalette(context);
        final appended = _createBlockNode(
          const ParsedRichBlock(kind: RichBlockKind.paragraph),
          palette,
        );
        setState(() => _blocks.add(appended));
        target = appended;
      }
      _activeBlockId = target.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        target!.focusNode?.requestFocus();
        final c = target.textCtrl;
        if (c != null) {
          c.selection = TextSelection.collapsed(offset: c.text.length);
        }
        _syncRichBarState();
      });
    } else {
      _mdFocusNode.requestFocus();
      final c = _mdCtrl;
      if (c != null) {
        c.selection = TextSelection.collapsed(offset: c.text.length);
      }
    }
  }

  void _scheduleSave({Duration delay = const Duration(milliseconds: 350)}) {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(delay, () => unawaited(_flushSave(awaitListRefresh: false)));
  }

  void _markDirtyAndSnapshot({required bool forceSnapshot}) {
    final current = _currentMarkdown();
    final now = DateTime.now();
    final shouldBreak = forceSnapshot ||
        (current.length - _lastSnapshot.length).abs() >= 6 ||
        now.difference(_lastUndoPushAt).inMilliseconds >= 450;
    if (current != _lastSnapshot && shouldBreak) {
      _undoStack.add(_lastSnapshot);
      if (_undoStack.length > 60) _undoStack.removeAt(0);
      _redoStack.clear();
      _lastSnapshot = current;
      _lastUndoPushAt = now;
    }
    _updateWordCount();
    _scheduleSave();
    _syncHandleBarState();
  }

  void _onMdContentChanged(String value) {
    final ctrl = _mdCtrl;
    _updateWordCount();
    if (ctrl != null) {
      final composing = ctrl.value.composing;
      if (composing.isValid && !composing.isCollapsed) {
        _scheduleSave();
        return;
      }
      if (value.length == _prevMdText.length + 1) {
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
    }
    _prevMdText = value;
    _markDirtyAndSnapshot(forceSnapshot: value.endsWith('\n'));
  }

  void _applySerializedDocument(String nextContent) {
    final palette = _resolvePalette(context);
    _mdCtrl?.value = TextEditingValue(
      text: nextContent,
      selection: TextSelection.collapsed(offset: nextContent.length),
    );
    _prevMdText = nextContent;
    _rebuildBlocksFromMarkdown(nextContent, palette);
    _updateWordCount();
    setState(() {});
    _syncRichBarState();
    _syncHandleBarState();
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    final current = _currentMarkdown();
    _redoStack.add(current);
    final prev = _undoStack.removeLast();
    _lastSnapshot = prev;
    _applySerializedDocument(prev);
    _scheduleSave();
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    final current = _currentMarkdown();
    _undoStack.add(current);
    final next = _redoStack.removeLast();
    _lastSnapshot = next;
    _applySerializedDocument(next);
    _scheduleSave();
  }

  Future<void> _switchFormatMode(EditorFormatMode nextMode) async {
    if (_formatMode == nextMode) return;
    await _flushSave(awaitListRefresh: false);
    if (!mounted) return;
    final current = _currentMarkdown();
    final palette = _resolvePalette(context);
    _unfocusAll();
    if (nextMode == EditorFormatMode.richText) {
      _rebuildBlocksFromMarkdown(current, palette);
    } else {
      _mdCtrl?.text = current;
      _prevMdText = current;
    }
    _updateWordCount();
    setState(() => _formatMode = nextMode);
    _syncHandleBarState();
  }

  Future<bool> _flushSave({bool awaitListRefresh = false, String? explicitContent}) {
    _saveDebounce?.cancel();
    final note = _note;
    if (note == null || _purgedEmpty) return Future<bool>.value(true);
    if (note.isLocked && _activePassphrase == null) return Future<bool>.value(true);
    final content = explicitContent ?? _currentMarkdown();

    final completer = Completer<bool>();
    _saveChain = _saveChain.catchError((_) {}).then((_) async {
      var ok = true;
      try {
        if (_purgedEmpty) {
          completer.complete(true);
          return;
        }
        if (content != _lastPersistedContent) {
          final NoteDetailModel updated;
          if (note.isLocked && _activePassphrase != null) {
            updated = await _core.updateLockedNote(note.id, _activePassphrase!, content);
          } else {
            updated = await _core.updateNote(note.id, content: content);
          }
          _lastPersistedContent = content;
          if (mounted) {
            setState(() => _note = updated);
          }
          if (awaitListRefresh) {
            await widget.controller.refreshAll();
          } else {
            unawaited(widget.controller.refreshAll());
          }
          widget.controller.scheduleAutoSync();
        } else if (awaitListRefresh) {
          await widget.controller.refreshAll();
        }
      } catch (_) {
        ok = false;
        if (mounted) {
          showSmartisanToast(context, '便签保存失败，请重试');
        }
      }
      completer.complete(ok);
    });
    return completer.future;
  }

  Future<void> _discardIfEmptyNewNote() async {
    if (_purgedEmpty || !widget.isNewNote) return;
    final note = _note;
    if (note != null && _isDocumentEmpty() && _lastPersistedContent.trim().isEmpty) {
      _purgedEmpty = true;
      await _saveChain.catchError((_) {});
      await widget.controller.purgeNote(note.id);
    }
  }

  void _insertMdFormatting(String prefix, [String suffix = '']) {
    final ctrl = _mdCtrl;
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
    _onMdContentChanged(nextText);
  }

  void _toggleMdLinePrefix(String prefix) {
    final ctrl = _mdCtrl;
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
    _onMdContentChanged(nextText);
  }

  void _toggleMdTodo() {
    final ctrl = _mdCtrl;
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
    _onMdContentChanged(nextText);
  }

  Future<void> _pickAndInsertImage() async {
    final isDark = _resolvePalette(context).isDark;
    final source = await showSmartisanMenuDialog<ImageSource>(
      context: context,
      isDark: isDark,
      title: '请选择操作',
      options: const [
        SmartisanMenuOption(label: '从相册选取', value: ImageSource.gallery),
        SmartisanMenuOption(label: '拍摄照片', value: ImageSource.camera),
      ],
    );
    if (source == null || !mounted) return;

    XFile? file;
    try {
      file = await _picker.pickImage(source: source, imageQuality: 85);
    } catch (_) {
      if (mounted) {
        showSmartisanToast(context, source == ImageSource.camera ? '无法打开相机' : '无法读取相册');
      }
      return;
    }
    if (file == null) return;

    final bytes = await file.readAsBytes();
    final saved = await _core.saveAttachmentBytes(bytes, mimeType: 'image/jpeg');
    final meta = saved['meta'] as Map<String, dynamic>;
    final hash = meta['sha256'] as String;
    await _core.getAttachmentPath(hash);
    if (!mounted) return;

    if (_formatMode == EditorFormatMode.richText) {
      final palette = _resolvePalette(context);
      final activeIdx = _blocks.indexWhere((b) => b.id == _activeBlockId);
      final insertAt = activeIdx >= 0 ? activeIdx + 1 : _blocks.length;
      final imgBlock = _createBlockNode(
        ParsedRichBlock(kind: RichBlockKind.image, imageHash: hash),
        palette,
      );
      final trailingPara = _createBlockNode(
        const ParsedRichBlock(kind: RichBlockKind.paragraph),
        palette,
      );
      setState(() {
        _blocks.insert(insertAt, imgBlock);
        _blocks.insert(insertAt + 1, trailingPara);
        _activeBlockId = trailingPara.id;
      });
      _markDirtyAndSnapshot(forceSnapshot: true);
    } else {
      _insertMdFormatting('\n![](attachment://$hash)\n');
    }
    await _flushSave(awaitListRefresh: true);
  }

  void _removeImageBlock(RichBlockNode block) {
    final idx = _blocks.indexOf(block);
    if (idx < 0) return;
    setState(() {
      final removed = _blocks.removeAt(idx);
      removed.dispose();
      if (_blocks.isEmpty) {
        _blocks.add(
          _createBlockNode(
            const ParsedRichBlock(kind: RichBlockKind.paragraph),
            _resolvePalette(context),
          ),
        );
      }
    });
    _markDirtyAndSnapshot(forceSnapshot: true);
    unawaited(_flushSave(awaitListRefresh: true));
  }

  void _removeAttachmentFromMd(String hash) {
    final ctrl = _mdCtrl;
    if (ctrl == null) return;
    final re = RegExp(r'\n?!\[[^\]]*\]\(attachment://' + RegExp.escape(hash) + r'\)\n?');
    final next = ctrl.text.replaceFirst(re, '\n').trim();
    ctrl.text = next;
    _onMdContentChanged(next);
    unawaited(_flushSave(awaitListRefresh: true));
  }

  Future<void> _downloadAttachmentImage(String path) async {
    try {
      final dir = await getTemporaryDirectory();
      final out = File('${dir.path}/smartisan_img_${DateTime.now().millisecondsSinceEpoch}.jpg');
      await File(path).copy(out.path);
      if (!mounted) return;
      await Share.shareXFiles([XFile(out.path)]);
    } catch (_) {
      if (mounted) showSmartisanToast(context, '图片导出失败');
    }
  }

  Future<void> _openAiAssistant() async {
    await _onDoneEdit();
    if (!mounted) return;
    final fullText = _currentMarkdown();

    String selectedText = '';
    if (_formatMode != EditorFormatMode.richText && _mdCtrl != null) {
      final sel = _mdCtrl!.selection;
      if (sel.isValid && !sel.isCollapsed) {
        selectedText = _mdCtrl!.text.substring(sel.start, sel.end);
      }
    } else {
      final active = _findActiveTextBlock();
      final c = active?.textCtrl;
      if (c != null && c.selection.isValid && !c.selection.isCollapsed) {
        final s = c.cleanOffset(c.selection.start);
        final e = c.cleanOffset(c.selection.end);
        selectedText = c.text.substring(s, e);
      }
    }

    final decision = await openSmartisanAiFlow(
      context: context,
      controller: widget.controller,
      selectedText: selectedText.isNotEmpty ? selectedText : fullText,
      fullContext: fullText,
    );
    if (decision == null || !mounted) return;

    if (decision.mode == AiApplyMode.saveAsNew) {
      final created = await widget.controller.createNewNote(initialContent: decision.text);
      if (!mounted) return;
      showSmartisanToast(context, '已另存为新便签');
      widget.onOpenLinkedNote(created.id);
      return;
    }

    final nextDoc = decision.mode == AiApplyMode.replace
        ? decision.text
        : (fullText.trim().isEmpty ? decision.text : '$fullText\n\n${decision.text}');
    _undoStack.add(fullText);
    _redoStack.clear();
    _lastSnapshot = nextDoc;
    _applySerializedDocument(nextDoc);
    await _flushSave(awaitListRefresh: true);
    if (mounted) showSmartisanToast(context, '已应用 AI 生成内容');
  }

  Future<void> _openShareStudio() async {
    await _flushSave(awaitListRefresh: false);
    final note = _note;
    if (note == null || !mounted) return;
    await Navigator.of(context).push(
      SmartisanPaperRoute<void>(
        builder: (_) => ShareStudioPage(
          controller: widget.controller,
          note: note.copyWith(content: _currentMarkdown()),
        ),
      ),
    );
  }

  Future<void> _showAnchoredFormatPopover() async {
    final note = _note;
    if (note == null) return;
    final p = _resolvePalette(context);

    final box = _modeBtnKey.currentContext?.findRenderObject() as RenderBox?;
    final screen = MediaQuery.sizeOf(context);
    final anchorBottom = box != null
        ? box.localToGlobal(Offset(0, box.size.height)).dy
        : MediaQuery.paddingOf(context).top + 90.0;
    final anchorRight = box != null
        ? (screen.width - box.localToGlobal(Offset(box.size.width, 0)).dx).clamp(4.0, 48.0)
        : 8.0;

    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'format_mode_popover',
      barrierColor: Colors.black.withValues(alpha: p.isDark ? 0.35 : 0.14),
      transitionDuration: SmartisanMotion.popupEnter,
      pageBuilder: (ctx, anim, _) => _AnchoredFormatModePopover(
        isDark: p.isDark,
        top: anchorBottom - 4,
        right: (anchorRight - 6).clamp(2.0, 48.0),
        currentMode: _formatMode,
        isPinned: note.isPinned,
        isLocked: note.isLocked,
        onSelectMode: (mode) {
          Navigator.of(ctx).pop();
          unawaited(_switchFormatMode(mode));
        },
        onTogglePin: () async {
          Navigator.of(ctx).pop();
          await _flushSave(awaitListRefresh: false);
          final updated = await _core.updateNote(note.id, isPinned: !note.isPinned);
          if (mounted) {
            setState(() => _note = updated);
            showSmartisanToast(context, updated.isPinned ? '已置顶便签' : '已取消置顶');
          }
          await widget.controller.refreshAll();
        },
        onOpenHistory: () async {
          Navigator.of(ctx).pop();
          await _flushSave(awaitListRefresh: false);
          if (!mounted) return;
          showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            builder: (_) => VersionHistorySheet(
              noteId: note.id,
              currentContent: _currentMarkdown(),
              palette: p,
              onRestored: (restored) {
                _lastSnapshot = restored.content;
                _lastPersistedContent = restored.content;
                _applySerializedDocument(restored.content);
                setState(() => _note = restored);
                widget.controller.refreshAll();
                showSmartisanToast(context, '已恢复历史版本');
              },
            ),
          );
        },
        onToggleLock: () {
          Navigator.of(ctx).pop();
          _toggleLockFlow();
        },
      ),
      transitionBuilder: (ctx, anim, _, child) {
        final curved = CurvedAnimation(
          parent: anim,
          curve: SmartisanMotion.decelerateQuint,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.90, end: 1.0).animate(curved),
            alignment: Alignment.topRight,
            child: child,
          ),
        );
      },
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
          await _flushSave(awaitListRefresh: false);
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
    await _flushSave(awaitListRefresh: false);

    final hasMaster = await _core.hasVaultPassphrase();
    if (!mounted) return;

    final pin = await Navigator.of(context).push<String>(
      SmartisanPaperRoute<String>(
        builder: (_) => SmartisanPinPage(
          controller: widget.controller,
          mode: hasMaster ? SmartisanPinMode.verify : SmartisanPinMode.setup,
          title: note.isLocked ? '验证密码以解除加密' : (hasMaster ? '输入私密密码' : '开启私密密码'),
          onVerify: hasMaster ? (p) => _core.verifyVaultPassphrase(p) : null,
        ),
      ),
    );
    if (pin == null || pin.isEmpty || !mounted) return;

    if (!hasMaster) {
      await _core.setVaultPassphrase(pin);
    }

    widget.controller.setSessionVaultPassphrase(pin);
    if (note.isLocked) {
      await _core.unlockNotePermanently(note.id, pin);
      if (mounted) showSmartisanToast(context, '已解除此便签加密');
    } else {
      await _core.lockNote(note.id, pin);
      if (mounted) showSmartisanToast(context, '已端到端加密此便签');
    }
    await widget.controller.refreshAll();
    widget.controller.scheduleAutoSync();
    await _loadNote();
  }

  Future<void> _unlockSessionFlow() async {
    final note = _note;
    if (note == null) return;
    final auth = LocalAuthentication();
    final cachedPass = widget.controller.sessionVaultPassphrase;
    var canBio = false;
    if (cachedPass != null) {
      try {
        canBio = await auth.canCheckBiometrics;
      } catch (_) {}
    }

    if (!mounted) return;
    final pin = await Navigator.of(context).push<String>(
      SmartisanPaperRoute<String>(
        builder: (_) => SmartisanPinPage(
          controller: widget.controller,
          mode: SmartisanPinMode.verify,
          title: '解锁私密便签',
          showBiometricKey: canBio,
          onBiometricTap: canBio
              ? () async {
                  try {
                    return await auth.authenticate(localizedReason: '解锁私密便签');
                  } catch (_) {
                    return false;
                  }
                }
              : null,
          onVerify: (candidate) async {
            try {
              await _core.decryptLockedNote(note.id, candidate);
              return true;
            } catch (_) {
              return false;
            }
          },
        ),
      ),
    );
    if (pin == null || pin.isEmpty || !mounted) return;

    final effectivePass = pin == '__biometric__' ? cachedPass! : pin;
    try {
      final plain = await _core.decryptLockedNote(note.id, effectivePass);
      widget.controller.setSessionVaultPassphrase(effectivePass);
      _applyUnlockedContent(plain, effectivePass);
    } catch (_) {
      if (mounted) showSmartisanToast(context, '密码不正确');
    }
  }

  void _applyUnlockedContent(String plain, String pass) {
    final p = _resolvePalette(context);
    _mdCtrl?.removeListener(_syncMdBarState);
    _mdCtrl?.dispose();
    _mdCtrl = SmartisanMarkdownController(
      text: plain,
      palette: p,
      fontScale: widget.controller.fontScale,
    )..addListener(_syncMdBarState);
    _rebuildBlocksFromMarkdown(plain, p);
    _lastSnapshot = plain;
    _prevMdText = plain;
    _lastPersistedContent = plain;
    _updateWordCount();
    setState(() {
      _unlockedForSession = true;
      _activePassphrase = pass;
    });
    _syncHandleBarState();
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
                  const SizedBox(width: 4),
                  SmartisanUndoRedoButton(
                    isDark: isDark,
                    isRedo: false,
                    enabled: _undoStack.isNotEmpty,
                    tooltip: '撤销',
                    onTap: _undo,
                  ),
                  const SizedBox(width: 4),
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
                                  _preparedClose = true;
                                  await widget.controller.purgeNote(note.id);
                                  _closeSelf();
                                },
                              ),
                              const SizedBox(width: 4),
                              SmartisanTitleBarIconButton(
                                isDark: isDark,
                                assetKey: 'btn_restore',
                                tooltip: '恢复便签',
                                onTap: () async {
                                  _preparedClose = true;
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
                                  const SizedBox(width: 4),
                                  SmartisanTitleBarIconButton(
                                    isDark: isDark,
                                    assetKey: 'btn_pic',
                                    tooltip: '插入图片',
                                    onTap: _pickAndInsertImage,
                                  ),
                                  const SizedBox(width: 4),
                                  SmartisanTitleBarIconButton(
                                    isDark: isDark,
                                    assetKey: 'btn_save',
                                    tooltip: '完成',
                                    onTap: _onDoneEdit,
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
                                  const SizedBox(width: 4),
                                  SmartisanTrashAnimButton(
                                    isDark: isDark,
                                    onDeleteConfirmed: () async {
                                      _preparedClose = true;
                                      await widget.controller.softDeleteNote(note.id);
                                      _closeSelf();
                                    },
                                  ),
                                  const SizedBox(width: 4),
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
            headingActive: _barHeading,
            centerActive: _barCenter,
            bulletActive: _barBullet,
            boldActive: _barBold,
            quoteActive: _barQuote,
            todoActive: _barTodo,
            onHeading: _formatMode == EditorFormatMode.richText
                ? () => _toggleRichBlockKind(RichBlockKind.heading)
                : () => _toggleMdLinePrefix('# '),
            onCenter: _formatMode == EditorFormatMode.richText
                ? _toggleRichCenter
                : () => _toggleMdLinePrefix('[居中] '),
            onBullet: _formatMode == EditorFormatMode.richText
                ? () => _toggleRichBlockKind(RichBlockKind.bullet)
                : () => _toggleMdLinePrefix('- '),
            onBold: _formatMode == EditorFormatMode.richText
                ? _toggleRichBold
                : () => _insertMdFormatting('**', '**'),
            onQuote: _formatMode == EditorFormatMode.richText
                ? () => _toggleRichBlockKind(RichBlockKind.quote)
                : () => _toggleMdLinePrefix('> '),
            onTodo: _formatMode == EditorFormatMode.richText
                ? () => _toggleRichBlockKind(RichBlockKind.todo)
                : _toggleMdTodo,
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
        if (_mdCtrl != null) {
          _mdCtrl!.palette = p;
          _mdCtrl!.fontScale = widget.controller.fontScale;
        }
        for (final b in _blocks) {
          final c = b.textCtrl;
          if (c != null) {
            c.palette = p;
            c.fontScale = widget.controller.fontScale;
          }
        }

        if (widget.externalTitleBar) {
          return _buildBodyColumn(p);
        }

        return PopScope(
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) unawaited(_prepareClose());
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
            Icon(Icons.lock_outline_rounded, size: 46, color: p.listTitle),
            const SizedBox(height: 14),
            Text(
              '此便签已端到端加密',
              style: TextStyle(color: p.listTitle, fontSize: 16.5, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: 176,
              child: SmartisanLongButton(
                label: '输入密码解锁',
                isDark: p.isDark,
                onTap: _unlockSessionFlow,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyPaperPlaceholder(SmartisanPalette p) {
    final isDark = p.isDark;
    return Column(
      children: [
        Container(
          height: 51,
          decoration: BoxDecoration(
            image: SmartisanAssets.ninePatchDecoration(
              _effectivePaper.headerAssetKey,
              isDark: isDark,
              scale: 3.0,
            ),
          ),
        ),
        Expanded(
          child: _SmartisanRuledPaperBackground(
            itemAssetKey: _effectivePaper.itemAssetKey,
            isDark: isDark,
            lineHeight: _ruledLineHeight,
          ),
        ),
      ],
    );
  }

  String _formatSmartisanHeaderTime(DateTime dt) {
    final local = dt.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = DateTime(local.year, local.month, local.day);
    final diffDays = today.difference(date).inDays;
    final hm = DateFormat('HH:mm').format(local);
    if (diffDays == 0) return '今天 $hm';
    if (diffDays == 1) return '昨天 $hm';
    if (local.year == now.year) return '${local.month}月${local.day}日 $hm';
    return '${local.year}年${local.month}月${local.day}日 $hm';
  }

  Widget _buildAuthenticPaperSheet(SmartisanPalette p, NoteDetailModel note) {
    final isDark = p.isDark;
    final folder = widget.controller.folders.where((f) => f.id == note.folderId).firstOrNull;
    final folderName = folder?.name ?? '全部便签';
    final folderAssetPrefix =
        folder != null ? 'detail_folder_other' : 'detail_folder_all';

    final timeStr = _formatSmartisanHeaderTime(note.updatedAt);
    final lineH = _ruledLineHeight;

    return Column(
      children: [
        Container(
          height: 51,
          decoration: BoxDecoration(
            image: SmartisanAssets.ninePatchDecoration(
              _effectivePaper.headerAssetKey,
              isDark: isDark,
              scale: 3.0,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(36, 2, 10, 2),
            child: Row(
              children: [
                _DetailFolderPillButton(
                  assetPrefix: folderAssetPrefix,
                  label: folderName,
                  isDark: isDark,
                  textColor: p.folderText,
                  onTap: _showMoveFolderSheet,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ValueListenableBuilder<int>(
                    valueListenable: _wordCountNotifier,
                    builder: (ctx, count, _) {
                      return Text(
                        '$timeStr  |  $count',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: p.timeText,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      );
                    },
                  ),
                ),
                StarBounceButton(
                  starred: note.isStarred,
                  isDark: isDark,
                  useDetailIcon: true,
                  size: 28,
                  onTap: () async {
                    await _flushSave(awaitListRefresh: false);
                    final updated =
                        await _core.updateNote(note.id, isStarred: !note.isStarred);
                    if (mounted) setState(() => _note = updated);
                    await widget.controller.refreshAll();
                  },
                ),
                const SizedBox(width: 4),
                GestureDetector(
                  key: _modeBtnKey,
                  behavior: HitTestBehavior.opaque,
                  onTap: _showAnchoredFormatPopover,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_formatMode == EditorFormatMode.plain)
                          Image(
                            image: SmartisanAssets.imageProvider(
                              'icon_mode_normal',
                              isDark: isDark,
                              scale: 3.0,
                            ),
                            width: 24,
                            height: 24,
                          )
                        else
                          Image(
                            image: SmartisanAssets.imageProvider(
                              _formatMode == EditorFormatMode.markdown
                                  ? 'icon_detail_mode_md'
                                  : 'icon_detail_mode_rtf',
                              isDark: isDark,
                              scale: 3.0,
                            ),
                            width: 26,
                            height: 14,
                            fit: BoxFit.contain,
                          ),
                        const SizedBox(width: 5),
                        Image(
                          image: SmartisanAssets.imageProvider(
                            'mode_arrow',
                            isDark: isDark,
                            scale: 3.0,
                          ),
                          width: 14,
                          height: 14,
                          color: p.folderText,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (ctx, box) {
              final minH = box.maxHeight.clamp(220.0, 4000.0);
              return SingleChildScrollView(
                physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: IgnorePointer(
                        child: _SmartisanRuledPaperBackground(
                          itemAssetKey: _effectivePaper.itemAssetKey,
                          isDark: isDark,
                          lineHeight: lineH,
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _focusEndOfDocument,
                      ),
                    ),
                    ConstrainedBox(
                      constraints: BoxConstraints(minHeight: minH),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _formatMode == EditorFormatMode.richText
                              ? _buildWysiwygBlocks(p, note.deletedAt != null, lineH)
                              : _buildMarkdownOrPlainEditor(p, note, lineH),
                          SizedBox(height: lineH * 2),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  int _computeWordCount() {
    if (_formatMode == EditorFormatMode.richText) {
      var total = 0;
      for (final b in _blocks) {
        if (b.textCtrl != null) {
          total += b.textCtrl!.text.replaceAll(RegExp(r'\s+'), '').length;
        }
      }
      return total;
    }
    return (_mdCtrl?.text ?? '').replaceAll(RegExp(r'\s+'), '').length;
  }

  Widget _buildWysiwygBlocks(SmartisanPalette p, bool readOnly, double lineH) {
    final fontScale = widget.controller.fontScale;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < _blocks.length; i++)
          _buildSingleWysiwygBlock(
            _blocks[i],
            index: i,
            palette: p,
            fontScale: fontScale,
            readOnly: readOnly,
            lineH: lineH,
          ),
      ],
    );
  }

  Widget _buildSingleWysiwygBlock(
    RichBlockNode block, {
    required int index,
    required SmartisanPalette palette,
    required double fontScale,
    required bool readOnly,
    required double lineH,
  }) {
    if (block.kind == RichBlockKind.divider) {
      return SizedBox(
        key: ValueKey(block.id),
        height: lineH,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(38, 0, 18, 0),
          child: Center(
            child: Container(height: 0.9, color: palette.dividerDark),
          ),
        ),
      );
    }

    if (block.kind == RichBlockKind.image && block.imageHash != null) {
      return Padding(
        key: ValueKey(block.id),
        padding: const EdgeInsets.fromLTRB(34, 8, 14, 8),
        child: _SmartisanImageBlockCard(
          hash: block.imageHash!,
          isDark: palette.isDark,
          palette: palette,
          captionCtrl: block.captionCtrl!,
          captionFocusNode: block.captionFocusNode!,
          showCaptionField: block.showCaptionField,
          readOnly: readOnly,
          onToggleCaption: () {
            setState(() => block.showCaptionField = !block.showCaptionField);
            if (block.showCaptionField) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) block.captionFocusNode?.requestFocus();
              });
            }
          },
          onCaptionChanged: (v) {
            block.imageCaption = v;
            _markDirtyAndSnapshot(forceSnapshot: false);
          },
          onDownload: (path) => _downloadAttachmentImage(path),
          onDelete: () => _removeImageBlock(block),
        ),
      );
    }

    final ctrl = block.textCtrl!;
    final focus = block.focusNode!;
    final baseStyle = ctrl.resolveBaseStyle();
    final strut = ctrl.resolveStrutStyle();
    final textField = TextField(
      controller: ctrl,
      focusNode: focus,
      readOnly: readOnly,
      maxLines: null,
      keyboardType: TextInputType.multiline,
      textAlign: block.centered ? TextAlign.center : TextAlign.start,
      style: baseStyle,
      strutStyle: strut,
      cursorColor: palette.cursorColor,
      cursorWidth: 1.8,
      cursorHeight: (baseStyle.fontSize ?? 16.0) * 1.28,
      onChanged: (v) => _onBlockTextChanged(block, v),
      onTap: () {
        _activeBlockId = block.id;
        _syncRichBarState();
      },
      decoration: const InputDecoration(
        border: InputBorder.none,
        isCollapsed: true,
        contentPadding: EdgeInsets.zero,
      ),
    );

    switch (block.kind) {
      case RichBlockKind.todo:
        return Padding(
          key: ValueKey(block.id),
          padding: const EdgeInsets.fromLTRB(34, 0, 18, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.only(top: ((lineH - 28.0) / 2.0).clamp(2.0, 14.0)),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: readOnly ? null : () => _toggleRichTodoChecked(block),
                  child: Image(
                    image: SmartisanAssets.imageProvider(
                      block.checked ? 'todo_checked' : 'todo_unchecked',
                      isDark: false,
                      scale: 3.0,
                    ),
                    width: 28,
                    height: 28,
                    color: (!block.checked && palette.isDark) ? const Color(0xFF7B7670) : null,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(child: textField),
            ],
          ),
        );
      case RichBlockKind.bullet:
        return Padding(
          key: ValueKey(block.id),
          padding: const EdgeInsets.fromLTRB(40, 0, 18, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.only(
                  top: ((lineH - 5.0) / 2.0).clamp(10.0, 26.0),
                  right: 11,
                ),
                child: Container(
                  width: 5.0,
                  height: 5.0,
                  decoration: BoxDecoration(
                    color: palette.isDark ? const Color(0xFF8A827A) : const Color(0x4C724F2D),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              Expanded(child: textField),
            ],
          ),
        );
      case RichBlockKind.quote:
        return Padding(
          key: ValueKey(block.id),
          padding: const EdgeInsets.fromLTRB(38, 0, 18, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.only(
                  top: ((lineH - 11.0) / 2.0).clamp(8.0, 22.0),
                  right: 8,
                ),
                child: Image(
                  image: SmartisanAssets.imageProvider(
                    palette.isDark ? 'quote_sign_dark' : 'quote_sign',
                    isDark: false,
                    scale: 3.0,
                  ),
                  width: 14,
                  height: 11,
                  color: palette.isDark ? const Color(0xFF77716A) : const Color(0x55724F2D),
                ),
              ),
              Expanded(child: textField),
            ],
          ),
        );
      case RichBlockKind.heading:
        return Padding(
          key: ValueKey(block.id),
          padding: const EdgeInsets.fromLTRB(38, 0, 18, 0),
          child: textField,
        );
      default:
        return Padding(
          key: ValueKey(block.id),
          padding: const EdgeInsets.fromLTRB(38, 0, 18, 0),
          child: textField,
        );
    }
  }

  Widget _buildMarkdownOrPlainEditor(SmartisanPalette p, NoteDetailModel note, double lineH) {
    final ctrl = _mdCtrl!;
    final isPlain = _formatMode == EditorFormatMode.plain;
    final bodySize = SmartisanMetrics.detailBodySize * widget.controller.fontScale;
    final lineRatio = lineH / bodySize;

    return Padding(
      padding: const EdgeInsets.fromLTRB(38, 0, 18, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: ctrl,
            focusNode: _mdFocusNode,
            readOnly: note.deletedAt != null,
            maxLines: null,
            keyboardType: TextInputType.multiline,
            cursorColor: p.cursorColor,
            cursorWidth: 1.8,
            cursorHeight: bodySize * 1.28,
            strutStyle: StrutStyle(
              fontSize: bodySize,
              height: lineRatio,
              forceStrutHeight: true,
            ),
            style: isPlain
                ? TextStyle(
                    color: p.bodyText,
                    fontSize: bodySize,
                    height: lineRatio,
                  )
                : null,
            onChanged: _onMdContentChanged,
            decoration: const InputDecoration(
              border: InputBorder.none,
              isCollapsed: true,
              contentPadding: EdgeInsets.zero,
            ),
          ),
          if (note.attachmentHashes.isNotEmpty) ...[
            const SizedBox(height: 16),
            for (final hash in note.attachmentHashes)
              _SmartisanSimpleImageCard(
                hash: hash,
                isDark: p.isDark,
                onDelete: () => _removeAttachmentFromMd(hash),
              ),
          ],
        ],
      ),
    );
  }
}

class _SmartisanRuledPaperBackground extends StatelessWidget {
  const _SmartisanRuledPaperBackground({
    required this.itemAssetKey,
    required this.isDark,
    required this.lineHeight,
  });

  final String itemAssetKey;
  final bool isDark;
  final double lineHeight;

  @override
  Widget build(BuildContext context) {
    final stripDecoration = BoxDecoration(
      image: SmartisanAssets.ninePatchDecoration(
        itemAssetKey,
        isDark: isDark,
        scale: 3.0,
      ),
    );

    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (ctx, constraints) {
          final h = constraints.maxHeight.isFinite ? constraints.maxHeight : 760.0;
          final rows = (h / lineHeight).ceil().clamp(1, 320);
          return ClipRect(
            child: OverflowBox(
              alignment: Alignment.topCenter,
              minHeight: h,
              maxHeight: double.infinity,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < rows; i++)
                    Container(
                      width: double.infinity,
                      height: lineHeight,
                      decoration: stripDecoration,
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _DetailFolderPillButton extends StatefulWidget {
  const _DetailFolderPillButton({
    required this.assetPrefix,
    required this.label,
    required this.isDark,
    required this.textColor,
    required this.onTap,
  });

  final String assetPrefix;
  final String label;
  final bool isDark;
  final Color textColor;
  final VoidCallback onTap;

  @override
  State<_DetailFolderPillButton> createState() => _DetailFolderPillButtonState();
}

class _DetailFolderPillButtonState extends State<_DetailFolderPillButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final key = _down ? '${widget.assetPrefix}_press' : widget.assetPrefix;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) {
        setState(() => _down = false);
        HapticFeedback.selectionClick();
        widget.onTap();
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 52, maxWidth: 112),
        child: Container(
          height: 22,
          padding: const EdgeInsets.fromLTRB(21, 0, 17, 0),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            image: SmartisanAssets.ninePatchDecoration(
              key,
              isDark: widget.isDark,
              scale: 3.0,
            ),
          ),
          child: Text(
            widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              height: 1.1,
              color: widget.textColor,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _AnchoredFormatModePopover extends StatelessWidget {
  const _AnchoredFormatModePopover({
    required this.isDark,
    required this.top,
    required this.right,
    required this.currentMode,
    required this.isPinned,
    required this.isLocked,
    required this.onSelectMode,
    required this.onTogglePin,
    required this.onOpenHistory,
    required this.onToggleLock,
  });

  final bool isDark;
  final double top;
  final double right;
  final EditorFormatMode currentMode;
  final bool isPinned;
  final bool isLocked;
  final ValueChanged<EditorFormatMode> onSelectMode;
  final VoidCallback onTogglePin;
  final VoidCallback onOpenHistory;
  final VoidCallback onToggleLock;

  @override
  Widget build(BuildContext context) {
    final divider = isDark ? const Color(0xFF363436) : const Color(0xFFE9E9E9);
    final headerColor = isDark ? const Color(0xFF8A8A8A) : const Color(0x4C000000);
    final textColor = isDark ? const Color(0xFFD6D6D6) : const Color(0xB3000000);

    final innerContent = ClipRRect(
      borderRadius: BorderRadius.circular(isDark ? 9 : 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: Text(
              '选择排版模式',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: headerColor,
              ),
            ),
          ),
          Container(height: 0.7, color: divider),
          for (final mode in EditorFormatMode.values) ...[
            _PopoverMenuRow(
              isDark: isDark,
              label: mode.displayName,
              textColor: textColor,
              checked: currentMode == mode,
              onTap: () => onSelectMode(mode),
            ),
            Container(
              height: 0.6,
              margin: const EdgeInsets.symmetric(horizontal: 14),
              color: divider,
            ),
          ],
          _PopoverMenuRow(
            isDark: isDark,
            label: isPinned ? '取消置顶' : '置顶此便签',
            textColor: textColor,
            onTap: onTogglePin,
          ),
          if (!isLocked) ...[
            Container(
              height: 0.6,
              margin: const EdgeInsets.symmetric(horizontal: 14),
              color: divider,
            ),
            _PopoverMenuRow(
              isDark: isDark,
              label: '时光机历史版本',
              textColor: textColor,
              onTap: onOpenHistory,
            ),
          ],
          Container(
            height: 0.6,
            margin: const EdgeInsets.symmetric(horizontal: 14),
            color: divider,
          ),
          _PopoverMenuRow(
            isDark: isDark,
            label: isLocked ? '解除此便签加密' : '私密加密此便签',
            textColor: textColor,
            onTap: onToggleLock,
          ),
        ],
      ),
    );

    return Stack(
      children: [
        Positioned(
          top: top,
          right: right,
          child: Material(
            color: Colors.transparent,
            child: isDark
                ? Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Container(
                          width: 196,
                          decoration: BoxDecoration(
                            color: const Color(0xFF262426),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFF3A373A), width: 0.8),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.45),
                                blurRadius: 18,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: innerContent,
                        ),
                      ),
                      Positioned(
                        top: 0.8,
                        right: 22,
                        child: CustomPaint(
                          size: const Size(16, 8.5),
                          painter: const _PopoverTopArrowPainter(
                            fill: Color(0xFF262426),
                            border: Color(0xFF3A373A),
                          ),
                        ),
                      ),
                    ],
                  )
                : Container(
                    width: 220,
                    padding: const EdgeInsets.fromLTRB(22, 14, 14, 24),
                    decoration: BoxDecoration(
                      image: SmartisanAssets.ninePatchDecoration(
                        'popup_mode_bg',
                        isDark: false,
                        scale: 3.0,
                      ),
                    ),
                    child: innerContent,
                  ),
          ),
        ),
      ],
    );
  }
}

class _PopoverTopArrowPainter extends CustomPainter {
  const _PopoverTopArrowPainter({required this.fill, required this.border});

  final Color fill;
  final Color border;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, size.height)
      ..lineTo(size.width / 2, 0)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = fill);
    final stroke = Path()
      ..moveTo(0, size.height)
      ..lineTo(size.width / 2, 0)
      ..lineTo(size.width, size.height);
    canvas.drawPath(
      stroke,
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );
  }

  @override
  bool shouldRepaint(covariant _PopoverTopArrowPainter oldDelegate) {
    return oldDelegate.fill != fill || oldDelegate.border != border;
  }
}

class _PopoverMenuRow extends StatefulWidget {
  const _PopoverMenuRow({
    required this.isDark,
    required this.label,
    required this.textColor,
    required this.onTap,
    this.checked = false,
  });

  final bool isDark;
  final String label;
  final Color textColor;
  final VoidCallback onTap;
  final bool checked;

  @override
  State<_PopoverMenuRow> createState() => _PopoverMenuRowState();
}

class _PopoverMenuRowState extends State<_PopoverMenuRow> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final downBg = widget.isDark ? const Color(0xFF333133) : const Color(0xFFF0F0F0);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) {
        setState(() => _down = false);
        HapticFeedback.selectionClick();
        widget.onTap();
      },
      child: Container(
        height: 44,
        color: _down ? downBg : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Expanded(
              child: Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14.5,
                  color: widget.textColor,
                  fontWeight: widget.checked ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            if (widget.checked)
              Image(
                image: SmartisanAssets.imageProvider(
                  'folder_selected',
                  isDark: false,
                  scale: 3.0,
                ),
                width: 24,
                height: 24,
              ),
          ],
        ),
      ),
    );
  }
}

class _SmartisanImageBlockCard extends StatelessWidget {
  const _SmartisanImageBlockCard({
    required this.hash,
    required this.isDark,
    required this.palette,
    required this.captionCtrl,
    required this.captionFocusNode,
    required this.showCaptionField,
    required this.readOnly,
    required this.onToggleCaption,
    required this.onCaptionChanged,
    required this.onDownload,
    required this.onDelete,
  });

  final String hash;
  final bool isDark;
  final SmartisanPalette palette;
  final TextEditingController captionCtrl;
  final FocusNode captionFocusNode;
  final bool showCaptionField;
  final bool readOnly;
  final VoidCallback onToggleCaption;
  final ValueChanged<String> onCaptionChanged;
  final ValueChanged<String> onDownload;
  final VoidCallback onDelete;

  void _openPreview(BuildContext context, String path) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.92),
      builder: (ctx) => GestureDetector(
        onTap: () => Navigator.pop(ctx),
        child: InteractiveViewer(
          child: Center(child: Image.file(File(path), fit: BoxFit.contain)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final path = RustCore.instance.cachedAttachmentPath(hash);
    if (path == null) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.fromLTRB(9, 8, 9, 13),
      decoration: BoxDecoration(
        image: SmartisanAssets.ninePatchDecoration(
          'detail_img_bg',
          isDark: isDark,
          scale: 3.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            children: [
              GestureDetector(
                onTap: () => _openPreview(context, path),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2.5),
                  child: Image.file(File(path), fit: BoxFit.cover, width: double.infinity),
                ),
              ),
              if (!readOnly)
                Positioned(
                  top: 6,
                  left: 6,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onDelete,
                    child: Image(
                      image: SmartisanAssets.imageProvider(
                        'img_btn_delete',
                        isDark: false,
                        scale: 3.0,
                      ),
                      width: 40,
                      height: 40,
                    ),
                  ),
                ),
              Positioned(
                top: 6,
                right: 6,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!readOnly) ...[
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: onToggleCaption,
                        child: Image(
                          image: SmartisanAssets.imageProvider(
                            'img_btn_caption',
                            isDark: false,
                            scale: 3.0,
                          ),
                          width: 38,
                          height: 38,
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onDownload(path),
                      child: Image(
                        image: SmartisanAssets.imageProvider(
                          'img_btn_download',
                          isDark: false,
                          scale: 3.0,
                        ),
                        width: 38,
                        height: 38,
                      ),
                    ),
                    const SizedBox(width: 4),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _openPreview(context, path),
                      child: Image(
                        image: SmartisanAssets.imageProvider(
                          'img_btn_preview',
                          isDark: false,
                          scale: 3.0,
                        ),
                        width: 38,
                        height: 38,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (showCaptionField)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 6, 2),
              child: TextField(
                controller: captionCtrl,
                focusNode: captionFocusNode,
                readOnly: readOnly,
                maxLines: 2,
                minLines: 1,
                textAlign: TextAlign.center,
                onChanged: onCaptionChanged,
                style: TextStyle(
                  color: palette.quoteText,
                  fontSize: SmartisanMetrics.detailCaptionSize,
                  height: 1.45,
                ),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  isCollapsed: true,
                  hintText: '图片说明',
                  hintStyle: TextStyle(
                    color: palette.timeText.withValues(alpha: 0.60),
                    fontSize: SmartisanMetrics.detailCaptionSize,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SmartisanSimpleImageCard extends StatelessWidget {
  const _SmartisanSimpleImageCard({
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
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: Image.file(File(path), fit: BoxFit.cover, width: double.infinity),
          ),
          Positioned(
            top: 6,
            left: 6,
            child: GestureDetector(
              onTap: onDelete,
              child: Image(
                image: SmartisanAssets.imageProvider('img_btn_delete', isDark: false, scale: 3.0),
                width: 40,
                height: 40,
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
    required this.boldActive,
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
  final bool boldActive;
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
              _MdBarBtn(isDark: isDark, bgKey: 'md_btn_center', label: '**粗体**', onTap: onBold),
              _MdBarBtn(isDark: isDark, bgKey: 'md_btn_center', label: '> 引用', onTap: onQuote),
              _MdBarBtn(isDark: isDark, bgKey: 'md_btn_right', label: '待办', onTap: onTodo),
            ],
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF37322A) : const Color(0xFFFCF1D9),
        border: Border(
          top: BorderSide(
            color: isDark ? const Color(0xFF524637) : const Color(0xFFE7CE9F),
            width: 0.9,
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
              label: '粗体',
              active: boldActive,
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
              label: '待办事项',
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
        ? (highlighted ? const Color(0xFF2B261F) : const Color(0xFF37322A))
        : (highlighted ? const Color(0xFFF6E3BC) : const Color(0xFFFCF1D9));
    final dividerColor = widget.isDark ? const Color(0xFF544736) : const Color(0xFFE9CF9E);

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
          color: bgColor,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned(
                top: 1,
                child: ClipRect(
                  child: Align(
                    alignment: Alignment.center,
                    widthFactor: 0.84,
                    heightFactor: 0.88,
                    child: Image(
                      image: SmartisanAssets.imageProvider(
                        highlighted ? '${widget.assetKey}_active' : widget.assetKey,
                        isDark: widget.isDark,
                        scale: 3.0,
                      ),
                      height: 44,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: 4.5,
                child: Text(
                  widget.label,
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 9.8,
                    height: 1.0,
                    fontWeight: highlighted ? FontWeight.w600 : FontWeight.w400,
                    color: highlighted
                        ? (widget.isDark ? const Color(0xFFE3AE71) : const Color(0xFFC27E35))
                        : (widget.isDark ? const Color(0xFFC69F72) : const Color(0xFFD0A26D)),
                  ),
                ),
              ),
              if (widget.showRightDivider)
                Positioned(
                  right: 0,
                  top: 13,
                  bottom: 13,
                  child: Container(width: 0.8, color: dividerColor),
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
