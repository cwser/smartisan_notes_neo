import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/strings.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_app_bar.dart';
import '../../widgets/smartisan_dialogs.dart';
import '../editor/editor_surfaces.dart';

class TodosHubPage extends StatefulWidget {
  const TodosHubPage({
    super.key,
    required this.controller,
    required this.onOpenNote,
  });

  final AppController controller;
  final ValueChanged<String> onOpenNote;

  @override
  State<TodosHubPage> createState() => _TodosHubPageState();
}

enum _TodoFilter { pending, all, completed }

class _TodosHubPageState extends State<TodosHubPage> {
  List<TodoItemModel> _items = const [];
  final Set<String> _toggling = {};
  bool _loading = true;
  _TodoFilter _filter = _TodoFilter.pending;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await widget.controller.core.listTodos();
      if (!mounted) return;
      setState(() {
        _items = list;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggle(TodoItemModel item) async {
    final key = '${item.noteId}:${item.lineIndex}';
    if (!_toggling.add(key)) return;
    HapticFeedback.selectionClick();
    try {
      await widget.controller.core.toggleTodoItem(item.noteId, item.lineIndex, !item.checked);
      widget.controller.scheduleAutoSync();
      await Future.wait([_load(), widget.controller.refreshAll()]);
    } catch (_) {
      if (mounted) showSmartisanToast(context, '更新待办状态失败，请重试');
    } finally {
      _toggling.remove(key);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.paletteFor(context);
    final isDark = p.isDark;
    final accent = isDark ? const Color(0xFFD1AF85) : p.titleBarColor;
    final pendingCount = _items.where((e) => !e.checked).length;
    final doneCount = _items.where((e) => e.checked).length;
    final visible = switch (_filter) {
      _TodoFilter.pending => _items.where((e) => !e.checked).toList(),
      _TodoFilter.completed => _items.where((e) => e.checked).toList(),
      _TodoFilter.all => _items,
    };

    // Group visible todos by noteId while preserving order.
    final grouped = <String, List<TodoItemModel>>{};
    for (final item in visible) {
      grouped.putIfAbsent(item.noteId, () => []).add(item);
    }
    final groupEntries = grouped.entries.toList(growable: false);

    Widget filterPill(_TodoFilter value, String label, int count) {
      final selected = _filter == value;
      return GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _filter = value);
        },
        child: AnimatedContainer(
          duration: SmartisanMotion.listAdjust,
          curve: SmartisanMotion.decelerateQuint,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? accent
                : (isDark ? const Color(0xFF282628) : const Color(0xFFFFFCF6)),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: selected ? accent : p.dividerDark,
              width: 0.7,
            ),
            boxShadow: selected
                ? null
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? .20 : .05),
                      blurRadius: 3,
                      offset: const Offset(0, 1),
                    ),
                  ],
          ),
          child: Text(
            '${context.tr(label)} ($count)',
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? p.paperBg : p.listTitle,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: p.windowBg,
      body: SmartisanWoodBackground(
        isDark: isDark,
        child: Column(
          children: [
            SmartisanTitleBar(
              palette: p,
              title: context.tr('全部待办'),
              leading: SmartisanTitleBarIconButton(
                isDark: isDark,
                assetKey: 'btn_back',
                tooltip: context.tr('返回'),
                onTap: () => Navigator.pop(context),
              ),
              trailing: SmartisanTitleBarIconButton(
                isDark: isDark,
                tooltip: context.tr('刷新'),
                icon: Icon(Icons.refresh_rounded, color: p.titleBarText, size: 20),
                onTap: _load,
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
              child: Row(
                children: [
                  filterPill(_TodoFilter.pending, '未完成', pendingCount),
                  const SizedBox(width: 8),
                  filterPill(_TodoFilter.completed, '已完成', doneCount),
                  const SizedBox(width: 8),
                  filterPill(_TodoFilter.all, '全部', _items.length),
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? Center(
                      child: CircularProgressIndicator.adaptive(
                        valueColor: AlwaysStoppedAnimation(accent),
                      ),
                    )
                  : grouped.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.task_alt_rounded, size: 42, color: p.timeText),
                          const SizedBox(height: 10),
                          Text(
                            context.tr(
                              _filter == _TodoFilter.pending
                                  ? '暂无未完成待办事项'
                                  : '暂无待办事项（在便签中使用待办即可自动汇总）',
                            ),
                            style: TextStyle(color: p.quoteText, fontSize: 14.5),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                      itemCount: groupEntries.length,
                      itemBuilder: (ctx, groupIdx) {
                        final entry = groupEntries[groupIdx];
                        return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF222022) : const Color(0xFFFFFCF6),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: p.dividerDark, width: .7),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                InkWell(
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(10),
                                  ),
                                  onTap: () {
                                    Navigator.pop(context);
                                    widget.onOpenNote(entry.key);
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(14, 10, 10, 8),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.description_outlined,
                                          size: 15,
                                          color: accent,
                                        ),
                                        const SizedBox(width: 7),
                                        Expanded(
                                          child: Text(
                                            entry.value.first.noteTitle,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w600,
                                              color: p.listTitle,
                                            ),
                                          ),
                                        ),
                                        Icon(
                                          Icons.chevron_right_rounded,
                                          size: 17,
                                          color: p.timeText,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                Divider(height: 1, color: p.dividerDark),
                                for (final todo in entry.value)
                                  InkWell(
                                    onTap: () => _toggle(todo),
                                    child: Padding(
                                      padding: EdgeInsets.fromLTRB(
                                        14 + todo.indent * 18.0,
                                        9,
                                        14,
                                        9,
                                      ),
                                      child: Row(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Padding(
                                            padding: const EdgeInsets.only(top: 2.5),
                                            child: AnimatedSwitcher(
                                              duration: const Duration(milliseconds: 180),
                                              switchInCurve: Curves.easeOutBack,
                                              transitionBuilder: (child, anim) =>
                                                  ScaleTransition(scale: anim, child: child),
                                              child: Image(
                                                key: ValueKey(todo.checked),
                                                image: editorImage(
                                                  todo.checked ? 'todo_checked' : 'todo_notCheck',
                                                  false,
                                                ),
                                                width: 15,
                                                height: 15,
                                                color: !todo.checked && isDark
                                                    ? const Color(0xFF9A9188)
                                                    : null,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              todo.text,
                                              style: TextStyle(
                                                fontSize: 14.5,
                                                height: 1.4,
                                                color: todo.checked ? p.timeText : p.bodyText,
                                                decoration: todo.checked
                                                    ? TextDecoration.lineThrough
                                                    : null,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
