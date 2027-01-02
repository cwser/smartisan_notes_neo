import '../../l10n/strings.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderFlex;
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
import 'editor_surfaces.dart';
import '../../widgets/smartisan_app_bar.dart';
import '../../widgets/smartisan_dialogs.dart';
import '../../widgets/smartisan_icons.dart';
import '../../widgets/smartisan_pin_page.dart';
import '../ai_assistant/ai_dialogue.dart';
import '../ai_assistant/ai_write_sheet.dart';
import '../folders/folder_popover.dart';
import '../settings/settings_page.dart';
import '../share_studio/share_menu.dart';
import 'checklist_editor.dart';
import 'editor_overlays.dart';
import 'image_crop_page.dart';
import 'markdown_text_controller.dart';
import 'markdown_preview.dart';
import 'note_draft.dart';
import 'outline_editor.dart';
import 'rich_block_document.dart';
import 'version_history_sheet.dart';
import '../sync/conflict_merge_sheet.dart';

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

/// Single-pass zero-allocation visible character counter for editor word count.
int countVisibleNoteChars(
  String text, {
  bool stripStructuredPrefixes = false,
  bool stripMarkdownTags = false,
}) {
  final len = text.length;
  var count = 0;
  var i = 0;
  var atLineStart = true;

  while (i < len) {
    final c = text.codeUnitAt(i);
    if (c == 0x0A || c == 0x0D) {
      atLineStart = true;
      i++;
      continue;
    }

    if (stripStructuredPrefixes && atLineStart) {
      var j = i;
      while (j < len && (text.codeUnitAt(j) == 0x20 || text.codeUnitAt(j) == 0x09)) {
        j++;
      }
      if (j < len) {
        final first = text.codeUnitAt(j);
        if (first == 0x2D && j + 1 < len && text.codeUnitAt(j + 1) == 0x20) {
          if (j + 5 < len &&
              text.codeUnitAt(j + 2) == 0x5B &&
              text.codeUnitAt(j + 4) == 0x5D &&
              text.codeUnitAt(j + 5) == 0x20 &&
              (text.codeUnitAt(j + 3) == 0x20 ||
                  text.codeUnitAt(j + 3) == 0x78 ||
                  text.codeUnitAt(j + 3) == 0x58)) {
            i = j + 6;
            atLineStart = false;
            continue;
          }
          i = j + 2;
          atLineStart = false;
          continue;
        } else if ((first == 0x2A || first == 0x2B) &&
            j + 1 < len &&
            text.codeUnitAt(j + 1) == 0x20) {
          i = j + 2;
          atLineStart = false;
          continue;
        } else if (first == 0x23) {
          var h = j;
          while (h < len && h - j < 6 && text.codeUnitAt(h) == 0x23) {
            h++;
          }
          if (h < len && text.codeUnitAt(h) == 0x20) {
            i = h + 1;
            atLineStart = false;
            continue;
          }
        }
      }
      atLineStart = false;
    }

    if ((stripStructuredPrefixes || stripMarkdownTags) &&
        c == 0x21 &&
        i + 1 < len &&
        text.codeUnitAt(i + 1) == 0x5B) {
      final skipped = _matchAttachmentTokenEnd(text, i);
      if (skipped > i) {
        i = skipped;
        atLineStart = false;
        continue;
      }
    }

    if (stripMarkdownTags && c == 0x3C) {
      final skipped = _matchGfmHtmlTagEnd(text, i);
      if (skipped > i) {
        i = skipped;
        atLineStart = false;
        continue;
      }
    }

    atLineStart = false;
    if (c <= 0x20 || c == 0x00A0 || c == 0x3000) {
      i++;
      continue;
    }
    if (c >= 0xD800 && c <= 0xDBFF && i + 1 < len) {
      final next = text.codeUnitAt(i + 1);
      if (next >= 0xDC00 && next <= 0xDFFF) {
        count++;
        i += 2;
        continue;
      }
    }
    count++;
    i++;
  }
  return count;
}

int _matchAttachmentTokenEnd(String text, int start) {
  final closeBracket = text.indexOf('](attachment://', start + 2);
  if (closeBracket < 0) return start;
  final hashStart = closeBracket + 15;
  if (hashStart + 64 >= text.length) return start;
  if (text.codeUnitAt(hashStart + 64) != 0x29) return start;
  for (var k = 0; k < 64; k++) {
    final h = text.codeUnitAt(hashStart + k);
    final isHex =
        (h >= 0x30 && h <= 0x39) || (h >= 0x61 && h <= 0x66) || (h >= 0x41 && h <= 0x46);
    if (!isHex) return start;
  }
  return hashStart + 65;
}

int _matchGfmHtmlTagEnd(String text, int start) {
  final len = text.length;
  if (start + 2 >= len) return start;
  var p = start + 1;
  if (text.codeUnitAt(p) == 0x2F) p++;
  final nameStart = p;
  while (p < len) {
    final ch = text.codeUnitAt(p);
    final alnum = (ch >= 0x41 && ch <= 0x5A) ||
        (ch >= 0x61 && ch <= 0x7A) ||
        (ch >= 0x30 && ch <= 0x39);
    if (!alnum) break;
    p++;
  }
  final nameLen = p - nameStart;
  bool validTag = false;
  if (nameLen == 1) {
    final c0 = text.codeUnitAt(nameStart) | 0x20;
    validTag = c0 == 0x70;
  } else if (nameLen == 2) {
    final c0 = text.codeUnitAt(nameStart) | 0x20;
    final c1 = text.codeUnitAt(nameStart + 1);
    validTag = c0 == 0x68 && c1 >= 0x31 && c1 <= 0x36;
  } else if (nameLen == 3) {
    validTag = (text.codeUnitAt(nameStart) | 0x20) == 0x64 &&
        (text.codeUnitAt(nameStart + 1) | 0x20) == 0x69 &&
        (text.codeUnitAt(nameStart + 2) | 0x20) == 0x76;
  } else if (nameLen == 4) {
    validTag = (text.codeUnitAt(nameStart) | 0x20) == 0x6D &&
        (text.codeUnitAt(nameStart + 1) | 0x20) == 0x61 &&
        (text.codeUnitAt(nameStart + 2) | 0x20) == 0x72 &&
        (text.codeUnitAt(nameStart + 3) | 0x20) == 0x6B;
  } else if (nameLen == 7) {
    final sub = text.substring(nameStart, p).toLowerCase();
    validTag = sub == 'details' || sub == 'summary';
  }
  if (!validTag || p >= len) return start;
  final afterName = text.codeUnitAt(p);
  if (afterName == 0x3E) return p + 1;
  if (afterName != 0x20 && afterName != 0x09) return start;
  while (p < len) {
    final ch = text.codeUnitAt(p);
    if (ch == 0x3E) return p + 1;
    if (ch == 0x0A || ch == 0x3C) return start;
    p++;
  }
  return start;
}

class NoteEditorHandle {
  final ValueNotifier<NoteEditorBarState> barState = ValueNotifier(const NoteEditorBarState());

  _NoteEditorPageState? _editor;

  bool get canSwipeBack => _editor?._canSwipeBack ?? false;

  Future<bool> prepareClose() async => await _editor?._prepareClose() ?? true;
  Future<void> reloadIfSelected(String id) async {
    final editor = _editor;
    if (editor?._note?.id == id) await editor!._refreshCurrentNote();
  }

  void undo() => _editor?._undo();
  void redo() => _editor?._redo();
  void openAi() => _editor?._openAiAssistant();
  void pickImage() => _editor?._pickAndInsertImage();
  Future<void> doneEdit() async => _editor?._onDoneEdit();
  void startDeleteAnim() => _editor?._startDeletePaperAnim();
  Future<void> softDelete() async => _editor?._softDelete();
  Future<void> purge() async => _editor?._finishTrashAction(restore: false);
  Future<void> restore() async => _editor?._finishTrashAction(restore: true);
  void openShare() => _editor?._openShareStudio();
  void toggleFind() => _editor?._toggleFindBar();
  void toggleFocusMode() => _editor?._toggleFocusMode();
  void openToc() => _editor?._openTocSheet();
  void togglePreview() => _editor?._toggleMarkdownLivePreview();
  void openVoiceMemo() => _editor?._openVoiceMemoFlow();
  void applyFormatShortcut(String kind) => _editor?._applyShortcutFormat(kind);
  NoteDetailModel? get currentNote => _editor?._note;

  void dispose() {
    _editor = null;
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
    this.pageEntrance,
    this.imagePicker,
    this.embedded = false,
    this.externalTitleBar = false,
    this.isNewNote = false,
    this.handle,
    this.onRequestClose,
    this.initialSearchQuery,
    this.onPinStickyNote,
    this.onToggleSidebar,
    this.sidebarCollapsed = false,
  });

  final AppController controller;
  final String noteId;
  final ValueChanged<String> onOpenLinkedNote;
  final Future<NoteDetailModel?>? prefetchedNote;
  final Animation<double>? pageEntrance;
  final ImagePicker? imagePicker;
  final bool embedded;
  final bool externalTitleBar;
  final bool isNewNote;
  final NoteEditorHandle? handle;
  final VoidCallback? onRequestClose;
  final String? initialSearchQuery;
  final ValueChanged<NoteDetailModel>? onPinStickyNote;
  final VoidCallback? onToggleSidebar;
  final bool sidebarCollapsed;

  @override
  State<NoteEditorPage> createState() => _NoteEditorPageState();
}

class _NoteEditorPageState extends State<NoteEditorPage>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  RustCore get _core => widget.controller.core;
  final FocusNode _mdFocusNode = FocusNode();
  final ScrollController _editorScrollCtrl = ScrollController();
  final ChecklistEditorController _checklistCtrl = ChecklistEditorController();
  final OutlineEditorController _outlineCtrl = OutlineEditorController();
  final _imageSizes = <String, Size>{};
  bool _pickingImage = false;
  bool _importingPhotos = false;
  final GlobalKey _modeBtnKey = GlobalKey();
  final ValueNotifier<int> _wordCountNotifier = ValueNotifier(0);
  late final AnimationController _deleteAnimCtrl;
  String? _pendingDeleteId;

  NoteDetailModel? _note;
  SmartisanMarkdownController? _mdCtrl;
  final List<RichBlockNode> _blocks = [];
  int _nextBlockSeq = 1;
  String? _activeBlockId;
  bool _internalMutating = false;

  String? _draggingImageBlockId;
  final GlobalKey _blocksKey = GlobalKey();
  final GlobalKey _bodyKey = GlobalKey();
  EdgeDraggingAutoScroller? _imageAutoScroll;
  Offset? _imagePointer;
  Offset? _imagePreviewOffset;
  double? _imageDropY;
  int? _imageDropIndex;

  AiFeatureSpec? _aiFeature;
  String? _aiTopic;
  String? _aiToneLabel;
  String? _aiToneDesc;
  String _aiSelectedText = '';
  String Function(String)? _replaceAiSelection;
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
  NoteDraft? _draft;
  int _loadGeneration = 0;
  DateTime _lastUndoPushAt = DateTime.fromMillisecondsSinceEpoch(0);
  Future<bool>? _closing;

  bool _loading = true;
  bool _editing = false;
  bool _livePreview = false;
  bool _focusMode = false;
  bool _findOpen = false;
  final TextEditingController _findCtrl = TextEditingController();
  final TextEditingController _replaceCtrl = TextEditingController();
  List<int> _findMatches = const [];
  int _activeFindIndex = 0;
  String? _slashQuery;
  String? _wikiQuery;
  List<NoteSummaryModel> _backlinks = const [];
  NoteSummaryModel? _conflictPartner;
  bool _ocrBusy = false;
  Timer? _countDebounce;

  void _editMarkdown(int offset) {
    if (!_canEditBody || _formatMode != EditorFormatMode.markdown) return;
    final ctrl = _mdCtrl!;
    setState(() => _editing = true);
    ctrl.selection = TextSelection.collapsed(offset: offset.clamp(0, ctrl.text.length));
    _syncHandleBarState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _editing && _mdCtrl == ctrl && _formatMode == EditorFormatMode.markdown) {
        _mdFocusNode.requestFocus();
      }
    });
  }

  bool _hasTextFocus = false;
  bool _keyboardDismissed = false;
  bool _keyboardVisible = false;
  bool _unlockedForSession = false;
  Timer? _saveDebounce;

  bool _barHeading = false;
  bool _barCenter = false;
  bool _barBullet = false;
  bool _barBold = false;
  bool _barQuote = false;
  bool _barTodo = false;

  double get _ruledLineHeight => editorLineHeight(widget.controller.fontScale);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _deleteAnimCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 660));
    _formatMode = widget.controller.defaultFormatMode;
    _mdFocusNode.addListener(_onMdFocusChanged);
    widget.handle?._editor = this;
    widget.controller.syncingNotifier.addListener(_onSyncChanged);
    _loadNote(initial: true);
  }

  @override
  void didChangeMetrics() {
    // Scaffold consumes the keyboard inset before it reaches its body.
    // Follow the real keyboard edges without rebuilding the note per frame.
    final visible = View.of(context).viewInsets.bottom > 0;
    if (_keyboardVisible == visible) return;
    _keyboardVisible = visible;
    final dismissed = _hasTextFocus && !visible;
    if (dismissed != _keyboardDismissed) setState(() => _keyboardDismissed = dismissed);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(_flushSave());
    }
  }

  @override
  void didUpdateWidget(covariant NoteEditorPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.syncingNotifier.removeListener(_onSyncChanged);
      widget.controller.syncingNotifier.addListener(_onSyncChanged);
    }
    if (oldWidget.handle != widget.handle) {
      if (oldWidget.handle?._editor == this) oldWidget.handle?._editor = null;
      widget.handle?._editor = this;
      _syncHandleBarState();
    }
    if (oldWidget.noteId != widget.noteId) {
      unawaited(_flushSave());
      _closing = null;
      _livePreview = false;
      _findOpen = false;
      _findMatches = const [];
      _activeFindIndex = 0;
      _slashQuery = null;
      _wikiQuery = null;
      _clearInlineAi();
      _loadNote(initial: true);
    }
  }

  Future<void> _softDelete() async {
    final note = _note;
    if (note == null || note.id != _pendingDeleteId || note.deletedAt != null) return;
    _pendingDeleteId = null;
    if (!await _flushSave() || !mounted) {
      if (mounted) _deleteAnimCtrl.reverse();
      return;
    }
    try {
      await widget.controller.softDeleteNote(note.id);
      if (mounted && _note?.id == note.id) _closeSelf();
    } catch (_) {
      if (!mounted || _note?.id != note.id) return;
      _deleteAnimCtrl.reverse();
      showSmartisanToast(context, '未能移到回收站，请重试');
    }
  }

  Future<void> _finishTrashAction({required bool restore}) async {
    final note = _note;
    if (note == null || note.deletedAt == null) return;
    if (!restore) {
      final confirmed = await showSmartisanDialog(
        context: context,
        isDark: _resolvePalette(context).isDark,
        title: '永久删除这篇便签？',
        message: context.tr('删除后无法恢复。'),
        confirmText: '永久删除',
        destructive: true,
      );
      if (confirmed != true || !mounted) return;
    }
    final controller = widget.controller;
    if (restore) {
      await controller.restoreNote(note.id);
    } else {
      await controller.purgeNote(note.id);
    }
    if (mounted) _closeSelf();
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
        if (mounted && h._editor == this) h.barState.value = next;
      });
    } else {
      h.barState.value = next;
    }
  }

  void _unfocusAll({bool finishEditing = true}) {
    _documentSelection = null;
    _mdFocusNode.unfocus();
    _checklistCtrl.unfocus();
    _outlineCtrl.unfocus();
    for (final b in _blocks) {
      b.focusNode?.unfocus();
      b.captionFocusNode?.unfocus();
    }
    FocusManager.instance.primaryFocus?.unfocus();
    _hasTextFocus = false;
    _keyboardDismissed = false;
    if (mounted && (_editing || (finishEditing && _livePreview))) {
      setState(() {
        if (finishEditing) {
          _editing = false;
          _livePreview = false;
        }
      });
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

  String _currentMarkdown() => _draft?.content ?? _note?.content ?? '';

  String _serializeMarkdown() {
    if (_formatMode == EditorFormatMode.richText) {
      return serializeBlocksToMarkdown(_blocks);
    }
    return _mdCtrl?.text ?? '';
  }

  void _queueWordCount(String content) {
    if (content.length < 2000) {
      _updateWordCount();
      return;
    }
    _countDebounce ??= Timer(const Duration(milliseconds: 180), _updateWordCount);
  }

  void _updateWordCount() {
    _countDebounce?.cancel();
    _countDebounce = null;
    final count = _computeWordCount();
    if (_wordCountNotifier.value != count) {
      _wordCountNotifier.value = count;
    }
  }

  Future<void> _onDoneEdit() async {
    _unfocusAll();
    await _flushSave();
  }

  bool get _canSwipeBack {
    if (_loading ||
        _closing != null ||
        _pickingImage ||
        _importingPhotos ||
        _draggingImageBlockId != null ||
        _documentSelection != null ||
        _aiPanelActive ||
        _aiTopicInputOpen) {
      return false;
    }
    if (!_hasTextFocus) return true;
    if (_mdFocusNode.hasFocus) return _mdCtrl?.selection.isCollapsed ?? true;
    for (final block in _blocks) {
      if (block.captionFocusNode?.hasFocus ?? false) return false;
      if (block.focusNode?.hasFocus ?? false) return block.textCtrl?.selection.isCollapsed ?? true;
    }
    return true;
  }

  Future<bool> _prepareClose() => _closing ??= _finishEditing().whenComplete(() {
    _closing = null;
  });

  Future<bool> _finishEditing() async {
    // A failed save must leave the same editing surface and selection in place.
    if (_draft?.hasUnsavedChanges == true && !await _flushSave()) return false;
    if (!mounted) return false;
    _unfocusAll();
    final note = _note;
    final draft = _draft;
    if (widget.isNewNote &&
        note != null &&
        draft != null &&
        note.attachmentHashes.isEmpty &&
        draft.pristineEmpty) {
      _saveDebounce?.cancel();
      try {
        await widget.controller.purgeNote(note.id);
        if (mounted && _draft == draft) _draft = null;
        return true;
      } catch (_) {
        if (mounted) showSmartisanToast(context, '未能移除空白便签，请重试');
        return false;
      }
    }
    return _flushSave();
  }

  void _disposeBlocks() {
    _documentSelection = null;
    for (final b in _blocks) {
      b.dispose();
    }
    _blocks.clear();
  }

  void _startDeletePaperAnim() {
    _pendingDeleteId = _note?.id;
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
      _replaceAiSelection = null;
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
    widget.controller.syncingNotifier.removeListener(_onSyncChanged);
    _cancelAiStream();
    if (widget.handle?._editor == this) widget.handle?._editor = null;
    unawaited(_flushSave());
    _deleteAnimCtrl.dispose();
    _imageAutoScroll?.stopAutoScroll();
    _editorScrollCtrl.dispose();
    _countDebounce?.cancel();
    _wordCountNotifier.dispose();
    _mdFocusNode.removeListener(_onMdFocusChanged);
    _checklistCtrl.dispose();
    _outlineCtrl.dispose();
    _mdCtrl?.removeListener(_syncMdBarState);
    _mdCtrl?.dispose();
    _mdFocusNode.dispose();
    _findCtrl.dispose();
    _replaceCtrl.dispose();
    _disposeBlocks();
    super.dispose();
  }

  void _onStructuredFocusChanged(bool hasFocus) {
    if ((_formatMode != EditorFormatMode.checklist && _formatMode != EditorFormatMode.outline) ||
        !mounted ||
        !_canEditBody) {
      return;
    }
    final lostFocus = _hasTextFocus && !hasFocus;
    if (_hasTextFocus != hasFocus || (hasFocus && !_editing)) {
      setState(() {
        _hasTextFocus = hasFocus;
        if (hasFocus) _editing = true;
      });
      _syncHandleBarState();
    }
    if (lostFocus) {
      unawaited(_flushSave());
    }
  }

  void _onMdFocusChanged() {
    if (_formatMode == EditorFormatMode.richText ||
        _formatMode == EditorFormatMode.checklist ||
        _formatMode == EditorFormatMode.outline ||
        !mounted ||
        !_canEditBody) {
      return;
    }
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
      unawaited(_flushSave());
    }
  }

  void _recomputeRichEditingState() {
    if (_formatMode != EditorFormatMode.richText || !mounted || !_canEditBody) return;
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
      unawaited(_flushSave());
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
        if (mounted) setState(() {});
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
        if (!_canEditBody) return KeyEventResult.ignored;
        if (_documentSelection case final anchor?) {
          if (event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.delete ||
                  event.logicalKey == LogicalKeyboardKey.backspace)) {
            _replaceDocumentSelection(anchor, '');
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        }
        if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.tab) {
          final target = _blocks.where((b) => b.id == id).firstOrNull;
          if (target != null &&
              (target.kind == RichBlockKind.bullet ||
                  target.kind == RichBlockKind.ordered ||
                  target.kind == RichBlockKind.todo)) {
            final delta = HardwareKeyboard.instance.isShiftPressed ? -1 : 1;
            final next = (target.indent + delta).clamp(0, 3);
            if (next != target.indent) {
              setState(() => target.indent = next);
              _markDirtyAndSnapshot(forceSnapshot: true);
            }
            return KeyEventResult.handled;
          }
        }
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

    final toggleBodyCtrl = parsed.kind == RichBlockKind.toggle
        ? TextEditingController(text: parsed.toggleBody)
        : null;
    final toggleBodyFocus = parsed.kind == RichBlockKind.toggle ? FocusNode() : null;

    final node = RichBlockNode(
      id: id,
      kind: parsed.kind,
      centered: parsed.centered,
      checked: parsed.checked,
      headingLevel: parsed.headingLevel,
      indent: parsed.indent,
      orderedIndex: parsed.orderedIndex,
      codeLanguage: parsed.codeLanguage,
      toggleBody: parsed.toggleBody,
      toggleExpanded: parsed.kind == RichBlockKind.toggle && parsed.toggleBody.isNotEmpty,
      textCtrl: ctrl,
      toggleBodyCtrl: toggleBodyCtrl,
      focusNode: focus,
      toggleBodyFocusNode: toggleBodyFocus,
      lastCleanText: parsed.text,
    );

    focus.addListener(() {
      if (!focus.hasFocus && _documentSelection == node && mounted) {
        setState(() => _documentSelection = null);
      }
      if (focus.hasFocus) {
        _activeBlockId = node.id;
        _syncRichBarState();
      }
      _recomputeRichEditingState();
    });

    var previousValue = ctrl.value;
    ctrl.addListener(() {
      final previous = previousValue;
      previousValue = ctrl.value;
      if (_internalMutating) return;
      if (previous.text == ctrl.text && previous.selection != ctrl.selection) {
        if (_documentSelection == node && mounted) setState(() => _documentSelection = null);
        node.pendingBold = null;
      }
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
        : (b.pendingBold ?? isRangeBold(ctrl.boldSpans, start, start));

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

  static final _mdHeading = RegExp(r'^ {0,3}(#{1,6})[ \t]+');
  static final _mdCenteredHeading = RegExp(
    r'''^\s*<h([1-6])\s+align\s*=\s*["']center["']\s*>(.*)</h\1>\s*$''',
    caseSensitive: false,
  );
  static final _mdCenteredBlock = RegExp(
    r'''^\s*<(p|div)\s+align\s*=\s*["']center["']\s*>(.*)</\1>\s*$''',
    caseSensitive: false,
  );
  static final _mdBlockPrefixRe = RegExp(r'^\s*(?:[-*+]\s+|>\s+|\d+\.\s+)');

  void _syncMdBarState() {
    final ctrl = _mdCtrl;
    if (ctrl == null ||
        !mounted ||
        (_formatMode != EditorFormatMode.markdown && _formatMode != EditorFormatMode.plain)) {
      return;
    }
    final text = ctrl.text;
    final pos = ctrl.selection.isValid ? ctrl.selection.start.clamp(0, text.length) : text.length;
    final lineStart = pos == 0 ? 0 : (text.lastIndexOf('\n', pos - 1) + 1);
    final endIdx = text.indexOf('\n', lineStart);
    final line = text.substring(lineStart, endIdx == -1 ? text.length : endIdx);

    final centeredH = _mdCenteredHeading.hasMatch(line);
    final h = _mdHeading.hasMatch(line) || centeredH;
    final c = centeredH || _mdCenteredBlock.hasMatch(line);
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

  RichBlockNode? _documentSelection;
  bool get _canEditBody => _draft != null && !_aiPanelActive;

  void _selectDocument(RichBlockNode anchor) {
    if (!mounted || !_blocks.contains(anchor)) return;
    final ctrl = anchor.textCtrl!;
    ctrl.selection = TextSelection(baseOffset: 0, extentOffset: ctrl.text.length);
    setState(() => _documentSelection = anchor);
  }

  String get _visibleDocument => [
    for (final b in _blocks) b.textCtrl?.text ?? serializeBlocksToMarkdown([b]),
  ].join('\n');

  Future<void> _copyDocument({required bool cut}) async {
    final anchor = _documentSelection;
    if (anchor == null || (cut && !_canEditBody)) return;
    final text = _visibleDocument;
    try {
      await Clipboard.setData(ClipboardData(text: text));
    } on PlatformException {
      if (mounted) showSmartisanToast(context, '无法访问剪贴板，请检查系统权限');
      return;
    }
    if (!mounted ||
        !cut ||
        !_canEditBody ||
        _documentSelection != anchor ||
        _visibleDocument != text) {
      return;
    }
    _replaceDocumentSelection(anchor, '');
  }

  Future<void> _pasteDocument() async {
    final anchor = _documentSelection;
    if (anchor == null || !_canEditBody) return;
    final String? text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } on PlatformException {
      if (mounted) showSmartisanToast(context, '无法访问剪贴板，请检查系统权限');
      return;
    }
    if (!mounted || text == null || text.isEmpty || !_canEditBody || _documentSelection != anchor) {
      return;
    }
    _replaceDocumentSelection(anchor, text.replaceAll('\r\n', '\n').replaceAll('\r', '\n'));
  }

  // Keep the focused EditableText mounted so replacing the document does not
  // interrupt an active input connection or the first composing syllable.
  void _replaceDocumentSelection(RichBlockNode anchor, String text, {bool fromKeyboard = false}) {
    final ctrl = anchor.textCtrl!;
    _documentSelection = null;
    final removed = _blocks.where((b) => b != anchor).toList();
    setState(() {
      _blocks.removeWhere((b) => b != anchor);
      anchor.kind = ctrl.kind = RichBlockKind.paragraph;
      anchor.checked = ctrl.checked = false;
      anchor.centered = false;
      anchor.pendingBold = null;
      anchor.lastCleanText = '';
      ctrl.boldSpans = [];
      if (!fromKeyboard) {
        ctrl.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final b in removed) {
        b.dispose();
      }
    });
    if (text.contains('\n')) {
      _splitBlockLines(anchor, text.split('\n'));
    } else {
      anchor.lastCleanText = text;
      _markDirtyAndSnapshot(forceSnapshot: true);
      _syncRichBarState();
    }
  }

  Widget _selectionToolbar(EditableTextState state, [RichBlockNode? block]) {
    final items = state.contextMenuButtonItems;
    final multi = block != null && _blocks.length > 1;
    final selection = state.textEditingValue.selection;
    final text = state.textEditingValue.text;
    if (multi && _documentSelection == block) {
      items.clear();
      void add(ContextMenuButtonType type, VoidCallback action) {
        items.add(
          ContextMenuButtonItem(
            type: type,
            onPressed: () {
              state.hideToolbar();
              action();
            },
          ),
        );
      }

      if (_canEditBody) add(ContextMenuButtonType.cut, () => _copyDocument(cut: true));
      add(ContextMenuButtonType.copy, () => _copyDocument(cut: false));
      if (_canEditBody && state.pasteEnabled) add(ContextMenuButtonType.paste, _pasteDocument);
    } else if (multi || (text.isNotEmpty && selection.end - selection.start < text.length)) {
      items.removeWhere((item) => item.type == ContextMenuButtonType.selectAll);
      items.insert(
        items.length.clamp(0, 3),
        ContextMenuButtonItem(
          type: ContextMenuButtonType.selectAll,
          onPressed: () {
            if (!multi) {
              state.selectAll(SelectionChangedCause.toolbar);
              return;
            }
            state.hideToolbar(false);
            _selectDocument(block);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (state.mounted && _documentSelection == block) state.showToolbar();
            });
          },
        ),
      );
    }
    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: state.contextMenuAnchors,
      buttonItems: items,
    );
  }

  void _onBlockTextChanged(RichBlockNode node, String value) {
    if (_internalMutating || !_canEditBody) return;
    if (_documentSelection == node) {
      _replaceDocumentSelection(node, value, fromKeyboard: true);
      return;
    }
    final ctrl = node.textCtrl;
    if (ctrl == null) return;

    final composing = ctrl.value.composing;
    if (composing.isValid && !composing.isCollapsed) {
      _updateWordCount();
      _scheduleSave();
      return;
    }

    if (value.contains('\n') && node.kind != RichBlockKind.code) {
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
    _detectInlineTriggers(value, ctrl.selection.baseOffset);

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
      ctrl.value = const TextEditingValue(text: '', selection: TextSelection.collapsed(offset: 0));
      _internalMutating = false;
      _markDirtyAndSnapshot(forceSnapshot: true);
      setState(() {});
      _syncRichBarState();
      return;
    }

    final text = ctrl.text;
    final targetCursor = ctrl.selection.isValid
        ? ctrl.selection.extentOffset - text.lastIndexOf('\n') - 1
        : rest.last.length;
    final spans = adjustBoldSpansForEdit(
      existing: ctrl.boldSpans,
      oldText: node.lastCleanText,
      newText: text,
      pendingBold: node.pendingBold,
    );
    List<BoldSpanRange> lineSpans(int start, int length) => normalizeBoldSpans([
      for (final span in spans)
        if (span.start < start + length && span.end > start)
          BoldSpanRange(span.start - start, span.end - start),
    ], length);

    _internalMutating = true;
    ctrl.boldSpans = lineSpans(0, before.length);
    node.lastCleanText = before;
    ctrl.value = TextEditingValue(
      text: before,
      selection: TextSelection.collapsed(offset: before.length),
    );
    _internalMutating = false;

    final singleEnter = rest.length == 1;
    final carryKind =
        singleEnter && (node.kind == RichBlockKind.todo || node.kind == RichBlockKind.bullet)
        ? node.kind
        : RichBlockKind.paragraph;

    final inserted = <RichBlockNode>[];
    var offset = before.length + 1;
    for (var i = 0; i < rest.length; i++) {
      final lineText = rest[i];
      final bold = lineSpans(offset, lineText.length);
      offset += lineText.length + 1;
      inserted.add(
        _createBlockNode(
          ParsedRichBlock(
            kind: i == 0 ? carryKind : RichBlockKind.paragraph,
            text: lineText,
            boldSpans: bold,
            checked: false,
          ),
          palette,
        ),
      );
    }

    final focusTarget = inserted.last;

    setState(() {
      _blocks.insertAll(idx + 1, inserted);
      _activeBlockId = focusTarget.id;
    });
    _markDirtyAndSnapshot(forceSnapshot: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_blocks.contains(focusTarget)) return;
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
    final mergedSpans = normalizeBoldSpans([
      ...prevCtrl.boldSpans,
      ...ctrl.boldSpans.map((s) => BoldSpanRange(s.start + joinOffset, s.end + joinOffset)),
    ], mergedText.length);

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
    _markDirtyAndSnapshot(forceSnapshot: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      prev.focusNode?.requestFocus();
      prevCtrl.selection = TextSelection.collapsed(
        offset: joinOffset.clamp(0, prevCtrl.text.length),
      );
      _syncRichBarState();
    });
  }

  void _applyBlockFormat(void Function(List<RichBlockNode> targets) apply) {
    final node = _findActiveTextBlock();
    if (node == null || !_canEditBody) return;
    final targets = _documentSelection == null
        ? [node]
        : _blocks.where((block) => block.isTextBlock).toList();
    HapticFeedback.selectionClick();
    setState(() => apply(targets));
    _markDirtyAndSnapshot(forceSnapshot: true);
    _syncRichBarState();
    node.focusNode?.requestFocus();
  }

  void _toggleRichBlockKind(RichBlockKind target) {
    _applyBlockFormat((targets) {
      final next = targets.every((b) => b.kind == target) ? RichBlockKind.paragraph : target;
      for (final b in targets) {
        b.kind = b.textCtrl!.kind = next;
        if (next != RichBlockKind.todo) b.checked = b.textCtrl!.checked = false;
      }
    });
  }

  void _toggleRichCenter() {
    _applyBlockFormat((targets) {
      final center = !targets.every((b) => b.centered);
      for (final b in targets) {
        b.centered = center;
      }
    });
  }

  void _toggleRichBold() {
    if (_documentSelection != null) {
      _applyBlockFormat((targets) {
        final fields = targets.map((b) => b.textCtrl!).where((c) => c.text.isNotEmpty);
        final bold = !fields.every((c) => isRangeBold(c.boldSpans, 0, c.text.length));
        for (final field in fields) {
          field.boldSpans = bold ? [BoldSpanRange(0, field.text.length)] : [];
        }
      });
      return;
    }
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
    unawaited(_flushSave());
  }

  Future<void> _readImageSize(String path) async {
    if (_imageSizes.containsKey(path)) return;
    final buffer = await ui.ImmutableBuffer.fromFilePath(path);
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      _imageSizes[path] = Size(descriptor.width.toDouble(), descriptor.height.toDouble());
      descriptor.dispose();
    } finally {
      buffer.dispose();
    }
  }

  static final RegExp _kAttachmentHashRe = RegExp(r'attachment://([a-fA-F0-9]{64})');
  static final RegExp _kHashTagStripRe = RegExp(r'(?:^|\s)#[\u4e00-\u9fffA-Za-z0-9_/\-]+');
  static final RegExp _kSlashTriggerRe = RegExp(r'(?:^|\s)/([^\s/]{0,20})$');

  List<String> _liveAttachmentHashes(NoteDetailModel note) {
    final text = _mdCtrl?.text ?? note.content;
    final seen = <String>{};
    final out = <String>[];
    for (final m in _kAttachmentHashRe.allMatches(text)) {
      final hash = m.group(1)!;
      if (seen.add(hash)) out.add(hash);
    }
    return out;
  }

  Future<void> _loadAttachments(NoteDetailModel note, String content) async {
    final hashes = note.isLocked
        ? _kAttachmentHashRe.allMatches(content).map((m) => m[1]!).toSet()
        : note.attachmentHashes;
    final paths = await Future.wait(hashes.map(_core.getAttachmentPath));
    for (final path in paths.nonNulls) {
      if (!mounted) break;
      try {
        await _readImageSize(path);
      } catch (_) {
        // Keep the document readable even when one attachment is damaged.
      }
    }
  }

  void _onSyncChanged() {
    if (!widget.controller.syncingNotifier.value) unawaited(_refreshCurrentNote());
  }

  Future<void> _refreshCurrentNote() async {
    final current = _note;
    if (current == null) return;
    bool canRefresh() =>
        identical(_note, current) &&
        _closing == null &&
        _aiFeature == null &&
        !(_draft?.hasUnsavedChanges ?? false);
    if (!canRefresh()) return;
    NoteDetailModel? latest;
    try {
      latest = await _core.getNote(current.id);
    } catch (_) {
      if (mounted && canRefresh()) showSmartisanToast(context, '无法重新读取便签，请稍后重试');
      return;
    }
    if (!mounted || !canRefresh()) return;
    if (latest != null &&
        latest.rev == current.rev &&
        latest.content == current.content &&
        latest.updatedAt == current.updatedAt &&
        latest.deletedAt == current.deletedAt &&
        latest.isLocked == current.isLocked) {
      return;
    }
    await _loadNote(refreshed: Future.value(latest));
  }

  Future<EditorFormatMode> _loadFormatMode(String id) async {
    final controller = widget.controller;
    try {
      final stored = await controller.core.getSetting('editor.format.$id');
      if (stored != null) return EditorFormatMode.fromApi(stored);
    } catch (_) {
      // A missing preference must not prevent reading the note.
    }
    return controller.defaultFormatMode;
  }

  Future<void> _loadNote({bool initial = false, Future<NoteDetailModel?>? refreshed}) async {
    final generation = ++_loadGeneration;
    final core = _core;
    final id = widget.noteId;
    final controller = widget.controller;
    final prefetched = initial ? widget.prefetchedNote : refreshed;
    final format = initial && widget.isNewNote && prefetched != null
        ? Future.value(controller.defaultFormatMode)
        : _loadFormatMode(id);
    bool current() => mounted && generation == _loadGeneration;
    _endImageDrag();
    _pendingDeleteId = null;
    _deleteAnimCtrl.reset();
    _keyboardDismissed = false;
    _draft = null;
    _note = null;
    _loading = true;
    _editing = false;
    _livePreview = false;
    _hasTextFocus = false;
    _unlockedForSession = false;
    _undoStack.clear();
    _redoStack.clear();
    _findOpen = false;
    _findMatches = const [];
    _activeFindIndex = 0;
    _syncHandleBarState();
    if (!initial) setState(() {});

    final note = await (prefetched ?? core.getNote(id));
    if (!current()) return;
    if (note == null || note.id != id) {
      setState(() => _loading = false);
      _syncHandleBarState();
      return;
    }

    var content = note.content;
    String? passphrase;
    if (note.isLocked) {
      final cachedPass = controller.sessionVaultPassphrase;
      if (cachedPass != null) {
        try {
          content = await core.decryptLockedNote(note.id, cachedPass);
          passphrase = cachedPass;
        } catch (_) {
          // Leave the note locked and allow a manual unlock.
        }
      }
    }

    if (!current()) return;
    final mode = await format;
    if (!current()) return;
    _formatMode = mode;
    await _loadAttachments(note, content);
    if (!mounted || generation != _loadGeneration) return;
    _unlockedForSession = passphrase != null;
    _beginDraft(note, content, passphrase: passphrase);
    final palette = _resolvePalette(context);
    _mdCtrl?.removeListener(_syncMdBarState);
    _mdCtrl?.dispose();
    _mdCtrl = SmartisanMarkdownController(
      text: content,
      palette: palette,
      fontScale: widget.controller.fontScale,
    )..addListener(_syncMdBarState);
    if (_formatMode == EditorFormatMode.richText) {
      _rebuildBlocksFromMarkdown(content, palette);
    } else {
      _disposeBlocks();
    }
    _lastSnapshot = content;
    _prevMdText = content;
    _updateWordCount();

    final startEditing = widget.isNewNote && content.isEmpty && !note.isLocked;
    _conflictPartner = note.isLocked || note.deletedAt != null
        ? null
        : findConflictSibling(note, widget.controller.notes);
    _backlinks = const [];
    _slashQuery = null;
    _wikiQuery = null;
    setState(() {
      _note = note;
      _loading = false;
      if (startEditing) {
        _editing = true;
        _hasTextFocus = true;
      }
    });
    _syncHandleBarState();
    if (!note.isLocked && note.deletedAt == null) {
      unawaited(_loadBacklinks(note.title, generation));
    }
    final q = widget.initialSearchQuery?.trim();
    if (q != null && q.isNotEmpty && !note.isLocked) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || generation != _loadGeneration) return;
        _openFindWithQuery(q);
      });
    }

    if (startEditing) {
      void focus() {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (current() && _editing && _closing == null) _focusEndOfDocument();
        });
      }

      final page = widget.pageEntrance;
      if (page == null || page.isCompleted) {
        focus();
      } else {
        void finished(AnimationStatus status) {
          if (status != AnimationStatus.completed && status != AnimationStatus.dismissed) return;
          page.removeStatusListener(finished);
          if (status == AnimationStatus.completed && current()) focus();
        }

        page.addStatusListener(finished);
      }
    }
  }

  void _onPaperTap(TapUpDetails tap) {
    final body = _bodyKey.currentContext?.findRenderObject() as RenderBox?;
    if (_draft == null || body == null || !body.hasSize) return;
    final local = body.globalToLocal(tap.globalPosition);
    if (local.dy < body.size.height) return;
    if (_formatMode == EditorFormatMode.checklist) {
      _checklistCtrl.focusOrAddAtEnd();
      return;
    }
    if (_formatMode == EditorFormatMode.outline) {
      _outlineCtrl.focusOrAddAtEnd();
      return;
    }
    if (_formatMode == EditorFormatMode.markdown && _livePreview && _isCompactPreviewWidth) {
      setState(() => _livePreview = false);
      _focusEndOfDocument();
      return;
    }
    final current = _currentMarkdown();
    if (current.isNotEmpty && !current.endsWith('\n')) {
      if (_formatMode == EditorFormatMode.richText) {
        final next = _createBlockNode(
          const ParsedRichBlock(kind: RichBlockKind.paragraph),
          _resolvePalette(context),
        );
        setState(() => _blocks.add(next));
        _markDirtyAndSnapshot(forceSnapshot: true);
      } else {
        final next = '$current\n';
        _mdCtrl!.value = TextEditingValue(
          text: next,
          selection: TextSelection.collapsed(offset: next.length),
        );
        _onMdContentChanged(next);
      }
    }
    _focusEndOfDocument();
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
    if (_formatMode == EditorFormatMode.checklist) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _editing && _formatMode == EditorFormatMode.checklist) {
          _checklistCtrl.focusOrAddAtEnd();
        }
      });
      return;
    }
    if (_formatMode == EditorFormatMode.outline) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _editing && _formatMode == EditorFormatMode.outline) {
          _outlineCtrl.focusOrAddAtEnd();
        }
      });
      return;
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
        if (!mounted || !_editing || !_blocks.contains(target)) return;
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

  void _scheduleSave([String? content]) {
    _draft?.content = content ?? _serializeMarkdown();
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 350), () => unawaited(_flushSave()));
  }

  void _markDirtyAndSnapshot({required bool forceSnapshot}) {
    final current = _serializeMarkdown();
    final now = DateTime.now();
    final couldUndo = _undoStack.isNotEmpty;
    final couldRedo = _redoStack.isNotEmpty;
    final shouldBreak =
        !couldUndo ||
        forceSnapshot ||
        (current.length - _lastSnapshot.length).abs() >= 6 ||
        now.difference(_lastUndoPushAt).inMilliseconds >= 450;
    if (current != _lastSnapshot && shouldBreak) {
      _undoStack.add(_lastSnapshot);
      if (_undoStack.length > 60) _undoStack.removeAt(0);
      _lastUndoPushAt = forceSnapshot ? DateTime.fromMillisecondsSinceEpoch(0) : now;
    }
    if (current != _lastSnapshot) _redoStack.clear();
    _lastSnapshot = current;
    _queueWordCount(current);
    _scheduleSave(current);
    if (couldUndo != _undoStack.isNotEmpty || couldRedo != _redoStack.isNotEmpty) {
      if (!widget.externalTitleBar) setState(() {});
      _syncHandleBarState();
    }
  }

  void _onMdContentChanged(String value) {
    final ctrl = _mdCtrl;
    if (ctrl != null && _formatMode == EditorFormatMode.markdown) {
      final composing = ctrl.value.composing;
      if (composing.isValid && !composing.isCollapsed) {
        _queueWordCount(value);
        _scheduleSave(value);
        return;
      }
      if (value.length == _prevMdText.length + 1) {
        final pos = ctrl.selection.baseOffset;
        if (pos > 0 && pos <= value.length && value[pos - 1] == '\n') {
          final prevLineEnd = pos - 1;
          final prevLineStart = prevLineEnd == 0
              ? 0
              : (value.lastIndexOf('\n', prevLineEnd - 1) + 1);
          final prefix = SmartisanMarkdownController.continuedList(
            value,
            prevLineStart,
            prevLineEnd,
          );
          if (prefix != null) {
            final at = prefix.isEmpty ? prevLineStart : pos;
            final next = value.replaceRange(at, pos, prefix);
            ctrl.value = TextEditingValue(
              text: next,
              selection: TextSelection.collapsed(offset: at + prefix.length),
            );
            value = next;
          }
        }
      }
    }
    _prevMdText = value;
    _detectInlineTriggers(value, ctrl?.selection.baseOffset ?? value.length);
    _markDirtyAndSnapshot(forceSnapshot: value.endsWith('\n'));
  }

  void _onStructuredModeChanged(String value, {bool forceSnapshot = false}) {
    if (_mdCtrl != null && _mdCtrl!.text != value) {
      _mdCtrl!.text = value;
    }
    _prevMdText = value;
    _markDirtyAndSnapshot(forceSnapshot: forceSnapshot);
  }

  Future<void> _loadBacklinks(String title, int generation) async {
    final cleaned = title.replaceAll(_kHashTagStripRe, '').trim();
    final query = cleaned.isNotEmpty ? cleaned : title.trim();
    if (query.isEmpty) return;
    try {
      final rows = await _core.getBacklinks(query);
      if (!mounted || generation != _loadGeneration) return;
      final filtered = rows.where((n) => n.id != _note?.id).toList();
      if (filtered.length != _backlinks.length ||
          filtered.any((n) => !_backlinks.any((b) => b.id == n.id))) {
        setState(() => _backlinks = filtered);
      }
    } catch (_) {}
  }

  void _detectInlineTriggers(String text, int cursor) {
    if (!_canEditBody || _formatMode == EditorFormatMode.plain) return;
    if (cursor < 0 || cursor > text.length) {
      if (_slashQuery != null || _wikiQuery != null) {
        setState(() {
          _slashQuery = null;
          _wikiQuery = null;
        });
      }
      return;
    }
    final before = text.substring(0, cursor);
    final lineStart = before.lastIndexOf('\n') + 1;
    final linePrefix = before.substring(lineStart);
    String? nextWiki;
    final wikiStart = linePrefix.lastIndexOf('[[');
    if (wikiStart >= 0 && !linePrefix.substring(wikiStart).contains(']]')) {
      nextWiki = linePrefix.substring(wikiStart + 2);
    }
    String? nextSlash;
    if (nextWiki == null) {
      final slashMatch = _kSlashTriggerRe.firstMatch(linePrefix);
      if (slashMatch != null) {
        nextSlash = slashMatch.group(1) ?? '';
      }
    }
    if (nextSlash != _slashQuery || nextWiki != _wikiQuery) {
      setState(() {
        _slashQuery = nextSlash;
        _wikiQuery = nextWiki;
      });
    }
  }

  void _clearActiveSlashOrWikiToken({required String tokenPrefix}) {
    if (_formatMode == EditorFormatMode.richText) {
      final node = _findActiveTextBlock();
      final ctrl = node?.textCtrl;
      if (node == null || ctrl == null) return;
      final pos = ctrl.selection.baseOffset.clamp(0, ctrl.text.length);
      final idx = ctrl.text.substring(0, pos).lastIndexOf(tokenPrefix);
      if (idx < 0) return;
      final next = ctrl.text.replaceRange(idx, pos, '');
      _internalMutating = true;
      node.lastCleanText = next;
      ctrl.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: idx),
      );
      _internalMutating = false;
      _markDirtyAndSnapshot(forceSnapshot: false);
    } else if (_mdCtrl != null) {
      final ctrl = _mdCtrl!;
      final pos = ctrl.selection.baseOffset.clamp(0, ctrl.text.length);
      final idx = ctrl.text.substring(0, pos).lastIndexOf(tokenPrefix);
      if (idx < 0) return;
      final next = ctrl.text.replaceRange(idx, pos, '');
      ctrl.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: idx),
      );
      _prevMdText = next;
      _markDirtyAndSnapshot(forceSnapshot: false);
    }
  }

  void _insertTextAtCursor(String snippet) {
    if (_formatMode == EditorFormatMode.richText) {
      final node = _findActiveTextBlock();
      final ctrl = node?.textCtrl;
      if (node == null || ctrl == null) return;
      final sel = ctrl.selection;
      final start = sel.isValid ? sel.start.clamp(0, ctrl.text.length) : ctrl.text.length;
      final end = sel.isValid ? sel.end.clamp(0, ctrl.text.length) : ctrl.text.length;
      final next = ctrl.text.replaceRange(start, end, snippet);
      _onBlockTextChanged(node, next);
      if (!next.contains('\n')) {
        _internalMutating = true;
        ctrl.value = TextEditingValue(
          text: next,
          selection: TextSelection.collapsed(offset: start + snippet.length),
        );
        _internalMutating = false;
      }
      _markDirtyAndSnapshot(forceSnapshot: true);
      setState(() {});
    } else if (_formatMode == EditorFormatMode.checklist ||
        _formatMode == EditorFormatMode.outline) {
      final current = _currentMarkdown();
      final prefix = _formatMode == EditorFormatMode.checklist ? '- [ ] ' : '- ';
      final lines = current.split('\n');
      var insertAt = lines.length;
      while (insertAt > 0 &&
          (lines[insertAt - 1].trim().isEmpty ||
              _kAttachmentHashRe.hasMatch(lines[insertAt - 1]))) {
        insertAt--;
      }
      lines.insert(insertAt, '$prefix$snippet');
      final next = lines.join('\n');
      _onStructuredModeChanged(next, forceSnapshot: true);
      setState(() {});
    } else if (_mdCtrl != null) {
      final ctrl = _mdCtrl!;
      final sel = ctrl.selection;
      final start = sel.isValid ? sel.start.clamp(0, ctrl.text.length) : ctrl.text.length;
      final end = sel.isValid ? sel.end.clamp(0, ctrl.text.length) : ctrl.text.length;
      final next = ctrl.text.replaceRange(start, end, snippet);
      ctrl.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: start + snippet.length),
      );
      _prevMdText = next;
      _markDirtyAndSnapshot(forceSnapshot: true);
      setState(() {});
    }
  }

  Future<void> _executeSlashCommand(SlashCommandKind kind) async {
    setState(() => _slashQuery = null);
    _clearActiveSlashOrWikiToken(tokenPrefix: '/');
    final p = _resolvePalette(context);
    switch (kind) {
      case SlashCommandKind.heading1:
        _applyShortcutFormat('h1');
        break;
      case SlashCommandKind.heading2:
        _applyShortcutFormat('h2');
        break;
      case SlashCommandKind.heading3:
        _applyShortcutFormat('h3');
        break;
      case SlashCommandKind.todo:
        _applyShortcutFormat('todo');
        break;
      case SlashCommandKind.bullet:
        _applyShortcutFormat('bullet');
        break;
      case SlashCommandKind.ordered:
        if (_formatMode == EditorFormatMode.richText) {
          _toggleRichBlockKind(RichBlockKind.ordered);
        } else {
          _toggleMdLinePrefix('1. ');
        }
        break;
      case SlashCommandKind.quote:
        if (_formatMode == EditorFormatMode.richText) {
          _toggleRichBlockKind(RichBlockKind.quote);
        } else {
          _toggleMdLinePrefix('> ');
        }
        break;
      case SlashCommandKind.codeBlock:
        if (_formatMode == EditorFormatMode.richText) {
          final active = _findActiveTextBlock();
          final idx = active == null ? _blocks.length - 1 : _blocks.indexOf(active);
          final codeNode = _createBlockNode(
            const ParsedRichBlock(kind: RichBlockKind.code, codeLanguage: 'text'),
            p,
          );
          setState(() => _blocks.insert((idx + 1).clamp(0, _blocks.length), codeNode));
          _markDirtyAndSnapshot(forceSnapshot: true);
          WidgetsBinding.instance.addPostFrameCallback((_) => codeNode.focusNode?.requestFocus());
        } else {
          _insertTextAtCursor('```\n\n```');
        }
        break;
      case SlashCommandKind.toggleBlock:
        if (_formatMode == EditorFormatMode.richText) {
          final active = _findActiveTextBlock();
          final idx = active == null ? _blocks.length - 1 : _blocks.indexOf(active);
          final toggleNode = _createBlockNode(
            const ParsedRichBlock(kind: RichBlockKind.toggle, text: '折叠标题', toggleBody: ''),
            p,
          )..toggleExpanded = true;
          setState(() => _blocks.insert((idx + 1).clamp(0, _blocks.length), toggleNode));
          _markDirtyAndSnapshot(forceSnapshot: true);
          WidgetsBinding.instance.addPostFrameCallback((_) => toggleNode.focusNode?.requestFocus());
        } else {
          _insertTextAtCursor('<details>\n<summary>折叠标题</summary>\n\n内容\n\n</details>');
        }
        break;
      case SlashCommandKind.divider:
        if (_formatMode == EditorFormatMode.richText) {
          final active = _findActiveTextBlock();
          final idx = active == null ? _blocks.length - 1 : _blocks.indexOf(active);
          final div = _createBlockNode(const ParsedRichBlock(kind: RichBlockKind.divider), p);
          final after = _createBlockNode(const ParsedRichBlock(kind: RichBlockKind.paragraph), p);
          setState(() {
            final pos = (idx + 1).clamp(0, _blocks.length);
            _blocks.insert(pos, div);
            _blocks.insert(pos + 1, after);
          });
          _markDirtyAndSnapshot(forceSnapshot: true);
          WidgetsBinding.instance.addPostFrameCallback((_) => after.focusNode?.requestFocus());
        } else {
          _insertTextAtCursor('\n---\n');
        }
        break;
      case SlashCommandKind.table:
        final tableMd = await showMarkdownTableEditor(context, p);
        if (tableMd != null && mounted) _insertTextAtCursor('\n$tableMd\n');
        break;
      case SlashCommandKind.mathBlock:
        _insertTextAtCursor('\n\$\$\nE = mc^2\n\$\$\n');
        break;
      case SlashCommandKind.dateStamp:
        final stamp = DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now());
        _insertTextAtCursor(stamp);
        break;
      case SlashCommandKind.wikiLink:
        _insertTextAtCursor('[[');
        setState(() => _wikiQuery = '');
        break;
      case SlashCommandKind.image:
        await _pickAndInsertImage();
        break;
      case SlashCommandKind.smartLink:
        await _pasteSmartWebLink();
        break;
      case SlashCommandKind.voiceMemo:
        await _openVoiceMemoFlow();
        break;
      case SlashCommandKind.aiWrite:
        await _openAiAssistant();
        break;
    }
  }

  void _insertWikiLinkSelection(String title) {
    setState(() => _wikiQuery = null);
    _clearActiveSlashOrWikiToken(tokenPrefix: '[[');
    _insertTextAtCursor('[[$title]]');
  }

  Future<void> _openOrCreateWikiLink(String targetTitle) async {
    final clean = targetTitle.trim();
    if (clean.isEmpty) return;
    if (!await _flushSave() || !mounted) return;
    final lower = clean.toLowerCase();
    NoteSummaryModel? hit = widget.controller.notes
        .where((n) => !n.isLocked && n.deletedAt == null && n.title.trim().toLowerCase() == lower)
        .firstOrNull;
    if (hit == null) {
      try {
        final searchHits = await _core.searchNotes(clean);
        hit = searchHits
            .map((h) => h.note)
            .where((n) => n.title.trim().toLowerCase() == lower)
            .firstOrNull;
      } catch (_) {}
    }
    if (!mounted) return;
    if (hit != null) {
      widget.onOpenLinkedNote(hit.id);
      return;
    }
    final create = await showSmartisanDialog(
      context: context,
      isDark: _resolvePalette(context).isDark,
      title: '创建关联便签？',
      message: context.english
          ? 'Note "$clean" does not exist yet. Create and open it?'
          : '未找到便签「$clean」，是否立即新建并跳转？',
      confirmText: '新建并打开',
    );
    if (create == true && mounted) {
      final created = await widget.controller.createNewNote(initialContent: '# $clean\n\n');
      if (mounted) widget.onOpenLinkedNote(created.id);
    }
  }

  void _toggleFindBar() {
    if (_note == null || (_note!.isLocked && !_unlockedForSession)) return;
    setState(() {
      _findOpen = !_findOpen;
      if (!_findOpen) {
        _findMatches = const [];
        _activeFindIndex = 0;
      } else {
        _recomputeFindMatches(_findCtrl.text);
      }
    });
  }

  void _openFindWithQuery(String query) {
    _findCtrl.text = query;
    setState(() => _findOpen = true);
    _recomputeFindMatches(query, jump: true);
  }

  void _recomputeFindMatches(String query, {bool jump = false}) {
    final q = query.trim().toLowerCase();
    final content = _currentMarkdown();
    final matches = <int>[];
    if (q.isNotEmpty) {
      final lower = content.toLowerCase();
      var from = 0;
      while (from <= lower.length - q.length) {
        final idx = lower.indexOf(q, from);
        if (idx < 0) break;
        matches.add(idx);
        from = idx + q.length;
      }
    }
    setState(() {
      _findMatches = matches;
      _activeFindIndex = matches.isEmpty ? 0 : _activeFindIndex.clamp(0, matches.length - 1);
    });
    if (jump && matches.isNotEmpty) _jumpToActiveFindMatch();
  }

  void _jumpToActiveFindMatch() {
    if (_findMatches.isEmpty) return;
    final offset = _findMatches[_activeFindIndex];
    final len = _findCtrl.text.trim().length;
    final total = _currentMarkdown().length;
    if (_formatMode == EditorFormatMode.markdown || _formatMode == EditorFormatMode.plain) {
      if (_readingMarkdown) setState(() => _editing = true);
      final ctrl = _mdCtrl;
      if (ctrl != null && offset + len <= ctrl.text.length) {
        ctrl.selection = TextSelection(baseOffset: offset, extentOffset: offset + len);
      }
    }
    if (_editorScrollCtrl.hasClients && total > 0) {
      final maxScroll = _editorScrollCtrl.position.maxScrollExtent;
      final ratio = (offset / total).clamp(0.0, 1.0);
      _editorScrollCtrl.animateTo(
        (ratio * maxScroll).clamp(0.0, maxScroll),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _stepFindMatch(int delta) {
    if (_findMatches.isEmpty) return;
    setState(() {
      _activeFindIndex = (_activeFindIndex + delta) % _findMatches.length;
      if (_activeFindIndex < 0) _activeFindIndex += _findMatches.length;
    });
    _jumpToActiveFindMatch();
  }

  void _replaceCurrentFindMatch() {
    if (!_canEditBody || _findMatches.isEmpty) return;
    final q = _findCtrl.text.trim();
    if (q.isEmpty) return;
    final content = _currentMarkdown();
    final start = _findMatches[_activeFindIndex];
    if (start + q.length > content.length) return;
    final replacement = _replaceCtrl.text;
    final updated = content.replaceRange(start, start + q.length, replacement);
    _undoStack.add(content);
    _redoStack.clear();
    _lastSnapshot = updated;
    _applySerializedDocument(updated);
    _scheduleSave(updated);
    _recomputeFindMatches(q, jump: true);
  }

  void _replaceAllFindMatches() {
    if (!_canEditBody || _findMatches.isEmpty) return;
    final q = _findCtrl.text.trim();
    if (q.isEmpty) return;
    final content = _currentMarkdown();
    final replacement = _replaceCtrl.text;
    final updated = content.replaceAll(RegExp(RegExp.escape(q), caseSensitive: false), replacement);
    if (updated == content) return;
    final count = _findMatches.length;
    _undoStack.add(content);
    _redoStack.clear();
    _lastSnapshot = updated;
    _applySerializedDocument(updated);
    _scheduleSave(updated);
    _recomputeFindMatches(q);
    showSmartisanToast(context, context.english ? 'Replaced $count matches' : '已替换 $count 处');
  }

  void _toggleFocusMode() {
    HapticFeedback.selectionClick();
    setState(() => _focusMode = !_focusMode);
    if (widget.onToggleSidebar != null && _focusMode != widget.sidebarCollapsed) {
      widget.onToggleSidebar!();
    }
  }

  double _editorWidth = 800;

  bool get _isCompactPreviewWidth => _editorWidth < 560;
  bool get _isSideBySidePreviewWidth => _editorWidth >= 900;

  bool get _isCompactMarkdownPreview =>
      _formatMode == EditorFormatMode.markdown &&
      _editing &&
      _livePreview &&
      !_aiPanelActive &&
      !_aiTopicInputOpen &&
      _isCompactPreviewWidth;

  void _toggleMarkdownLivePreview() {
    if (_formatMode != EditorFormatMode.markdown) return;
    final next = !_livePreview;
    final compact = _isCompactPreviewWidth;
    HapticFeedback.selectionClick();
    setState(() {
      if (!_editing) _editing = true;
      _livePreview = next;
    });
    if (compact) {
      if (next) {
        _mdFocusNode.unfocus();
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _editing && !_livePreview && _formatMode == EditorFormatMode.markdown) {
            _mdFocusNode.requestFocus();
          }
        });
      }
    }
    _syncHandleBarState();
  }

  Future<void> _openTocSheet() async {
    final p = _resolvePalette(context);
    final selected = await showDocumentTocSheet(context, p, _currentMarkdown());
    if (selected == null || !mounted) return;
    final total = _currentMarkdown().length;
    if (_editorScrollCtrl.hasClients && total > 0) {
      final ratio = (selected.charOffset / total).clamp(0.0, 1.0);
      final target = ratio * _editorScrollCtrl.position.maxScrollExtent;
      await _editorScrollCtrl.animateTo(
        target,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _openVoiceMemoFlow() async {
    if (!_canEditBody) return;
    final p = _resolvePalette(context);
    final transcript = await showVoiceMemoSheet(context, widget.controller, p);
    if (transcript == null || transcript.trim().isEmpty || !mounted) return;
    final current = _currentMarkdown();
    final next = current.trim().isEmpty
        ? transcript.trim()
        : '${current.trimRight()}\n\n${transcript.trim()}';
    _undoStack.add(current);
    _redoStack.clear();
    _lastSnapshot = next;
    _applySerializedDocument(next);
    await _flushSave();
    if (mounted) showSmartisanToast(context, '已插入语音转写内容');
  }

  Future<void> _pasteSmartWebLink() async {
    if (!_canEditBody) return;
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = clip?.text?.trim() ?? '';
    final uri = Uri.tryParse(raw);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
      if (mounted) showSmartisanToast(context, '剪贴板中未检测到 HTTP/HTTPS 网页链接');
      return;
    }
    if (mounted) showSmartisanToast(context, '正在获取网页标题…');
    String title = uri.host;
    try {
      title = await _core.fetchPageTitle(raw);
    } catch (_) {}
    if (!mounted) return;
    final safeTitle = title.replaceAll('[', '【').replaceAll(']', '】');
    _insertTextAtCursor('[$safeTitle]($raw)');
    showSmartisanToast(context, '已插入网页标题链接');
  }

  static final RegExp _kExternalImgRe = RegExp(r'!\[([^\]]*)\]\((https?://[^)\s]+)\)');

  Future<void> _localizeExternalImages() async {
    if (!_canEditBody) return;
    final content = _currentMarkdown();
    final matches = _kExternalImgRe.allMatches(content).toList();
    if (matches.isEmpty) {
      showSmartisanToast(context, '当前便签没有需要本地化的外链图片');
      return;
    }
    setState(() => _importingPhotos = true);
    var updated = content;
    var okCount = 0;
    try {
      for (final m in matches) {
        final alt = m.group(1) ?? '';
        final url = m.group(2)!;
        try {
          final saved = await _core.downloadRemoteImage(url);
          final hash = saved['meta']['sha256'] as String;
          final path = saved['path'] as String?;
          if (path != null) await _readImageSize(path);
          updated = updated.replaceFirst(m.group(0)!, '![$alt](attachment://$hash)');
          okCount++;
        } catch (_) {}
      }
      if (!mounted) return;
      if (okCount > 0) {
        _undoStack.add(content);
        _redoStack.clear();
        _lastSnapshot = updated;
        _applySerializedDocument(updated);
        await _flushSave();
        if (mounted) showSmartisanToast(context, '已将 $okCount 张外链图片保存至本机');
      } else {
        showSmartisanToast(context, '外链图片下载失败，请检查网络连接');
      }
    } finally {
      if (mounted) setState(() => _importingPhotos = false);
    }
  }

  Future<void> _ocrImageBlock(RichBlockNode block, String path) async {
    if (_ocrBusy) return;
    if (!widget.controller.hasAiConfigured) {
      showSmartisanToast(context, '请先在设置中配置支持识图的 AI 模型');
      return;
    }
    setState(() => _ocrBusy = true);
    showSmartisanToast(context, '正在识别图片文字…');
    try {
      final bytes = await File(path).readAsBytes();
      final text = await _core.ocrImage(base64Encode(bytes));
      if (!mounted) return;
      final clean = text.trim();
      if (clean.isEmpty) {
        showSmartisanToast(context, '未识别到文字');
        return;
      }
      final p = _resolvePalette(context);
      final action = await showSmartisanPopup<String>(
        context: context,
        builder: (dCtx) => SmartisanDialogFrame(
          isDark: p.isDark,
          title: '图片文字识别结果',
          cancelText: '复制',
          confirmText: '插入图片下方',
          onCancel: () => Navigator.pop(dCtx, 'copy'),
          onConfirm: () => Navigator.pop(dCtx, 'insert'),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 280),
            child: SingleChildScrollView(
              child: SelectableText(
                clean,
                style: TextStyle(color: p.bodyText, fontSize: 14.5, height: 1.55),
              ),
            ),
          ),
        ),
      );
      if (!mounted || action == null) return;
      if (action == 'copy') {
        await Clipboard.setData(ClipboardData(text: clean));
        if (mounted) showSmartisanToast(context, '已复制识别文字');
      } else if (action == 'insert') {
        final idx = _blocks.indexOf(block);
        final inserted = parseMarkdownToBlocks(clean)
            .map((parsed) => _createBlockNode(parsed, _resolvePalette(context)))
            .toList();
        setState(() {
          _blocks.insertAll((idx + 1).clamp(0, _blocks.length), inserted);
        });
        _markDirtyAndSnapshot(forceSnapshot: true);
        await _flushSave();
        if (mounted) showSmartisanToast(context, '已插入识别文字');
      }
    } catch (e) {
      if (mounted) showSmartisanToast(context, e is StateError ? e.message : '识图失败，请确认模型支持图片输入');
    } finally {
      if (mounted) setState(() => _ocrBusy = false);
    }
  }

  Future<void> _openConflictMergeFlow() async {
    final note = _note;
    final partnerSummary = _conflictPartner;
    if (note == null || partnerSummary == null) return;
    if (!await _flushSave() || !mounted) return;
    final partner = await _core.getNote(partnerSummary.id);
    if (partner == null || !mounted) return;
    final res = await showConflictMergeSheet(
      context,
      controller: widget.controller,
      palette: _resolvePalette(context),
      currentNote: note.copyWith(content: _currentMarkdown()),
      partnerNote: partner,
    );
    if (res == null || !mounted) return;
    final prev = _currentMarkdown();
    if (res.mergedContent != prev) {
      _undoStack.add(prev);
      _redoStack.clear();
      _lastSnapshot = res.mergedContent;
      _applySerializedDocument(res.mergedContent);
      await _flushSave();
    }
    if (res.deletePartner) {
      await widget.controller.softDeleteNote(partner.id);
    }
    if (mounted) {
      setState(() => _conflictPartner = null);
      showSmartisanToast(context, '冲突已合并解决');
    }
  }

  void _applyShortcutFormat(String kind) {
    if (!_canEditBody) return;
    if (_formatMode == EditorFormatMode.richText) {
      switch (kind) {
        case 'bold':
          _toggleRichBold();
          break;
        case 'italic':
          _wrapRichInline('*', '*');
          break;
        case 'code':
          _wrapRichInline('`', '`');
          break;
        case 'highlight':
          _wrapRichInline('==', '==');
          break;
        case 'h1':
        case 'h2':
        case 'h3':
          final level = int.parse(kind.substring(1));
          _applyBlockFormat((targets) {
            for (final b in targets) {
              b.kind = b.textCtrl!.kind = RichBlockKind.heading;
              b.headingLevel = b.textCtrl!.headingLevel = level;
            }
          });
          break;
        case 'todo':
          _toggleRichBlockKind(RichBlockKind.todo);
          break;
        case 'bullet':
          _toggleRichBlockKind(RichBlockKind.bullet);
          break;
      }
      return;
    }
    if (_formatMode == EditorFormatMode.markdown) {
      switch (kind) {
        case 'bold':
          _insertMdFormatting('**', '**');
          break;
        case 'italic':
          _insertMdFormatting('*', '*');
          break;
        case 'code':
          _insertMdFormatting('`', '`');
          break;
        case 'highlight':
          _insertMdFormatting('==', '==');
          break;
        case 'h1':
          _toggleMdLinePrefix('# ');
          break;
        case 'h2':
          _toggleMdLinePrefix('## ');
          break;
        case 'h3':
          _toggleMdLinePrefix('### ');
          break;
        case 'todo':
          _toggleMdTodo();
          break;
        case 'bullet':
          _toggleMdLinePrefix('- ');
          break;
      }
    }
  }

  void _wrapRichInline(String left, String right) {
    final node = _findActiveTextBlock();
    final ctrl = node?.textCtrl;
    if (node == null || ctrl == null) return;
    final sel = ctrl.selection;
    final start = sel.isValid ? sel.start.clamp(0, ctrl.text.length) : ctrl.text.length;
    final end = sel.isValid ? sel.end.clamp(0, ctrl.text.length) : ctrl.text.length;
    final inner = ctrl.text.substring(start, end);
    final next = ctrl.text.replaceRange(start, end, '$left$inner$right');
    _internalMutating = true;
    node.lastCleanText = next;
    ctrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(
        offset: inner.isEmpty ? start + left.length : start + left.length + inner.length + right.length,
      ),
    );
    _internalMutating = false;
    _markDirtyAndSnapshot(forceSnapshot: true);
    setState(() {});
  }

  void _applySerializedDocument(String nextContent) {
    final old = _currentMarkdown();
    var cursor = nextContent.length;
    if (_hasTextFocus) {
      // The end of the changed range stays visible on both undo and redo,
      // including when a paste creates or removes complete paragraphs.
      var oldEnd = old.length;
      while (cursor > 0 &&
          oldEnd > 0 &&
          old.codeUnitAt(oldEnd - 1) == nextContent.codeUnitAt(cursor - 1)) {
        oldEnd--;
        cursor--;
      }
      if (cursor < nextContent.length &&
          cursor > 0 &&
          (nextContent.codeUnitAt(cursor) & 0xfc00) == 0xdc00) {
        cursor++;
      }
    }
    _draft?.content = nextContent;
    final palette = _resolvePalette(context);
    _mdCtrl?.value = TextEditingValue(
      text: nextContent,
      selection: TextSelection.collapsed(offset: cursor),
    );
    _prevMdText = nextContent;
    if (_formatMode == EditorFormatMode.richText) {
      _rebuildBlocksFromMarkdown(nextContent, palette);
      if (_editing && _hasTextFocus) _focusRichCursor(nextContent, cursor);
    }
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
    _scheduleSave(prev);
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    final current = _currentMarkdown();
    _undoStack.add(current);
    final next = _redoStack.removeLast();
    _lastSnapshot = next;
    _applySerializedDocument(next);
    _scheduleSave(next);
  }

  // Map a rich-text caret to its Markdown line, counting formatting marks.
  int _rawColumn(RichBlockNode node, String rawLine, int offset) {
    final ctrl = node.textCtrl!;
    var column = rawLine.length - ctrl.text.length - 4 * ctrl.boldSpans.length + offset;
    for (final span in ctrl.boldSpans) {
      if (offset >= span.start) column += 2;
      if (offset > span.end) column += 2;
    }
    return column.clamp(0, rawLine.length);
  }

  int _markdownCursor(String current) {
    if (_formatMode != EditorFormatMode.richText) {
      return (_mdCtrl?.selection.extentOffset ?? 0).clamp(0, current.length);
    }
    final node = _findActiveTextBlock();
    if (node == null) return 0;
    final lines = current.split('\n');
    final index = _blocks.indexOf(node);
    if (index >= lines.length) return current.length;
    final prefix = lines.take(index).fold<int>(0, (count, line) => count + line.length + 1);
    final offset = node.textCtrl!.selection.extentOffset;
    return prefix + _rawColumn(node, lines[index], offset);
  }

  void _focusRichCursor(String document, int cursor) {
    final before = document.substring(0, cursor);
    final line = before.split('\n').length - 1;
    final node = _blocks[line];
    if (!node.isTextBlock) {
      _unfocusAll();
      return;
    }
    final pos = cursor - before.lastIndexOf('\n') - 1;
    final ctrl = node.textCtrl!;
    final rawLine = document.split('\n')[line];
    var low = 0;
    var high = ctrl.text.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (_rawColumn(node, rawLine, mid) < pos) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    ctrl.selection = TextSelection.collapsed(offset: low);
    _activeBlockId = node.id;
    node.focusNode?.requestFocus();
  }

  Future<void> _switchFormatMode(EditorFormatMode nextMode) async {
    final note = _note;
    final generation = _loadGeneration;
    if (_formatMode == nextMode || note == null) return;
    if (!await _flushSave() || !mounted || generation != _loadGeneration) return;
    try {
      await _core.setSetting('editor.format.${note.id}', nextMode.name);
    } catch (_) {
      if (mounted && generation == _loadGeneration) showSmartisanToast(context, '排版模式保存失败，请重试');
      return;
    }
    if (!mounted || generation != _loadGeneration) return;
    final current = _currentMarkdown();
    final palette = _resolvePalette(context);
    final resume = _hasTextFocus;
    final cursor = _markdownCursor(current);
    if (nextMode == EditorFormatMode.richText) {
      _rebuildBlocksFromMarkdown(current, palette);
    } else {
      _mdCtrl?.value = TextEditingValue(
        text: current,
        selection: TextSelection.collapsed(offset: cursor),
      );
      _prevMdText = current;
      _disposeBlocks();
    }
    _documentSelection = null;
    setState(() {
      _formatMode = nextMode;
      _livePreview = false;
    });
    if (resume) {
      if (nextMode == EditorFormatMode.richText) {
        _focusRichCursor(current, cursor);
      } else if (nextMode == EditorFormatMode.checklist) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _formatMode == EditorFormatMode.checklist) {
            _checklistCtrl.focusOrAddAtEnd();
          }
        });
      } else if (nextMode == EditorFormatMode.outline) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _formatMode == EditorFormatMode.outline) {
            _outlineCtrl.focusOrAddAtEnd();
          }
        });
      } else {
        _mdFocusNode.requestFocus();
      }
    }
    if (nextMode == EditorFormatMode.richText) {
      _syncRichBarState();
    } else {
      _syncMdBarState();
    }
    _updateWordCount();
    _syncHandleBarState();
  }

  void _beginDraft(NoteDetailModel note, String content, {String? passphrase}) {
    if (note.deletedAt != null || (note.isLocked && passphrase == null)) {
      _draft = null;
      return;
    }
    final controller = widget.controller;
    final core = controller.core;
    late final NoteDraft draft;
    draft = NoteDraft(
      content,
      write: (snapshot) async {
        final updated = note.isLocked
            ? await core.updateLockedNote(note.id, passphrase!, snapshot)
            : await core.updateNote(note.id, content: snapshot);
        if (mounted && _draft == draft) setState(() => _note = updated);
        controller.scheduleAutoSync();
        unawaited(
          controller.refreshAll().catchError((Object _) {
            if (mounted && _draft == draft) showSmartisanToast(context, '已保存，列表刷新失败');
          }),
        );
      },
    );
    _draft = draft;
  }

  Future<bool> _flushSave() async {
    _saveDebounce?.cancel();
    final draft = _draft;
    if (draft == null) return true;
    final saved = await draft.flush();
    if (!saved && mounted && _draft == draft) {
      showSmartisanToast(context, '便签保存失败，请重试');
    }
    return saved;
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
    if (prefix == '# ') {
      final centeredH = _mdCenteredHeading.firstMatch(line);
      final centeredP = _mdCenteredBlock.firstMatch(line);
      if (centeredH != null) {
        final inner = centeredH.group(2)!;
        final replaced = '<p align="center">$inner</p>';
        nextText = text.replaceRange(lineStart, lineEnd, replaced);
        nextCursor = lineStart + replaced.length - 4;
        ctrl.value = TextEditingValue(
          text: nextText,
          selection: TextSelection.collapsed(offset: nextCursor),
        );
        _onMdContentChanged(nextText);
        return;
      } else if (centeredP != null && centeredP.group(1)!.toLowerCase() == 'p') {
        final inner = centeredP.group(2)!;
        final replaced = '<h1 align="center">$inner</h1>';
        nextText = text.replaceRange(lineStart, lineEnd, replaced);
        nextCursor = lineStart + replaced.length - 5;
        ctrl.value = TextEditingValue(
          text: nextText,
          selection: TextSelection.collapsed(offset: nextCursor),
        );
        _onMdContentChanged(nextText);
        return;
      }
    }
    final existing = prefix == '# '
        ? _mdHeading.stringMatch(line)
        : (line.startsWith(prefix) ? prefix : null);
    if (existing != null) {
      nextText = text.replaceRange(lineStart, lineStart + existing.length, '');
      nextCursor = (pos - existing.length).clamp(lineStart, nextText.length);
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

  void _toggleMdCenter() {
    final ctrl = _mdCtrl;
    if (ctrl == null) return;
    HapticFeedback.selectionClick();
    final text = ctrl.text;
    final pos = ctrl.selection.isValid ? ctrl.selection.start.clamp(0, text.length) : text.length;
    final lineStart = pos == 0 ? 0 : (text.lastIndexOf('\n', pos - 1) + 1);
    final lineEndIdx = text.indexOf('\n', lineStart);
    final lineEnd = lineEndIdx == -1 ? text.length : lineEndIdx;
    final line = text.substring(lineStart, lineEnd);

    String replacement;
    int nextCursor;
    final ch = _mdCenteredHeading.firstMatch(line);
    final cb = _mdCenteredBlock.firstMatch(line);
    if (ch != null) {
      final lvl = (int.tryParse(ch.group(1)!) ?? 1).clamp(1, 6);
      final inner = ch.group(2)!;
      replacement = '${'#' * lvl} $inner';
      nextCursor = lineStart + replacement.length;
    } else if (cb != null) {
      replacement = cb.group(2)!;
      nextCursor = lineStart + replacement.length;
    } else {
      final hm = _mdHeading.firstMatch(line);
      if (hm != null) {
        final lvl = hm.group(1)!.length.clamp(1, 6);
        final inner = line.substring(hm.end);
        final openTag = '<h$lvl align="center">';
        replacement = '$openTag$inner</h$lvl>';
        final innerPos = (pos - lineStart - hm.end).clamp(0, inner.length);
        nextCursor = lineStart + openTag.length + innerPos;
      } else if (_mdBlockPrefixRe.hasMatch(line)) {
        const openTag = '<div align="center">';
        replacement = '$openTag$line</div>';
        nextCursor = lineStart + openTag.length + (pos - lineStart);
      } else {
        const openTag = '<p align="center">';
        replacement = '$openTag$line</p>';
        nextCursor = lineStart + openTag.length + (pos - lineStart);
      }
    }
    final nextText = text.replaceRange(lineStart, lineEnd, replacement);
    ctrl.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: nextCursor.clamp(0, nextText.length)),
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
    if (_pickingImage) return;
    _pickingImage = true;
    try {
      await _insertPickedImages();
    } finally {
      _pickingImage = false;
      if (mounted && _importingPhotos) setState(() => _importingPhotos = false);
    }
  }

  Future<void> _insertPickedImages() async {
    final draft = _draft;
    if (draft == null || _aiPanelActive) return;
    final picker = widget.imagePicker ?? ImagePicker();
    final format = _formatMode;
    final rich = format == EditorFormatMode.richText;
    final structured = format == EditorFormatMode.checklist || format == EditorFormatMode.outline;
    final anchor = rich ? _blocks.where((b) => b.id == _activeBlockId).firstOrNull : null;
    final target = rich ? anchor?.textCtrl : _mdCtrl;
    final selection = target?.selection;
    final pos = structured
        ? (target?.text.length ?? 0)
        : (selection != null && selection.isValid ? selection.end : target?.text.length ?? 0);
    final original = draft.content;
    bool active() =>
        mounted &&
        identical(draft, _draft) &&
        _closing == null &&
        format == _formatMode &&
        draft.content == original &&
        (anchor == null || _blocks.contains(anchor));
    final isDark = _resolvePalette(context).isDark;
    _unfocusAll(finishEditing: false);
    final source = await showSmartisanMenuDialog<ImageSource>(
      context: context,
      isDark: isDark,
      title: '请选择操作',
      options: const [
        SmartisanMenuOption(label: '从相册选取', value: ImageSource.gallery),
        SmartisanMenuOption(label: '拍摄照片', value: ImageSource.camera),
      ],
    );
    if (source == null || !active()) return;

    final List<XFile> files;
    try {
      if (source == ImageSource.camera) {
        final photo = await picker.pickImage(
          source: source,
          imageQuality: 92,
          requestFullMetadata: false,
        );
        files = [if (photo != null) photo];
      } else {
        files = await picker.pickMultiImage(imageQuality: 92, limit: 9, requestFullMetadata: false);
      }
    } catch (_) {
      if (mounted && active()) {
        showSmartisanToast(context, source == ImageSource.camera ? '无法打开相机' : '无法读取相册');
      }
      return;
    }
    if (files.isEmpty || !active()) return;
    setState(() => _importingPhotos = true);
    final hashes = <String>[];
    for (final file in files.take(9)) {
      try {
        final bytes = await file.readAsBytes();
        if (!active()) return;
        final saved = await _core.saveAttachmentBytes(bytes, mimeType: _imageType(bytes).mime);
        if (!active()) return;
        final hash = saved['meta']['sha256'] as String;
        final path = await _core.getAttachmentPath(hash);
        if (path != null) {
          await _readImageSize(path);
          hashes.add(hash);
        }
      } catch (_) {
        if (!active()) return;
      }
    }
    if (!mounted || !active()) return;
    if (hashes.length != files.length) {
      final failed = files.length - hashes.length;
      showSmartisanToast(
        context,
        context.english ? 'Failed to insert $failed image(s). Try again.' : '$failed 张图片未能插入，请重试',
      );
    }
    if (hashes.isEmpty) return;

    if (rich) {
      _insertRichPhotos(hashes, anchor, pos);
    } else {
      _insertMarkdownPhotos(hashes, pos);
    }
    await _flushSave();
  }

  void _insertRichPhotos(List<String> hashes, RichBlockNode? anchor, int pos) {
    final target = anchor?.textCtrl;
    final palette = _resolvePalette(context);
    final inserted = [
      for (final hash in hashes)
        _createBlockNode(ParsedRichBlock(kind: RichBlockKind.image, imageHash: hash), palette),
    ];
    final index = anchor == null ? _blocks.length : _blocks.indexOf(anchor);
    var slot = index;
    if (anchor != null) {
      if (target != null) {
        final text = target.text;
        if (pos > 0 && pos < text.length) {
          final spans = target.boldSpans;
          final remainder = _createBlockNode(
            ParsedRichBlock(
              kind: anchor.kind,
              centered: anchor.centered,
              headingLevel: anchor.headingLevel,
              text: text.substring(pos),
              boldSpans: normalizeBoldSpans([
                for (final span in spans)
                  if (span.end > pos) BoldSpanRange(span.start - pos, span.end - pos),
              ], text.length - pos),
            ),
            palette,
          );
          _internalMutating = true;
          target.boldSpans = normalizeBoldSpans(spans, pos);
          anchor.lastCleanText = text.substring(0, pos);
          target.value = TextEditingValue(
            text: anchor.lastCleanText,
            selection: TextSelection.collapsed(offset: pos),
          );
          _internalMutating = false;
          _blocks.insert(index + 1, remainder);
        }
        if (pos > 0) slot++;
      } else {
        slot++;
      }
    }
    if (slot == _blocks.length || !_blocks[slot].isTextBlock) {
      _blocks.insert(
        slot,
        _createBlockNode(const ParsedRichBlock(kind: RichBlockKind.paragraph), palette),
      );
    }
    _blocks[slot].textCtrl!.selection = const TextSelection.collapsed(offset: 0);
    setState(() {
      _blocks.insertAll(slot, inserted);
      _activeBlockId = _blocks[slot + inserted.length].id;
    });
    _markDirtyAndSnapshot(forceSnapshot: true);
    _revealPhoto(inserted.first);
  }

  void _revealPhoto(RichBlockNode first) {
    // Show the first photo without refocusing the field after the last
    // photo. On long inserts the automatic caret scroll can skip the batch.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final slot = _blocks.indexOf(first);
      if (!mounted || slot < 0 || !_editorScrollCtrl.hasClients) return;
      final column = _blocksKey.currentContext?.findRenderObject() as RenderFlex?;
      if (column == null || !column.hasSize) return;
      var photo = column.firstChild;
      for (var i = 0; i < slot && photo != null; i++) {
        photo = column.childAfter(photo);
      }
      if (photo == null) return;
      final view = _editorScrollCtrl.position;
      if (view.isScrollingNotifier.value) return;
      final top =
          photo.localToGlobal(Offset.zero, ancestor: column).dy +
          SmartisanMetrics.detailHeaderHeight;
      final shown = (photo.size.height + 12).clamp(0.0, view.viewportDimension * .65);
      final lower = top + shown - view.viewportDimension;
      final destination = view.pixels
          .clamp(lower, top)
          .clamp(view.minScrollExtent, view.maxScrollExtent);
      if ((destination - view.pixels).abs() > 1) {
        _editorScrollCtrl.animateTo(
          destination,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  void _insertMarkdownPhotos(List<String> hashes, int pos) {
    final ctrl = _mdCtrl!;
    final before = ctrl.text.substring(0, pos);
    final after = ctrl.text.substring(pos);
    final links = hashes.map((hash) => '![](attachment://$hash)').join('\n');
    final prefix = before.isEmpty || before.endsWith('\n') ? before : '$before\n';
    final body = '$prefix$links';
    final next = after.startsWith('\n') ? '$body$after' : '$body\n$after';
    ctrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: body.length + 1),
    );
    _prevMdText = next;
    _markDirtyAndSnapshot(forceSnapshot: true);
    if (mounted) setState(() {});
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
    unawaited(_flushSave());
  }

  void _removeAttachmentFromMd(String hash) {
    final ctrl = _mdCtrl;
    if (ctrl == null) return;
    final re = RegExp(r'\n?!\[[^\]]*\]\(attachment://' + RegExp.escape(hash) + r'\)\n?');
    final next = ctrl.text.replaceFirstMapped(re, (match) {
      final text = match.group(0)!;
      return text.startsWith('\n') && text.endsWith('\n') ? '\n' : '';
    });
    if (_formatMode == EditorFormatMode.checklist || _formatMode == EditorFormatMode.outline) {
      _onStructuredModeChanged(next, forceSnapshot: true);
      if (mounted) setState(() {});
    } else {
      ctrl.text = next;
      _prevMdText = next;
      _markDirtyAndSnapshot(forceSnapshot: true);
      if (mounted) setState(() {});
    }
    unawaited(_flushSave());
  }

  ({String extension, String mime}) _imageType(List<int> bytes) {
    if (bytes.length >= 12) {
      final type = String.fromCharCodes(bytes.take(12));
      if (type.startsWith('\x89PNG')) return (extension: 'png', mime: 'image/png');
      if (type.startsWith('GIF8')) return (extension: 'gif', mime: 'image/gif');
      if (type.startsWith('RIFF') && type.endsWith('WEBP')) {
        return (extension: 'webp', mime: 'image/webp');
      }
      if (type.startsWith('ftyp', 4)) {
        if (type.endsWith('avif')) return (extension: 'avif', mime: 'image/avif');
        return (extension: 'heic', mime: 'image/heic');
      }
    }
    return (extension: 'jpg', mime: 'image/jpeg');
  }

  Future<void> _downloadAttachmentImage(String path) async {
    try {
      final dir = await getTemporaryDirectory();
      final file = File(path);
      final header = await file.openRead(0, 12).first;
      final format = _imageType(header);
      final out = await file.copy(
        '${dir.path}/smartisan_img_${DateTime.now().millisecondsSinceEpoch}.${format.extension}',
      );
      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(out.path, mimeType: format.mime)],
          sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (_) {
      if (mounted) showSmartisanToast(context, '图片导出失败');
    }
  }

  Future<void> _editImageBlock(RichBlockNode block, String path) async {
    _unfocusAll();
    final isDark = _resolvePalette(context).isDark;
    final croppedBytes = await Navigator.of(context).push<Uint8List>(
      SmartisanPaperRoute<Uint8List>(
        builder: (_) => SmartisanImageCropPage(imagePath: path, isDark: isDark),
      ),
    );
    if (croppedBytes == null || !mounted || !_blocks.contains(block)) return;
    try {
      final saved = await _core.saveAttachmentBytes(croppedBytes, mimeType: 'image/png');
      final newHash = saved['meta']['sha256'] as String;
      final path = await _core.getAttachmentPath(newHash);
      if (!mounted || !_blocks.contains(block)) return;
      if (path == null) throw StateError('无法加载图片');
      await _readImageSize(path);
      if (!mounted || !_blocks.contains(block)) return;
      setState(() => block.imageHash = newHash);
    } catch (_) {
      if (mounted && _blocks.contains(block)) showSmartisanToast(context, '裁剪未能保存，已保留原图');
      return;
    }
    _markDirtyAndSnapshot(forceSnapshot: true);
    if (!await _flushSave()) return;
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
    unawaited(_flushSave());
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
    _unfocusAll();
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
    final note = _note;
    if (note == null || note.deletedAt != null) return;
    if (note.isLocked) {
      showSmartisanToast(context, '私密便签不使用 AI');
      return;
    }
    final fullText = _currentMarkdown();

    final rich = _formatMode == EditorFormatMode.richText;
    final block = rich ? _findActiveTextBlock() : null;
    final ctrl = rich ? block?.textCtrl : _mdCtrl;
    final selection = ctrl?.selection;
    var selectedText = '';
    String Function(String)? replaceSelection;
    if (_documentSelection == null &&
        ctrl != null &&
        selection != null &&
        selection.isValid &&
        !selection.isCollapsed) {
      final raw = ctrl.text;
      selectedText = selection.textInside(raw);
      if (selectedText.trim().isEmpty) {
        showSmartisanToast(context, '请选中需要处理的文字');
        return;
      }
      String replace(String output) => raw.replaceRange(selection.start, selection.end, output);
      if (block == null) {
        replaceSelection = replace;
      } else {
        final lines = fullText.split('\n');
        final index = _blocks.indexOf(block);
        final bold = block.textCtrl!.boldSpans;
        final body = serializeInlineBold(raw, bold);
        if (index < 0 || index >= lines.length || !lines[index].endsWith(body)) {
          showSmartisanToast(context, '请切换到 Markdown 模式后再选择这段文字');
          return;
        }
        final prefix = lines[index].substring(0, lines[index].length - body.length);
        replaceSelection = (output) {
          final next = replace(output);
          final spans = adjustBoldSpansForEdit(
            existing: bold,
            oldText: raw,
            newText: next,
            pendingBold: null,
          );
          lines[index] = prefix + serializeInlineBold(next, spans);
          return lines.join('\n');
        };
      }
    }

    _unfocusAll();
    if (!await _flushSave() || !mounted || _note?.id != note.id) return;
    final isDark = _resolvePalette(context).isDark;
    final picked = await showSmartisanAiFeatureChooser(context: context, isDark: isDark);
    if (picked == null ||
        !mounted ||
        _note?.id != note.id ||
        _note?.isLocked != false ||
        _currentMarkdown() != fullText) {
      return;
    }

    if (picked.feature.id == 'dialogue') {
      await _openAiDialogue(
        source: selectedText.isNotEmpty ? selectedText : fullText,
        replaceSelection: replaceSelection,
      );
      return;
    }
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
      _replaceAiSelection = replaceSelection;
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

  Future<void> _openAiDialogue({
    required String source,
    String Function(String)? replaceSelection,
    AiTurn? initial,
  }) async {
    final id = _note?.id;
    final document = _currentMarkdown();
    bool canSend() =>
        mounted &&
        id != null &&
        _note?.id == id &&
        _note?.isLocked == false &&
        _note?.deletedAt == null &&
        _draft != null &&
        _currentMarkdown() == document;
    if (!canSend()) return;
    if (!widget.controller.hasAiConfigured) {
      await _openAiConfigFromInline();
      if (!canSend() || !widget.controller.hasAiConfigured) return;
    }
    if (!mounted) return;
    final answer = await Navigator.of(context).push<String>(
      SmartisanPaperRoute<String>(
        builder: (_) => AiDialoguePage(
          editorId: id,
          controller: widget.controller,
          source: source,
          isSelection: replaceSelection != null,
          canSend: canSend,
          initial: initial,
        ),
      ),
    );
    if (answer == null || !canSend()) return;
    await _applyAiAnswer(answer, replaceSelection);
  }

  void _startInlineAiGeneration() {
    final feat = _aiFeature;
    if (feat == null || _note?.isLocked != false || _draft == null) return;
    _cancelAiStream();

    if (!widget.controller.hasAiConfigured) {
      setState(() {
        _aiStreaming = false;
        _aiNeedsConfig = true;
        _aiError = null;
      });
      return;
    }

    final hasExistingOutput = _aiOutput.isNotEmpty;
    final sourceText = _aiSelectedText.trim().isNotEmpty
        ? _aiSelectedText
        : (_aiTopic?.trim() ?? _currentMarkdown());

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
        hasExistingOutput: hasExistingOutput,
      ),
      'selected_text': sourceText,
    });
    _aiStreamHandle = handle;
    void followOutput({bool force = false}) {
      if (!force && _editorScrollCtrl.hasClients && _editorScrollCtrl.position.extentAfter > 72) {
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _aiStreamHandle != handle || !_editorScrollCtrl.hasClients) return;
        final position = _editorScrollCtrl.position;
        if (!position.isScrollingNotifier.value) position.jumpTo(position.maxScrollExtent);
      });
    }

    followOutput(force: true);
    _aiSub = handle.stream.listen((event) {
      if (!mounted) return;
      final type = event['type'] as String?;
      if (type == 'delta') {
        setState(() => _aiOutput += (event['text'] as String? ?? ''));
        followOutput();
      } else if (type == 'done') {
        final full = (event['full_text'] as String?) ?? _aiOutput;
        setState(() {
          _aiOutput = full;
          _aiStreaming = false;
        });
        followOutput();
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
    await Navigator.of(
      context,
    ).push(SmartisanPaperRoute<void>(builder: (_) => AiConfigPage(controller: widget.controller)));
    if (mounted && _aiFeature != null) {
      setState(() => _aiNeedsConfig = !widget.controller.hasAiConfigured);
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

  Future<void> _applyInlineAiResult() => _applyAiAnswer(_aiOutput.trim(), _replaceAiSelection);

  Future<void> _applyAiAnswer(String output, String Function(String)? replaceSelection) async {
    final id = _note?.id;
    final fullText = _currentMarkdown();
    if (output.isEmpty) return;
    final isDark = _resolvePalette(context).isDark;
    final mode = await showSmartisanActionSheet<AiApplyMode>(
      context: context,
      isDark: isDark,
      title: '使用 AI 生成的内容',
      actions: [
        SmartisanSheetAction(
          label: replaceSelection == null ? '替换整篇内容' : '替换选中文字',
          value: AiApplyMode.replace,
        ),
        const SmartisanSheetAction(label: '插入到当前便签末尾', value: AiApplyMode.append),
        const SmartisanSheetAction(label: '另存为新便签', value: AiApplyMode.saveAsNew),
      ],
    );
    if (mode == null ||
        !mounted ||
        _note?.id != id ||
        _note?.isLocked != false ||
        _note?.deletedAt != null ||
        _currentMarkdown() != fullText) {
      return;
    }
    _clearInlineAi();

    if (mode == AiApplyMode.saveAsNew) {
      final created = await widget.controller.createNewNote(initialContent: output);
      if (!mounted) return;
      showSmartisanToast(context, '已另存为新便签');
      widget.onOpenLinkedNote(created.id);
      return;
    }

    final nextDoc = mode == AiApplyMode.replace
        ? replaceSelection?.call(output) ?? output
        : (fullText.trim().isEmpty ? output : '$fullText\n\n$output');
    _undoStack.add(fullText);
    _redoStack.clear();
    _lastSnapshot = nextDoc;
    _applySerializedDocument(nextDoc);
    if (!await _flushSave()) return;
    if (mounted) showSmartisanToast(context, '已应用 AI 生成内容');
  }

  Future<void> _dismissInlineAi() async {
    if (_aiStreaming) _stopInlineAi();
    if (_aiOutput.trim().isEmpty) {
      _clearInlineAi();
      return;
    }
    final isDark = _resolvePalette(context).isDark;
    final discard = await showSmartisanDialog(
      context: context,
      isDark: isDark,
      title: '放弃本次 AI 生成内容？',
      message: context.tr('关闭后尚未应用的生成内容将不会保留。'),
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
      if (!note.isLocked) const SmartisanMenuOption(label: '页内查找与替换', value: 'find'),
      if (!note.isLocked) const SmartisanMenuOption(label: '文档目录', value: 'toc'),
      if (!note.isLocked)
        SmartisanMenuOption(label: _focusMode ? '退出专注写作' : '专注写作模式', value: 'focus'),
      if (!note.isLocked) const SmartisanMenuOption(label: '语音速记转文字', value: 'voice'),
      if (!note.isLocked) const SmartisanMenuOption(label: '粘贴网页标题链接', value: 'smart_link'),
      if (!note.isLocked && _kExternalImgRe.hasMatch(_currentMarkdown()))
        const SmartisanMenuOption(label: '下载外链图片到本机', value: 'localize_images'),
      if (!note.isLocked && _conflictPartner != null)
        const SmartisanMenuOption(label: '对比合并冲突副本', value: 'conflict_merge'),
      if (!note.isLocked && widget.onPinStickyNote != null)
        const SmartisanMenuOption(label: '固定为悬浮便签', value: 'pin_sticky'),
      if (!note.isLocked) const SmartisanMenuOption(label: '时光机历史版本', value: 'history'),
      SmartisanMenuOption(label: note.isLocked ? '解除此便签加密' : '私密加密此便签', value: 'lock'),
      SmartisanMenuOption(label: note.isPinned ? '取消置顶' : '置顶此便签', value: 'pin'),
    ];

    _unfocusAll();
    final choice = await showSmartisanMenuDialog<String>(
      context: context,
      isDark: p.isDark,
      title: '更多操作',
      options: options,
    );
    if (choice == null || !mounted) return;

    switch (choice) {
      case 'find':
        _toggleFindBar();
        break;
      case 'toc':
        await _openTocSheet();
        break;
      case 'focus':
        _toggleFocusMode();
        break;
      case 'voice':
        await _openVoiceMemoFlow();
        break;
      case 'smart_link':
        await _pasteSmartWebLink();
        break;
      case 'localize_images':
        await _localizeExternalImages();
        break;
      case 'conflict_merge':
        await _openConflictMergeFlow();
        break;
      case 'pin_sticky':
        widget.onPinStickyNote?.call(note.copyWith(content: _currentMarkdown()));
        break;
      case 'history':
        if (!await _flushSave() || !mounted) return;
        showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          barrierColor: Colors.black.withValues(alpha: p.isDark ? 0.56 : 0.34),
          sheetAnimationStyle: const AnimationStyle(
            duration: SmartisanMotion.bottomSheet,
            reverseDuration: SmartisanMotion.bottomSheet,
            curve: SmartisanMotion.decelerateExpo,
            reverseCurve: SmartisanMotion.decelerateQuint,
          ),
          builder: (_) => VersionHistorySheet(
            noteId: note.id,
            currentContent: _currentMarkdown(),
            palette: p,
            onRestored: (restored) {
              _lastSnapshot = restored.content;
              _beginDraft(restored, restored.content);
              _applySerializedDocument(restored.content);
              setState(() => _note = restored);
              widget.controller.scheduleAutoSync();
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
        if (!await _flushSave() || !mounted) return;
        final updated = await _core.updateNote(note.id, isPinned: !note.isPinned);
        if (mounted) {
          setState(() => _note = updated);
          showSmartisanToast(context, updated.isPinned ? '已置顶便签' : '已取消置顶');
        }
        widget.controller.scheduleAutoSync();
        await widget.controller.refreshAll();
        break;
    }
  }

  Future<void> _openShareStudio() async {
    if (!await _flushSave()) return;
    final note = _note;
    if (note == null || !mounted) return;
    await showNoteShareMenu(context, widget.controller, note.copyWith(content: _currentMarkdown()));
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
      requestFocus: false,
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
          opacity: curved,
          child: ScaleTransition(
            alignment: Alignment(
              1 - 2 * (anchorRight + 24) / screen.width,
              2 * anchorBottom / screen.height - 1,
            ),
            scale: Tween<double>(begin: .82, end: 1).animate(curved),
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

    _unfocusAll();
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
          if (!await _flushSave() || !mounted) return;
          final updated = await _core.updateNote(
            note.id,
            folderId: targetFolderId,
            updateFolder: true,
          );
          if (mounted) setState(() => _note = updated);
          widget.controller.scheduleAutoSync();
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
    if (!await _flushSave() || !mounted) return;
    if (!note.isLocked) {
      final confirmed = await showSmartisanDialog(
        context: context,
        isDark: _resolvePalette(context).isDark,
        title: '加密这篇便签？',
        message: context.tr('只加密文字，图片仍保存在本机。之前已同步的副本不会被撤回。'),
        confirmText: '继续加密',
      );
      if (confirmed != true || !mounted) return;
    }
    _clearInlineAi();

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
    try {
      if (note.isLocked) {
        await _core.unlockNotePermanently(note.id, pin);
        if (mounted) showSmartisanToast(context, '已解除此便签加密');
      } else {
        await _core.lockNote(note.id, pin);
        if (mounted) showSmartisanToast(context, '已加密便签文字');
      }
    } catch (_) {
      if (mounted) showSmartisanToast(context, '操作失败，请检查便签密码后重试');
      return;
    }
    if (!mounted) return;
    final controller = widget.controller;
    controller.scheduleAutoSync();
    await Future.wait([_loadNote(), controller.refreshAll()]);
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
      if (!mounted || _note?.id != note.id) return;
      await _loadAttachments(note, plain);
      if (!mounted || _note?.id != note.id) return;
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
    if (_formatMode == EditorFormatMode.richText) {
      _rebuildBlocksFromMarkdown(plain, p);
    } else {
      _disposeBlocks();
    }
    _lastSnapshot = plain;
    _prevMdText = plain;
    _beginDraft(_note!, plain, passphrase: pass);
    _updateWordCount();
    setState(() {
      _unlockedForSession = true;
    });
    _syncHandleBarState();
  }

  List<StructuredToolbarItem>? _buildStructuredToolbarItems() {
    if (_formatMode == EditorFormatMode.checklist) {
      final c = _checklistCtrl;
      return [
        StructuredToolbarItem(
          icon: Icons.add_rounded,
          title: '新增',
          onPressed: c.addItem,
        ),
        StructuredToolbarItem(
          icon: Icons.format_indent_increase_rounded,
          title: '缩进',
          onPressed: c.hasFocusedItem && c.canIndent ? c.indent : null,
        ),
        StructuredToolbarItem(
          icon: Icons.format_indent_decrease_rounded,
          title: '反缩进',
          onPressed: c.hasFocusedItem && c.canOutdent ? c.outdent : null,
        ),
        StructuredToolbarItem(
          icon: Icons.arrow_upward_rounded,
          title: '上移',
          onPressed: c.canMoveUp ? c.moveUp : null,
        ),
        StructuredToolbarItem(
          icon: Icons.arrow_downward_rounded,
          title: '下移',
          onPressed: c.canMoveDown ? c.moveDown : null,
        ),
        StructuredToolbarItem(
          icon: Icons.delete_outline_rounded,
          title: '删除',
          onPressed: c.canDelete ? c.deleteItem : null,
        ),
      ];
    }
    if (_formatMode == EditorFormatMode.outline) {
      final o = _outlineCtrl;
      return [
        StructuredToolbarItem(
          icon: Icons.add_rounded,
          title: '新增',
          onPressed: o.addNode,
        ),
        StructuredToolbarItem(
          icon: Icons.format_indent_increase_rounded,
          title: '缩进',
          onPressed: o.canIndent ? o.indent : null,
        ),
        StructuredToolbarItem(
          icon: Icons.format_indent_decrease_rounded,
          title: '反缩进',
          onPressed: o.canOutdent ? o.outdent : null,
        ),
        StructuredToolbarItem(
          icon: o.isCollapsed ? Icons.unfold_more_rounded : Icons.unfold_less_rounded,
          title: o.isCollapsed ? '展开' : '折叠',
          active: o.isCollapsed,
          onPressed: o.canCollapse ? o.toggleCollapse : null,
        ),
        StructuredToolbarItem(
          icon: Icons.center_focus_strong_outlined,
          title: o.isZoomed ? '退出聚焦' : '聚焦',
          active: o.isZoomed,
          onPressed: o.canZoom ? o.toggleZoom : null,
        ),
        StructuredToolbarItem(
          icon: Icons.delete_outline_rounded,
          title: '删除',
          onPressed: o.canDelete ? o.deleteNode : null,
        ),
      ];
    }
    return null;
  }

  Widget _buildBodyColumn(SmartisanPalette p) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _editorWidth = constraints.maxWidth;
        return _buildBodyColumnInner(p);
      },
    );
  }

  Widget _buildBodyColumnInner(SmartisanPalette p) {
    final isDark = p.isDark;
    final note = _note;
    final compactPreview = _isCompactMarkdownPreview;
    final showQuickBar =
        note != null &&
        note.deletedAt == null &&
        (!note.isLocked || _unlockedForSession) &&
        _editing &&
        !_aiPanelActive &&
        (_formatMode == EditorFormatMode.richText ||
            _formatMode == EditorFormatMode.markdown ||
            _formatMode == EditorFormatMode.checklist ||
            _formatMode == EditorFormatMode.outline) &&
        ((_hasTextFocus && !_keyboardDismissed) || compactPreview);

    final paper = _DeletePaperTransition(
      animation: _deleteAnimCtrl,
      child: _loading
          ? _buildEmptyPaperPlaceholder(p)
          : note == null
          ? Center(
              child: Text(context.tr('未选择便签'), style: TextStyle(color: p.timeText)),
            )
          : (note.isLocked && !_unlockedForSession)
          ? _buildLockedGate(p)
          : _buildAuthenticPaperSheet(p, note),
    );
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
                    tooltip: context.tr('返回'),
                    onTap: () async {
                      if (await _prepareClose() && mounted) _closeSelf();
                    },
                  ),
                if (_editing) ...[
                  const SizedBox(width: 6),
                  SmartisanUndoRedoButton(
                    isDark: isDark,
                    isRedo: false,
                    enabled: _undoStack.isNotEmpty,
                    tooltip: context.tr('撤销'),
                    onTap: _undo,
                  ),
                  const SizedBox(width: 6),
                  SmartisanUndoRedoButton(
                    isDark: isDark,
                    isRedo: true,
                    enabled: _redoStack.isNotEmpty,
                    tooltip: context.tr('重做'),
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
                                tooltip: context.tr('彻底删除'),
                                onTap: () => _finishTrashAction(restore: false),
                              ),
                              const SizedBox(width: 6),
                              SmartisanTitleBarIconButton(
                                isDark: isDark,
                                assetKey: 'btn_restore',
                                tooltip: context.tr('恢复便签'),
                                onTap: () => _finishTrashAction(restore: true),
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
                                tooltip: context.tr('AI 写作助手'),
                                onTap: _openAiAssistant,
                              ),
                              const SizedBox(width: 6),
                              SmartisanTitleBarIconButton(
                                isDark: isDark,
                                assetKey: 'btn_pic',
                                tooltip: context.tr('插入图片'),
                                onTap: _pickAndInsertImage,
                              ),
                              const SizedBox(width: 6),
                              SmartisanTitleBarIconButton(
                                isDark: isDark,
                                assetKey: 'btn_save',
                                tooltip: context.tr('完成'),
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
                                tooltip: context.tr('AI 写作助手'),
                                onTap: _openAiAssistant,
                              ),
                              const SizedBox(width: 6),
                              SmartisanTrashAnimButton(
                                isDark: isDark,
                                onDeleteStart: _startDeletePaperAnim,
                                onDeleteConfirmed: _softDelete,
                              ),
                              const SizedBox(width: 6),
                              SmartisanTitleBarIconButton(
                                isDark: isDark,
                                assetKey: 'btn_share',
                                tooltip: context.tr('分享'),
                                onTap: _openShareStudio,
                              ),
                            ],
                          ),
                  ),
          ),
        Expanded(
          child: widget.pageEntrance == null
              ? paper
              : SmartisanPaperEntrance(
                  key: ValueKey(widget.noteId),
                  page: widget.pageEntrance!,
                  child: paper,
                ),
        ),
        if (_slashQuery != null && _canEditBody && !_aiPanelActive)
          SlashCommandBar(
            palette: p,
            query: _slashQuery!,
            onSelect: _executeSlashCommand,
            onDismiss: () => setState(() => _slashQuery = null),
          ),
        if (_wikiQuery != null && _canEditBody && !_aiPanelActive)
          WikiLinkSuggestBar(
            palette: p,
            query: _wikiQuery!,
            candidates: widget.controller.notes,
            onSelect: _insertWikiLinkSelection,
            onDismiss: () => setState(() => _wikiQuery = null),
          ),
        if (_focusMode && note != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
            decoration: BoxDecoration(
              color: p.isDark ? const Color(0xFF222022) : const Color(0xFFF6ECDA),
              border: Border(top: BorderSide(color: p.dividerDark, width: .6)),
            ),
            child: ValueListenableBuilder<int>(
              valueListenable: _wordCountNotifier,
              builder: (_, count, _) {
                final paras = _currentMarkdown()
                    .split('\n')
                    .where((l) => l.trim().isNotEmpty)
                    .length;
                final mins = (count / 300).ceil().clamp(1, 999);
                return Row(
                  children: [
                    Icon(Icons.center_focus_strong_outlined, size: 14, color: p.quoteText),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        context.english
                            ? 'Focus mode · $count chars · $paras paragraphs · ~$mins min read'
                            : '专注写作 · $count 字 · $paras 段 · 约 $mins 分钟阅读',
                        style: TextStyle(fontSize: 12, color: p.quoteText),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    GestureDetector(
                      onTap: _toggleFocusMode,
                      child: Text(
                        context.tr('退出专注'),
                        style: TextStyle(
                          fontSize: 12,
                          color: p.isDark ? const Color(0xFFD1AF85) : p.titleBarColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 225),
          reverseDuration: const Duration(milliseconds: 175),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, progress) => SizeTransition(
            sizeFactor: progress,
            alignment: Alignment.topCenter,
            child: FadeTransition(opacity: progress, child: child),
          ),
          child: _aiTopicInputOpen && _aiFeature != null
              ? SmartisanAiInlineInputBar(
                  isDark: isDark,
                  initialValue: _aiTopic ?? '',
                  hintText: context.english ? 'Enter a topic' : aiTopicHintFor(_aiFeature!.id),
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
              : !showQuickBar
              ? null
              : TextFieldTapRegion(
                  child: ListenableBuilder(
                    listenable: Listenable.merge([_checklistCtrl, _outlineCtrl]),
                    builder: (_, _) => FormatToolbar(
                      onTogglePreview: _formatMode == EditorFormatMode.markdown
                          ? _toggleMarkdownLivePreview
                          : null,
                      previewVisible: _livePreview,
                      compactPreview: compactPreview,
                      structuredItems: _buildStructuredToolbarItems(),
                      isDark: isDark,
                      mode: _formatMode,
                      enabled:
                          !compactPreview &&
                          !_blocks.any((b) => b.captionFocusNode?.hasFocus ?? false),
                      active: {
                        if (_barHeading) 'header',
                        if (_barCenter) 'center',
                        if (_barBullet) 'list',
                        if (_barBold) 'bold',
                        if (_barQuote) 'quote',
                        if (_barTodo) 'gtask',
                      },
                      onHeading: _formatMode == EditorFormatMode.richText
                          ? () => _toggleRichBlockKind(RichBlockKind.heading)
                          : () => _toggleMdLinePrefix('# '),
                      onCenter: _formatMode == EditorFormatMode.richText
                          ? _toggleRichCenter
                          : _toggleMdCenter,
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
                  ),
                ),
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
          _mdCtrl!.plain = _formatMode == EditorFormatMode.plain;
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
            body: AnimatedBuilder(
              animation: _deleteAnimCtrl,
              child: _buildBodyColumn(p),
              builder: (_, content) => SmartisanWoodBackground(
                isDark: p.isDark,
                showBarShadow: _deleteAnimCtrl.isDismissed,
                child: content!,
              ),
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
              context.tr('此便签的文字已加密'),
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

  EditorPaper _paper(SmartisanPalette p) => EditorPaper(
    style: _effectivePaper,
    dark: p.isDark,
    lineHeight: _ruledLineHeight,
    ruled: !_readingMarkdown && !_isCompactMarkdownPreview,
  );

  bool get _readingMarkdown =>
      _formatMode == EditorFormatMode.markdown && !_editing && (_mdCtrl?.text.isNotEmpty ?? false);

  Widget _buildEmptyPaperPlaceholder(SmartisanPalette p) => ClipRect(
    child: Stack(
      children: [
        Positioned(
          left: -2,
          right: -2,
          top: 0,
          bottom: 0,
          child: DecoratedBox(decoration: _paper(p)),
        ),
      ],
    ),
  );

  String _formatSmartisanHeaderTime(DateTime dt) {
    final local = dt.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = DateTime(local.year, local.month, local.day);
    final diffDays = today.difference(date).inDays;
    if (context.english) return DateFormat('MMM d, yyyy · HH:mm', 'en').format(local);
    final hm = DateFormat('HH:mm').format(local);
    if (diffDays == 0) return '今天 $hm';
    if (diffDays == 1) return '昨天 $hm';
    if (local.year == now.year) return '${local.month}月${local.day}日 $hm';
    return '${local.year}年${local.month}月${local.day}日 $hm';
  }

  Widget _buildAuthenticPaperSheet(SmartisanPalette p, NoteDetailModel note) =>
      LayoutBuilder(builder: (_, box) => _paperContents(p, note, box.maxHeight));

  Widget _paperContents(SmartisanPalette p, NoteDetailModel note, double height) {
    final isDark = p.isDark;
    final folder = widget.controller.folders.where((f) => f.id == note.folderId).firstOrNull;
    final folderName = folder?.name ?? context.tr('全部便签');
    final folderAssetPrefix = folder != null ? 'detail_button_document' : 'detail_button_all';

    final timeStr = _formatSmartisanHeaderTime(note.updatedAt);
    final lineH = _ruledLineHeight;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final aiTextColor = isDark ? const Color(0xFFD89242) : const Color(0xFFC27B2B);
    final showTopicAction =
        (_aiFeature?.needsTopicAlways ?? false) || (_aiTopic?.isNotEmpty ?? false);
    final showTopSplitPreview =
        _formatMode == EditorFormatMode.markdown &&
        !_isCompactPreviewWidth &&
        !_isSideBySidePreviewWidth;
    final showSidePreview =
        _formatMode == EditorFormatMode.markdown &&
        _editing &&
        _livePreview &&
        !_aiPanelActive &&
        !_aiTopicInputOpen &&
        _isSideBySidePreviewWidth;

    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            left: -2,
            right: -2,
            top: 0,
            bottom: 0,
            child: Column(
              children: [
                if (_findOpen)
                  EditorFindBar(
                    palette: p,
                    findController: _findCtrl,
                    replaceController: _replaceCtrl,
                    matchCount: _findMatches.length,
                    activeMatchIndex: _activeFindIndex,
                    readOnly: !_canEditBody,
                    onQueryChanged: (q) => _recomputeFindMatches(q, jump: true),
                    onPrevious: () => _stepFindMatch(-1),
                    onNext: () => _stepFindMatch(1),
                    onReplaceOne: _replaceCurrentFindMatch,
                    onReplaceAll: _replaceAllFindMatches,
                    onClose: _toggleFindBar,
                  ),
                if (_conflictPartner != null && !note.isLocked && note.deletedAt == null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF33291E) : const Color(0xFFFDF2DF),
                      border: Border(bottom: BorderSide(color: p.dividerDark, width: .6)),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.compare_arrows_rounded,
                          size: 16,
                          color: isDark ? const Color(0xFFE6B566) : const Color(0xFFB56E18),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            context.tr('检测到同步冲突副本，可对比合并两版内容'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, color: p.pullRefreshText),
                          ),
                        ),
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: _openConflictMergeFlow,
                          child: Text(
                            context.tr('对比合并'),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: isDark ? const Color(0xFFE6B566) : const Color(0xFFB56E18),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (showTopSplitPreview)
                  AnimatedSize(
                    duration: const Duration(milliseconds: 190),
                    alignment: Alignment.topCenter,
                    curve: Curves.easeOutCubic,
                    child: !_editing || !_livePreview || _aiPanelActive || _aiTopicInputOpen
                        ? const SizedBox.shrink()
                        : SizedBox(
                            width: double.infinity,
                            height: (height * .38).clamp(0.0, 290.0),
                            child: LiveMarkdownPane(
                              key: ObjectKey(_mdCtrl),
                              controller: _mdCtrl!,
                              palette: p,
                              scale: widget.controller.fontScale,
                              attachment: _core.cachedAttachmentPath,
                              onTapWikiLink: _openOrCreateWikiLink,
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
                            context.tr(_aiError!),
                            style: TextStyle(color: p.warningRed, fontSize: 12.5, height: 1.4),
                          ),
                        ),
                        const SizedBox(width: 10),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _startInlineAiGeneration,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: p.warningRed.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              context.tr('重试'),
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
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: Stack(
                          children: [
                      LayoutBuilder(
                        builder: (ctx, box) {
                          final minH = box.maxHeight.clamp(90.0, double.infinity);
                          return SingleChildScrollView(
                            controller: _editorScrollCtrl,
                            physics: const BouncingScrollPhysics(
                              parent: AlwaysScrollableScrollPhysics(),
                            ),
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: RepaintBoundary(
                                    child: DecoratedBox(decoration: _paper(p)),
                                  ),
                                ),
                                Positioned.fill(
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTapUp: _aiPanelActive ? null : _onPaperTap,
                                  ),
                                ),
                                ConstrainedBox(
                                  constraints: BoxConstraints(minHeight: minH),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      SizedBox(
                                        height: SmartisanMetrics.detailHeaderHeight,
                                        child: Padding(
                                          padding: const EdgeInsets.fromLTRB(33, 0, 10, 0),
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
                                              const SizedBox(width: 6),
                                              Expanded(
                                                child: SizedBox(
                                                  key: const ValueKey('editor_meta'),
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
                                                                  fontSize: 11.0,
                                                                  color: p.detailTimeText,
                                                                  fontFeatures: const [
                                                                    FontFeature.tabularFigures(),
                                                                  ],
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
                                              Tooltip(
                                                message: context.tr('更多操作（时光机 / 私密加密 / 置顶）'),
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
                                                                color: note.isLocked
                                                                    ? p.warningRed
                                                                    : p.favStar,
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
                                              if (_formatMode == EditorFormatMode.markdown &&
                                                  !_editing &&
                                                  _canEditBody)
                                                IconButton(
                                                  tooltip: context.english
                                                      ? 'Edit Markdown'
                                                      : '编辑 Markdown',
                                                  icon: Icon(
                                                    Icons.edit_outlined,
                                                    size: 17,
                                                    color: p.folderText,
                                                  ),
                                                  constraints: const BoxConstraints.tightFor(
                                                    width: 30,
                                                    height: 34,
                                                  ),
                                                  padding: EdgeInsets.zero,
                                                  onPressed: () => _editMarkdown(
                                                    _mdCtrl!.selection.isValid
                                                        ? _mdCtrl!.selection.extentOffset
                                                        : _mdCtrl!.text.length,
                                                  ),
                                                ),
                                              StarBounceButton(
                                                starred: note.isStarred,
                                                isDark: isDark,
                                                useDetailIcon: true,
                                                size: 26,
                                                onTap: () async {
                                                  if (!await _flushSave() || !mounted) return;
                                                  final updated = await _core.updateNote(
                                                    note.id,
                                                    isStarred: !note.isStarred,
                                                  );
                                                  if (mounted) setState(() => _note = updated);
                                                  widget.controller.scheduleAutoSync();
                                                  await widget.controller.refreshAll();
                                                },
                                              ),
                                              const SizedBox(width: 4),
                                              _FormatMenuButton(
                                                key: _modeBtnKey,
                                                mode: _formatMode,
                                                dark: isDark,
                                                onPressed: _showAnchoredFormatPopover,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      KeyedSubtree(
                                        key: _bodyKey,
                                        child: switch (_formatMode) {
                                          EditorFormatMode.richText => _buildWysiwygBlocks(
                                            p,
                                            note.deletedAt != null || _aiPanelActive,
                                            lineH,
                                          ),
                                          EditorFormatMode.checklist => Column(
                                            crossAxisAlignment: CrossAxisAlignment.stretch,
                                            children: [
                                              SmartisanChecklistEditor(
                                                key: ValueKey('checklist_${note.id}'),
                                                controller: _checklistCtrl,
                                                markdown: _mdCtrl?.text ?? note.content,
                                                palette: p,
                                                fontScale: widget.controller.fontScale,
                                                readOnly: note.deletedAt != null || _aiPanelActive,
                                                onChanged: _onStructuredModeChanged,
                                                onStructuralChanged: (v) =>
                                                    _onStructuredModeChanged(v, forceSnapshot: true),
                                                onFocusChanged: _onStructuredFocusChanged,
                                                onEditingStarted: () {
                                                  if (!_editing) {
                                                    setState(() => _editing = true);
                                                    _syncHandleBarState();
                                                  }
                                                },
                                              ),
                                              if (_liveAttachmentHashes(note) case final liveHashes
                                                  when liveHashes.isNotEmpty)
                                                Padding(
                                                  padding: const EdgeInsets.fromLTRB(
                                                    2 + SmartisanMetrics.detailPaddingLeft,
                                                    14,
                                                    2 + SmartisanMetrics.detailPaddingRight,
                                                    0,
                                                  ),
                                                  child: Column(
                                                    children: [
                                                      for (final hash in liveHashes)
                                                        _SmartisanSimpleImageCard(
                                                          path: _core.cachedAttachmentPath(hash),
                                                          imageSize:
                                                              _imageSizes[_core.cachedAttachmentPath(hash)],
                                                          isDark: p.isDark,
                                                          onDelete: note.deletedAt != null || _aiPanelActive
                                                              ? null
                                                              : () => _removeAttachmentFromMd(hash),
                                                        ),
                                                    ],
                                                  ),
                                                ),
                                            ],
                                          ),
                                          EditorFormatMode.outline => Column(
                                            crossAxisAlignment: CrossAxisAlignment.stretch,
                                            children: [
                                              SmartisanOutlineEditor(
                                                key: ValueKey('outline_${note.id}'),
                                                controller: _outlineCtrl,
                                                markdown: _mdCtrl?.text ?? note.content,
                                                palette: p,
                                                fontScale: widget.controller.fontScale,
                                                readOnly: note.deletedAt != null || _aiPanelActive,
                                                onChanged: _onStructuredModeChanged,
                                                onStructuralChanged: (v) =>
                                                    _onStructuredModeChanged(v, forceSnapshot: true),
                                                onFocusChanged: _onStructuredFocusChanged,
                                                onEditingStarted: () {
                                                  if (!_editing) {
                                                    setState(() => _editing = true);
                                                    _syncHandleBarState();
                                                  }
                                                },
                                              ),
                                              if (_liveAttachmentHashes(note) case final liveHashes
                                                  when liveHashes.isNotEmpty)
                                                Padding(
                                                  padding: const EdgeInsets.fromLTRB(
                                                    2 + SmartisanMetrics.detailPaddingLeft,
                                                    14,
                                                    2 + SmartisanMetrics.detailPaddingRight,
                                                    0,
                                                  ),
                                                  child: Column(
                                                    children: [
                                                      for (final hash in liveHashes)
                                                        _SmartisanSimpleImageCard(
                                                          path: _core.cachedAttachmentPath(hash),
                                                          imageSize:
                                                              _imageSizes[_core.cachedAttachmentPath(hash)],
                                                          isDark: p.isDark,
                                                          onDelete: note.deletedAt != null || _aiPanelActive
                                                              ? null
                                                              : () => _removeAttachmentFromMd(hash),
                                                        ),
                                                    ],
                                                  ),
                                                ),
                                            ],
                                          ),
                                          _ => _buildMarkdownOrPlainEditor(p, note, lineH),
                                        },
                                      ),
                                      if (!_aiPanelActive && _backlinks.isNotEmpty)
                                        BacklinksPanel(
                                          palette: p,
                                          backlinks: _backlinks,
                                          onOpenNote: widget.onOpenLinkedNote,
                                        ),
                                      if (_aiPanelActive) _buildInlineAiSection(p, aiTextColor),
                                      SizedBox(
                                        height: _aiPanelActive
                                            ? 92 + bottomInset
                                            : lineH * 2 + bottomInset,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                      if (_importingPhotos)
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: LinearProgressIndicator(
                            minHeight: 2,
                            color: p.cursorColor,
                            backgroundColor: Colors.transparent,
                          ),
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
                if (showSidePreview)
                  Expanded(
                    child: LiveMarkdownPane(
                      key: ObjectKey(_mdCtrl),
                      controller: _mdCtrl!,
                      palette: p,
                      scale: widget.controller.fontScale,
                      attachment: _core.cachedAttachmentPath,
                      onTapWikiLink: _openOrCreateWikiLink,
                      sideBySide: true,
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
        ? '${context.tr(feat.label)} · ${context.tr(_aiToneLabel!)}'
        : context.tr(feat.label);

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
                  context.english
                      ? 'AI · $title'
                      : _aiStreaming
                      ? 'AI 助手 · $title（生成中…）'
                      : 'AI 助手 · $title',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: aiTextColor),
                ),
                const Spacer(),
                if (_aiTopic != null && _aiTopic!.isNotEmpty)
                  Flexible(
                    child: Text(
                      context.english ? 'Topic: $_aiTopic' : '主题：$_aiTopic',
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
                  context.tr('正在构思内容…'),
                  style: TextStyle(color: aiTextColor.withValues(alpha: 0.82), fontSize: 14.5),
                ),
              ],
            )
          else if (_aiNeedsConfig)
            Text(
              context.tr('尚未配置 AI。可以使用本机 Ollama，或自行填写兼容接口。调用时会发送选中文字，未选中时会发送当前正文。'),
              style: TextStyle(color: p.quoteText, fontSize: 13.5, height: 1.65),
            )
          else if (_aiError == null)
            Text(
              context.english
                  ? 'Generate sends the selection or current note to ${Uri.tryParse(widget.controller.activeAiProfile.baseUrl)?.host}.'
                  : '点击「生成」后，会将选中文字或当前正文发送至 ${Uri.tryParse(widget.controller.activeAiProfile.baseUrl)?.host ?? "已配置的接口"}。',
              style: TextStyle(color: p.quoteText, fontSize: 13.5, height: 1.65),
            ),
          if (_aiOutput.isNotEmpty) ...[
            if (!_aiStreaming && _aiError == null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: Image(image: aiAsset('icon_ai_knowledgebase', p.isDark), width: 20),
                  onPressed: () => _openAiDialogue(
                    source: _aiSelectedText,
                    replaceSelection: _replaceAiSelection,
                    initial: (question: [title, ?_aiTopic].join(' · '), answer: _aiOutput),
                  ),
                  label: Text(context.tr('继续追问'), style: TextStyle(color: aiTextColor)),
                ),
              ),
            const SizedBox(height: 8),
            Text(
              context.tr('以上内容由 AI 生成，请谨慎参考和使用'),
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
        final ctrl = b.textCtrl;
        if (ctrl != null) {
          total += countVisibleNoteChars(ctrl.text);
        }
      }
      return total;
    }
    final raw = _mdCtrl?.text ?? '';
    return countVisibleNoteChars(
      raw,
      stripStructuredPrefixes:
          _formatMode == EditorFormatMode.checklist || _formatMode == EditorFormatMode.outline,
      stripMarkdownTags: _formatMode == EditorFormatMode.markdown,
    );
  }

  void _startImageDrag(RichBlockNode block, Offset pointer) {
    final context = _blocksKey.currentContext;
    if (context == null || !_blocks.contains(block)) return;
    _unfocusAll();
    HapticFeedback.mediumImpact();
    _draggingImageBlockId = block.id;
    _imageAutoScroll = EdgeDraggingAutoScroller(
      Scrollable.of(context),
      velocityScalar: 9,
      onScrollViewScrolled: () {
        final point = _imagePointer;
        if (mounted && point != null) _updateImageDrag(point);
      },
    );
    _updateImageDrag(pointer);
  }

  void _updateImageDrag(Offset pointer) {
    final column = _blocksKey.currentContext?.findRenderObject() as RenderFlex?;
    if (column == null || !column.hasSize || _draggingImageBlockId == null) return;
    _imagePointer = pointer;
    final local = column.globalToLocal(pointer);
    var index = 0;
    var y = 0.0;
    for (var child = column.firstChild; child != null; child = column.childAfter(child)) {
      if (local.dy < y + child.size.height / 2) break;
      y += child.size.height;
      index++;
    }
    if (index != _imageDropIndex && _imageDropIndex != null) HapticFeedback.selectionClick();
    setState(() {
      _imageDropIndex = index;
      _imageDropY = y;
      _imagePreviewOffset = local;
    });
    _imageAutoScroll?.startAutoScrollIfNecessary(
      Rect.fromCenter(center: pointer, width: 1, height: 84),
    );
  }

  void _endImageDrag([RichBlockNode? block]) {
    if (_draggingImageBlockId == null) return;
    final target = _imageDropIndex;
    _imageAutoScroll?.stopAutoScroll();
    _imageAutoScroll = null;
    _imagePointer = null;
    _imagePreviewOffset = null;
    _imageDropIndex = null;
    _imageDropY = null;
    _draggingImageBlockId = null;
    if (block != null && target != null) _moveImageBlockTo(block, target);
    if (mounted) setState(() {});
  }

  Widget _buildWysiwygBlocks(SmartisanPalette p, bool readOnly, double lineH) {
    final moving = _draggingImageBlockId == null
        ? null
        : _blocks.where((b) => b.id == _draggingImageBlockId).firstOrNull;
    final path = moving?.imageHash != null ? _core.cachedAttachmentPath(moving!.imageHash!) : null;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Column(
          key: _blocksKey,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final block in _blocks)
              ColoredBox(
                key: ValueKey(block.id),
                color: _documentSelection != null && _documentSelection != block
                    ? p.selectionBg
                    : Colors.transparent,
                child: _buildSingleWysiwygBlock(
                  block,
                  palette: p,
                  readOnly: readOnly,
                  lineH: lineH,
                ),
              ),
          ],
        ),
        if (_imageDropY case final y?)
          Positioned(
            left: 33,
            right: 11,
            top: y - 11.5,
            child: IgnorePointer(
              child: Center(
                child: Image(
                  image: editorImage('rtf_picture_location', p.isDark),
                  width: 82,
                  height: 23,
                ),
              ),
            ),
          ),
        if (_imagePreviewOffset != null && path != null)
          Positioned(
            left: (_imagePreviewOffset!.dx - 90).clamp(0, double.infinity),
            top: _imagePreviewOffset!.dy - 88,
            child: IgnorePointer(
              child: Transform.rotate(
                angle: -.045,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(3),
                    color: p.isDark ? const Color(0xff393639) : Colors.white,
                    boxShadow: const [
                      BoxShadow(color: Colors.black38, offset: Offset(0, 7), blurRadius: 12),
                    ],
                  ),
                  child: Image.file(
                    File(path),
                    width: 92,
                    height: 72,
                    fit: BoxFit.contain,
                    cacheWidth: 184,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildSingleWysiwygBlock(
    RichBlockNode block, {
    required SmartisanPalette palette,
    required bool readOnly,
    required double lineH,
  }) {
    if (block.kind == RichBlockKind.divider) {
      return SizedBox(
        key: ValueKey(block.id),
        height: lineH,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(38, 0, 18, 0),
          child: Center(child: Container(height: 0.9, color: palette.dividerDark)),
        ),
      );
    }

    if (block.kind == RichBlockKind.code) {
      final ctrl = block.textCtrl!;
      final focus = block.focusNode!;
      return Padding(
        key: ValueKey(block.id),
        padding: const EdgeInsets.fromLTRB(33, 6, 14, 6),
        child: Container(
          decoration: BoxDecoration(
            color: palette.bodyText.withValues(alpha: palette.isDark ? .08 : .05),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: palette.dividerDark, width: .6),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
                child: Row(
                  children: [
                    Text(
                      (block.codeLanguage.isEmpty ? 'CODE' : block.codeLanguage).toUpperCase(),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: palette.quoteText,
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      onTap: () async {
                        await Clipboard.setData(ClipboardData(text: ctrl.text));
                        if (mounted) showSmartisanToast(context, '已复制代码');
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        child: Text(
                          context.tr('复制'),
                          style: TextStyle(fontSize: 11, color: palette.quoteText),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: palette.dividerDark.withValues(alpha: .6)),
              Padding(
                padding: const EdgeInsets.all(10),
                child: TextField(
                  controller: ctrl,
                  focusNode: focus,
                  readOnly: readOnly,
                  maxLines: null,
                  style: ctrl.resolveBaseStyle(),
                  cursorColor: palette.cursorColor,
                  onChanged: (v) => _onBlockTextChanged(block, v),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    isCollapsed: true,
                    hintText: context.tr('输入代码…'),
                    hintStyle: TextStyle(color: palette.timeText.withValues(alpha: .5)),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (block.kind == RichBlockKind.toggle) {
      final ctrl = block.textCtrl!;
      final focus = block.focusNode!;
      final bodyCtrl = block.toggleBodyCtrl ??= TextEditingController(text: block.toggleBody);
      final bodyFocus = block.toggleBodyFocusNode ??= FocusNode();
      return Padding(
        key: ValueKey(block.id),
        padding: const EdgeInsets.fromLTRB(30, 4, 14, 4),
        child: Container(
          decoration: BoxDecoration(
            color: palette.bodyText.withValues(alpha: palette.isDark ? .05 : .03),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: palette.dividerDark, width: .6),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconButton(
                    icon: Icon(
                      block.toggleExpanded
                          ? Icons.arrow_drop_down_rounded
                          : Icons.arrow_right_rounded,
                      size: 20,
                      color: palette.quoteText,
                    ),
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints.tightFor(width: 30, height: 34),
                    padding: EdgeInsets.zero,
                    onPressed: () => setState(() => block.toggleExpanded = !block.toggleExpanded),
                  ),
                  Expanded(
                    child: TextField(
                      controller: ctrl,
                      focusNode: focus,
                      readOnly: readOnly,
                      maxLines: 1,
                      style: ctrl.resolveBaseStyle(),
                      cursorColor: palette.cursorColor,
                      onChanged: (v) => _onBlockTextChanged(block, v),
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        isDense: true,
                        hintText: context.tr('折叠标题'),
                      ),
                    ),
                  ),
                ],
              ),
              if (block.toggleExpanded)
                Padding(
                  padding: const EdgeInsets.fromLTRB(30, 0, 12, 10),
                  child: TextField(
                    controller: bodyCtrl,
                    focusNode: bodyFocus,
                    readOnly: readOnly,
                    maxLines: null,
                    style: TextStyle(
                      color: palette.bodyText,
                      fontSize: SmartisanMetrics.detailBodySize * widget.controller.fontScale,
                      height: 1.55,
                    ),
                    cursorColor: palette.cursorColor,
                    onChanged: (v) {
                      block.toggleBody = v;
                      _markDirtyAndSnapshot(forceSnapshot: false);
                    },
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      isCollapsed: true,
                      hintText: context.tr('输入折叠内容…'),
                      hintStyle: TextStyle(color: palette.timeText.withValues(alpha: .5)),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    if (block.kind == RichBlockKind.image && block.imageHash != null) {
      final isDragging = _draggingImageBlockId == block.id;
      final path = _core.cachedAttachmentPath(block.imageHash!);
      return AnimatedOpacity(
        key: ValueKey(block.id),
        duration: const Duration(milliseconds: 150),
        opacity: isDragging ? .38 : 1,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(27, 2, 7, 2),
          child: _SmartisanImageBlockCard(
            path: path,
            imageSize: _imageSizes[path],
            lineHeight: lineH,
            isDark: palette.isDark,
            palette: palette,
            captionCtrl: block.captionCtrl!,
            captionFocusNode: block.captionFocusNode!,
            showCaptionField: block.showCaptionField,
            readOnly: readOnly,
            canReorder: !readOnly && _blocks.length > 1,
            onToggleCaption: () {
              if (block.showCaptionField && block.captionCtrl!.text.isEmpty) {
                block.captionFocusNode?.unfocus();
                setState(() => block.showCaptionField = false);
              } else {
                setState(() => block.showCaptionField = true);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && _blocks.contains(block)) block.captionFocusNode?.requestFocus();
                });
              }
            },
            onCaptionChanged: (v) {
              block.imageCaption = v;
              _markDirtyAndSnapshot(forceSnapshot: false);
            },
            onSelect: _unfocusAll,
            onEdit: (path) => _editImageBlock(block, path),
            onDownload: (path) => _downloadAttachmentImage(path),
            onOcr: !readOnly && path != null && widget.controller.hasAiConfigured
                ? () => _ocrImageBlock(block, path)
                : null,
            onDelete: () async {
              _unfocusAll();
              final confirm = await showSmartisanDialog(
                context: context,
                isDark: palette.isDark,
                title: '删除这张图片？',
                cancelText: '取消',
                confirmText: '删除',
                destructive: true,
              );
              if (mounted && confirm == true) _removeImageBlock(block);
            },
            onQuickMoveTap: () => _showQuickImageMoveMenu(block),
            onDragStart: (position) => _startImageDrag(block, position),
            onDragUpdate: _updateImageDrag,
            onDragEnd: () => _endImageDrag(block),
            onDragCancel: _endImageDrag,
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
      contextMenuBuilder: (_, state) => _selectionToolbar(state, block),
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
      onTap: readOnly
          ? null
          : () {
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

    final leading = switch (block.kind) {
      RichBlockKind.todo => Semantics(
        checked: block.checked,
        label: '完成待办事项',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: readOnly ? null : () => _toggleRichTodoChecked(block),
          child: Center(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              switchInCurve: Curves.easeOutBack,
              transitionBuilder: (child, animation) =>
                  ScaleTransition(scale: animation, child: child),
              child: Image(
                key: ValueKey(block.checked),
                image: editorImage(block.checked ? 'todo_checked' : 'todo_notCheck', false),
                width: 15,
                height: 15,
                color: (!block.checked && palette.isDark) ? const Color(0xFF9A9188) : null,
              ),
            ),
          ),
        ),
      ),
      RichBlockKind.bullet => Center(
        child: Image(
          image: editorImage('rtf_dot', false),
          width: 4,
          height: 4,
          color: palette.isDark ? palette.quoteText : null,
        ),
      ),
      RichBlockKind.ordered => Center(
        child: Text(
          '${_orderedNumberFor(block)}.',
          style: TextStyle(
            color: palette.quoteText,
            fontSize: 13.5 * widget.controller.fontScale,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
      RichBlockKind.quote => Center(
        child: Image(
          image: editorImage('rtf_top_quote', false),
          width: 10,
          height: 9,
          color: palette.isDark ? palette.quoteText : null,
        ),
      ),
      _ => null,
    };
    return Padding(
      key: ValueKey(block.id),
      padding: EdgeInsets.fromLTRB(
        2 + SmartisanMetrics.detailPaddingLeft + block.indent * 20.0,
        0,
        2 + SmartisanMetrics.detailPaddingRight,
        0,
      ),
      child: Stack(
        children: [
          Padding(
            padding: EdgeInsets.only(left: leading == null ? 0 : 27),
            child: Actions(
              actions: {
                if (_blocks.length > 1)
                  SelectAllTextIntent: CallbackAction<SelectAllTextIntent>(
                    onInvoke: (_) {
                      _selectDocument(block);
                      return null;
                    },
                  ),
                if (_documentSelection == block) ...{
                  CopySelectionTextIntent: CallbackAction<CopySelectionTextIntent>(
                    onInvoke: (intent) => _copyDocument(cut: intent.collapseSelection),
                  ),
                  PasteTextIntent: CallbackAction<PasteTextIntent>(
                    onInvoke: (_) => _pasteDocument(),
                  ),
                },
              },
              child: textField,
            ),
          ),
          if (block.kind == RichBlockKind.quote)
            Positioned(
              left: 12,
              top: lineH * .5 + 9,
              bottom: 6,
              width: 3,
              child: Image(
                image: editorImage('rtf_line_quote', false),
                fit: BoxFit.fill,
                color: palette.isDark ? palette.quoteText : null,
              ),
            ),

          if (leading != null) SizedBox(width: 27, height: lineH, child: leading),
        ],
      ),
    );
  }

  Widget _buildMarkdownOrPlainEditor(SmartisanPalette p, NoteDetailModel note, double lineH) {
    final ctrl = _mdCtrl!;
    final isPlain = _formatMode == EditorFormatMode.plain;
    final showPreview = _readingMarkdown || _isCompactMarkdownPreview;
    final bodySize = SmartisanMetrics.detailBodySize * widget.controller.fontScale;
    final lineRatio = lineH / bodySize;

    final Widget child = showPreview
        ? Padding(
            key: ValueKey('md_preview_${note.id}'),
            padding: const EdgeInsets.fromLTRB(33, 7, 17, 6),
            child: NoteMarkdownPreview(
              source: ctrl.text,
              palette: p,
              scale: widget.controller.fontScale,
              attachment: _core.cachedAttachmentPath,
              onEdit: _canEditBody
                  ? (offset) {
                      if (_livePreview) setState(() => _livePreview = false);
                      _editMarkdown(offset);
                    }
                  : null,
              onTapWikiLink: _openOrCreateWikiLink,
            ),
          )
        : Padding(
            key: ValueKey('md_source_${note.id}'),
            padding: const EdgeInsets.fromLTRB(
              2 + SmartisanMetrics.detailPaddingLeft,
              0,
              2 + SmartisanMetrics.detailPaddingRight,
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: ctrl,
                  contextMenuBuilder: (_, state) => _selectionToolbar(state),
                  focusNode: _mdFocusNode,
                  readOnly: note.deletedAt != null || _aiPanelActive,
                  maxLines: null,
                  keyboardType: TextInputType.multiline,
                  cursorColor: p.cursorColor,
                  cursorWidth: 2.0,
                  cursorHeight: bodySize * 1.28,
                  onTap: note.deletedAt != null || _aiPanelActive
                      ? null
                      : () {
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
                      ? TextStyle(color: p.bodyText, fontSize: bodySize, height: lineRatio)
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
                      path: _core.cachedAttachmentPath(hash),
                      imageSize: _imageSizes[_core.cachedAttachmentPath(hash)],
                      isDark: p.isDark,
                      onDelete: note.deletedAt != null || _aiPanelActive
                          ? null
                          : () => _removeAttachmentFromMd(hash),
                    ),
                ],
              ],
            ),
          );

    if (isPlain) return child;
    return AnimatedSwitcher(
      duration: SmartisanMotion.navTransit,
      switchInCurve: SmartisanMotion.decelerateQuint,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (currentChild, previousChildren) => Stack(
        alignment: Alignment.topLeft,
        children: [...previousChildren, ?currentChild],
      ),
      child: child,
    );
  }

  int _orderedNumberFor(RichBlockNode block) {
    final idx = _blocks.indexOf(block);
    if (idx < 0) return 1;
    var count = 1;
    for (var i = idx - 1; i >= 0; i--) {
      if (_blocks[i].kind != RichBlockKind.ordered) break;
      if (_blocks[i].indent == block.indent) count++;
    }
    return count;
  }
}

// Keep the editor and its scroll offset mounted throughout the throw. A stable
// repaint boundary also avoids rasterizing every text field at each scale.
class _DeletePaperTransition extends StatelessWidget {
  const _DeletePaperTransition({required this.animation, required this.child});
  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 820;
    return LayoutBuilder(
      builder: (context, box) {
        final center = box.biggest.center(Offset.zero);
        final targetX = box.maxWidth - 76;
        final endScale = (32 / box.maxHeight).clamp(0.0, wide ? .055 : .06);
        return AnimatedBuilder(
          animation: animation,
          child: RepaintBoundary(child: child),
          builder: (context, paper) {
            final progress = animation.value;
            // Settle into the bin with decreasing speed. Keep the last part
            // of the travel visible instead of ending the x motion early.
            final move = const Cubic(.28, .04, .23, 1).transform(progress);
            final shrink = const Cubic(.36, .03, .23, 1).transform(progress);
            final tilt = const Interval(0, .64, curve: Curves.easeOut).transform(progress);
            final finish = const Interval(
              .58,
              1,
              curve: Cubic(.23, .04, .27, 1),
            ).transform(progress);
            final fade = const Interval(.74, 1, curve: Curves.easeInOut).transform(progress);
            final scale = 1 - (1 - endScale) * shrink;
            final angle = (wide ? -.10 : -.05) * tilt;
            // Keep the upper corner below the bar until the folded sheet fits the bin.
            final top = center.dx * angle.abs() * scale;
            final offset = Offset(
              (targetX - center.dx) * move - 22 * 4 * move * (1 - move),
              center.dy * (scale - 1) +
                  top * (1 - finish) -
                  (SmartisanMetrics.titleBarHeight / 2 + center.dy * endScale) * finish,
            );
            return IgnorePointer(
              ignoring: progress != 0,
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..translateByDouble(offset.dx, offset.dy, 0, 1)
                  ..rotateZ(angle)
                  ..scaleByDouble(scale, scale, 1, 1),
                child: Opacity(opacity: 1 - fade, child: paper),
              ),
            );
          },
        );
      },
    );
  }
}

class _FormatMenuButton extends StatefulWidget {
  const _FormatMenuButton({
    super.key,
    required this.mode,
    required this.dark,
    required this.onPressed,
  });

  final EditorFormatMode mode;
  final bool dark;
  final VoidCallback onPressed;

  @override
  State<_FormatMenuButton> createState() => _FormatMenuButtonState();
}

class _FormatMenuButtonState extends State<_FormatMenuButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final icon = switch (widget.mode) {
      EditorFormatMode.plain => 'style_icon_full',
      EditorFormatMode.markdown => 'md_active',
      EditorFormatMode.richText => 'icon_detail_mode_rtf',
      EditorFormatMode.checklist => null,
      EditorFormatMode.outline => null,
    };
    final vectorIcon = switch (widget.mode) {
      EditorFormatMode.checklist => Icons.checklist_rounded,
      EditorFormatMode.outline => Icons.account_tree_outlined,
      _ => null,
    };
    return Tooltip(
      message: context.tr('排版模式'),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: widget.onPressed,
        child: SizedBox(
          height: 38,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null)
                Image(
                  image: editorImage(icon, widget.dark),
                  width: 28,
                  height: 17,
                  fit: BoxFit.contain,
                )
              else
                SizedBox(
                  width: 28,
                  height: 17,
                  child: Icon(
                    vectorIcon,
                    size: 15.5,
                    color: widget.dark ? const Color(0xFFB5A38D) : const Color(0xFF9C846B),
                  ),
                ),
              Image(
                image: editorImage(_down ? 'icon_arrows_press' : 'icon_arrows_normal', widget.dark),
                width: 24,
                height: 17,
                gaplessPlayback: true,
              ),
            ],
          ),
        ),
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
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Container(
          constraints: const BoxConstraints(minWidth: 64, maxWidth: 102),
          height: 19,
          padding: const EdgeInsets.fromLTRB(19.5, 0, 14.5, 0),
          decoration: BoxDecoration(
            image: DecorationImage(
              image: editorImage(key, widget.isDark),
              fit: BoxFit.fill,
              centerSlice: const Rect.fromLTRB(16, 5, 23, 12),
            ),
          ),
          child: Center(
            widthFactor: 1,
            child: Text(
              widget.label,
              textAlign: TextAlign.center,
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

  String? _iconKeyFor(EditorFormatMode mode) {
    switch (mode) {
      case EditorFormatMode.plain:
        return 'style_icon_full';
      case EditorFormatMode.richText:
        return 'style_icon_rich';
      case EditorFormatMode.markdown:
        return 'style_icon_markdown';
      case EditorFormatMode.checklist:
      case EditorFormatMode.outline:
        return null;
    }
  }

  IconData? _vectorIconFor(EditorFormatMode mode) {
    switch (mode) {
      case EditorFormatMode.checklist:
        return Icons.checklist_rounded;
      case EditorFormatMode.outline:
        return Icons.account_tree_outlined;
      default:
        return null;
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
              iconData: _vectorIconFor(modes[i]),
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
    this.iconKey,
    this.iconData,
    required this.label,
    required this.textColor,
    required this.onTap,
    this.checked = false,
  });

  final bool isDark;
  final String? iconKey;
  final IconData? iconData;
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
            if (widget.iconKey != null)
              Image(
                image: editorImage(widget.iconKey!, widget.isDark),
                width: 23,
                height: 17,
                fit: BoxFit.contain,
              )
            else
              SizedBox(
                width: 23,
                height: 17,
                child: Icon(
                  widget.iconData ?? Icons.notes_rounded,
                  size: 16,
                  color: widget.textColor,
                ),
              ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                context.tr(widget.label),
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
                image: editorImage('style_icon_selected', widget.isDark),
                width: 24,
                height: 24,
              ),
          ],
        ),
      ),
    );
  }
}

class _SmartisanImageBlockCard extends StatefulWidget {
  const _SmartisanImageBlockCard({
    required this.path,
    required this.isDark,
    required this.palette,
    required this.imageSize,
    required this.lineHeight,
    required this.captionCtrl,
    required this.captionFocusNode,
    required this.showCaptionField,
    required this.readOnly,
    required this.canReorder,
    required this.onSelect,
    required this.onDragCancel,
    required this.onToggleCaption,
    required this.onCaptionChanged,
    required this.onEdit,
    required this.onDownload,
    this.onOcr,
    required this.onDelete,
    required this.onQuickMoveTap,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
  });

  final String? path;
  final bool isDark;
  final SmartisanPalette palette;
  final Size? imageSize;
  final double lineHeight;
  final TextEditingController captionCtrl;
  final FocusNode captionFocusNode;
  final bool showCaptionField;
  final bool readOnly;
  final bool canReorder;
  final VoidCallback onSelect;
  final VoidCallback onDragCancel;
  final VoidCallback onToggleCaption;
  final ValueChanged<String> onCaptionChanged;
  final ValueChanged<String> onEdit;
  final ValueChanged<String> onDownload;
  final VoidCallback? onOcr;
  final VoidCallback onDelete;
  final VoidCallback onQuickMoveTap;
  final ValueChanged<Offset> onDragStart;
  final ValueChanged<Offset> onDragUpdate;
  final VoidCallback onDragEnd;

  @override
  State<_SmartisanImageBlockCard> createState() => _SmartisanImageBlockCardState();
}

class _SmartisanImageBlockCardState extends State<_SmartisanImageBlockCard> {
  bool _expanded = false;

  void _openPreview(BuildContext context, String path) {
    widget.onSelect();
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.92),
      builder: (ctx) => GestureDetector(
        onTap: () => Navigator.pop(ctx),
        child: InteractiveViewer(
          maxScale: 6,
          child: Center(child: Image.file(File(path), fit: BoxFit.contain)),
        ),
      ),
    );
  }

  Widget _action(String asset, String tooltip, String label, VoidCallback onTap) {
    return Tooltip(
      message: context.tr(tooltip),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _expanded = false);
          onTap();
        },
        child: SizedBox(
          width: 44,
          height: 52,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Image(image: editorImage('btn_unbrella_$asset', false), width: 27, height: 27),
              const SizedBox(height: 2),
              Text(
                context.tr(label),
                style: const TextStyle(color: Colors.white, fontSize: 10, height: 1.15),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final path = widget.path;
    final palette = widget.palette;
    final isDark = widget.isDark;
    return TapRegion(
      onTapOutside: !_expanded ? null : (_) => setState(() => _expanded = false),
      child: Container(
        padding: const EdgeInsets.fromLTRB(7, 7, 7, 10),
        decoration: _imageFrame(isDark),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              children: [
                GestureDetector(
                  onTap: () {
                    if (!_expanded) widget.onSelect();
                    setState(() => _expanded = !_expanded);
                  },
                  onDoubleTap: path == null ? null : () => _openPreview(context, path),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2.5),
                    child: _InlinePhoto(
                      path: path,
                      imageSize: widget.imageSize,
                      isDark: isDark,
                      lineHeight: widget.lineHeight,
                    ),
                  ),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    ignoring: !_expanded,
                    child: AnimatedSlide(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      offset: _expanded ? Offset.zero : const Offset(0, -.35),
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 140),
                        opacity: _expanded ? 1 : 0,
                        child: Container(
                          height: 64,
                          padding: EdgeInsets.only(
                            left: 3,
                            right: widget.canReorder ? 46 : 3,
                            bottom: 10,
                          ),
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Colors.black54, Colors.black45, Colors.transparent],
                              stops: [0, .74, 1],
                            ),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (!widget.readOnly) ...[
                                  _action('delete', '删除图片', '删除', widget.onDelete),
                                  _action('edit', '图片说明', '说明', widget.onToggleCaption),
                                  if (path != null)
                                    _action('insert', '裁剪旋转', '裁剪', () => widget.onEdit(path)),
                                ],
                                if (path != null) ...[
                                  if (widget.onOcr != null)
                                    Tooltip(
                                      message: context.tr('识别图中文字'),
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () {
                                          HapticFeedback.selectionClick();
                                          setState(() => _expanded = false);
                                          widget.onOcr!();
                                        },
                                        child: SizedBox(
                                          width: 44,
                                          height: 52,
                                          child: Column(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            children: [
                                              const Icon(
                                                Icons.document_scanner_outlined,
                                                size: 22,
                                                color: Colors.white,
                                              ),
                                              const SizedBox(height: 3),
                                              Text(
                                                context.tr('识字'),
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 10,
                                                  height: 1.15,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  _action('save', '导出图片', '导出', () => widget.onDownload(path)),
                                  _action(
                                    'detail',
                                    '查看大图',
                                    '大图',
                                    () => _openPreview(context, path),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (widget.canReorder)
                  Positioned(
                    top: 0,
                    right: 0,
                    child: Tooltip(
                      message: context.tr('长按拖动或点击调整图片位置'),
                      triggerMode: TooltipTriggerMode.manual,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          setState(() => _expanded = false);
                          widget.onQuickMoveTap();
                        },
                        onLongPressStart: (details) {
                          setState(() => _expanded = false);
                          widget.onDragStart(details.globalPosition);
                        },
                        onLongPressMoveUpdate: (details) =>
                            widget.onDragUpdate(details.globalPosition),
                        onLongPressEnd: (_) => widget.onDragEnd(),
                        onLongPressCancel: widget.onDragCancel,
                        child: Image(
                          image: editorImage('btn_unbrella_move', isDark),
                          width: 43,
                          height: 43,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              child: !widget.showCaptionField
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(6, 8, 6, 2),
                      child: TextField(
                        controller: widget.captionCtrl,
                        focusNode: widget.captionFocusNode,
                        readOnly: widget.readOnly,
                        maxLines: 2,
                        minLines: 1,
                        textInputAction: TextInputAction.done,
                        inputFormatters: [FilteringTextInputFormatter.singleLineFormatter],
                        textAlign: TextAlign.center,
                        onChanged: widget.onCaptionChanged,
                        style: TextStyle(
                          color: palette.quoteText,
                          fontSize: SmartisanMetrics.detailCaptionSize,
                          height: 1.45,
                        ),
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          isCollapsed: true,
                          hintText: context.tr('图片说明'),
                          hintStyle: TextStyle(
                            color: palette.timeText.withValues(alpha: 0.60),
                            fontSize: SmartisanMetrics.detailCaptionSize,
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

BoxDecoration _imageFrame(bool dark) => BoxDecoration(
  image: DecorationImage(
    image: ExactAssetImage(editorImage('note_picture_bg', dark).assetName, scale: dark ? 3 : 2),
    centerSlice: const Rect.fromLTRB(11, 11, 16, 16),
    fit: BoxFit.fill,
  ),
);

Widget _missingImage(bool dark) => SizedBox(
  height: 100,
  child: Center(
    child: Image(image: editorImage('icon_detail_image_fail', dark), width: 36, height: 36),
  ),
);

class _InlinePhoto extends StatelessWidget {
  const _InlinePhoto({
    required this.path,
    required this.imageSize,
    required this.isDark,
    this.lineHeight,
  });
  final String? path;
  final Size? imageSize;
  final bool isDark;
  final double? lineHeight;

  @override
  Widget build(BuildContext context) {
    final size = imageSize;
    if (size == null || path == null) return _missingImage(isDark);
    final maxHeight = MediaQuery.sizeOf(context).height * .65;
    final density = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (_, box) {
        // The image, frame (7+10) and margins (2+2) occupy complete
        // ruled lines. The next paragraph remains on its original baseline.
        final natural = (box.maxWidth / size.aspectRatio).clamp(
          80.0,
          maxHeight.clamp(100.0, 850.0),
        );
        final line = lineHeight;
        final height = line == null ? natural : ((natural + 21) / line).round() * line - 21;
        return SizedBox(
          width: box.maxWidth,
          height: height,
          child: Image(
            image: ResizeImage(
              FileImage(File(path!)),
              policy: ResizeImagePolicy.fit,
              width: (box.maxWidth * density).ceil().clamp(1, 2048),
              height: (height * density).ceil().clamp(1, 2048),
            ),
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => _missingImage(isDark),
          ),
        );
      },
    );
  }
}

class _SmartisanSimpleImageCard extends StatelessWidget {
  const _SmartisanSimpleImageCard({
    required this.path,
    required this.isDark,
    required this.imageSize,
    required this.onDelete,
  });

  final String? path;
  final bool isDark;
  final Size? imageSize;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
      decoration: _imageFrame(isDark),
      child: Stack(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: _InlinePhoto(path: path, imageSize: imageSize, isDark: isDark),
          ),
          if (onDelete != null)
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
