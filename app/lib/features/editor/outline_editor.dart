import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/strings.dart';
import '../../theme/smartisan_theme.dart';
import 'editor_surfaces.dart';

class OutlineNode {
  OutlineNode({
    required this.id,
    required this.text,
    this.indent = 0,
    this.collapsed = false,
  });

  final String id;
  String text;
  int indent;
  bool collapsed;
}

class ParsedOutlineDoc {
  const ParsedOutlineDoc({
    required this.title,
    required this.nodes,
    this.attachments = const [],
  });

  final String title;
  final List<OutlineNode> nodes;
  final List<String> attachments;
}

final RegExp _kOutlineAttachmentRe = RegExp(r'^!\[[^\]]*\]\(attachment://[a-fA-F0-9]{64}\)$');

ParsedOutlineDoc parseMarkdownOutline(String markdown) {
  if (markdown.trim().isEmpty) {
    return ParsedOutlineDoc(
      title: '',
      nodes: [OutlineNode(id: 'o_0', text: '')],
    );
  }
  final lines = markdown.split('\n');
  var title = '';
  var startIdx = 0;
  if (lines.first.startsWith('# ')) {
    title = lines.first.substring(2).trim();
    startIdx = 1;
    while (startIdx < lines.length && lines[startIdx].trim().isEmpty) {
      startIdx++;
    }
  }
  final nodes = <OutlineNode>[];
  final attachments = <String>[];
  var seq = 0;
  for (var i = startIdx; i < lines.length; i++) {
    final raw = lines[i];
    if (raw.trim().isEmpty) continue;
    final trimmed = raw.trimLeft();
    if (_kOutlineAttachmentRe.hasMatch(trimmed.trimRight())) {
      attachments.add(trimmed.trimRight());
      continue;
    }
    final spaces = raw.length - trimmed.length;
    final indent = (spaces ~/ 2).clamp(0, 6);
    var body = trimmed;
    if (body.startsWith('- ') || body.startsWith('* ') || body.startsWith('+ ')) {
      body = body.substring(2);
    }
    nodes.add(OutlineNode(id: 'o_${seq++}', text: body, indent: indent));
  }
  if (nodes.isEmpty) {
    nodes.add(OutlineNode(id: 'o_0', text: ''));
  }
  return ParsedOutlineDoc(title: title, nodes: nodes, attachments: attachments);
}

String serializeMarkdownOutline(
  String title,
  List<OutlineNode> nodes, {
  List<String> attachments = const [],
}) {
  final lines = <String>[];
  final cleanTitle = title.trim();
  if (cleanTitle.isNotEmpty) {
    lines.add('# $cleanTitle');
    lines.add('');
  }
  for (final n in nodes) {
    final prefix = '  ' * n.indent.clamp(0, 6);
    lines.add('$prefix- ${n.text}');
  }
  if (attachments.isNotEmpty) {
    if (lines.isNotEmpty) lines.add('');
    lines.addAll(attachments);
  }
  return lines.join('\n');
}

class OutlineEditorController extends ChangeNotifier {
  _SmartisanOutlineEditorState? _state;
  Object? _lastSig;

  bool get hasFocus => _state?._anyFocus ?? false;
  bool get hasFocusedNode => _state?._focusedIdx != null;
  bool get canIndent => _state?._canIndentFocused ?? false;
  bool get canOutdent => _state?._canOutdentFocused ?? false;
  bool get canCollapse => _state?._canCollapseFocused ?? false;
  bool get isCollapsed => _state?._isFocusedCollapsed ?? false;
  bool get isZoomed => _state?._zoomedNodeId != null;
  bool get canZoom => (_state?._focusedIdx != null) || isZoomed;
  bool get canDelete => (_state?._focusedIdx != null) && (_state?._nodes.length ?? 0) > 1;

  void addNode() => _state?._addAfterFocused();
  void indent() => _state?._indentFocused(1);
  void outdent() => _state?._indentFocused(-1);
  void toggleCollapse() => _state?._toggleCollapseFocused();
  void toggleZoom() => _state?._toggleZoomFocused();
  void deleteNode() => _state?._deleteFocused();
  void focusOrAddAtEnd() => _state?._focusOrAddAtEnd();
  void unfocus() => _state?._unfocusAll();

  void _attach(_SmartisanOutlineEditorState state) {
    _state = state;
    _lastSig = null;
  }

  void _detach(_SmartisanOutlineEditorState state) {
    if (_state == state) {
      _state = null;
      _lastSig = null;
    }
  }

  void _notify() {
    final sig = (
      hasFocus,
      hasFocusedNode,
      canIndent,
      canOutdent,
      canCollapse,
      isCollapsed,
      isZoomed,
      canZoom,
      canDelete,
    );
    if (sig == _lastSig) return;
    _lastSig = sig;
    notifyListeners();
  }
}

class SmartisanOutlineEditor extends StatefulWidget {
  const SmartisanOutlineEditor({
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
  final OutlineEditorController? controller;
  final VoidCallback? onEditingStarted;
  final ValueChanged<bool>? onFocusChanged;

  @override
  State<SmartisanOutlineEditor> createState() => _SmartisanOutlineEditorState();
}

class _SmartisanOutlineEditorState extends State<SmartisanOutlineEditor> {
  late TextEditingController _titleCtrl;
  late FocusNode _titleFocus;
  final List<OutlineNode> _nodes = [];
  final List<String> _attachments = [];
  final Map<String, TextEditingController> _ctrls = {};
  final Map<String, FocusNode> _focuses = {};
  String? _zoomedNodeId;
  String? _focusedId;
  bool _lastHasFocus = false;
  String _lastEmitted = '';
  int _seq = 100;

  bool get _anyFocus =>
      _titleFocus.hasFocus || _focuses.values.any((f) => f.hasFocus);

  int? get _focusedIdx {
    final id = _focusedId;
    if (id == null) return null;
    final idx = _nodes.indexWhere((n) => n.id == id);
    return idx >= 0 ? idx : null;
  }

  bool get _canIndentFocused {
    final idx = _focusedIdx;
    if (idx == null || idx == 0) return false;
    final maxIndent = (_nodes[idx - 1].indent + 1).clamp(0, 6);
    return _nodes[idx].indent < maxIndent;
  }

  bool get _canOutdentFocused {
    final idx = _focusedIdx;
    if (idx == null) return false;
    final zoomedIdx = _zoomedNodeId == null
        ? -1
        : _nodes.indexWhere((n) => n.id == _zoomedNodeId);
    final minIndent = zoomedIdx >= 0 && idx > zoomedIdx ? _nodes[zoomedIdx].indent + 1 : 0;
    return _nodes[idx].indent > minIndent;
  }

  bool get _canCollapseFocused {
    final idx = _focusedIdx;
    if (idx == null) return false;
    if (_nodes[idx].id == _zoomedNodeId) return false;
    return _hasChildren(idx);
  }

  bool get _isFocusedCollapsed {
    final idx = _focusedIdx;
    return idx != null && _nodes[idx].collapsed;
  }

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController();
    _titleFocus = FocusNode()..addListener(_onTitleFocus);
    widget.controller?._attach(this);
    _load(widget.markdown);
  }

  @override
  void didUpdateWidget(covariant SmartisanOutlineEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?._detach(this);
      widget.controller?._attach(this);
    }
    if (widget.markdown != _lastEmitted) {
      _load(widget.markdown);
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

  void _onTitleFocus() {
    if (_titleFocus.hasFocus) {
      if (_focusedId != null && mounted) setState(() => _focusedId = null);
      widget.onEditingStarted?.call();
    }
    _syncFocusState();
  }

  void _load(String md) {
    _disposeNodes();
    final parsed = parseMarkdownOutline(md);
    _titleCtrl.text = parsed.title;
    _nodes
      ..clear()
      ..addAll(parsed.nodes);
    _attachments
      ..clear()
      ..addAll(parsed.attachments);
    for (final n in _nodes) {
      _ensureNode(n);
    }
    _zoomedNodeId = null;
    _focusedId = null;
    _lastEmitted = md;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.controller?._notify();
    });
  }

  void _ensureNode(OutlineNode n) {
    _ctrls.putIfAbsent(n.id, () => TextEditingController(text: n.text));
    _focuses.putIfAbsent(
      n.id,
      () => FocusNode()
        ..addListener(() {
          if (_focuses[n.id]?.hasFocus == true) {
            if (_focusedId != n.id && mounted) setState(() => _focusedId = n.id);
            widget.onEditingStarted?.call();
          }
          _syncFocusState();
        }),
    );
  }

  void _disposeNodes() {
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
    _titleCtrl.dispose();
    _titleFocus.dispose();
    _disposeNodes();
    super.dispose();
  }

  void _emit({bool structural = false}) {
    final md = serializeMarkdownOutline(
      _titleCtrl.text,
      _nodes,
      attachments: _attachments,
    );
    _lastEmitted = md;
    if (structural && widget.onStructuralChanged != null) {
      widget.onStructuralChanged!(md);
    } else {
      widget.onChanged(md);
    }
    widget.controller?._notify();
  }

  void _unfocusAll() {
    _titleFocus.unfocus();
    for (final f in _focuses.values) {
      f.unfocus();
    }
  }

  void _focusNode(String id, {bool atEnd = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focuses[id]?.requestFocus();
      final c = _ctrls[id];
      if (c != null) {
        c.selection = TextSelection.collapsed(offset: atEnd ? c.text.length : 0);
      }
    });
  }

  bool _hasChildren(int idx) =>
      idx + 1 < _nodes.length && _nodes[idx + 1].indent > _nodes[idx].indent;

  int _subtreeEnd(int idx) {
    final baseIndent = _nodes[idx].indent;
    var end = idx + 1;
    while (end < _nodes.length && _nodes[end].indent > baseIndent) {
      end++;
    }
    return end;
  }

  List<int> _visibleIndices() {
    final zoomedIdx = _zoomedNodeId == null
        ? -1
        : _nodes.indexWhere((n) => n.id == _zoomedNodeId);
    final rangeStart = zoomedIdx >= 0 ? zoomedIdx : 0;
    final rangeEnd = zoomedIdx >= 0 ? _subtreeEnd(zoomedIdx) : _nodes.length;
    final visible = <int>[];
    int? hiddenAboveIndent;
    for (var i = rangeStart; i < rangeEnd; i++) {
      final node = _nodes[i];
      if (hiddenAboveIndent != null) {
        if (node.indent > hiddenAboveIndent) continue;
        hiddenAboveIndent = null;
      }
      visible.add(i);
      if (node.collapsed && i != zoomedIdx) {
        hiddenAboveIndent = node.indent;
      }
    }
    return visible;
  }

  List<OutlineNode> _breadcrumbs(int zoomedIdx) {
    final chain = <OutlineNode>[_nodes[zoomedIdx]];
    var curIndent = _nodes[zoomedIdx].indent;
    for (var i = zoomedIdx - 1; i >= 0 && curIndent > 0; i--) {
      if (_nodes[i].indent < curIndent) {
        chain.add(_nodes[i]);
        curIndent = _nodes[i].indent;
      }
    }
    return chain.reversed.toList();
  }

  void _focusOrAddAtEnd() {
    if (widget.readOnly) return;
    final visible = _visibleIndices();
    if (visible.isNotEmpty) {
      final last = _nodes[visible.last];
      if (last.text.trim().isEmpty) {
        _focusedId = last.id;
        _focusNode(last.id);
        return;
      }
      _insertAfter(visible.last);
      return;
    }
    if (_nodes.isNotEmpty) _insertAfter(0);
  }

  void _addAfterFocused() {
    if (widget.readOnly) return;
    final idx = _focusedIdx;
    if (idx != null) {
      _insertAfter(idx);
      return;
    }
    final visible = _visibleIndices();
    _insertAfter(visible.isEmpty ? 0 : visible.last);
  }

  void _insertAfter(int idx, {String initialText = ''}) {
    if (widget.readOnly) return;
    HapticFeedback.selectionClick();
    final current = _nodes[idx];
    final isZoomRoot = current.id == _zoomedNodeId;
    final nextIndent = isZoomRoot ? (current.indent + 1).clamp(0, 6) : current.indent;
    final insertPos = current.collapsed && !isZoomRoot ? _subtreeEnd(idx) : idx + 1;
    final fresh = OutlineNode(id: 'o_${_seq++}', text: initialText, indent: nextIndent);
    _ensureNode(fresh);
    setState(() {
      _nodes.insert(insertPos, fresh);
      _focusedId = fresh.id;
    });
    _emit(structural: true);
    _focusNode(fresh.id, atEnd: initialText.isEmpty);
  }

  void _removeNode(int idx) {
    if (widget.readOnly || _nodes.length <= 1) return;
    HapticFeedback.selectionClick();
    final node = _nodes[idx];
    if (_zoomedNodeId == node.id) _zoomedNodeId = null;
    final subtreeEnd = _subtreeEnd(idx);
    final prevId = idx > 0 ? _nodes[idx - 1].id : (_nodes.length > 1 ? _nodes[1].id : null);
    setState(() {
      // Promote any direct subtree one level so deleting a parent (even collapsed)
      // never leaves orphaned or invalid-indent descendants.
      for (var i = idx + 1; i < subtreeEnd; i++) {
        _nodes[i].indent = (_nodes[i].indent - 1).clamp(0, 6);
      }
      _nodes.removeAt(idx);
      _ctrls.remove(node.id)?.dispose();
      _focuses.remove(node.id)?.dispose();
      if (_nodes.isNotEmpty) {
        _nodes[0].indent = 0;
        for (var i = 1; i < _nodes.length; i++) {
          final maxIndent = (_nodes[i - 1].indent + 1).clamp(0, 6);
          if (_nodes[i].indent > maxIndent) {
            _nodes[i].indent = maxIndent;
          }
        }
      }
      if (_focusedId == node.id) _focusedId = prevId;
    });
    _emit(structural: true);
    if (prevId != null) _focusNode(prevId);
  }

  void _deleteFocused() {
    final idx = _focusedIdx;
    if (idx != null) _removeNode(idx);
  }

  void _indentNode(int idx, int delta) {
    if (widget.readOnly) return;
    final node = _nodes[idx];
    final zoomedIdx = _zoomedNodeId == null
        ? -1
        : _nodes.indexWhere((n) => n.id == _zoomedNodeId);
    final minIndent = zoomedIdx >= 0 && idx > zoomedIdx ? _nodes[zoomedIdx].indent + 1 : 0;
    final maxIndent = idx == 0 ? 0 : (_nodes[idx - 1].indent + 1).clamp(0, 6);
    final next = (node.indent + delta).clamp(minIndent, maxIndent);
    if (next == node.indent) return;
    HapticFeedback.selectionClick();
    final diff = next - node.indent;
    final end = _subtreeEnd(idx);
    setState(() {
      for (var i = idx; i < end; i++) {
        _nodes[i].indent = (_nodes[i].indent + diff).clamp(0, 6);
      }
    });
    _emit(structural: true);
  }

  void _indentFocused(int delta) {
    final idx = _focusedIdx;
    if (idx != null) _indentNode(idx, delta);
  }

  void _toggleCollapseFocused() {
    final idx = _focusedIdx;
    if (idx == null || !_canCollapseFocused) return;
    HapticFeedback.selectionClick();
    setState(() => _nodes[idx].collapsed = !_nodes[idx].collapsed);
    widget.controller?._notify();
  }

  void _toggleZoomFocused() {
    final idx = _focusedIdx;
    HapticFeedback.selectionClick();
    setState(() {
      if (idx == null) {
        _zoomedNodeId = null;
      } else if (_nodes[idx].id == _zoomedNodeId) {
        _zoomedNodeId = null;
      } else {
        _zoomedNodeId = _nodes[idx].id;
        _nodes[idx].collapsed = false;
      }
    });
    widget.controller?._notify();
  }

  void _handleTitleChanged(String raw) {
    if (raw.contains('\n')) {
      final clean = raw.replaceAll('\n', '');
      _titleCtrl.value = TextEditingValue(
        text: clean,
        selection: TextSelection.collapsed(offset: clean.length),
      );
      _emit();
      if (_nodes.isNotEmpty) _focusNode(_nodes.first.id, atEnd: false);
      return;
    }
    _emit();
  }

  void _handleNodeChanged(int idx, OutlineNode node, String raw) {
    if (raw.contains('\n')) {
      final parts = raw.split('\n');
      final first = parts.first;
      final rest = parts.sublist(1).join(' ');
      final ctrl = _ctrls[node.id]!;
      // Pressing Enter on an empty indented node outdents one level (standard outliner behavior).
      if (first.isEmpty && rest.isEmpty && _canOutdentFocused) {
        ctrl.value = const TextEditingValue(
          text: '',
          selection: TextSelection.collapsed(offset: 0),
        );
        _indentNode(idx, -1);
        return;
      }
      node.text = first;
      ctrl.value = TextEditingValue(
        text: first,
        selection: TextSelection.collapsed(offset: first.length),
      );
      _insertAfter(idx, initialText: rest);
      return;
    }
    node.text = raw;
    _emit();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final scale = widget.fontScale;
    final lineH = editorLineHeight(scale);
    final titleSize = 18.0 * scale;
    final titleRatio = lineH / titleSize;
    final accent = p.isDark ? const Color(0xFFD1AF85) : p.titleBarColor;

    final zoomedIdx = _zoomedNodeId == null
        ? -1
        : _nodes.indexWhere((n) => n.id == _zoomedNodeId);
    final baseIndent = zoomedIdx >= 0 ? _nodes[zoomedIdx].indent : 0;
    final visibleIndices = _visibleIndices();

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
          child: zoomedIdx >= 0
              ? SizedBox(
                  height: lineH,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _zoomedNodeId = null);
                            widget.controller?._notify();
                          },
                          child: Text(
                            context.tr('全部大纲'),
                            style: TextStyle(
                              color: accent,
                              fontSize: 13 * scale,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        for (final crumb in _breadcrumbs(zoomedIdx)) ...[
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Icon(Icons.chevron_right_rounded, size: 15, color: p.timeText),
                          ),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => _zoomedNodeId = crumb.id);
                              widget.controller?._notify();
                            },
                            child: Text(
                              crumb.text.isEmpty ? context.tr('未命名节点') : crumb.text,
                              style: TextStyle(
                                color: crumb.id == _zoomedNodeId ? p.listTitle : accent,
                                fontSize: 13 * scale,
                                fontWeight: crumb.id == _zoomedNodeId
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                )
              : TextField(
                  controller: _titleCtrl,
                  focusNode: _titleFocus,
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
                    hintText: context.tr('大纲主题'),
                    hintStyle: TextStyle(
                      color: p.timeText.withValues(alpha: .55),
                      fontSize: titleSize,
                      fontWeight: FontWeight.w600,
                      height: titleRatio,
                    ),
                  ),
                  onChanged: _handleTitleChanged,
                ),
        ),
        for (final idx in visibleIndices)
          _buildOutlineRow(
            idx,
            (_nodes[idx].indent - baseIndent).clamp(0, 6),
            p,
            scale,
            lineH,
            accent,
            isZoomRoot: idx == zoomedIdx,
            showHint: visibleIndices.length == 1 && _nodes[idx].text.isEmpty,
          ),
      ],
    );
  }

  Widget _buildOutlineRow(
    int idx,
    int relIndent,
    SmartisanPalette p,
    double scale,
    double lineH,
    Color accent, {
    required bool isZoomRoot,
    required bool showHint,
  }) {
    final node = _nodes[idx];
    final hasKids = _hasChildren(idx);
    final hiddenKids = node.collapsed ? (_subtreeEnd(idx) - idx - 1) : 0;
    final ctrl = _ctrls[node.id]!;
    final focus = _focuses[node.id]!;
    final fontSize = (isZoomRoot ? 17.0 : SmartisanMetrics.detailBodySize) * scale;
    final lineRatio = lineH / fontSize;

    return Padding(
      key: ValueKey('outline_node_${node.id}'),
      padding: EdgeInsets.fromLTRB(
        2 + SmartisanMetrics.detailPaddingLeft + relIndent * 20.0,
        0,
        2 + SmartisanMetrics.detailPaddingRight,
        0,
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (relIndent > 0)
            Positioned(
              left: -8,
              top: 0,
              bottom: 0,
              width: 1,
              child: ColoredBox(color: p.dividerDark.withValues(alpha: .65)),
            ),
          Padding(
            padding: EdgeInsets.only(left: 27, right: hiddenKids > 0 ? 30 : 0),
            child: Focus(
              onKeyEvent: (_, event) {
                if (event is! KeyDownEvent || widget.readOnly) return KeyEventResult.ignored;
                if (event.logicalKey == LogicalKeyboardKey.tab) {
                  final shift = HardwareKeyboard.instance.isShiftPressed;
                  _indentNode(idx, shift ? -1 : 1);
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.backspace && ctrl.text.isEmpty) {
                  if (node.indent > 0) {
                    _indentNode(idx, -1);
                  } else if (_nodes.length > 1) {
                    _removeNode(idx);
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
                onChanged: (v) => _handleNodeChanged(idx, node, v),
                cursorColor: p.cursorColor,
                cursorWidth: 2.0,
                cursorHeight: fontSize * 1.28,
                style: TextStyle(
                  color: isZoomRoot ? p.listTitle : p.bodyText,
                  fontSize: fontSize,
                  fontWeight: isZoomRoot ? FontWeight.w700 : FontWeight.w400,
                  height: lineRatio,
                ),
                strutStyle: StrutStyle(
                  fontSize: fontSize,
                  height: lineRatio,
                  forceStrutHeight: true,
                ),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  isCollapsed: true,
                  contentPadding: EdgeInsets.zero,
                  hintText: showHint ? context.tr('输入节点内容') : null,
                  hintStyle: TextStyle(
                    color: p.timeText.withValues(alpha: .45),
                    fontSize: fontSize,
                    height: lineRatio,
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 27,
            height: lineH,
            child: Row(
              children: [
                SizedBox(
                  width: 13,
                  height: lineH,
                  child: hasKids && !isZoomRoot
                      ? GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => node.collapsed = !node.collapsed);
                            widget.controller?._notify();
                          },
                          child: Center(
                            child: Icon(
                              node.collapsed
                                  ? Icons.arrow_right_rounded
                                  : Icons.arrow_drop_down_rounded,
                              size: 16,
                              color: p.timeText,
                            ),
                          ),
                        )
                      : null,
                ),
                Tooltip(
                  message: context.tr('点击聚焦此分支'),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _zoomedNodeId = isZoomRoot ? null : node.id;
                        node.collapsed = false;
                      });
                      widget.controller?._notify();
                    },
                    child: SizedBox(
                      width: 14,
                      height: lineH,
                      child: Center(
                        child: Container(
                          width: hasKids ? 6.5 : 4.5,
                          height: hasKids ? 6.5 : 4.5,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isZoomRoot || node.collapsed
                                ? accent
                                : (p.isDark ? p.quoteText : const Color(0xFF7D634A)),
                            boxShadow: node.collapsed
                                ? [
                                    BoxShadow(
                                      color: accent.withValues(alpha: .32),
                                      spreadRadius: 2.2,
                                    ),
                                  ]
                                : null,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (hiddenKids > 0)
            Positioned(
              right: 2,
              top: 0,
              height: lineH,
              child: Center(
                child: Text(
                  '+$hiddenKids',
                  style: TextStyle(
                    fontSize: 11.5 * scale,
                    color: p.timeText,
                    fontWeight: FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
