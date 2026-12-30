import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/strings.dart';
import '../../theme/smartisan_theme.dart';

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
  const ParsedOutlineDoc({required this.title, required this.nodes});

  final String title;
  final List<OutlineNode> nodes;
}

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
  var seq = 0;
  for (var i = startIdx; i < lines.length; i++) {
    final raw = lines[i];
    if (raw.trim().isEmpty) continue;
    final trimmed = raw.trimLeft();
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
  return ParsedOutlineDoc(title: title, nodes: nodes);
}

String serializeMarkdownOutline(String title, List<OutlineNode> nodes) {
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
  return lines.join('\n');
}

class SmartisanOutlineEditor extends StatefulWidget {
  const SmartisanOutlineEditor({
    super.key,
    required this.markdown,
    required this.palette,
    required this.fontScale,
    required this.readOnly,
    required this.onChanged,
    this.onEditingStarted,
  });

  final String markdown;
  final SmartisanPalette palette;
  final double fontScale;
  final bool readOnly;
  final ValueChanged<String> onChanged;
  final VoidCallback? onEditingStarted;

  @override
  State<SmartisanOutlineEditor> createState() => _SmartisanOutlineEditorState();
}

class _SmartisanOutlineEditorState extends State<SmartisanOutlineEditor> {
  late TextEditingController _titleCtrl;
  late FocusNode _titleFocus;
  final List<OutlineNode> _nodes = [];
  final Map<String, TextEditingController> _ctrls = {};
  final Map<String, FocusNode> _focuses = {};
  String? _zoomedNodeId;
  String? _focusedId;
  String _lastEmitted = '';
  int _seq = 100;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController();
    _titleFocus = FocusNode()
      ..addListener(() {
        if (_titleFocus.hasFocus) {
          setState(() => _focusedId = null);
          widget.onEditingStarted?.call();
        }
      });
    _load(widget.markdown);
  }

  @override
  void didUpdateWidget(covariant SmartisanOutlineEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.markdown != oldWidget.markdown && widget.markdown != _lastEmitted) {
      _load(widget.markdown);
    }
  }

  void _load(String md) {
    _disposeNodes();
    final parsed = parseMarkdownOutline(md);
    _titleCtrl.text = parsed.title;
    _nodes
      ..clear()
      ..addAll(parsed.nodes);
    for (final n in _nodes) {
      _ensureNode(n);
    }
    _zoomedNodeId = null;
    _lastEmitted = md;
  }

  void _ensureNode(OutlineNode n) {
    _ctrls.putIfAbsent(n.id, () => TextEditingController(text: n.text));
    _focuses.putIfAbsent(
      n.id,
      () => FocusNode()
        ..addListener(() {
          if (_focuses[n.id]?.hasFocus == true) {
            if (_focusedId != n.id) setState(() => _focusedId = n.id);
            widget.onEditingStarted?.call();
          }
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
    _titleCtrl.dispose();
    _titleFocus.dispose();
    _disposeNodes();
    super.dispose();
  }

  void _emit() {
    final md = serializeMarkdownOutline(_titleCtrl.text, _nodes);
    _lastEmitted = md;
    widget.onChanged(md);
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

  void _insertAfter(int idx) {
    if (widget.readOnly) return;
    final current = _nodes[idx];
    final nextIndent = current.collapsed ? current.indent : current.indent;
    final insertPos = current.collapsed ? _subtreeEnd(idx) : idx + 1;
    final fresh = OutlineNode(id: 'o_${_seq++}', text: '', indent: nextIndent);
    _ensureNode(fresh);
    setState(() => _nodes.insert(insertPos, fresh));
    _emit();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focuses[fresh.id]?.requestFocus();
    });
  }

  void _removeNode(int idx) {
    if (widget.readOnly || _nodes.length <= 1) return;
    final node = _nodes[idx];
    if (_zoomedNodeId == node.id) _zoomedNodeId = null;
    final prevId = idx > 0 ? _nodes[idx - 1].id : null;
    setState(() {
      _nodes.removeAt(idx);
      _ctrls.remove(node.id)?.dispose();
      _focuses.remove(node.id)?.dispose();
    });
    _emit();
    if (prevId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _focuses[prevId]?.requestFocus();
        final c = _ctrls[prevId];
        if (c != null) c.selection = TextSelection.collapsed(offset: c.text.length);
      });
    }
  }

  void _indentNode(int idx, int delta) {
    if (widget.readOnly) return;
    final node = _nodes[idx];
    final maxIndent = idx == 0 ? 0 : (_nodes[idx - 1].indent + 1).clamp(0, 6);
    final next = (node.indent + delta).clamp(0, maxIndent);
    if (next == node.indent) return;
    HapticFeedback.selectionClick();
    final diff = next - node.indent;
    final end = _subtreeEnd(idx);
    setState(() {
      for (var i = idx; i < end; i++) {
        _nodes[i].indent = (_nodes[i].indent + diff).clamp(0, 6);
      }
    });
    _emit();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final scale = widget.fontScale;
    final accent = p.isDark ? const Color(0xFFD1AF85) : p.titleBarColor;
    final zoomedIdx = _zoomedNodeId == null
        ? -1
        : _nodes.indexWhere((n) => n.id == _zoomedNodeId);
    final baseIndent = zoomedIdx >= 0 ? _nodes[zoomedIdx].indent : 0;
    final rangeStart = zoomedIdx >= 0 ? zoomedIdx : 0;
    final rangeEnd = zoomedIdx >= 0 ? _subtreeEnd(zoomedIdx) : _nodes.length;

    // Filter out nodes hidden under collapsed ancestors.
    final visibleIndices = <int>[];
    int? hiddenAboveIndent;
    for (var i = rangeStart; i < rangeEnd; i++) {
      final node = _nodes[i];
      if (hiddenAboveIndent != null) {
        if (node.indent > hiddenAboveIndent) {
          continue;
        }
        hiddenAboveIndent = null;
      }
      visibleIndices.add(i);
      if (node.collapsed && i != zoomedIdx) {
        hiddenAboveIndent = node.indent;
      }
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 6, 14, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (zoomedIdx >= 0)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Color.alphaBlend(
                  p.bodyText.withValues(alpha: p.isDark ? .06 : .035),
                  p.paperBg,
                ),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: p.dividerDark, width: .6),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () => setState(() => _zoomedNodeId = null),
                      child: Text(
                        context.tr('全部大纲'),
                        style: TextStyle(
                          color: accent,
                          fontSize: 12.5,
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
                        onTap: () => setState(() => _zoomedNodeId = crumb.id),
                        child: Text(
                          crumb.text.isEmpty ? context.tr('未命名节点') : crumb.text,
                          style: TextStyle(
                            color: crumb.id == _zoomedNodeId ? p.listTitle : accent,
                            fontSize: 12.5,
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
          else
            TextField(
              controller: _titleCtrl,
              focusNode: _titleFocus,
              readOnly: widget.readOnly,
              maxLines: null,
              style: TextStyle(
                color: p.listTitle,
                fontSize: 18 * scale,
                fontWeight: FontWeight.w700,
                height: 1.45,
              ),
              cursorColor: p.cursorColor,
              decoration: InputDecoration(
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 4),
                hintText: context.tr('大纲主题'),
                hintStyle: TextStyle(color: p.timeText.withValues(alpha: .65)),
              ),
              onChanged: (_) => _emit(),
            ),
          const SizedBox(height: 6),
          for (final idx in visibleIndices)
            _buildOutlineRow(
              idx,
              (_nodes[idx].indent - baseIndent).clamp(0, 6),
              p,
              scale,
              accent,
              isZoomRoot: idx == zoomedIdx,
            ),
          if (!widget.readOnly)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => _insertAfter(visibleIndices.isEmpty ? 0 : visibleIndices.last),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                child: Row(
                  children: [
                    Icon(Icons.add_circle_outline_rounded, size: 17, color: accent),
                    const SizedBox(width: 8),
                    Text(
                      context.tr('添加大纲节点'),
                      style: TextStyle(color: p.quoteText, fontSize: 13.5 * scale),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildOutlineRow(
    int idx,
    int relIndent,
    SmartisanPalette p,
    double scale,
    Color accent, {
    required bool isZoomRoot,
  }) {
    final node = _nodes[idx];
    final hasKids = _hasChildren(idx);
    final hiddenKids = node.collapsed ? (_subtreeEnd(idx) - idx - 1) : 0;
    final ctrl = _ctrls[node.id]!;
    final focus = _focuses[node.id]!;
    final focused = _focusedId == node.id;

    return Padding(
      key: ValueKey('outline_node_${node.id}'),
      padding: EdgeInsets.only(left: relIndent * 20.0),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (relIndent > 0)
              Container(
                width: 1,
                margin: const EdgeInsets.only(right: 6, top: 2, bottom: 2),
                color: p.dividerDark.withValues(alpha: .8),
              ),
            SizedBox(
              width: 18,
              height: 30,
              child: hasKids && !isZoomRoot
                  ? GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => node.collapsed = !node.collapsed);
                      },
                      child: Icon(
                        node.collapsed
                            ? Icons.arrow_right_rounded
                            : Icons.arrow_drop_down_rounded,
                        size: 18,
                        color: p.quoteText,
                      ),
                    )
                  : const SizedBox.shrink(),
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
                },
                child: SizedBox(
                  width: 18,
                  height: 30,
                  child: Center(
                    child: Container(
                      width: hasKids ? 8 : 6,
                      height: hasKids ? 8 : 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isZoomRoot || node.collapsed ? accent : p.quoteText,
                        boxShadow: node.collapsed
                            ? [
                                BoxShadow(
                                  color: accent.withValues(alpha: .35),
                                  spreadRadius: 2.5,
                                ),
                              ]
                            : null,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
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
                  maxLines: 1,
                  textInputAction: TextInputAction.next,
                  onSubmitted: (_) => _insertAfter(idx),
                  onChanged: (v) {
                    node.text = v;
                    _emit();
                  },
                  cursorColor: p.cursorColor,
                  style: TextStyle(
                    color: isZoomRoot ? p.listTitle : p.bodyText,
                    fontSize: (isZoomRoot ? 17.5 : SmartisanMetrics.detailBodySize) * scale,
                    fontWeight: isZoomRoot ? FontWeight.w700 : FontWeight.w400,
                    height: 1.5,
                  ),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 5),
                    hintText: context.tr('输入节点内容'),
                    hintStyle: TextStyle(color: p.timeText.withValues(alpha: .45)),
                  ),
                ),
              ),
            ),
            if (hiddenKids > 0)
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 4),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: .16),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '+$hiddenKids',
                    style: TextStyle(fontSize: 10.5, color: accent, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            if (focused && !widget.readOnly) ...[
              IconButton(
                tooltip: context.tr('减少缩进'),
                icon: Icon(Icons.format_indent_decrease_rounded, size: 16, color: p.quoteText),
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints.tightFor(width: 26, height: 30),
                padding: EdgeInsets.zero,
                onPressed: node.indent > 0 ? () => _indentNode(idx, -1) : null,
              ),
              IconButton(
                tooltip: context.tr('增加缩进'),
                icon: Icon(Icons.format_indent_increase_rounded, size: 16, color: p.quoteText),
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints.tightFor(width: 26, height: 30),
                padding: EdgeInsets.zero,
                onPressed: () => _indentNode(idx, 1),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
