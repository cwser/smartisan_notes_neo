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
import '../settings/settings_page.dart';
import '../share_studio/share_studio_page.dart';
import 'image_crop_page.dart';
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
  VoidCallback? _onStartDeleteAnim;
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
  void startDeleteAnim() => _onStartDeleteAnim?.call();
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

class _NoteEditorPageState extends State<NoteEditorPage>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  final RustCore _core = RustCore.instance;
  final FocusNode _mdFocusNode = FocusNode();
  final ScrollController _editorScrollCtrl = ScrollController();
  final ImagePicker _picker = ImagePicker();
  final GlobalKey _modeBtnKey = GlobalKey();
  final ValueNotifier<int> _wordCountNotifier = ValueNotifier(0);
  late final AnimationController _deleteAnimCtrl;

  NoteDetailModel? _note;
  SmartisanMarkdownController? _mdCtrl;
  final List<RichBlockNode> _blocks = [];
  int _nextBlockSeq = 1;
  String? _activeBlockId;
  bool _internalMutating = false;

  String? _draggingImageBlockId;
  double _imageDragDy = 0;
  int? _imageDropIndex;

  AiFeatureSpec? _aiFeature;
  String? _aiTopic;
  String? _aiToneLabel;
  String? _aiToneDesc;
  String _aiSelectedText = '';
  String _aiOutput = '';
  String? _aiError;
  bool _aiNeedsConfig = false;
  bool _aiStreaming = false;
  bool _aiTopicInputOpen = false;
  RustStreamHandle? _aiStreamHandle;
  StreamSubscription<Map<String, dynamic>>? _aiSub;

  bool get _aiPanelActive => _aiFeature != null && !_aiTopicInputOpen;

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
  bool _hasTextFocus = false;
  bool _keyboardWasVisible = false;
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
    _deleteAnimCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    );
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
    h._onStartDeleteAnim = _startDeletePaperAnim;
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
    _hasTextFocus = false;
    _keyboardWasVisible = false;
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

  void _startDeletePaperAnim() {
    _unfocusAll();
    _cancelAiStream();
    _deleteAnimCtrl.forward(from: 0);
  }

  void _cancelAiStream() {
    _aiSub?.cancel();
    _aiStreamHandle?.cancel();
    _aiSub = null;
    _aiStreamHandle = null;
  }

  void _clearInlineAi() {
    _cancelAiStream();
    if (!mounted) return;
    setState(() {
      _aiFeature = null;
      _aiTopic = null;
      _aiToneLabel = null;
      _aiToneDesc = null;
      _aiSelectedText = '';
      _aiOutput = '';
      _aiError = null;
      _aiNeedsConfig = false;
      _aiStreaming = false;
      _aiTopicInputOpen = false;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _saveDebounce?.cancel();
    _cancelAiStream();
    if (!_preparedClose) {
      final snapshotContent = _currentMarkdown();
      if (snapshotContent != _lastPersistedContent && snapshotContent.trim().isNotEmpty) {
        unawaited(_flushSave(awaitListRefresh: true, explicitContent: snapshotContent));
      }
    }
    _deleteAnimCtrl.dispose();
    _editorScrollCtrl.dispose();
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
    final lostFocus = _hasTextFocus && !hasFocus;
    if (_hasTextFocus != hasFocus || (hasFocus && !_editing)) {
      setState(() {
        _hasTextFocus = hasFocus;
        if (hasFocus) _editing = true;
      });
      _syncHandleBarState();
    }
    if (lostFocus) {
      unawaited(_flushSave(awaitListRefresh: true));
    }
  }

  void _recomputeRichEditingState() {
    if (_formatMode != EditorFormatMode.richText || !mounted) return;
    final anyFocused = _blocks.any(
      (b) => (b.focusNode?.hasFocus ?? false) || (b.captionFocusNode?.hasFocus ?? false),
    );
    final lostFocus = _hasTextFocus && !anyFocused;
    if (_hasTextFocus != anyFocused || (anyFocused && !_editing)) {
      setState(() {
        _hasTextFocus = anyFocused;
        if (anyFocused) _editing = true;
      });
      _syncHandleBarState();
    }
    if (lostFocus) {
      unawaited(_flushSave(awaitListRefresh: true));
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

    final startEditing = widget.isNewNote && content.isEmpty && !note.isLocked;
    setState(() {
      _note = note;
      _loading = false;
      if (startEditing) {
        _editing = true;
        _hasTextFocus = true;
      }
    });
    _syncHandleBarState();

    if (startEditing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusEndOfDocument();
      });
    }
  }

  void _focusEndOfDocument() {
    if (_note == null || _note!.deletedAt != null) return;
    if (!_editing || !_hasTextFocus) {
      setState(() {
        _editing = true;
        _hasTextFocus = true;
      });
      _syncHandleBarState();
    }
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

  Future<void> _editImageBlock(RichBlockNode block, String path) async {
    final isDark = _resolvePalette(context).isDark;
    final croppedBytes = await Navigator.of(context).push<Uint8List>(
      SmartisanPaperRoute<Uint8List>(
        builder: (_) => SmartisanImageCropPage(imagePath: path, isDark: isDark),
      ),
    );
    if (croppedBytes == null || !mounted) return;
    final saved = await _core.saveAttachmentBytes(croppedBytes, mimeType: 'image/png');
    final meta = saved['meta'] as Map<String, dynamic>;
    final newHash = meta['sha256'] as String;
    await _core.getAttachmentPath(newHash);
    if (!mounted) return;
    setState(() => block.imageHash = newHash);
    _markDirtyAndSnapshot(forceSnapshot: true);
    await _flushSave(awaitListRefresh: true);
    if (mounted) showSmartisanToast(context, '图片已裁剪保存');
  }

  void _moveImageBlockTo(RichBlockNode block, int targetIdx) {
    final oldIdx = _blocks.indexOf(block);
    if (oldIdx < 0) return;
    final clamped = targetIdx.clamp(0, _blocks.length);
    if (clamped == oldIdx || clamped == oldIdx + 1) return;
    HapticFeedback.lightImpact();
    setState(() {
      final item = _blocks.removeAt(oldIdx);
      final insertIdx = clamped > oldIdx ? clamped - 1 : clamped;
      _blocks.insert(insertIdx.clamp(0, _blocks.length), item);
    });
    _markDirtyAndSnapshot(forceSnapshot: true);
    unawaited(_flushSave(awaitListRefresh: true));
  }

  Future<void> _showQuickImageMoveMenu(RichBlockNode block) async {
    final idx = _blocks.indexOf(block);
    if (idx < 0 || _blocks.length <= 1) return;
    final isDark = _resolvePalette(context).isDark;
    final opts = <SmartisanMenuOption<String>>[
      if (idx > 0) const SmartisanMenuOption(label: '上移一段', value: 'up'),
      if (idx < _blocks.length - 1) const SmartisanMenuOption(label: '下移一段', value: 'down'),
      if (idx > 0) const SmartisanMenuOption(label: '移至顶部', value: 'top'),
      if (idx < _blocks.length - 1) const SmartisanMenuOption(label: '移至底部', value: 'bottom'),
    ];
    if (opts.isEmpty) return;
    final action = await showSmartisanMenuDialog<String>(
      context: context,
      isDark: isDark,
      title: '调整图片位置',
      options: opts,
    );
    if (action == null || !mounted) return;
    switch (action) {
      case 'up':
        _moveImageBlockTo(block, idx - 1);
        break;
      case 'down':
        _moveImageBlockTo(block, idx + 2);
        break;
      case 'top':
        _moveImageBlockTo(block, 0);
        break;
      case 'bottom':
        _moveImageBlockTo(block, _blocks.length);
        break;
    }
  }

  Future<void> _openAiAssistant() async {
    await _onDoneEdit();
    if (!mounted) return;
    final isDark = _resolvePalette(context).isDark;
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

    final picked = await showSmartisanAiFeatureChooser(context: context, isDark: isDark);
    if (picked == null || !mounted) return;

    final noteEmpty = selectedText.trim().isEmpty && fullText.trim().isEmpty;
    final needsTopic =
        picked.feature.needsTopicAlways || (picked.feature.needsTopicWhenEmpty && noteEmpty);

    if (!needsTopic && noteEmpty) {
      showSmartisanToast(context, '请先在便签中输入内容后再使用「${picked.feature.label}」');
      return;
    }

    setState(() {
      _aiFeature = picked.feature;
      _aiToneLabel = picked.toneLabel;
      _aiToneDesc = picked.toneDesc;
      _aiSelectedText = selectedText.isNotEmpty ? selectedText : fullText;
      _aiOutput = '';
      _aiError = null;
      _aiNeedsConfig = false;
      _aiStreaming = false;
      _aiTopicInputOpen = needsTopic;
      if (!needsTopic) _aiTopic = null;
    });

    if (!needsTopic) {
      _startInlineAiGeneration();
    }
  }

  void _startInlineAiGeneration() {
    final feat = _aiFeature;
    if (feat == null) return;
    _cancelAiStream();

    if (!widget.controller.hasAiConfigured) {
      setState(() {
        _aiStreaming = false;
        _aiNeedsConfig = true;
        _aiError = '尚未配置 AI 模型接口，前往设置填写 API Key 后即可使用';
      });
      return;
    }

    final fullContext = _currentMarkdown();
    final sourceText = _aiSelectedText.trim().isNotEmpty
        ? _aiSelectedText
        : (_aiTopic?.trim() ?? fullContext);

    setState(() {
      _aiOutput = '';
      _aiError = null;
      _aiNeedsConfig = false;
      _aiStreaming = true;
    });

    final handle = _core.startStream('ai.stream_write', {
      'action': buildSmartisanAiActionPayload(
        feature: feat,
        topic: _aiTopic,
        toneDesc: _aiToneDesc,
        hasExistingOutput: _aiOutput.isNotEmpty,
      ),
      'selected_text': sourceText,
      'context': fullContext,
    });
    _aiStreamHandle = handle;

    _aiSub = handle.stream.listen((event) {
      if (!mounted) return;
      final type = event['type'] as String?;
      if (type == 'delta') {
        setState(() => _aiOutput += (event['text'] as String? ?? ''));
        if (_editorScrollCtrl.hasClients) {
          _editorScrollCtrl.jumpTo(_editorScrollCtrl.position.maxScrollExtent);
        }
      } else if (type == 'done') {
        final full = (event['full_text'] as String?) ?? _aiOutput;
        setState(() {
          _aiOutput = full;
          _aiStreaming = false;
        });
      } else if (type == 'error') {
        setState(() {
          _aiError = (event['message'] as String?) ?? 'AI 请求失败，请检查网络或接口配置';
          _aiStreaming = false;
        });
      }
    });
  }

  void _stopInlineAi() {
    HapticFeedback.lightImpact();
    _cancelAiStream();
    if (mounted) setState(() => _aiStreaming = false);
  }

  Future<void> _openAiConfigFromInline() async {
    await Navigator.of(context).push(
      SmartisanPaperRoute<void>(
        builder: (_) => SettingsPage(controller: widget.controller, openAiConfigDirectly: true),
      ),
    );
    if (mounted && widget.controller.hasAiConfigured && _aiFeature != null) {
      _startInlineAiGeneration();
    }
  }

  Future<void> _pickInlineAiTone() async {
    final isDark = _resolvePalette(context).isDark;
    final picked = await showSmartisanActionSheet<(String, String)>(
      context: context,
      isDark: isDark,
      title: '切换语气',
      actions: [
        for (final t in kAiTones)
          SmartisanSheetAction(
            label: t.$1,
            subtitle: t.$2,
            value: t,
            checked: _aiToneLabel == t.$1,
          ),
      ],
    );
    if (picked != null && mounted) {
      setState(() {
        _aiToneLabel = picked.$1;
        _aiToneDesc = picked.$2;
      });
      _startInlineAiGeneration();
    }
  }

  Future<void> _applyInlineAiResult() async {
    final output = _aiOutput.trim();
    if (output.isEmpty) return;
    final isDark = _resolvePalette(context).isDark;
    final mode = await showSmartisanActionSheet<AiApplyMode>(
      context: context,
      isDark: isDark,
      title: '使用 AI 生成的内容',
      actions: const [
        SmartisanSheetAction(
          label: '应用到当前便签',
          subtitle: '替换当前内容',
          value: AiApplyMode.replace,
        ),
        SmartisanSheetAction(
          label: '插入到当前便签末尾',
          value: AiApplyMode.append,
        ),
        SmartisanSheetAction(
          label: '另存为新便签',
          value: AiApplyMode.saveAsNew,
        ),
      ],
    );
    if (mode == null || !mounted) return;

    final fullText = _currentMarkdown();
    _clearInlineAi();

    if (mode == AiApplyMode.saveAsNew) {
      final created = await widget.controller.createNewNote(initialContent: output);
      if (!mounted) return;
      showSmartisanToast(context, '已另存为新便签');
      widget.onOpenLinkedNote(created.id);
      return;
    }

    final nextDoc = mode == AiApplyMode.replace
        ? output
        : (fullText.trim().isEmpty ? output : '$fullText\n\n$output');
    _undoStack.add(fullText);
    _redoStack.clear();
    _lastSnapshot = nextDoc;
    _applySerializedDocument(nextDoc);
    await _flushSave(awaitListRefresh: true);
    if (mounted) showSmartisanToast(context, '已应用 AI 生成内容');
  }

  Future<void> _dismissInlineAi() async {
    if (_aiStreaming) {
      _cancelAiStream();
    }
    if (_aiOutput.trim().isEmpty) {
      _clearInlineAi();
      return;
    }
    final isDark = _resolvePalette(context).isDark;
    final discard = await showSmartisanDialog(
      context: context,
      isDark: isDark,
      title: '放弃本次 AI 生成内容？',
      message: '关闭后尚未应用的生成内容将不会保留。',
      cancelText: '继续查看',
      confirmText: '放弃',
      destructive: true,
    );
    if (discard == true && mounted) {
      _clearInlineAi();
    }
  }

  Future<void> _showNoteMoreActionsSheet() async {
    final note = _note;
    if (note == null || note.deletedAt != null) return;
    final p = _resolvePalette(context);

    final options = <SmartisanMenuOption<String>>[
      if (!note.isLocked)
        const SmartisanMenuOption(label: '时光机历史版本', value: 'history'),
      SmartisanMenuOption(
        label: note.isLocked ? '解除此便签加密' : '私密加密此便签',
        value: 'lock',
      ),
      SmartisanMenuOption(
        label: note.isPinned ? '取消置顶' : '置顶此便签',
        value: 'pin',
      ),
    ];

    final choice = await showSmartisanMenuDialog<String>(
      context: context,
      isDark: p.isDark,
      title: '更多操作',
      options: options,
    );
    if (choice == null || !mounted) return;

    switch (choice) {
      case 'history':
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
        break;
      case 'lock':
        await _toggleLockFlow();
        break;
      case 'pin':
        await _flushSave(awaitListRefresh: false);
        final updated = await _core.updateNote(note.id, isPinned: !note.isPinned);
        if (mounted) {
          setState(() => _note = updated);
          showSmartisanToast(context, updated.isPinned ? '已置顶便签' : '已取消置顶');
        }
        await widget.controller.refreshAll();
        break;
    }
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
        onSelectMode: (mode) {
          Navigator.of(ctx).pop();
          unawaited(_switchFormatMode(mode));
        },
      ),
      transitionBuilder: (ctx, anim, _, child) {
        final curved = CurvedAnimation(
          parent: anim,
          curve: SmartisanMotion.decelerateExpo,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: Tween<double>(begin: 0.5, end: 1.0).animate(curved),
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, -0.015),
              end: Offset.zero,
            ).animate(curved),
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
    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;
    if (viewInsetsBottom > 40 && !_keyboardWasVisible) {
      _keyboardWasVisible = true;
    }
    final showQuickBar = note != null &&
        (!note.isLocked || _unlockedForSession) &&
        _editing &&
        !_aiPanelActive &&
        _formatMode != EditorFormatMode.plain &&
        (viewInsetsBottom > 40 || (!_keyboardWasVisible && _hasTextFocus));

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
                  const SizedBox(width: 6),
                  SmartisanUndoRedoButton(
                    isDark: isDark,
                    isRedo: false,
                    enabled: _undoStack.isNotEmpty,
                    tooltip: '撤销',
                    onTap: _undo,
                  ),
                  const SizedBox(width: 6),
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
                              const SizedBox(width: 6),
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
                                  const SizedBox(width: 6),
                                  SmartisanTitleBarIconButton(
                                    isDark: isDark,
                                    assetKey: 'btn_pic',
                                    tooltip: '插入图片',
                                    onTap: _pickAndInsertImage,
                                  ),
                                  const SizedBox(width: 6),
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
                                  const SizedBox(width: 6),
                                  SmartisanTrashAnimButton(
                                    isDark: isDark,
                                    onDeleteStart: _startDeletePaperAnim,
                                    onDeleteConfirmed: () async {
                                      _preparedClose = true;
                                      await widget.controller.softDeleteNote(note.id);
                                      _closeSelf();
                                    },
                                  ),
                                  const SizedBox(width: 6),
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
          child: AnimatedBuilder(
            animation: _deleteAnimCtrl,
            builder: (ctx, child) {
              final raw = _deleteAnimCtrl.value;
              if (raw <= 0.001) return child!;
              final t = SmartisanMotion.decelerateExpo.transform(raw);
              final scale = (1.0 - 0.86 * t).clamp(0.12, 1.0);
              final opacity = (1.0 - ((t - 0.62) / 0.38).clamp(0.0, 1.0)).clamp(0.0, 1.0);
              return ColoredBox(
                color: p.deleteWoodBg,
                child: Opacity(
                  opacity: opacity,
                  child: Transform.translate(
                    offset: Offset(0, -203.0 * t),
                    child: Transform.scale(
                      scale: scale,
                      alignment: const Alignment(0.45, -1.0),
                      child: child,
                    ),
                  ),
                ),
              );
            },
            child: _loading
                ? _buildEmptyPaperPlaceholder(p)
                : note == null
                    ? Center(child: Text('未选择便签', style: TextStyle(color: p.timeText)))
                    : (note.isLocked && !_unlockedForSession)
                        ? _buildLockedGate(p)
                        : _buildAuthenticPaperSheet(p, note),
          ),
        ),
        if (_aiTopicInputOpen && _aiFeature != null)
          SmartisanAiInlineInputBar(
            isDark: isDark,
            initialValue: _aiTopic ?? '',
            hintText: aiTopicHintFor(_aiFeature!.id),
            onClose: () {
              if (_aiOutput.isNotEmpty) {
                setState(() => _aiTopicInputOpen = false);
              } else {
                _clearInlineAi();
              }
            },
            onSubmit: (topic) {
              setState(() {
                _aiTopic = topic;
                _aiTopicInputOpen = false;
              });
              _startInlineAiGeneration();
            },
          )
        else if (showQuickBar)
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
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            left: -3,
            right: -3,
            top: -1,
            bottom: 0,
            child: Column(
              children: [
                Container(
                  height: SmartisanMetrics.detailHeaderHeight,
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
            ),
          ),
        ],
      ),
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
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final aiTextColor = isDark ? const Color(0xFFD89242) : const Color(0xFFC27B2B);
    final showTopicAction =
        (_aiFeature?.needsTopicAlways ?? false) || (_aiTopic?.isNotEmpty ?? false);

    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            left: -3,
            right: -3,
            top: -1,
            bottom: 0,
            child: Column(
              children: [
                Container(
                  height: SmartisanMetrics.detailHeaderHeight,
                  decoration: BoxDecoration(
                    image: SmartisanAssets.ninePatchDecoration(
                      _effectivePaper.headerAssetKey,
                      isDark: isDark,
                      scale: 3.0,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(38.3, 1.0, 14.3, 0.0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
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
                          child: GestureDetector(
                            key: const ValueKey('editor_meta_more_btn'),
                            behavior: HitTestBehavior.opaque,
                            onTap: _showNoteMoreActionsSheet,
                            child: SizedBox(
                              height: 36,
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: ValueListenableBuilder<int>(
                                  valueListenable: _wordCountNotifier,
                                  builder: (ctx, count, _) {
                                    return Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (note.isLocked) ...[
                                          Icon(
                                            Icons.lock_outline_rounded,
                                            size: 11.0,
                                            color: p.folderText,
                                          ),
                                          const SizedBox(width: 3),
                                        ],
                                        Flexible(
                                          child: Text(
                                            '$timeStr  |  $count',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 10.0,
                                              color: p.detailTimeText,
                                              fontFeatures: const [FontFeature.tabularFigures()],
                                            ),
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),
                        ),
                        Tooltip(
                          message: '更多操作（时光机 / 私密加密 / 置顶）',
                          child: GestureDetector(
                            key: const ValueKey('editor_more_actions_btn'),
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              _showNoteMoreActionsSheet();
                            },
                            child: SizedBox(
                              width: 26,
                              height: 30,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  Icon(
                                    Icons.more_horiz_rounded,
                                    size: 18,
                                    color: p.folderText,
                                  ),
                                  if (note.isLocked || note.isPinned)
                                    Positioned(
                                      top: 5,
                                      right: 2,
                                      child: Container(
                                        width: 4.5,
                                        height: 4.5,
                                        decoration: BoxDecoration(
                                          color: note.isLocked ? p.warningRed : p.favStar,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                        StarBounceButton(
                          starred: note.isStarred,
                          isDark: isDark,
                          useDetailIcon: true,
                          size: 26,
                          onTap: () async {
                            await _flushSave(awaitListRefresh: false);
                            final updated =
                                await _core.updateNote(note.id, isStarred: !note.isStarred);
                            if (mounted) setState(() => _note = updated);
                            await widget.controller.refreshAll();
                          },
                        ),
                        const SizedBox(width: 7),
                        GestureDetector(
                          key: _modeBtnKey,
                          behavior: HitTestBehavior.opaque,
                          onTap: _showAnchoredFormatPopover,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 1),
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
                                    width: 22,
                                    height: 22,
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
                                    width: 25,
                                    height: 14,
                                    fit: BoxFit.contain,
                                  ),
                                const SizedBox(width: 7),
                                Image(
                                  image: SmartisanAssets.imageProvider(
                                    'mode_arrow',
                                    isDark: isDark,
                                    scale: 3.0,
                                  ),
                                  width: 13,
                                  height: 13,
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
                if (_aiPanelActive && _aiError != null)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 19, vertical: 9),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF2B1C1C) : const Color(0xFFFDF0EE),
                      border: Border(
                        bottom: BorderSide(
                          color: isDark ? const Color(0xFF472828) : const Color(0x26CC3E39),
                          width: 0.7,
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _aiError!,
                            style: TextStyle(color: p.warningRed, fontSize: 12.5, height: 1.4),
                          ),
                        ),
                        const SizedBox(width: 10),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _aiNeedsConfig ? _openAiConfigFromInline : _startInlineAiGeneration,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: p.warningRed.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              _aiNeedsConfig ? '去配置' : '重试',
                              style: TextStyle(
                                color: p.warningRed,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: Stack(
                    children: [
                      LayoutBuilder(
                        builder: (ctx, box) {
                          final minH = box.maxHeight.clamp(220.0, 4000.0);
                          return SingleChildScrollView(
                            controller: _editorScrollCtrl,
                            physics: const BouncingScrollPhysics(
                              parent: AlwaysScrollableScrollPhysics(),
                            ),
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
                                    onTap: _aiPanelActive ? null : _focusEndOfDocument,
                                  ),
                                ),
                                ConstrainedBox(
                                  constraints: BoxConstraints(minHeight: minH),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      _formatMode == EditorFormatMode.richText
                                          ? _buildWysiwygBlocks(
                                              p,
                                              note.deletedAt != null || _aiPanelActive,
                                              lineH,
                                            )
                                          : _buildMarkdownOrPlainEditor(p, note, lineH),
                                      if (_aiPanelActive) _buildInlineAiSection(p, aiTextColor),
                                      SizedBox(height: _aiPanelActive ? 92 + bottomInset : lineH * 2),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                      if (_aiPanelActive)
                        Positioned(
                          left: 13,
                          right: 13,
                          bottom: 8 + bottomInset,
                          child: SmartisanAiFloatingBar(
                            isDark: isDark,
                            streaming: _aiStreaming,
                            needsConfig: _aiNeedsConfig,
                            hasOutput: _aiOutput.trim().isNotEmpty,
                            showTopicAction: showTopicAction,
                            onStop: _stopInlineAi,
                            onApply: _applyInlineAiResult,
                            onRefresh: _startInlineAiGeneration,
                            onEditTopic: () => setState(() => _aiTopicInputOpen = true),
                            onPickTone: _pickInlineAiTone,
                            onOpenConfig: _openAiConfigFromInline,
                            onCancel: _dismissInlineAi,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInlineAiSection(SmartisanPalette p, Color aiTextColor) {
    final feat = _aiFeature!;
    final title = _aiToneLabel != null
        ? (feat.id == 'tone' ? '语气转变 · $_aiToneLabel' : '${feat.label} · $_aiToneLabel')
        : feat.label;

    return Padding(
      padding: const EdgeInsets.fromLTRB(39, 12, 18, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: aiTextColor.withValues(alpha: 0.35), width: 0.8),
              ),
            ),
            child: Row(
              children: [
                Text(
                  _aiStreaming ? 'AI 助手 · $title（生成中…）' : 'AI 助手 · $title',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: aiTextColor,
                  ),
                ),
                const Spacer(),
                if (_aiTopic != null && _aiTopic!.isNotEmpty)
                  Flexible(
                    child: Text(
                      '主题：$_aiTopic',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: p.timeText),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          if (_aiOutput.isNotEmpty)
            SelectableText(
              _aiOutput,
              style: TextStyle(
                color: aiTextColor,
                fontSize: SmartisanMetrics.detailBodySize * widget.controller.fontScale,
                height: 1.75,
              ),
            )
          else if (_aiStreaming)
            Row(
              children: [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 1.8, color: aiTextColor),
                ),
                const SizedBox(width: 10),
                Text(
                  '正在构思内容…',
                  style: TextStyle(color: aiTextColor.withValues(alpha: 0.82), fontSize: 14.5),
                ),
              ],
            )
          else if (_aiNeedsConfig)
            Text(
              '当前为纯本地模式，尚未绑定自定义 AI 模型接口。支持 DeepSeek、OpenAI、Claude、Gemini 及本地 Ollama。',
              style: TextStyle(color: p.quoteText, fontSize: 13.5, height: 1.65),
            ),
          if (_aiOutput.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              '以上内容由 AI 生成，请谨慎参考和使用',
              style: TextStyle(color: p.timeText.withValues(alpha: 0.72), fontSize: 11.5),
            ),
          ],
        ],
      ),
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

  Widget _buildImageDropIndicator(bool isDark) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(39, 2, 18, 2),
      child: Center(
        child: Image(
          image: SmartisanAssets.imageProvider(
            'detail_img_indicator',
            isDark: isDark,
            scale: 3.0,
          ),
          width: 71,
          height: 19,
          fit: BoxFit.contain,
        ),
      ),
    );
  }

  Widget _buildWysiwygBlocks(SmartisanPalette p, bool readOnly, double lineH) {
    final fontScale = widget.controller.fontScale;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < _blocks.length; i++) ...[
          if (_imageDropIndex == i) _buildImageDropIndicator(p.isDark),
          _buildSingleWysiwygBlock(
            _blocks[i],
            index: i,
            palette: p,
            fontScale: fontScale,
            readOnly: readOnly,
            lineH: lineH,
          ),
        ],
        if (_imageDropIndex == _blocks.length) _buildImageDropIndicator(p.isDark),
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
      final isDragging = _draggingImageBlockId == block.id;
      return Transform.translate(
        key: ValueKey(block.id),
        offset: isDragging ? Offset(0, _imageDragDy.clamp(-80.0, 80.0)) : Offset.zero,
        child: Transform.scale(
          scale: isDragging ? 1.015 : 1.0,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(34, 8, 14, 8),
            child: _SmartisanImageBlockCard(
              hash: block.imageHash!,
              isDark: palette.isDark,
              palette: palette,
              captionCtrl: block.captionCtrl!,
              captionFocusNode: block.captionFocusNode!,
              showCaptionField: block.showCaptionField,
              readOnly: readOnly,
              canReorder: !readOnly && _blocks.length > 1,
              dragging: isDragging,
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
              onEdit: (path) => _editImageBlock(block, path),
              onDownload: (path) => _downloadAttachmentImage(path),
              onDelete: () => _removeImageBlock(block),
              onQuickMoveTap: () => _showQuickImageMoveMenu(block),
              onDragStart: () {
                HapticFeedback.mediumImpact();
                setState(() {
                  _draggingImageBlockId = block.id;
                  _imageDragDy = 0;
                  _imageDropIndex = index;
                });
              },
              onDragUpdate: (dy) {
                final nextDy = _imageDragDy + dy;
                final steps = (nextDy / lineH).round();
                final target = (index + steps).clamp(0, _blocks.length);
                setState(() {
                  _imageDragDy = nextDy;
                  _imageDropIndex = target;
                });
              },
              onDragEnd: () {
                final target = _imageDropIndex;
                setState(() {
                  _draggingImageBlockId = null;
                  _imageDragDy = 0;
                  _imageDropIndex = null;
                });
                if (target != null) {
                  _moveImageBlockTo(block, target);
                }
              },
            ),
          ),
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
      cursorWidth: 2.0,
      cursorHeight: (baseStyle.fontSize ?? 16.0) * 1.28,
      onChanged: (v) => _onBlockTextChanged(block, v),
      onTap: () {
        _activeBlockId = block.id;
        if (!_editing) {
          setState(() => _editing = true);
          _syncHandleBarState();
        }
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
          padding: const EdgeInsets.fromLTRB(33.5, 0, 18, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.only(top: ((lineH - 28.67) / 2.0).clamp(2.0, 14.0)),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: readOnly ? null : () => _toggleRichTodoChecked(block),
                  child: Image(
                    image: SmartisanAssets.imageProvider(
                      block.checked ? 'todo_checked' : 'todo_unchecked',
                      isDark: false,
                      scale: 3.0,
                    ),
                    width: 28.67,
                    height: 28.67,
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
          padding: const EdgeInsets.fromLTRB(41, 0, 18, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.only(
                  top: ((lineH - 4.7) / 2.0).clamp(10.0, 26.0),
                  right: 11,
                ),
                child: Container(
                  width: 4.7,
                  height: 4.7,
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
          padding: const EdgeInsets.fromLTRB(39, 0, 18, 0),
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
          padding: const EdgeInsets.fromLTRB(39, 0, 18, 0),
          child: textField,
        );
      default:
        return Padding(
          key: ValueKey(block.id),
          padding: const EdgeInsets.fromLTRB(39, 0, 18, 0),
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
      padding: const EdgeInsets.fromLTRB(39, 0, 18, 0),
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
            cursorWidth: 2.0,
            cursorHeight: bodySize * 1.28,
            onTap: () {
              if (!_editing) {
                setState(() => _editing = true);
                _syncHandleBarState();
              }
            },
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
        constraints: const BoxConstraints(minWidth: 64, maxWidth: 102),
        child: Container(
          height: 20,
          padding: const EdgeInsets.fromLTRB(19.5, 0, 14.5, 0),
          alignment: Alignment.centerLeft,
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
              fontSize: 10.0,
              height: 1.05,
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
    required this.onSelectMode,
  });

  final bool isDark;
  final double top;
  final double right;
  final EditorFormatMode currentMode;
  final ValueChanged<EditorFormatMode> onSelectMode;

  String _iconKeyFor(EditorFormatMode mode) {
    switch (mode) {
      case EditorFormatMode.plain:
        return 'icon_mode_normal';
      case EditorFormatMode.richText:
        return 'icon_mode_rtf';
      case EditorFormatMode.markdown:
        return 'icon_mode_md';
    }
  }

  @override
  Widget build(BuildContext context) {
    final divider = isDark ? const Color(0xFF363436) : const Color(0xFFE9E9E9);
    final textColor = isDark ? const Color(0xFFD6D6D6) : const Color(0xB3000000);
    const modes = EditorFormatMode.values;

    final innerContent = ClipRRect(
      borderRadius: BorderRadius.circular(isDark ? 9 : 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < modes.length; i++) ...[
            _PopoverMenuRow(
              isDark: isDark,
              iconKey: _iconKeyFor(modes[i]),
              label: modes[i].displayName,
              textColor: textColor,
              checked: currentMode == modes[i],
              onTap: () => onSelectMode(modes[i]),
            ),
            if (i < modes.length - 1)
              Container(
                height: 0.6,
                margin: const EdgeInsets.symmetric(horizontal: 14),
                color: divider,
              ),
          ],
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
                    width: 218,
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
    required this.iconKey,
    required this.label,
    required this.textColor,
    required this.onTap,
    this.checked = false,
  });

  final bool isDark;
  final String iconKey;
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
        height: 45,
        color: _down ? downBg : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            Image(
              image: SmartisanAssets.imageProvider(
                widget.iconKey,
                isDark: widget.isDark,
                scale: 3.0,
              ),
              width: 24,
              height: 24,
              fit: BoxFit.contain,
            ),
            const SizedBox(width: 10),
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
    required this.canReorder,
    required this.dragging,
    required this.onToggleCaption,
    required this.onCaptionChanged,
    required this.onEdit,
    required this.onDownload,
    required this.onDelete,
    required this.onQuickMoveTap,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
  });

  final String hash;
  final bool isDark;
  final SmartisanPalette palette;
  final TextEditingController captionCtrl;
  final FocusNode captionFocusNode;
  final bool showCaptionField;
  final bool readOnly;
  final bool canReorder;
  final bool dragging;
  final VoidCallback onToggleCaption;
  final ValueChanged<String> onCaptionChanged;
  final ValueChanged<String> onEdit;
  final ValueChanged<String> onDownload;
  final VoidCallback onDelete;
  final VoidCallback onQuickMoveTap;
  final VoidCallback onDragStart;
  final ValueChanged<double> onDragUpdate;
  final VoidCallback onDragEnd;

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

  Widget _imgActionBtn(String assetKey, VoidCallback onTap, {String? tooltip}) {
    final child = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      child: Image(
        image: SmartisanAssets.imageProvider(assetKey, isDark: false, scale: 3.0),
        width: 34,
        height: 34,
      ),
    );
    return tooltip != null ? Tooltip(message: tooltip, child: child) : child;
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
        boxShadow: dragging
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ]
            : null,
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
              Positioned(
                top: 6,
                left: 6,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!readOnly) ...[
                      _imgActionBtn('img_btn_delete', onDelete, tooltip: '删除图片'),
                      const SizedBox(width: 4),
                      _imgActionBtn('img_btn_caption', onToggleCaption, tooltip: '图片说明'),
                      const SizedBox(width: 4),
                      _imgActionBtn('img_btn_edit', () => onEdit(path), tooltip: '裁剪旋转'),
                      const SizedBox(width: 4),
                    ],
                    _imgActionBtn('img_btn_download', () => onDownload(path), tooltip: '导出图片'),
                    const SizedBox(width: 4),
                    _imgActionBtn('img_btn_preview', () => _openPreview(context, path), tooltip: '查看大图'),
                  ],
                ),
              ),
              if (canReorder)
                Positioned(
                  top: 6,
                  right: 6,
                  child: Tooltip(
                    message: '拖动或点击调整图片位置',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onQuickMoveTap,
                      onVerticalDragStart: (_) => onDragStart(),
                      onVerticalDragUpdate: (d) => onDragUpdate(d.delta.dy),
                      onVerticalDragEnd: (_) => onDragEnd(),
                      onVerticalDragCancel: onDragEnd,
                      child: Image(
                        image: SmartisanAssets.imageProvider(
                          'detail_img_move',
                          isDark: false,
                          scale: 3.0,
                        ),
                        width: 34,
                        height: 34,
                      ),
                    ),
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
    final bottom =
        MediaQuery.viewInsetsOf(context).bottom > 0 ? 0.0 : MediaQuery.paddingOf(context).bottom;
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
        color: isDark ? const Color(0xFF3E392F) : const Color(0xFFFAEDCE),
        border: Border(
          top: BorderSide(
            color: isDark ? const Color(0xFF5F503C) : const Color(0xA3E6B972),
            width: 0.85,
          ),
        ),
      ),
      padding: EdgeInsets.only(bottom: bottom),
      child: SizedBox(
        height: SmartisanMetrics.rtfInputBarHeight,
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
        ? (highlighted ? const Color(0xFF2D281E) : const Color(0xFF3E392F))
        : (highlighted ? const Color(0xFFF7DEA9) : const Color(0xFFFAEDCE));
    final dividerColor = widget.isDark ? const Color(0x4DE0AB6E) : const Color(0xFFEFCE93);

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
          height: SmartisanMetrics.rtfInputBarHeight,
          color: bgColor,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned(
                top: 6.5,
                child: SizedBox(
                  width: 17,
                  height: 16,
                  child: ClipRect(
                    child: OverflowBox(
                      alignment: Alignment.topCenter,
                      minWidth: 18.6,
                      maxWidth: 18.6,
                      minHeight: 42.66,
                      maxHeight: 42.66,
                      child: Transform.translate(
                        offset: const Offset(0, -7.2),
                        child: Image(
                          image: SmartisanAssets.imageProvider(
                            highlighted ? '${widget.assetKey}_active' : widget.assetKey,
                            isDark: widget.isDark,
                            scale: 3.0,
                          ),
                          width: 18.6,
                          height: 42.66,
                          fit: BoxFit.contain,
                        ),
                      ),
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
                    fontSize: 9.5,
                    height: 1.0,
                    fontWeight: highlighted ? FontWeight.w600 : FontWeight.w400,
                    color: highlighted
                        ? (widget.isDark ? const Color(0xFFE5AF72) : const Color(0xFFCC8739))
                        : (widget.isDark ? const Color(0xFFC49E72) : const Color(0xB3CC8739)),
                  ),
                ),
              ),
              if (widget.showRightDivider)
                Positioned(
                  right: 0,
                  top: 12,
                  bottom: 12,
                  child: Container(width: 0.7, color: dividerColor),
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
