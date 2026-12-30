import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/strings.dart';
import '../../theme/smartisan_assets.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_resize.dart';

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
  const ParsedChecklistDoc({required this.header, required this.items});

  final String header;
  final List<ChecklistEntry> items;
}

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
  var seenItem = false;
  var seq = 0;

  for (final raw in lines) {
    final trimmed = raw.trimLeft();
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
    return joined.replaceFirst(RegExp(r'^#{1,3}\s+'), '');
  }

  // If no explicit checklist lines existed yet, keep line 1 as title and remaining lines as tasks.
  if (items.isEmpty && headerLines.length > 1) {
    final first = headerLines.first.replaceFirst(RegExp(r'^#{1,3}\s+'), '');
    final rest = headerLines.skip(1).where((l) => l.trim().isNotEmpty).toList();
    if (rest.isNotEmpty) {
      return ParsedChecklistDoc(
        header: first,
        items: [
          for (final l in rest)
            ChecklistEntry(
              id: 'c_${seq++}',
              text: l.trim().replaceFirst(RegExp(r'^[-*+]\s+'), ''),
            ),
        ],
      );
    }
  }

  return ParsedChecklistDoc(
    header: cleanHeader(headerLines),
    items: items.isEmpty ? [ChecklistEntry(id: 'c_0', text: '')] : items,
  );
}

String serializeMarkdownChecklist(String header, List<ChecklistEntry> items) {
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
  return out.join('\n');
}

class SmartisanChecklistEditor extends StatefulWidget {
  const SmartisanChecklistEditor({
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
  State<SmartisanChecklistEditor> createState() => _SmartisanChecklistEditorState();
}

class _SmartisanChecklistEditorState extends State<SmartisanChecklistEditor> {
  late TextEditingController _headerCtrl;
  late FocusNode _headerFocus;
  final List<ChecklistEntry> _items = [];
  final Map<String, TextEditingController> _ctrls = {};
  final Map<String, FocusNode> _focuses = {};
  String? _focusedId;
  bool _showCompleted = true;
  String _lastEmitted = '';
  int _seq = 100;

  @override
  void initState() {
    super.initState();
    _headerCtrl = TextEditingController();
    _headerFocus = FocusNode()..addListener(_onHeaderFocus);
    _loadFromMarkdown(widget.markdown);
  }

  @override
  void didUpdateWidget(covariant SmartisanChecklistEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.markdown != oldWidget.markdown && widget.markdown != _lastEmitted) {
      _loadFromMarkdown(widget.markdown);
    }
  }

  void _onHeaderFocus() {
    if (_headerFocus.hasFocus) {
      setState(() => _focusedId = null);
      widget.onEditingStarted?.call();
    }
  }

  void _loadFromMarkdown(String md) {
    _disposeItemControllers();
    final parsed = parseMarkdownChecklist(md);
    _headerCtrl.text = parsed.header;
    _items
      ..clear()
      ..addAll(parsed.items);
    for (final item in _items) {
      _ensureItemControllers(item);
    }
    _lastEmitted = md;
  }

  void _ensureItemControllers(ChecklistEntry item) {
    _ctrls.putIfAbsent(item.id, () => TextEditingController(text: item.text));
    _focuses.putIfAbsent(
      item.id,
      () => FocusNode()
        ..addListener(() {
          if (_focuses[item.id]?.hasFocus == true) {
            if (_focusedId != item.id) setState(() => _focusedId = item.id);
            widget.onEditingStarted?.call();
          }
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
    _headerCtrl.dispose();
    _headerFocus.dispose();
    _disposeItemControllers();
    super.dispose();
  }

  void _emit() {
    final serialized = serializeMarkdownChecklist(_headerCtrl.text, _items);
    _lastEmitted = serialized;
    widget.onChanged(serialized);
  }

  void _addItem({int? afterIndex, int indent = 0, bool focus = true}) {
    if (widget.readOnly) return;
    final entry = ChecklistEntry(id: 'c_${_seq++}', text: '', indent: indent.clamp(0, 3));
    _ensureItemControllers(entry);
    setState(() {
      if (afterIndex != null && afterIndex >= 0 && afterIndex < _items.length) {
        _items.insert(afterIndex + 1, entry);
      } else {
        // Insert before completed items when appending at the bottom.
        final firstDone = _items.indexWhere((e) => e.checked);
        if (firstDone >= 0) {
          _items.insert(firstDone, entry);
        } else {
          _items.add(entry);
        }
      }
    });
    _emit();
    if (focus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focuses[entry.id]?.requestFocus();
      });
    }
  }

  void _removeItem(ChecklistEntry item) {
    if (widget.readOnly || _items.length <= 1) return;
    final idx = _items.indexOf(item);
    final prevId = idx > 0 ? _items[idx - 1].id : null;
    setState(() {
      _items.removeAt(idx);
      _ctrls.remove(item.id)?.dispose();
      _focuses.remove(item.id)?.dispose();
    });
    _emit();
    if (prevId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _focuses[prevId]?.requestFocus();
        final c = _ctrls[prevId];
        if (c != null) {
          c.selection = TextSelection.collapsed(offset: c.text.length);
        }
      });
    }
  }

  void _toggleChecked(ChecklistEntry item) {
    if (widget.readOnly) return;
    HapticFeedback.selectionClick();
    setState(() {
      item.checked = !item.checked;
    });
    _emit();
  }

  void _clearCompleted() {
    if (widget.readOnly) return;
    HapticFeedback.lightImpact();
    setState(() {
      final done = _items.where((e) => e.checked).toList();
      for (final d in done) {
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
    _emit();
  }

  void _changeIndent(ChecklistEntry item, int delta) {
    if (widget.readOnly) return;
    final next = (item.indent + delta).clamp(0, 3);
    if (next == item.indent) return;
    HapticFeedback.selectionClick();
    setState(() => item.indent = next);
    _emit();
  }

  void _moveItem(ChecklistEntry item, int delta) {
    if (widget.readOnly) return;
    final idx = _items.indexOf(item);
    final target = idx + delta;
    if (idx < 0 || target < 0 || target >= _items.length) return;
    HapticFeedback.selectionClick();
    setState(() {
      final moved = _items.removeAt(idx);
      _items.insert(target, moved);
    });
    _emit();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final scale = widget.fontScale;
    final accent = p.isDark ? const Color(0xFFD1AF85) : p.titleBarColor;
    final activeItems = _items.where((e) => !e.checked).toList();
    final doneItems = _items.where((e) => e.checked).toList();
    final total = _items.where((e) => e.text.trim().isNotEmpty || e.checked).length;
    final doneCount = doneItems.length;
    final ratio = total == 0 ? 0.0 : (doneCount / total).clamp(0.0, 1.0);

    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 6, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _headerCtrl,
            focusNode: _headerFocus,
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
              hintText: context.tr('清单标题'),
              hintStyle: TextStyle(color: p.timeText.withValues(alpha: .65)),
            ),
            onChanged: (_) => _emit(),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: Color.alphaBlend(
                p.bodyText.withValues(alpha: p.isDark ? .06 : .035),
                p.paperBg,
              ),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: p.dividerDark, width: .6),
            ),
            child: Row(
              children: [
                Icon(Icons.checklist_rounded, size: 16, color: accent),
                const SizedBox(width: 7),
                Text(
                  context.english
                      ? '$doneCount / $total done'
                      : '已完成 $doneCount / $total',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: p.quoteText,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: ratio,
                      minHeight: 5,
                      backgroundColor: p.dividerDark.withValues(alpha: .6),
                      valueColor: AlwaysStoppedAnimation(accent),
                    ),
                  ),
                ),
                if (doneCount > 0 && !widget.readOnly) ...[
                  const SizedBox(width: 8),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _clearCompleted,
                    child: Text(
                      context.tr('清理已完成'),
                      style: TextStyle(
                        fontSize: 11.5,
                        color: p.warningRed.withValues(alpha: .85),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          for (final item in activeItems) _buildRow(item, p, scale, accent),
          if (!widget.readOnly)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => _addItem(),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                child: Row(
                  children: [
                    Icon(Icons.add_circle_outline_rounded, size: 18, color: accent),
                    const SizedBox(width: 8),
                    Text(
                      context.tr('添加待办事项'),
                      style: TextStyle(color: p.quoteText, fontSize: 14 * scale),
                    ),
                  ],
                ),
              ),
            ),
          if (doneItems.isNotEmpty) ...[
            const SizedBox(height: 10),
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => setState(() => _showCompleted = !_showCompleted),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                child: Row(
                  children: [
                    Icon(
                      _showCompleted
                          ? Icons.keyboard_arrow_down_rounded
                          : Icons.keyboard_arrow_right_rounded,
                      size: 18,
                      color: p.timeText,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      context.english ? 'Completed ($doneCount)' : '已完成 ($doneCount)',
                      style: TextStyle(
                        color: p.timeText,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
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
                        for (final item in doneItems) _buildRow(item, p, scale, accent),
                      ],
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRow(ChecklistEntry item, SmartisanPalette p, double scale, Color accent) {
    final ctrl = _ctrls[item.id]!;
    final focus = _focuses[item.id]!;
    final focused = _focusedId == item.id;
    final idx = _items.indexOf(item);
    return Padding(
      key: ValueKey('checklist_row_${item.id}'),
      padding: EdgeInsets.only(left: item.indent * 22.0, top: 2, bottom: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _toggleChecked(item),
              child: Image(
                image: SmartisanAssets.imageProvider(
                  item.checked ? 'todo_checked' : 'todo_unchecked',
                  isDark: false,
                  scale: 3.0,
                ),
                width: 24,
                height: 24,
                color: !item.checked && p.isDark ? const Color(0xFF7B7670) : null,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Focus(
              onKeyEvent: (node, event) {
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
                maxLines: 1,
                textInputAction: TextInputAction.next,
                onSubmitted: (_) => _addItem(afterIndex: idx, indent: item.indent),
                onChanged: (v) {
                  item.text = v;
                  _emit();
                },
                cursorColor: p.cursorColor,
                style: TextStyle(
                  color: item.checked ? p.timeText : p.bodyText,
                  fontSize: SmartisanMetrics.detailBodySize * scale,
                  height: 1.5,
                  decoration: item.checked ? TextDecoration.lineThrough : null,
                  decorationColor: p.timeText,
                ),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 5),
                  hintText: context.tr('待办内容'),
                  hintStyle: TextStyle(color: p.timeText.withValues(alpha: .45)),
                ),
              ),
            ),
          ),
          if (focused && !widget.readOnly) ...[
            IconButton(
              tooltip: context.tr('减少缩进'),
              icon: Icon(Icons.format_indent_decrease_rounded, size: 16, color: p.quoteText),
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 28, height: 30),
              padding: EdgeInsets.zero,
              onPressed: item.indent > 0 ? () => _changeIndent(item, -1) : null,
            ),
            IconButton(
              tooltip: context.tr('增加缩进'),
              icon: Icon(Icons.format_indent_increase_rounded, size: 16, color: p.quoteText),
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 28, height: 30),
              padding: EdgeInsets.zero,
              onPressed: item.indent < 3 ? () => _changeIndent(item, 1) : null,
            ),
            IconButton(
              tooltip: context.tr('上移'),
              icon: Icon(Icons.arrow_upward_rounded, size: 15, color: p.quoteText),
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 26, height: 30),
              padding: EdgeInsets.zero,
              onPressed: idx > 0 ? () => _moveItem(item, -1) : null,
            ),
            IconButton(
              tooltip: context.tr('下移'),
              icon: Icon(Icons.arrow_downward_rounded, size: 15, color: p.quoteText),
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 26, height: 30),
              padding: EdgeInsets.zero,
              onPressed: idx < _items.length - 1 ? () => _moveItem(item, 1) : null,
            ),
          ],
        ],
      ),
    );
  }
}
