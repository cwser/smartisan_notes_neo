import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/strings.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_resize.dart';
import 'editor_surfaces.dart';

class ChecklistEntry {
  ChecklistEntry({
    required this.id,
    required this.text,
    this.checked = false,
    this.indent = 0,
  });

  final String id;
  String text;
  bool checked;
  int indent;
}

class ParsedChecklistDoc {
  const ParsedChecklistDoc({
    required this.header,
    required this.items,
    this.attachments = const [],
  });

  final String header;
  final List<ChecklistEntry> items;
  final List<String> attachments;
}

final RegExp _kAttachmentLineRe = RegExp(r'^!\[[^\]]*\]\(attachment://[a-fA-F0-9]{64}\)$');
final RegExp _kChecklistHeadingPrefixRe = RegExp(r'^#{1,3}\s+');
final RegExp _kChecklistBulletPrefixRe = RegExp(r'^[-*+]\s+');

ParsedChecklistDoc parseMarkdownChecklist(String markdown) {
  if (markdown.trim().isEmpty) {
    return ParsedChecklistDoc(
      header: '',
      items: [ChecklistEntry(id: 'c_0', text: '')],
    );
  }
  final lines = markdown.split('\n');
  final headerLines = <String>[];
  final items = <ChecklistEntry>[];
  final attachments = <String>[];
  var seenItem = false;
  var seq = 0;

  for (final raw in lines) {
    final trimmed = raw.trimLeft();
    if (_kAttachmentLineRe.hasMatch(trimmed.trimRight())) {
      attachments.add(trimmed.trimRight());
      continue;
    }
    final indentSpaces = raw.length - trimmed.length;
    final indent = (indentSpaces ~/ 2).clamp(0, 3);
    if (trimmed.startsWith('- [x] ') || trimmed.startsWith('- [X] ')) {
      seenItem = true;
      items.add(
        ChecklistEntry(
          id: 'c_${seq++}',
          text: trimmed.substring(6),
          checked: true,
          indent: indent,
        ),
      );
    } else if (trimmed.startsWith('- [ ] ')) {
      seenItem = true;
      items.add(
        ChecklistEntry(
          id: 'c_${seq++}',
          text: trimmed.substring(6),
          checked: false,
          indent: indent,
        ),
      );
    } else if (!seenItem) {
      headerLines.add(raw);
    } else if (trimmed.startsWith('- ') || trimmed.startsWith('* ')) {
      items.add(
        ChecklistEntry(
          id: 'c_${seq++}',
          text: trimmed.substring(2),
          checked: false,
          indent: indent,
        ),
      );
    } else if (trimmed.isNotEmpty) {
      items.add(
        ChecklistEntry(
          id: 'c_${seq++}',
          text: trimmed,
          checked: false,
          indent: 0,
        ),
      );
    }
  }

  String cleanHeader(List<String> raw) {
    final joined = raw.join('\n').trimRight();
    return joined.replaceFirst(_kChecklistHeadingPrefixRe, '');
  }

  // If no explicit checklist lines existed yet, keep line 1 as title and remaining lines as tasks.
  if (items.isEmpty && headerLines.length > 1) {
    final first = headerLines.first.replaceFirst(_kChecklistHeadingPrefixRe, '');
    final rest = headerLines.skip(1).where((l) => l.trim().isNotEmpty).toList();
    if (rest.isNotEmpty) {
      return ParsedChecklistDoc(
        header: first,
        items: [
          for (final l in rest)
            ChecklistEntry(
              id: 'c_${seq++}',
              text: l.trim().replaceFirst(_kChecklistBulletPrefixRe, ''),
            ),
        ],
        attachments: attachments,
      );
    }
  }

  return ParsedChecklistDoc(
    header: cleanHeader(headerLines),
    items: items.isEmpty ? [ChecklistEntry(id: 'c_0', text: '')] : items,
    attachments: attachments,
  );
}

String serializeMarkdownChecklist(
  String header,
  List<ChecklistEntry> items, {
  List<String> attachments = const [],
}) {
  final out = <String>[];
  final cleanHeader = header.trimRight();
  if (cleanHeader.isNotEmpty) {
    final line = cleanHeader.startsWith('#') ? cleanHeader : '# $cleanHeader';
    out.add(line);
    if (items.isNotEmpty) out.add('');
  }
  for (final item in items) {
    final prefix = '  ' * item.indent.clamp(0, 3);
    final mark = item.checked ? 'x' : ' ';
    out.add('$prefix- [$mark] ${item.text}');
  }
  if (attachments.isNotEmpty) {
    if (out.isNotEmpty) out.add('');
    out.addAll(attachments);
  }
  return out.join('\n');
}

class ChecklistEditorController extends ChangeNotifier {
  _SmartisanChecklistEditorState? _state;
  Object? _lastSig;

  bool get hasFocus => _state?._anyFocus ?? false;
  bool get hasFocusedItem => _state?._focusedItem != null;
  bool get canIndent => (_state?._focusedItem?.indent ?? 3) < 3;
  bool get canOutdent => (_state?._focusedItem?.indent ?? 0) > 0;
  bool get canMoveUp => _state?._canMoveFocused(-1) ?? false;
  bool get canMoveDown => _state?._canMoveFocused(1) ?? false;
  bool get canDelete => (_state?._focusedItem != null) && (_state?._items.length ?? 0) > 1;
  int get doneCount => _state?._doneCount ?? 0;

  void addItem() => _state?._addAfterFocused();
  void indent() => _state?._indentFocused(1);
  void outdent() => _state?._indentFocused(-1);
  void moveUp() => _state?._moveFocused(-1);
  void moveDown() => _state?._moveFocused(1);
  void deleteItem() => _state?._deleteFocused();
  void clearCompleted() => _state?._clearCompleted();
  void focusOrAddAtEnd() => _state?._focusOrAddAtEnd();
  void unfocus() => _state?._unfocusAll();

  void _attach(_SmartisanChecklistEditorState state) {
    _state = state;
    _lastSig = null;
  }

  void _detach(_SmartisanChecklistEditorState state) {
    if (_state == state) {
      _state = null;
      _lastSig = null;
    }
  }

  void _notify() {
    final sig = (
      hasFocus,
      hasFocusedItem,
      canIndent,
      canOutdent,
      canMoveUp,
      canMoveDown,
      canDelete,
      doneCount,
    );
    if (sig == _lastSig) return;
    _lastSig = sig;
    notifyListeners();
  }
}

class SmartisanChecklistEditor extends StatefulWidget {
  const SmartisanChecklistEditor({
    super.key,
    required this.markdown,
    required this.palette,
    required this.fontScale,
    required this.readOnly,
    required this.onChanged,
    this.onStructuralChanged,
    this.controller,
    this.onEditingStarted,
    this.onFocusChanged,
  });

  final String markdown;
  final SmartisanPalette palette;
  final double fontScale;
  final bool readOnly;
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onStructuralChanged;
  final ChecklistEditorController? controller;
  final VoidCallback? onEditingStarted;
  final ValueChanged<bool>? onFocusChanged;

  @override
  State<SmartisanChecklistEditor> createState() => _SmartisanChecklistEditorState();
}

class _SmartisanChecklistEditorState extends State<SmartisanChecklistEditor> {
  late TextEditingController _headerCtrl;
  late FocusNode _headerFocus;
  final List<ChecklistEntry> _items = [];
  final List<String> _attachments = [];
  final Map<String, TextEditingController> _ctrls = {};
  final Map<String, FocusNode> _focuses = {};
  String? _focusedId;
  bool _showCompleted = true;
  bool _lastHasFocus = false;
  String _lastEmitted = '';
  int _seq = 100;

  bool get _anyFocus =>
      _headerFocus.hasFocus || _focuses.values.any((f) => f.hasFocus);

  int get _doneCount => _items.where((e) => e.checked).length;

  ChecklistEntry? get _focusedItem {
    final id = _focusedId;
    if (id == null) return null;
    for (final item in _items) {
      if (item.id == id) return item;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _headerCtrl = TextEditingController();
    _headerFocus = FocusNode()..addListener(_onHeaderFocus);
    widget.controller?._attach(this);
    _loadFromMarkdown(widget.markdown);
  }

  @override
  void didUpdateWidget(covariant SmartisanChecklistEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?._detach(this);
      widget.controller?._attach(this);
    }
    if (widget.markdown != _lastEmitted) {
      _loadFromMarkdown(widget.markdown);
    }
  }

  void _syncFocusState() {
    final focused = _anyFocus;
    if (focused != _lastHasFocus) {
      _lastHasFocus = focused;
      widget.onFocusChanged?.call(focused);
    }
    widget.controller?._notify();
  }

  void _onHeaderFocus() {
    if (_headerFocus.hasFocus) {
      if (_focusedId != null && mounted) setState(() => _focusedId = null);
      widget.onEditingStarted?.call();
    }
    _syncFocusState();
  }

  void _loadFromMarkdown(String md) {
    _disposeItemControllers();
    final parsed = parseMarkdownChecklist(md);
    _headerCtrl.text = parsed.header;
    _items
      ..clear()
      ..addAll(parsed.items);
    _attachments
      ..clear()
      ..addAll(parsed.attachments);
    for (final item in _items) {
      _ensureItemControllers(item);
    }
    _focusedId = null;
    _lastEmitted = md;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.controller?._notify();
    });
  }

  void _ensureItemControllers(ChecklistEntry item) {
    _ctrls.putIfAbsent(item.id, () => TextEditingController(text: item.text));
    _focuses.putIfAbsent(
      item.id,
      () => FocusNode()
        ..addListener(() {
          if (_focuses[item.id]?.hasFocus == true) {
            if (_focusedId != item.id && mounted) setState(() => _focusedId = item.id);
            widget.onEditingStarted?.call();
          }
          _syncFocusState();
        }),
    );
  }

  void _disposeItemControllers() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    for (final f in _focuses.values) {
      f.dispose();
    }
    _ctrls.clear();
    _focuses.clear();
  }

  @override
  void dispose() {
    widget.controller?._detach(this);
    _headerCtrl.dispose();
    _headerFocus.dispose();
    _disposeItemControllers();
    super.dispose();
  }

  void _emit({bool structural = false}) {
    final serialized = serializeMarkdownChecklist(
      _headerCtrl.text,
      _items,
      attachments: _attachments,
    );
    _lastEmitted = serialized;
    if (structural && widget.onStructuralChanged != null) {
      widget.onStructuralChanged!(serialized);
    } else {
      widget.onChanged(serialized);
    }
    widget.controller?._notify();
  }

  void _unfocusAll() {
    _headerFocus.unfocus();
    for (final f in _focuses.values) {
      f.unfocus();
    }
  }

  void _focusItem(String id, {bool atEnd = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focuses[id]?.requestFocus();
      final c = _ctrls[id];
      if (c != null) {
        c.selection = TextSelection.collapsed(offset: atEnd ? c.text.length : 0);
      }
    });
  }

  void _focusOrAddAtEnd() {
    if (widget.readOnly) return;
    final active = _items.where((e) => !e.checked).toList();
    if (active.isNotEmpty && active.last.text.trim().isEmpty) {
      _focusedId = active.last.id;
      _focusItem(active.last.id);
      return;
    }
    _addItem(indent: active.isNotEmpty ? active.last.indent : 0);
  }

  void _addAfterFocused() {
    if (widget.readOnly) return;
    final item = _focusedItem;
    if (item != null) {
      final idx = _items.indexOf(item);
      if (idx >= 0) {
        _addItem(afterIndex: idx, indent: item.indent, checked: item.checked);
        return;
      }
    }
    _addItem();
  }

  void _addItem({
    int? afterIndex,
    int indent = 0,
    bool checked = false,
    String initialText = '',
    bool focus = true,
  }) {
    if (widget.readOnly) return;
    HapticFeedback.selectionClick();
    final entry = ChecklistEntry(
      id: 'c_${_seq++}',
      text: initialText,
      checked: checked,
      indent: indent.clamp(0, 3),
    );
    _ensureItemControllers(entry);
    setState(() {
      if (afterIndex != null && afterIndex >= 0 && afterIndex < _items.length) {
        _items.insert(afterIndex + 1, entry);
      } else {
        final firstDone = _items.indexWhere((e) => e.checked);
        if (firstDone >= 0) {
          _items.insert(firstDone, entry);
        } else {
          _items.add(entry);
        }
      }
      _focusedId = entry.id;
    });
    _emit(structural: true);
    if (focus) _focusItem(entry.id, atEnd: initialText.isEmpty);
  }

  void _deleteFocused() {
    final item = _focusedItem;
    if (item != null) _removeItem(item);
  }

  void _removeItem(ChecklistEntry item) {
    if (widget.readOnly || _items.length <= 1) return;
    HapticFeedback.selectionClick();
    final section = _items.where((e) => e.checked == item.checked).toList();
    final secIdx = section.indexOf(item);
    final prevId = secIdx > 0
        ? section[secIdx - 1].id
        : (secIdx + 1 < section.length ? section[secIdx + 1].id : null);
    final idx = _items.indexOf(item);
    if (idx < 0) return;
    setState(() {
      _items.removeAt(idx);
      _ctrls.remove(item.id)?.dispose();
      _focuses.remove(item.id)?.dispose();
      if (_focusedId == item.id) _focusedId = prevId;
    });
    _emit(structural: true);
    if (prevId != null) {
      _focusItem(prevId);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _headerFocus.requestFocus();
      });
    }
  }

  void _toggleChecked(ChecklistEntry item) {
    if (widget.readOnly) return;
    HapticFeedback.selectionClick();
    setState(() {
      item.checked = !item.checked;
    });
    _emit(structural: true);
  }

  void _clearCompleted() {
    if (widget.readOnly || _doneCount == 0) return;
    HapticFeedback.lightImpact();
    setState(() {
      final done = _items.where((e) => e.checked).toList();
      for (final d in done) {
        if (_focusedId == d.id) _focusedId = null;
        _items.remove(d);
        _ctrls.remove(d.id)?.dispose();
        _focuses.remove(d.id)?.dispose();
      }
      if (_items.isEmpty) {
        final fresh = ChecklistEntry(id: 'c_${_seq++}', text: '');
        _ensureItemControllers(fresh);
        _items.add(fresh);
      }
    });
    _emit(structural: true);
  }

  void _changeIndent(ChecklistEntry item, int delta) {
    if (widget.readOnly) return;
    final next = (item.indent + delta).clamp(0, 3);
    if (next == item.indent) return;
    HapticFeedback.selectionClick();
    setState(() => item.indent = next);
    _emit(structural: true);
  }

  void _indentFocused(int delta) {
    final item = _focusedItem;
    if (item != null) _changeIndent(item, delta);
  }

  bool _canMoveFocused(int delta) {
    final item = _focusedItem;
    if (item == null) return false;
    final section = _items.where((e) => e.checked == item.checked).toList();
    final secIdx = section.indexOf(item);
    final target = secIdx + delta;
    return secIdx >= 0 && target >= 0 && target < section.length;
  }

  void _moveFocused(int delta) {
    final item = _focusedItem;
    if (item == null || widget.readOnly) return;
    final section = _items.where((e) => e.checked == item.checked).toList();
    final secIdx = section.indexOf(item);
    final targetSecIdx = secIdx + delta;
    if (secIdx < 0 || targetSecIdx < 0 || targetSecIdx >= section.length) return;
    final swapPartner = section[targetSecIdx];
    final a = _items.indexOf(item);
    final b = _items.indexOf(swapPartner);
    if (a < 0 || b < 0) return;
    HapticFeedback.selectionClick();
    setState(() {
      _items[a] = swapPartner;
      _items[b] = item;
    });
    _emit(structural: true);
  }

  void _handleHeaderChanged(String raw) {
    if (raw.contains('\n')) {
      final clean = raw.replaceAll('\n', '');
      _headerCtrl.value = TextEditingValue(
        text: clean,
        selection: TextSelection.collapsed(offset: clean.length),
      );
      _emit();
      final active = _items.where((e) => !e.checked).toList();
      if (active.isNotEmpty) {
        _focusItem(active.first.id, atEnd: false);
      } else {
        _addItem();
      }
      return;
    }
    _emit();
  }

  void _handleItemChanged(ChecklistEntry item, String raw) {
    if (raw.contains('\n')) {
      final parts = raw.split('\n');
      final first = parts.first;
      final rest = parts.sublist(1).join(' ');
      final ctrl = _ctrls[item.id]!;
      item.text = first;
      ctrl.value = TextEditingValue(
        text: first,
        selection: TextSelection.collapsed(offset: first.length),
      );
      final idx = _items.indexOf(item);
      _addItem(
        afterIndex: idx,
        indent: item.indent,
        checked: item.checked,
        initialText: rest,
      );
      return;
    }
    item.text = raw;
    _emit();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final scale = widget.fontScale;
    final lineH = editorLineHeight(scale);
    final titleSize = 18.0 * scale;
    final titleRatio = lineH / titleSize;

    final activeItems = _items.where((e) => !e.checked).toList();
    final doneItems = _items.where((e) => e.checked).toList();
    final total = _items.where((e) => e.text.trim().isNotEmpty || e.checked).length;
    final doneCount = doneItems.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            2 + SmartisanMetrics.detailPaddingLeft,
            0,
            2 + SmartisanMetrics.detailPaddingRight,
            0,
          ),
          child: TextField(
            controller: _headerCtrl,
            focusNode: _headerFocus,
            readOnly: widget.readOnly,
            maxLines: null,
            keyboardType: TextInputType.multiline,
            style: TextStyle(
              color: p.listTitle,
              fontSize: titleSize,
              fontWeight: FontWeight.w700,
              height: titleRatio,
            ),
            strutStyle: StrutStyle(
              fontSize: titleSize,
              height: titleRatio,
              forceStrutHeight: true,
            ),
            cursorColor: p.cursorColor,
            cursorWidth: 2.0,
            cursorHeight: titleSize * 1.28,
            decoration: InputDecoration(
              border: InputBorder.none,
              isCollapsed: true,
              contentPadding: EdgeInsets.zero,
              hintText: context.tr('清单标题'),
              hintStyle: TextStyle(
                color: p.timeText.withValues(alpha: .55),
                fontSize: titleSize,
                fontWeight: FontWeight.w600,
                height: titleRatio,
              ),
            ),
            onChanged: _handleHeaderChanged,
          ),
        ),
        for (var i = 0; i < activeItems.length; i++)
          _buildRow(
            activeItems[i],
            p,
            scale,
            lineH,
            showHint: activeItems.length == 1 && activeItems[i].text.isEmpty,
          ),
        if (doneItems.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              2 + SmartisanMetrics.detailPaddingLeft,
              0,
              2 + SmartisanMetrics.detailPaddingRight,
              0,
            ),
            child: SizedBox(
              height: lineH,
              child: Row(
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _showCompleted = !_showCompleted);
                    },
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 27,
                          height: lineH,
                          child: Center(
                            child: Icon(
                              _showCompleted
                                  ? Icons.keyboard_arrow_down_rounded
                                  : Icons.keyboard_arrow_right_rounded,
                              size: 16,
                              color: p.timeText,
                            ),
                          ),
                        ),
                        Text(
                          context.english
                              ? 'Completed $doneCount / $total'
                              : '已完成 $doneCount / $total',
                          style: TextStyle(
                            color: p.timeText,
                            fontSize: 12.5 * scale,
                            fontWeight: FontWeight.w500,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  if (!widget.readOnly)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _clearCompleted,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                        child: Text(
                          context.tr('清理已完成'),
                          style: TextStyle(
                            color: p.timeText,
                            fontSize: 12 * scale,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          SmartisanResize(
            child: _showCompleted
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final item in doneItems)
                        _buildRow(item, p, scale, lineH, showHint: false),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ],
    );
  }

  Widget _buildRow(
    ChecklistEntry item,
    SmartisanPalette p,
    double scale,
    double lineH, {
    required bool showHint,
  }) {
    final ctrl = _ctrls[item.id]!;
    final focus = _focuses[item.id]!;
    final bodySize = SmartisanMetrics.detailBodySize * scale;
    final lineRatio = lineH / bodySize;

    return Padding(
      key: ValueKey('checklist_row_${item.id}'),
      padding: EdgeInsets.fromLTRB(
        2 + SmartisanMetrics.detailPaddingLeft + item.indent * 20.0,
        0,
        2 + SmartisanMetrics.detailPaddingRight,
        0,
      ),
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 27),
            child: Focus(
              onKeyEvent: (_, event) {
                if (event is! KeyDownEvent || widget.readOnly) return KeyEventResult.ignored;
                if (event.logicalKey == LogicalKeyboardKey.tab) {
                  final shift = HardwareKeyboard.instance.isShiftPressed;
                  _changeIndent(item, shift ? -1 : 1);
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.backspace && ctrl.text.isEmpty) {
                  if (item.indent > 0) {
                    _changeIndent(item, -1);
                  } else if (_items.length > 1) {
                    _removeItem(item);
                  }
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: TextField(
                controller: ctrl,
                focusNode: focus,
                readOnly: widget.readOnly,
                maxLines: null,
                keyboardType: TextInputType.multiline,
                onChanged: (v) => _handleItemChanged(item, v),
                cursorColor: p.cursorColor,
                cursorWidth: 2.0,
                cursorHeight: bodySize * 1.28,
                style: TextStyle(
                  color: item.checked ? p.timeText : p.bodyText,
                  fontSize: bodySize,
                  height: lineRatio,
                  decoration: item.checked ? TextDecoration.lineThrough : null,
                  decorationColor: p.timeText,
                ),
                strutStyle: StrutStyle(
                  fontSize: bodySize,
                  height: lineRatio,
                  forceStrutHeight: true,
                ),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  isCollapsed: true,
                  contentPadding: EdgeInsets.zero,
                  hintText: showHint ? context.tr('待办内容') : null,
                  hintStyle: TextStyle(
                    color: p.timeText.withValues(alpha: .45),
                    fontSize: bodySize,
                    height: lineRatio,
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 27,
            height: lineH,
            child: Semantics(
              checked: item.checked,
              label: '完成待办事项',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.readOnly ? null : () => _toggleChecked(item),
                child: Center(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    switchInCurve: Curves.easeOutBack,
                    transitionBuilder: (child, animation) =>
                        ScaleTransition(scale: animation, child: child),
                    child: Image(
                      key: ValueKey(item.checked),
                      image: editorImage(item.checked ? 'todo_checked' : 'todo_notCheck', false),
                      width: 15,
                      height: 15,
                      color: (!item.checked && p.isDark) ? const Color(0xFF9A9188) : null,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
