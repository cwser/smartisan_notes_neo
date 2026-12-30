import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/strings.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_assets.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_dialogs.dart';

class PaletteCommand {
  const PaletteCommand({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.keywords,
    this.shortcut,
    required this.onRun,
  });

  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final String keywords;
  final String? shortcut;
  final VoidCallback onRun;
}

Future<void> showCommandPalette(
  BuildContext context, {
  required AppController controller,
  required SmartisanPalette palette,
  required List<PaletteCommand> commands,
  required ValueChanged<String> onOpenNote,
}) async {
  await showSmartisanPopup<void>(
    context: context,
    builder: (ctx) => _CommandPaletteDialog(
      controller: controller,
      palette: palette,
      commands: commands,
      onOpenNote: onOpenNote,
    ),
  );
}

class _CommandPaletteDialog extends StatefulWidget {
  const _CommandPaletteDialog({
    required this.controller,
    required this.palette,
    required this.commands,
    required this.onOpenNote,
  });

  final AppController controller;
  final SmartisanPalette palette;
  final List<PaletteCommand> commands;
  final ValueChanged<String> onOpenNote;

  @override
  State<_CommandPaletteDialog> createState() => _CommandPaletteDialogState();
}

sealed class _PaletteRow {}

class _CommandRow extends _PaletteRow {
  _CommandRow(this.command);
  final PaletteCommand command;
}

class _NoteRow extends _PaletteRow {
  _NoteRow(this.note);
  final NoteSummaryModel note;
}

class _CommandPaletteDialogState extends State<_CommandPaletteDialog> {
  final _ctrl = TextEditingController();
  int _selected = 0;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  List<_PaletteRow> _buildRows() {
    final q = _ctrl.text.trim().toLowerCase();
    final cmds = widget.commands.where((c) {
      if (q.isEmpty) return true;
      return c.title.toLowerCase().contains(q) ||
          c.subtitle.toLowerCase().contains(q) ||
          c.keywords.toLowerCase().contains(q);
    });
    final notes = widget.controller.notes
        .where((n) => !n.isLocked && n.deletedAt == null)
        .where(
          (n) =>
              q.isEmpty ||
              n.title.toLowerCase().contains(q) ||
              n.excerpt.toLowerCase().contains(q),
        )
        .take(q.isEmpty ? 5 : 10);
    return [
      if (q.isNotEmpty) ...[
        for (final n in notes) _NoteRow(n),
        for (final c in cmds) _CommandRow(c),
      ] else ...[
        for (final c in cmds) _CommandRow(c),
        for (final n in notes) _NoteRow(n),
      ],
    ];
  }

  void _activate(_PaletteRow row) {
    Navigator.pop(context);
    switch (row) {
      case _CommandRow(:final command):
        command.onRun();
      case _NoteRow(:final note):
        widget.onOpenNote(note.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final accent = p.isDark ? const Color(0xFFD1AF85) : p.titleBarColor;
    final rows = _buildRows();
    if (_selected >= rows.length) _selected = rows.isEmpty ? 0 : rows.length - 1;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 44),
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 480),
        child: Container(
          decoration: BoxDecoration(
            color: p.isDark ? const Color(0xFF242224) : const Color(0xFFFFFCF6),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.dividerDark, width: .9),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: p.isDark ? .55 : .22),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Focus(
            onKeyEvent: (_, event) {
              if (event is! KeyDownEvent) return KeyEventResult.ignored;
              if (event.logicalKey == LogicalKeyboardKey.escape) {
                Navigator.of(context).pop();
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.arrowDown && rows.isNotEmpty) {
                setState(() => _selected = (_selected + 1) % rows.length);
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.arrowUp && rows.isNotEmpty) {
                setState(() => _selected = (_selected - 1 + rows.length) % rows.length);
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.enter && rows.isNotEmpty) {
                _activate(rows[_selected]);
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                  child: Row(
                    children: [
                      Icon(Icons.search_rounded, size: 20, color: accent),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _ctrl,
                          autofocus: true,
                          onChanged: (_) => setState(() => _selected = 0),
                          onSubmitted: (_) {
                            if (rows.isNotEmpty) _activate(rows[_selected]);
                          },
                          style: TextStyle(color: p.listTitle, fontSize: 15.5),
                          cursorColor: p.cursorColor,
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            isDense: true,
                            hintText: context.tr('搜索便签、切换视图或输入命令…'),
                            hintStyle: TextStyle(color: p.timeText, fontSize: 14.5),
                          ),
                        ),
                      ),
                      GestureDetector(
                        onTap: () => Navigator.of(context).pop(),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: p.bodyText.withValues(alpha: .07),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            'ESC',
                            style: TextStyle(fontSize: 10.5, color: p.timeText),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: p.dividerDark),
                if (rows.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(28),
                    child: Text(
                      context.tr('未找到匹配的便签或命令'),
                      style: TextStyle(color: p.timeText, fontSize: 14),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      itemCount: rows.length,
                      itemBuilder: (_, i) {
                        final row = rows[i];
                        final active = i == _selected;
                        final bg = active
                            ? accent.withValues(alpha: p.isDark ? .20 : .12)
                            : Colors.transparent;
                        return InkWell(
                          onTap: () => _activate(row),
                          onHover: (h) {
                            if (h && _selected != i) setState(() => _selected = i);
                          },
                          child: Container(
                            color: bg,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                            child: switch (row) {
                              _CommandRow(:final command) => Row(
                                children: [
                                  Icon(command.icon, size: 18, color: active ? accent : p.quoteText),
                                  const SizedBox(width: 11),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          context.tr(command.title),
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w500,
                                            color: p.listTitle,
                                          ),
                                        ),
                                        Text(
                                          context.tr(command.subtitle),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(fontSize: 11.5, color: p.timeText),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (command.shortcut != null)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: p.bodyText.withValues(alpha: .07),
                                        borderRadius: BorderRadius.circular(5),
                                        border: Border.all(color: p.dividerDark, width: .5),
                                      ),
                                      child: Text(
                                        command.shortcut!,
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: p.quoteText,
                                          fontFamily: 'monospace',
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              _NoteRow(:final note) => Row(
                                children: [
                                  Icon(
                                    Icons.description_outlined,
                                    size: 17,
                                    color: active ? accent : p.quoteText,
                                  ),
                                  const SizedBox(width: 11),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          note.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w500,
                                            color: p.listTitle,
                                          ),
                                        ),
                                        if (note.excerpt.isNotEmpty)
                                          Text(
                                            note.excerpt,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(fontSize: 11.5, color: p.timeText),
                                          ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    context.tr('打开便签'),
                                    style: TextStyle(fontSize: 11, color: p.timeText),
                                  ),
                                ],
                              ),
                            },
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showShortcutsGuideSheet(BuildContext context, SmartisanPalette palette) async {
  const entries = [
    ('新建便签', '⌘N / Ctrl+N'),
    ('快速捕获浮窗', '⌘⇧N / Ctrl+Shift+N'),
    ('全局命令面板与快速跳转', '⌘K / Ctrl+K'),
    ('打开或新建今日日记', '⌘D / Ctrl+D'),
    ('页内查找与替换', '⌘F / Ctrl+F'),
    ('全局搜索便签', '⌘⇧F / Ctrl+Shift+F'),
    ('切换 Markdown 实时预览', '⌘P / Ctrl+P'),
    ('专注写作模式', '⌘⇧↵ / Ctrl+Shift+Enter'),
    ('手动立即同步', '⌘⇧S / Ctrl+Shift+S'),
    ('打开设置', '⌘, / Ctrl+,'),
    ('加粗 / 斜体 / 行内代码', '⌘B / ⌘I / ⌘E'),
    ('一级 / 二级 / 三级标题', '⌘1 / ⌘2 / ⌘3'),
    ('斜杠命令 / 双向链接补全', '/   与   [['),
  ];
  final isDark = palette.isDark;
  await showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: isDark ? const Color(0xFF1C1A1C) : const Color(0xFFF7F7F7),
    barrierColor: Colors.black.withValues(alpha: isDark ? 0.56 : 0.34),
    sheetAnimationStyle: const AnimationStyle(
      duration: SmartisanMotion.bottomSheet,
      reverseDuration: SmartisanMotion.bottomSheet,
      curve: SmartisanMotion.decelerateExpo,
      reverseCurve: SmartisanMotion.decelerateQuint,
    ),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
    ),
    clipBehavior: Clip.antiAlias,
    constraints: BoxConstraints(
      maxWidth: 520,
      maxHeight: MediaQuery.sizeOf(context).height * .72,
    ),
    builder: (ctx) {
      final p = palette;
      final titleColor = isDark ? const Color(0xFFA8A8A8) : const Color(0xFF666666);
      return SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              height: 48,
              decoration: BoxDecoration(
                image: DecorationImage(
                  image: AssetImage(SmartisanAssets.path('dialog_title_bg', isDark: isDark)),
                  fit: BoxFit.fill,
                ),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Text(
                    ctx.tr('快捷键一览'),
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: titleColor,
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: IconButton(
                      tooltip: ctx.tr('关闭'),
                      icon: Image.asset(
                        'assets/ios/icon_navbar_close.png',
                        width: 28,
                        height: 28,
                        color: isDark ? Colors.white54 : const Color(0xFF858585),
                      ),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: p.dividerDark),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                itemCount: entries.length,
                separatorBuilder: (_, _) => Divider(height: 1, color: p.dividerDark.withValues(alpha: .5)),
                itemBuilder: (_, i) {
                  final (label, keys) = entries[i];
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            ctx.tr(label),
                            style: TextStyle(fontSize: 14, color: p.bodyText),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: p.bodyText.withValues(alpha: .07),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: p.dividerDark, width: .6),
                          ),
                          child: Text(
                            keys,
                            style: TextStyle(
                              fontSize: 12,
                              fontFamily: 'monospace',
                              color: p.quoteText,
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
      );
    },
  );
}
