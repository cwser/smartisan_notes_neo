import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../l10n/strings.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_assets.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_dialogs.dart';
import '../../widgets/smartisan_resize.dart';

// ==================== SLASH COMMAND MENU ====================

enum SlashCommandKind {
  heading1,
  heading2,
  heading3,
  todo,
  bullet,
  ordered,
  quote,
  codeBlock,
  toggleBlock,
  divider,
  table,
  mathBlock,
  dateStamp,
  wikiLink,
  image,
  smartLink,
  voiceMemo,
  aiWrite,
}

class SlashCommandItem {
  const SlashCommandItem({
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.keywords,
  });

  final SlashCommandKind kind;
  final String title;
  final String subtitle;
  final IconData icon;
  final String keywords;
}

const List<SlashCommandItem> kSlashCommands = [
  SlashCommandItem(
    kind: SlashCommandKind.heading1,
    title: '一级标题',
    subtitle: '# 大标题',
    icon: Icons.title_rounded,
    keywords: 'h1 title bt biaoti 标题',
  ),
  SlashCommandItem(
    kind: SlashCommandKind.heading2,
    title: '二级标题',
    subtitle: '## 小节标题',
    icon: Icons.format_size_rounded,
    keywords: 'h2 subtitle 标题',
  ),
  SlashCommandItem(
    kind: SlashCommandKind.heading3,
    title: '三级标题',
    subtitle: '### 子标题',
    icon: Icons.text_fields_rounded,
    keywords: 'h3 标题',
  ),
  SlashCommandItem(
    kind: SlashCommandKind.todo,
    title: '待办事项',
    subtitle: '- [ ] 复选框任务',
    icon: Icons.check_box_outlined,
    keywords: 'todo task check db 待办 清单',
  ),
  SlashCommandItem(
    kind: SlashCommandKind.bullet,
    title: '无序列表',
    subtitle: '- 项目符号',
    icon: Icons.format_list_bulleted_rounded,
    keywords: 'list bullet ul 列表',
  ),
  SlashCommandItem(
    kind: SlashCommandKind.ordered,
    title: '有序列表',
    subtitle: '1. 编号列表',
    icon: Icons.format_list_numbered_rounded,
    keywords: 'ol number ordered 有序 编号',
  ),
  SlashCommandItem(
    kind: SlashCommandKind.quote,
    title: '引用块',
    subtitle: '> 摘录或批注',
    icon: Icons.format_quote_rounded,
    keywords: 'quote yy 引用',
  ),
  SlashCommandItem(
    kind: SlashCommandKind.codeBlock,
    title: '代码块',
    subtitle: '``` 语法高亮代码',
    icon: Icons.code_rounded,
    keywords: 'code dm 代码',
  ),
  SlashCommandItem(
    kind: SlashCommandKind.toggleBlock,
    title: '可折叠块',
    subtitle: '收起长段细节',
    icon: Icons.unfold_more_rounded,
    keywords: 'toggle collapse details zd 折叠',
  ),
  SlashCommandItem(
    kind: SlashCommandKind.table,
    title: '插入表格',
    subtitle: '可视化编辑 Markdown 表格',
    icon: Icons.table_chart_outlined,
    keywords: 'table bg 表格',
  ),
  SlashCommandItem(
    kind: SlashCommandKind.divider,
    title: '分割线',
    subtitle: '--- 段落分隔',
    icon: Icons.horizontal_rule_rounded,
    keywords: 'hr divider line fgx 分割线',
  ),
  SlashCommandItem(
    kind: SlashCommandKind.mathBlock,
    title: '数学公式',
    subtitle: r'$$ LaTeX 公式块',
    icon: Icons.functions_rounded,
    keywords: 'math latex formula gs 公式',
  ),
  SlashCommandItem(
    kind: SlashCommandKind.dateStamp,
    title: '当前日期与时间',
    subtitle: '插入今天时间戳',
    icon: Icons.today_rounded,
    keywords: 'date time today rq 日期 时间',
  ),
  SlashCommandItem(
    kind: SlashCommandKind.wikiLink,
    title: '双链其他便签',
    subtitle: '[[便签标题]] 关联笔记',
    icon: Icons.link_rounded,
    keywords: 'wiki link backlink sl 双链 链接',
  ),
  SlashCommandItem(
    kind: SlashCommandKind.image,
    title: '插入图片',
    subtitle: '从相册或文件选择图片',
    icon: Icons.image_outlined,
    keywords: 'image photo pic tp 图片',
  ),
  SlashCommandItem(
    kind: SlashCommandKind.smartLink,
    title: '粘贴网页标题链接',
    subtitle: '自动抓取剪贴板链接标题',
    icon: Icons.public_rounded,
    keywords: 'url paste web title lj 网页 链接',
  ),
  SlashCommandItem(
    kind: SlashCommandKind.voiceMemo,
    title: '语音速记转文字',
    subtitle: '录音或导入音频并转写',
    icon: Icons.mic_none_rounded,
    keywords: 'voice audio mic yy 语音 录音',
  ),
  SlashCommandItem(
    kind: SlashCommandKind.aiWrite,
    title: 'AI 写作助手',
    subtitle: '续写、润色、整理与头脑风暴',
    icon: Icons.auto_awesome_outlined,
    keywords: 'ai write polish 写作',
  ),
];

class SlashCommandBar extends StatelessWidget {
  const SlashCommandBar({
    super.key,
    required this.palette,
    required this.query,
    required this.onSelect,
    required this.onDismiss,
  });

  final SmartisanPalette palette;
  final String query;
  final ValueChanged<SlashCommandKind> onSelect;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final q = query.trim().toLowerCase();
    final items = q.isEmpty
        ? kSlashCommands
        : kSlashCommands
            .where(
              (c) =>
                  c.title.toLowerCase().contains(q) ||
                  c.subtitle.toLowerCase().contains(q) ||
                  c.keywords.toLowerCase().contains(q),
            )
            .toList();
    final accent = p.isDark ? const Color(0xFFD1AF85) : p.titleBarColor;
    return Material(
      color: Colors.transparent,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
        constraints: const BoxConstraints(maxHeight: 220),
        decoration: BoxDecoration(
          color: p.isDark ? const Color(0xFF262426) : const Color(0xFFFFFCF6),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: p.dividerDark, width: .8),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: p.isDark ? .45 : .14),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 6, 4),
              child: Row(
                children: [
                  Icon(Icons.bolt_rounded, size: 14, color: accent),
                  const SizedBox(width: 5),
                  Text(
                    q.isEmpty
                        ? context.tr('斜杠命令 · 插入块或工具')
                        : '${context.tr("筛选")}：$q',
                    style: TextStyle(fontSize: 11.5, color: p.quoteText, fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onDismiss,
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(Icons.close_rounded, size: 14, color: p.timeText),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: p.dividerDark),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                  context.tr('没有匹配的命令'),
                  style: TextStyle(color: p.timeText, fontSize: 13),
                ),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final item = items[i];
                    return InkWell(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        onSelect(item.kind);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        child: Row(
                          children: [
                            Container(
                              width: 26,
                              height: 26,
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: p.isDark ? .18 : .10),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Icon(item.icon, size: 15, color: accent),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                context.tr(item.title),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: p.listTitle,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                context.tr(item.subtitle),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.end,
                                style: TextStyle(fontSize: 11.5, color: p.timeText),
                              ),
                            ),
                          ],
                        ),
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

// ==================== WIKI-LINK AUTOCOMPLETE BAR ====================

class WikiLinkSuggestBar extends StatelessWidget {
  const WikiLinkSuggestBar({
    super.key,
    required this.palette,
    required this.query,
    required this.candidates,
    required this.onSelect,
    required this.onDismiss,
  });

  final SmartisanPalette palette;
  final String query;
  final List<NoteSummaryModel> candidates;
  final ValueChanged<String> onSelect;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final q = query.trim().toLowerCase();
    final matches = candidates
        .where((n) => !n.isLocked && n.deletedAt == null)
        .where((n) => q.isEmpty || n.title.toLowerCase().contains(q))
        .take(8)
        .toList();
    final accent = p.isDark ? const Color(0xFFD1AF85) : p.titleBarColor;
    return Material(
      color: Colors.transparent,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
        constraints: const BoxConstraints(maxHeight: 190),
        decoration: BoxDecoration(
          color: p.isDark ? const Color(0xFF262426) : const Color(0xFFFFFCF6),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: p.dividerDark, width: .8),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: p.isDark ? .45 : .14),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 6, 4),
              child: Row(
                children: [
                  Icon(Icons.link_rounded, size: 14, color: p.linkBlue),
                  const SizedBox(width: 5),
                  Text(
                    context.tr('插入双向链接'),
                    style: TextStyle(fontSize: 11.5, color: p.quoteText, fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  GestureDetector(
                    onTap: onDismiss,
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(Icons.close_rounded, size: 14, color: p.timeText),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: p.dividerDark),
            if (matches.isEmpty && q.isNotEmpty)
              ListTile(
                dense: true,
                leading: Icon(Icons.add_circle_outline_rounded, size: 17, color: accent),
                title: Text(
                  context.english ? 'Link to "[[$query]]"' : '链接到新便签「[[$query]]」',
                  style: TextStyle(color: p.listTitle, fontSize: 13.5),
                ),
                onTap: () => onSelect(query.trim()),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  itemCount: matches.length,
                  itemBuilder: (_, i) {
                    final note = matches[i];
                    return InkWell(
                      onTap: () => onSelect(note.title),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        child: Row(
                          children: [
                            Icon(Icons.description_outlined, size: 15, color: p.quoteText),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                note.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: p.listTitle, fontSize: 13.5),
                              ),
                            ),
                          ],
                        ),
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

// ==================== IN-NOTE FIND & REPLACE BAR ====================

class EditorFindBar extends StatefulWidget {
  const EditorFindBar({
    super.key,
    required this.palette,
    required this.findController,
    required this.replaceController,
    required this.matchCount,
    required this.activeMatchIndex,
    required this.readOnly,
    required this.onQueryChanged,
    required this.onPrevious,
    required this.onNext,
    required this.onReplaceOne,
    required this.onReplaceAll,
    required this.onClose,
  });

  final SmartisanPalette palette;
  final TextEditingController findController;
  final TextEditingController replaceController;
  final int matchCount;
  final int activeMatchIndex;
  final bool readOnly;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onReplaceOne;
  final VoidCallback onReplaceAll;
  final VoidCallback onClose;

  @override
  State<EditorFindBar> createState() => _EditorFindBarState();
}

class _EditorFindBarState extends State<EditorFindBar> {
  bool _showReplace = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final accent = p.isDark ? const Color(0xFFD1AF85) : p.titleBarColor;
    final countLabel = widget.findController.text.isEmpty
        ? ''
        : widget.matchCount == 0
        ? '0/0'
        : '${widget.activeMatchIndex + 1}/${widget.matchCount}';

    Widget field(TextEditingController ctrl, String hint, {ValueChanged<String>? onChanged, VoidCallback? onSubmit}) {
      return Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          color: p.isDark ? const Color(0xFF1F1D1F) : Colors.white,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: p.dividerDark, width: .7),
        ),
        child: TextField(
          controller: ctrl,
          autofocus: onChanged != null,
          onChanged: onChanged,
          onSubmitted: onSubmit == null ? null : (_) => onSubmit(),
          style: TextStyle(color: p.bodyText, fontSize: 13),
          cursorColor: p.cursorColor,
          decoration: InputDecoration(
            border: InputBorder.none,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(vertical: 7),
            hintText: context.tr(hint),
            hintStyle: TextStyle(color: p.timeText, fontSize: 12.5),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 7, 8, 7),
      decoration: BoxDecoration(
        color: p.isDark ? const Color(0xFF282628) : const Color(0xFFF6ECDA),
        border: Border(bottom: BorderSide(color: p.dividerDark, width: .7)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (!widget.readOnly)
                IconButton(
                  tooltip: context.tr(_showReplace ? '隐藏替换' : '展开替换'),
                  icon: Icon(
                    _showReplace ? Icons.expand_less_rounded : Icons.find_replace_rounded,
                    size: 17,
                    color: p.quoteText,
                  ),
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints.tightFor(width: 28, height: 30),
                  padding: EdgeInsets.zero,
                  onPressed: () => setState(() => _showReplace = !_showReplace),
                ),
              Expanded(
                child: field(
                  widget.findController,
                  '页内查找',
                  onChanged: widget.onQueryChanged,
                  onSubmit: widget.onNext,
                ),
              ),
              if (countLabel.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  child: Text(
                    countLabel,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: widget.matchCount == 0 ? p.warningRed : p.quoteText,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              IconButton(
                tooltip: context.tr('上一个'),
                icon: Icon(Icons.keyboard_arrow_up_rounded, size: 19, color: p.bodyText),
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints.tightFor(width: 28, height: 30),
                padding: EdgeInsets.zero,
                onPressed: widget.matchCount > 0 ? widget.onPrevious : null,
              ),
              IconButton(
                tooltip: context.tr('下一个'),
                icon: Icon(Icons.keyboard_arrow_down_rounded, size: 19, color: p.bodyText),
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints.tightFor(width: 28, height: 30),
                padding: EdgeInsets.zero,
                onPressed: widget.matchCount > 0 ? widget.onNext : null,
              ),
              IconButton(
                tooltip: context.tr('关闭'),
                icon: Icon(Icons.close_rounded, size: 17, color: p.timeText),
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints.tightFor(width: 28, height: 30),
                padding: EdgeInsets.zero,
                onPressed: widget.onClose,
              ),
            ],
          ),
          if (_showReplace && !widget.readOnly) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                const SizedBox(width: 28),
                Expanded(
                  child: field(widget.replaceController, '替换为'),
                ),
                const SizedBox(width: 6),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: accent,
                    minimumSize: const Size(0, 30),
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  onPressed: widget.matchCount > 0 ? widget.onReplaceOne : null,
                  child: Text(context.tr('替换')),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: accent,
                    minimumSize: const Size(0, 30),
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  onPressed: widget.matchCount > 0 ? widget.onReplaceAll : null,
                  child: Text(context.tr('全部替换')),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// ==================== VISUAL MARKDOWN TABLE EDITOR ====================

Future<String?> showMarkdownTableEditor(BuildContext context, SmartisanPalette palette) async {
  var rows = 3;
  var cols = 3;
  final grid = List.generate(
    6,
    (r) => List.generate(
      6,
      (c) => TextEditingController(
        text: r == 0 ? '列 ${c + 1}' : '',
      ),
    ),
  );
  try {
    return await showSmartisanPopup<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          final p = palette;
          final accent = p.isDark ? const Color(0xFFD1AF85) : p.titleBarColor;
          return SmartisanDialogFrame(
            isDark: p.isDark,
            title: '插入 Markdown 表格',
            confirmText: '插入表格',
            onCancel: () => Navigator.pop(ctx),
            onConfirm: () {
              String esc(String s) => s.replaceAll('|', r'\|').replaceAll('\n', ' ').trim();
              final header =
                  '| ${[for (var c = 0; c < cols; c++) esc(grid[0][c].text).isEmpty ? '列${c + 1}' : esc(grid[0][c].text)].join(' | ')} |';
              final sep = '| ${List.filled(cols, '---').join(' | ')} |';
              final bodyRows = [
                for (var r = 1; r < rows; r++)
                  '| ${[for (var c = 0; c < cols; c++) esc(grid[r][c].text)].join(' | ')} |',
              ];
              Navigator.pop(ctx, [header, sep, ...bodyRows].join('\n'));
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 300),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Text('${ctx.tr("行数")}：$rows', style: TextStyle(color: p.quoteText, fontSize: 12.5)),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.remove_circle_outline, size: 17),
                          onPressed: rows > 2 ? () => setState(() => rows--) : null,
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.add_circle_outline, size: 17),
                          onPressed: rows < 6 ? () => setState(() => rows++) : null,
                        ),
                        const Spacer(),
                        Text('${ctx.tr("列数")}：$cols', style: TextStyle(color: p.quoteText, fontSize: 12.5)),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.remove_circle_outline, size: 17),
                          onPressed: cols > 2 ? () => setState(() => cols--) : null,
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.add_circle_outline, size: 17),
                          onPressed: cols < 6 ? () => setState(() => cols++) : null,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    for (var r = 0; r < rows; r++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: Row(
                          children: [
                            for (var c = 0; c < cols; c++)
                              Expanded(
                                child: Padding(
                                  padding: EdgeInsets.only(right: c == cols - 1 ? 0 : 5),
                                  child: TextField(
                                    controller: grid[r][c],
                                    style: TextStyle(
                                      color: p.bodyText,
                                      fontSize: 12.5,
                                      fontWeight: r == 0 ? FontWeight.w600 : FontWeight.w400,
                                    ),
                                    decoration: InputDecoration(
                                      isDense: true,
                                      contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 7,
                                      ),
                                      filled: true,
                                      fillColor: r == 0
                                          ? accent.withValues(alpha: p.isDark ? .18 : .09)
                                          : (p.isDark ? const Color(0xFF1E1C1E) : Colors.white),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(5),
                                        borderSide: BorderSide(color: p.dividerDark),
                                      ),
                                      hintText: r == 0 ? '表头' : '内容',
                                      hintStyle: TextStyle(color: p.timeText, fontSize: 11.5),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  } finally {
    for (final row in grid) {
      for (final ctrl in row) {
        ctrl.dispose();
      }
    }
  }
}

// ==================== BACKLINKS PANEL ====================

class BacklinksPanel extends StatefulWidget {
  const BacklinksPanel({
    super.key,
    required this.palette,
    required this.backlinks,
    required this.onOpenNote,
  });

  final SmartisanPalette palette;
  final List<NoteSummaryModel> backlinks;
  final ValueChanged<String> onOpenNote;

  @override
  State<BacklinksPanel> createState() => _BacklinksPanelState();
}

class _BacklinksPanelState extends State<BacklinksPanel> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    if (widget.backlinks.isEmpty) return const SizedBox.shrink();
    final p = widget.palette;
    final accent = p.isDark ? const Color(0xFFD1AF85) : p.titleBarColor;
    return Padding(
      padding: const EdgeInsets.fromLTRB(30, 12, 16, 4),
      child: Container(
        decoration: BoxDecoration(
          color: Color.alphaBlend(
            p.bodyText.withValues(alpha: p.isDark ? .06 : .035),
            p.paperBg,
          ),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: p.dividerDark, width: .6),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => setState(() => _expanded = !_expanded),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                child: Row(
                  children: [
                    Icon(Icons.call_received_rounded, size: 14, color: accent),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        context.english
                            ? 'Backlinks (${widget.backlinks.length})'
                            : '反向链接 (${widget.backlinks.length})',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: p.quoteText,
                        ),
                      ),
                    ),
                    Icon(
                      _expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                      size: 18,
                      color: p.timeText,
                    ),
                  ],
                ),
              ),
            ),
            SmartisanResize(
              child: _expanded
                  ? Column(
                      children: [
                        Divider(height: 1, color: p.dividerDark),
                        for (final item in widget.backlinks)
                          InkWell(
                            onTap: () => widget.onOpenNote(item.id),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              child: Row(
                                children: [
                                  Icon(Icons.description_outlined, size: 14, color: p.linkBlue),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            color: p.listTitle,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                        if (item.excerpt.isNotEmpty)
                                          Text(
                                            item.excerpt,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(fontSize: 11.5, color: p.timeText),
                                          ),
                                      ],
                                    ),
                                  ),
                                  Icon(Icons.chevron_right_rounded, size: 16, color: p.timeText),
                                ],
                              ),
                            ),
                          ),
                      ],
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}

// ==================== DOCUMENT TOC SHEET ====================

class TocHeadingEntry {
  const TocHeadingEntry({
    required this.level,
    required this.title,
    required this.lineIndex,
    required this.charOffset,
  });

  final int level;
  final String title;
  final int lineIndex;
  final int charOffset;
}

final RegExp _kTocHeadingRe = RegExp(r'^(#{1,3})\s+(.+)$');
final RegExp _kTocCenterHeadingRe = RegExp(
  r'''^<h([1-3])\s+align\s*=\s*["']center["']\s*>(.+)</h\1>$''',
  caseSensitive: false,
);

List<TocHeadingEntry> extractMarkdownHeadings(String markdown) {
  final out = <TocHeadingEntry>[];
  final lines = markdown.split('\n');
  var inFence = false;
  var offset = 0;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final trimmed = line.trim();
    if (trimmed.startsWith('```')) {
      inFence = !inFence;
    } else if (!inFence) {
      final m = _kTocHeadingRe.firstMatch(trimmed);
      if (m != null) {
        out.add(
          TocHeadingEntry(
            level: m.group(1)!.length,
            title: m.group(2)!.trim(),
            lineIndex: i,
            charOffset: offset,
          ),
        );
      } else {
        final cm = _kTocCenterHeadingRe.firstMatch(trimmed);
        if (cm != null) {
          out.add(
            TocHeadingEntry(
              level: int.parse(cm.group(1)!),
              title: cm.group(2)!.trim(),
              lineIndex: i,
              charOffset: offset,
            ),
          );
        }
      }
    }
    offset += line.length + 1;
  }
  return out;
}

Future<TocHeadingEntry?> showDocumentTocSheet(
  BuildContext context,
  SmartisanPalette palette,
  String markdown,
) async {
  final headings = extractMarkdownHeadings(markdown);
  final isDark = palette.isDark;
  return showModalBottomSheet<TocHeadingEntry>(
    context: context,
    useSafeArea: true,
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
    constraints: const BoxConstraints(maxWidth: 540),
    builder: (ctx) {
      final p = palette;
      final titleColor = isDark ? const Color(0xFFA8A8A8) : const Color(0xFF666666);
      return SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
                    ctx.tr('文档目录'),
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
            if (headings.isEmpty)
              Padding(
                padding: const EdgeInsets.all(28),
                child: Center(
                  child: Text(
                    ctx.tr('当前便签暂无标题（使用 # / ## / ### 添加章节标题）'),
                    style: TextStyle(color: p.timeText, fontSize: 14),
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: headings.length,
                  itemBuilder: (_, i) {
                    final h = headings[i];
                    return InkWell(
                      onTap: () => Navigator.pop(ctx, h),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(18 + (h.level - 1) * 18.0, 9, 18, 9),
                        child: Row(
                          children: [
                            Text(
                              'H${h.level}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: p.timeText,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                h.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: h.level == 1 ? 15 : 14,
                                  fontWeight: h.level == 1 ? FontWeight.w600 : FontWeight.w400,
                                  color: p.listTitle,
                                ),
                              ),
                            ),
                          ],
                        ),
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

// ==================== TEMPLATES & DAILY NOTE ====================

class NoteTemplate {
  const NoteTemplate({
    required this.id,
    required this.name,
    required this.description,
    required this.content,
    this.mode = EditorFormatMode.markdown,
    this.builtin = false,
  });

  final String id;
  final String name;
  final String description;
  final String content;
  final EditorFormatMode mode;
  final bool builtin;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'content': content,
    'mode': mode.name,
  };

  factory NoteTemplate.fromJson(Map<String, dynamic> j) => NoteTemplate(
    id: (j['id'] as String?) ?? 'tpl_${DateTime.now().millisecondsSinceEpoch}',
    name: (j['name'] as String?) ?? '自定义模板',
    description: (j['description'] as String?) ?? '',
    content: (j['content'] as String?) ?? '',
    mode: EditorFormatMode.fromApi(j['mode'] as String?),
    builtin: false,
  );
}

List<NoteTemplate> builtInNoteTemplates(DateTime now) {
  final dateStr = DateFormat('yyyy-MM-dd').format(now);
  final weekdayNames = const ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  final weekDay = weekdayNames[(now.weekday - 1).clamp(0, 6)];
  return [
    NoteTemplate(
      id: 'builtin_daily',
      name: '每日日记',
      description: '记录今日重点、灵感与复盘',
      mode: EditorFormatMode.markdown,
      builtin: true,
      content:
          '# $dateStr $weekDay 日记 #日记\n\n## 今日三件大事\n- [ ] \n- [ ] \n- [ ] \n\n## 随手记\n\n## 晚间复盘\n- 今日收获：\n- 明日待办：\n',
    ),
    NoteTemplate(
      id: 'builtin_meeting',
      name: '会议纪要',
      description: '议题、结论与行动项拆解',
      mode: EditorFormatMode.markdown,
      builtin: true,
      content:
          '# 会议纪要（$dateStr） #会议\n\n- **时间**：$dateStr\n- **参会人**：\n\n## 核心议题\n1. \n\n## 关键结论\n> \n\n## 行动项\n- [ ] 负责人：事项（截止日期）\n',
    ),
    NoteTemplate(
      id: 'builtin_reading',
      name: '读书笔记',
      description: '金句摘录、思考与行动启发',
      mode: EditorFormatMode.markdown,
      builtin: true,
      content:
          '# 《书名》读书笔记 #阅读\n\n- **作者**：\n- **日期**：$dateStr\n\n## 核心观点\n- \n\n## 金句摘录\n> \n\n## 我的思考与实践\n',
    ),
    NoteTemplate(
      id: 'builtin_checklist',
      name: '行动清单',
      description: '以清单模式管理待办与出行',
      mode: EditorFormatMode.checklist,
      builtin: true,
      content: '行动清单（$dateStr） #清单\n\n- [ ] 第一件事\n- [ ] 第二件事\n- [ ] 第三件事',
    ),
    NoteTemplate(
      id: 'builtin_outline',
      name: '思维大纲',
      description: '以树状大纲梳理方案结构',
      mode: EditorFormatMode.outline,
      builtin: true,
      content: '# 主题大纲\n\n- 背景与目标\n  - 当前痛点\n  - 预期结果\n- 实施路径\n  - 阶段一\n  - 阶段二\n- 风险与备选方案',
    ),
    NoteTemplate(
      id: 'builtin_weekly',
      name: '周报复盘',
      description: '本周进展、问题与下周计划',
      mode: EditorFormatMode.markdown,
      builtin: true,
      content:
          '# 周报（$dateStr） #周报\n\n## 本周完成\n- \n\n## 遇到的阻碍与解法\n- \n\n## 下周计划\n- [ ] \n',
    ),
  ];
}

const _kCustomTemplatesSettingKey = 'user_note_templates_v1';

Future<List<NoteTemplate>> loadCustomTemplates(AppController controller) async {
  try {
    final raw = await controller.core.getSetting(_kCustomTemplatesSettingKey);
    if (raw == null || raw.trim().isEmpty) return const [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list.map((e) => NoteTemplate.fromJson(e as Map<String, dynamic>)).toList();
  } catch (_) {
    return const [];
  }
}

Future<void> saveCustomTemplates(AppController controller, List<NoteTemplate> custom) async {
  await controller.core.setSetting(
    _kCustomTemplatesSettingKey,
    jsonEncode([for (final t in custom) t.toJson()]),
  );
}

Future<NoteDetailModel> openOrCreateDailyNote(
  AppController controller, {
  DateTime? date,
}) async {
  final target = date ?? DateTime.now();
  final ymd = DateFormat('yyyy-MM-dd').format(target);
  final existing = await controller.core.searchNotes('$ymd 日记');
  for (final hit in existing) {
    if (hit.note.title.contains(ymd) && hit.note.title.contains('日记')) {
      final full = await controller.core.getNote(hit.note.id);
      if (full != null) return full;
    }
  }
  final tpl = builtInNoteTemplates(target).first;
  final created = await controller.createNewNote(initialContent: tpl.content);
  await controller.core.setSetting('editor.format.${created.id}', tpl.mode.name);
  return created;
}

Future<NoteTemplate?> showNoteTemplatesSheet(
  BuildContext context,
  AppController controller,
  SmartisanPalette palette,
) async {
  var custom = await loadCustomTemplates(controller);
  if (!context.mounted) return null;
  final builtins = builtInNoteTemplates(DateTime.now());
  return showModalBottomSheet<NoteTemplate>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: palette.isDark ? const Color(0xFF1C1A1C) : const Color(0xFFF7F7F7),
    barrierColor: Colors.black.withValues(alpha: palette.isDark ? 0.56 : 0.34),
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
      maxWidth: 580,
      maxHeight: MediaQuery.sizeOf(context).height * .78,
    ),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final p = palette;
        final accent = p.isDark ? const Color(0xFFD1AF85) : p.titleBarColor;
        Future<void> addCustom() async {
          final nameCtrl = TextEditingController();
          final bodyCtrl = TextEditingController();
          final saved = await showSmartisanPopup<NoteTemplate>(
            context: ctx,
            builder: (dCtx) => SmartisanDialogFrame(
              isDark: p.isDark,
              title: '新建自定义模板',
              confirmText: '保存',
              onCancel: () => Navigator.pop(dCtx),
              onConfirm: () {
                final n = nameCtrl.text.trim();
                final b = bodyCtrl.text.trim();
                if (n.isEmpty || b.isEmpty) return;
                Navigator.pop(
                  dCtx,
                  NoteTemplate(
                    id: 'tpl_${DateTime.now().millisecondsSinceEpoch}',
                    name: n,
                    description: b.split('\n').first,
                    content: b,
                  ),
                );
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SmartisanDialogInput(
                    isDark: p.isDark,
                    controller: nameCtrl,
                    hintText: '例如：项目周会',
                    onSubmitted: () {},
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: bodyCtrl,
                    maxLines: 5,
                    style: TextStyle(color: p.bodyText, fontSize: 13.5),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: dCtx.tr('# 标题\n\n- 要点'),
                      hintStyle: TextStyle(color: p.timeText, fontSize: 13),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                    ),
                  ),
                ],
              ),
            ),
          );
          nameCtrl.dispose();
          bodyCtrl.dispose();
          if (saved != null) {
            custom = [...custom, saved];
            await saveCustomTemplates(controller, custom);
            if (ctx.mounted) setState(() {});
          }
        }

        final all = [...custom, ...builtins];
        return SafeArea(
          top: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 8, 8),
                child: Row(
                  children: [
                    Icon(Icons.auto_stories_outlined, size: 20, color: accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        ctx.tr('从模板新建便签'),
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          color: p.listTitle,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: addCustom,
                      icon: Icon(Icons.add, size: 17, color: accent),
                      label: Text(ctx.tr('新建模板'), style: TextStyle(color: accent, fontSize: 13.5)),
                    ),
                    IconButton(
                      icon: Icon(Icons.close_rounded, color: p.timeText),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: p.dividerDark),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: all.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final tpl = all[i];
                    return Material(
                      color: Color.alphaBlend(
                        p.bodyText.withValues(alpha: p.isDark ? .06 : .03),
                        p.paperBg,
                      ),
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => Navigator.pop(ctx, tpl),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: p.dividerDark, width: .6),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Text(
                                          ctx.tr(tpl.name),
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                            color: p.listTitle,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 1.5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: accent.withValues(alpha: .14),
                                            borderRadius: BorderRadius.circular(5),
                                          ),
                                          child: Text(
                                            ctx.tr(tpl.mode.displayName),
                                            style: TextStyle(fontSize: 10.5, color: accent),
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (tpl.description.isNotEmpty) ...[
                                      const SizedBox(height: 3),
                                      Text(
                                        ctx.tr(tpl.description),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 12.5, color: p.timeText),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              if (!tpl.builtin)
                                IconButton(
                                  tooltip: ctx.tr('删除模板'),
                                  icon: Icon(Icons.delete_outline_rounded, size: 18, color: p.timeText),
                                  onPressed: () async {
                                    custom = custom.where((t) => t.id != tpl.id).toList();
                                    await saveCustomTemplates(controller, custom);
                                    if (ctx.mounted) setState(() {});
                                  },
                                ),
                              Icon(Icons.chevron_right_rounded, color: p.timeText, size: 18),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

// ==================== VOICE MEMO & AI TRANSCRIPTION SHEET ====================

const _kAudioChannel = MethodChannel('smartisan_notes_neo/audio_recorder');

Future<String?> showVoiceMemoSheet(
  BuildContext context,
  AppController controller,
  SmartisanPalette palette,
) async {
  return showModalBottomSheet<String>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: palette.isDark ? const Color(0xFF1C1A1C) : const Color(0xFFF7F7F7),
    barrierColor: Colors.black.withValues(alpha: palette.isDark ? 0.56 : 0.34),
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
    constraints: const BoxConstraints(maxWidth: 520),
    builder: (ctx) => _VoiceMemoSheetBody(controller: controller, palette: palette),
  );
}

class _VoiceMemoSheetBody extends StatefulWidget {
  const _VoiceMemoSheetBody({required this.controller, required this.palette});

  final AppController controller;
  final SmartisanPalette palette;

  @override
  State<_VoiceMemoSheetBody> createState() => _VoiceMemoSheetBodyState();
}

class _VoiceMemoSheetBodyState extends State<_VoiceMemoSheetBody> {
  bool _recording = false;
  bool _busy = false;
  int _seconds = 0;
  Timer? _timer;
  String? _status;
  String? _transcript;
  final _modelCtrl = TextEditingController();

  bool get _canNativeRecord => Platform.isMacOS;

  @override
  void dispose() {
    _timer?.cancel();
    if (_recording) {
      unawaited(_audioCall('cancel'));
    }
    _modelCtrl.dispose();
    super.dispose();
  }

  Future<dynamic> _audioCall(String method) async {
    try {
      return await _kAudioChannel.invokeMethod(method);
    } catch (_) {
      return null;
    }
  }

  Future<void> _toggleRecord() async {
    if (_busy) return;
    if (!_recording) {
      try {
        final ok = await _kAudioChannel.invokeMethod<bool>('start');
        if (ok != true) {
          if (mounted) setState(() => _status = '无法启动麦克风录音，请检查系统麦克风权限');
          return;
        }
        _seconds = 0;
        _timer?.cancel();
        _timer = Timer.periodic(const Duration(seconds: 1), (_) {
          if (mounted) setState(() => _seconds++);
        });
        setState(() {
          _recording = true;
          _status = '正在录音… 点击停止后自动转写';
        });
      } catch (e) {
        if (mounted) setState(() => _status = '当前设备暂不支持直接录音，可使用下方「导入音频文件」');
      }
    } else {
      _timer?.cancel();
      setState(() {
        _recording = false;
        _busy = true;
        _status = '正在处理录音并调用 AI 转文字…';
      });
      try {
        final path = await _kAudioChannel.invokeMethod<String>('stop');
        if (path == null || path.isEmpty || !await File(path).exists()) {
          if (mounted) setState(() => _status = '未生成有效录音文件');
          return;
        }
        final bytes = await File(path).readAsBytes();
        await _transcribeBytes(bytes, 'voice_memo.m4a');
      } catch (e) {
        if (mounted) setState(() => _status = e is StateError ? e.message : '录音转写失败');
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  Future<void> _pickAudioFile() async {
    if (_busy || _recording) return;
    final picked = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Audio', extensions: ['m4a', 'mp3', 'wav', 'ogg', 'webm']),
      ],
    );
    if (picked == null || !mounted) return;
    setState(() {
      _busy = true;
      _status = '正在调用 AI 转写音频…';
    });
    try {
      final bytes = await picked.readAsBytes();
      await _transcribeBytes(bytes, picked.name);
    } catch (e) {
      if (mounted) setState(() => _status = e is StateError ? e.message : '转写失败，请检查 AI 配置');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _transcribeBytes(List<int> bytes, String filename) async {
    final text = await widget.controller.core.transcribeAudio(
      bytes,
      filename,
      model: _modelCtrl.text.trim().isEmpty ? null : _modelCtrl.text.trim(),
    );
    if (!mounted) return;
    setState(() {
      _transcript = text.trim();
      _status = _transcript!.isEmpty ? '未识别到有效语音内容' : '转写完成，可直接插入便签';
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final accent = p.isDark ? const Color(0xFFD1AF85) : p.titleBarColor;
    final mins = (_seconds ~/ 60).toString().padLeft(2, '0');
    final secs = (_seconds % 60).toString().padLeft(2, '0');

    final isDark = p.isDark;
    final titleColor = isDark ? const Color(0xFFA8A8A8) : const Color(0xFF666666);

    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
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
                  context.tr('语音速记与 AI 转文字'),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: titleColor,
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: IconButton(
                    tooltip: context.tr('关闭'),
                    icon: Image.asset(
                      'assets/ios/icon_navbar_close.png',
                      width: 28,
                      height: 28,
                      color: isDark ? Colors.white54 : const Color(0xFF858585),
                    ),
                    onPressed: () => Navigator.pop(context),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: p.dividerDark),
          Padding(
            padding: EdgeInsets.fromLTRB(
              18,
              14,
              18,
              16 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _modelCtrl,
                  style: TextStyle(color: p.bodyText, fontSize: 13.5),
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: context.tr('语音转写模型（可选，留空自动选用 whisper-1 / SenseVoice）'),
                    labelStyle: TextStyle(color: p.quoteText, fontSize: 12),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    if (_canNativeRecord) ...[
                      Expanded(
                        child: SmartisanLongButton(
                          isDark: p.isDark,
                          primary: true,
                          enabled: !_busy,
                          label: _recording
                              ? '${context.tr("停止录音")} ($mins:$secs)'
                              : '开始录音',
                          onTap: _toggleRecord,
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: SmartisanLongButton(
                        isDark: p.isDark,
                        primary: false,
                        enabled: !_busy && !_recording,
                        label: '导入音频转写',
                        onTap: _pickAudioFile,
                      ),
                    ),
                  ],
                ),
                if (_busy) ...[
                  const SizedBox(height: 12),
                  LinearProgressIndicator(minHeight: 2, color: accent),
                ],
                if (_status != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    context.tr(_status!),
                    style: TextStyle(color: p.quoteText, fontSize: 13),
                  ),
                ],
                if (_transcript != null && _transcript!.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    constraints: const BoxConstraints(maxHeight: 180),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: p.bodyText.withValues(alpha: p.isDark ? .06 : .04),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.dividerDark, width: .6),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        _transcript!,
                        style: TextStyle(color: p.bodyText, fontSize: 14.5, height: 1.55),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SmartisanLongButton(
                    isDark: p.isDark,
                    primary: true,
                    label: '插入到当前便签',
                    onTap: () => Navigator.pop(context, _transcript!),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
