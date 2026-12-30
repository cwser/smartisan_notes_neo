import 'package:flutter/material.dart';

import '../../animations/smartisan_transitions.dart';
import '../../l10n/strings.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/settings_controls.dart';
import '../../widgets/smartisan_app_bar.dart';
import '../../widgets/smartisan_dialogs.dart';
import '../../widgets/smartisan_search_field.dart';
import 'transfer_data.dart';
import 'transfer_service.dart';

class TransferPage extends StatefulWidget {
  const TransferPage({super.key, required this.controller, this.service});
  final AppController controller;
  final TransferService? service;

  @override
  State<TransferPage> createState() => _TransferPageState();
}

enum _Work { reading, importing, exporting, loading }

class _TransferPageState extends State<TransferPage> {
  late final _service = widget.service ?? TransferService(widget.controller, onProgress: _progress);
  final _formats = {TransferFormat.backup};
  String? _folderId;
  Set<String>? _noteIds;
  _Work? _work;
  String _count = '';

  bool get _en => context.english;
  SmartisanPalette get _palette => widget.controller.paletteFor(context);

  void _progress(int done, int total) {
    if (!mounted || _work == null || total <= 0) return;
    final value = '  $done/$total';
    if (_count != value) setState(() => _count = value);
  }

  Future<T?> _run<T>(_Work work, Future<T> Function() operation) async {
    if (_work != null) return null;
    setState(() {
      _work = work;
      _count = '';
    });
    try {
      return await operation();
    } catch (e) {
      if (!mounted) return null;
      final message = switch (e) {
        TransferException.empty => _en ? 'No notes available' : '没有可处理的便签',
        TransferException.tooLarge =>
          _en ? 'Too much data. Try smaller batches.' : '文件过大或便签过多，请分批处理',
        TransferException.missingImage =>
          _en ? 'Missing images. Download them first.' : '缺少图片，请先下载原图',
        TransferException.busy =>
          _en ? 'Please try again when the current task finishes.' : '当前任务完成后请重试',
        _ =>
          _en
              ? 'Could not complete the operation. Check files and permissions.'
              : '操作失败，请检查文件及读写权限',
      };
      showSmartisanToast(context, message);
      return null;
    } finally {
      if (mounted) setState(() => _work = null);
    }
  }

  Future<Set<int>?> _select(_SelectionPage page) =>
      Navigator.of(context).push(SmartisanPaperRoute<Set<int>>(builder: (_) => page));

  Future<void> _pick() async {
    final plan = await _run(_Work.reading, _service.pick);
    if (plan == null || !mounted) return;
    final choice = await _select(
      _SelectionPage(
        palette: _palette,
        title: _en ? 'Import preview' : '导入预览',
        confirm: _en ? 'Import' : '确认导入',
        items: [
          for (final n in plan.notes)
            (title: n.title, detail: _noteDetail(n.folder, n.images.isNotEmpty, n.content)),
        ],
        initial: {for (var i = 0; i < plan.notes.length; i++) i},
        plan: plan,
      ),
    );
    if (choice == null || choice.isEmpty || !mounted) return;
    final selected = ImportPlan(
      notes: [
        for (var i = 0; i < plan.notes.length; i++)
          if (choice.contains(i)) plan.notes[i],
      ],
      duplicates: plan.duplicates,
      errors: plan.errors,
    );
    final result = await _run(_Work.importing, () => _service.apply(selected));
    if (result == null || !mounted) return;
    showSmartisanToast(
      context,
      _en
          ? '${result.imported} imported · ${result.skipped} skipped · ${result.failed} failed'
          : '已导入 ${result.imported} 篇 · 跳过 ${result.skipped} 篇 · 失败 ${result.failed} 项',
      duration: const Duration(seconds: 3),
    );
  }

  String _noteDetail(String? folder, bool image, String source) {
    final line = source.indexOf('\n');
    final excerpt = line < 0
        ? ''
        : String.fromCharCodes(
            source
                .substring(line + 1, (line + 180).clamp(0, source.length))
                .trimLeft()
                .runes
                .take(72),
          ).split('\n').first;
    return [
      if (folder?.isNotEmpty == true) folder!,
      if (image) _en ? 'Image' : '含图片',
      if (excerpt.isNotEmpty && !excerpt.contains('attachment://')) excerpt,
    ].join(' · ');
  }

  Future<void> _scope() async {
    final c = widget.controller;
    final choice = await showSmartisanActionSheet<String>(
      context: context,
      isDark: _palette.isDark,
      title: _en ? 'Export range' : '导出范围',
      actions: [
        SmartisanSheetAction(
          label: '全部便签',
          value: '',
          checked: _folderId == null && _noteIds == null,
        ),
        SmartisanSheetAction(
          label: _en ? 'Choose notes' : '选择便签',
          value: '*',
          checked: _noteIds != null,
        ),
        for (final f in c.folders)
          SmartisanSheetAction(
            label: f.name,
            translate: false,
            value: f.id,
            checked: _folderId == f.id,
          ),
      ],
    );
    if (choice == null || !mounted) return;
    if (choice != '*') {
      setState(() {
        _folderId = choice.isEmpty ? null : choice;
        _noteIds = null;
      });
      return;
    }
    final input = await _run(_Work.loading, () => c.core.listNotes());
    if (!mounted || input == null) return;
    final notes = input.where((n) => !n.isLocked && n.deletedAt == null).toList();
    if (notes.isEmpty) {
      showSmartisanToast(context, _en ? 'No notes to export' : '没有可导出的便签');
      return;
    }
    final folders = {for (final f in c.folders) f.id: f.name};
    final selected = await _select(
      _SelectionPage(
        palette: _palette,
        title: _en ? 'Choose notes' : '选择便签',
        confirm: '完成',
        items: [
          for (final n in notes)
            (title: n.title, detail: _noteDetail(folders[n.folderId], n.hasImages, n.excerpt)),
        ],
        initial: {
          for (var i = 0; i < notes.length; i++)
            if (_noteIds?.contains(notes[i].id) == true) i,
        },
      ),
    );
    if (!mounted || selected == null || selected.isEmpty) return;
    setState(() {
      _folderId = null;
      _noteIds = {for (final i in selected) notes[i].id};
    });
  }

  _Item _format(TransferFormat format) => switch (format) {
    TransferFormat.backup => (
      title: _en ? 'Backup ZIP' : '便签备份 ZIP',
      detail: _en ? 'Notes, folders, images, formatting, stars and pins' : '保留原文、文件夹、图片、排版模式、星标和置顶',
    ),
    TransferFormat.markdown => (
      title: 'Markdown',
      detail: _en ? 'Markdown files and images' : 'Markdown 文件与图片',
    ),
    TransferFormat.text => (title: 'TXT', detail: _en ? 'One text file per note' : '每篇便签一个文本文件'),
    TransferFormat.html => (
      title: 'HTML',
      detail: _en ? 'Web pages with images' : '可在浏览器中打开的网页与图片',
    ),
    TransferFormat.json => (
      title: 'JSON',
      detail: _en ? 'Structured data without images' : '结构化便签数据，不含图片',
    ),
    TransferFormat.enex => (
      title: _en ? 'Evernote ENEX' : '印象笔记 ENEX',
      detail: _en ? 'Text, checklists and images' : '正文、待办和图片',
    ),
    TransferFormat.csv => (
      title: 'CSV',
      detail: _en ? 'One row per note, without images' : '表格中每篇便签一行，不含图片',
    ),
  };

  Future<void> _chooseFormats() async {
    final selected = await _select(
      _SelectionPage(
        palette: _palette,
        title: _en ? 'File formats' : '文件格式',
        confirm: '完成',
        items: TransferFormat.values.map(_format).toList(),
        initial: _formats.map((f) => f.index).toSet(),
        formats: true,
      ),
    );
    if (!mounted || selected == null || selected.isEmpty) return;
    setState(() {
      _formats
        ..clear()
        ..addAll(TransferFormat.values.where((f) => selected.contains(f.index)));
    });
  }

  Future<void> _export(BuildContext anchor) async {
    final box = anchor.findRenderObject()! as RenderBox;
    final origin = box.localToGlobal(Offset.zero) & box.size;
    final saved = await _run(
      _Work.exporting,
      () =>
          _service.export(Set.of(_formats), folderId: _folderId, noteIds: _noteIds, origin: origin),
    );
    if (saved == true && mounted) {
      showSmartisanToast(context, _en ? 'Export ready' : '导出文件已生成');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _palette;
    final folder = widget.controller.folders.where((f) => f.id == _folderId).firstOrNull;
    final count = _noteIds?.length;
    final range = count != null
        ? (_en ? '$count selected' : '已选 $count 篇')
        : _folderId == null
        ? '全部便签'
        : folder?.name ?? (_en ? 'Unavailable' : '文件夹不可用');
    final label = switch (_work) {
      _Work.reading => _en ? 'Reading…' : '正在读取…',
      _Work.importing => _en ? 'Importing…' : '正在导入…',
      _Work.exporting => _en ? 'Exporting…' : '正在导出…',
      _Work.loading => _en ? 'Loading…' : '正在加载…',
      null => '',
    };
    final progress = '$label$_count';
    final hint = TextStyle(
      fontSize: 13,
      height: 1.45,
      color: p.isDark ? const Color(0xFFA8A8A8) : const Color(0xFF727272),
    );
    return PopScope(
      canPop: _work == null,
      child: Scaffold(
        backgroundColor: p.settingsBg,
        body: AbsorbPointer(
          absorbing: _work != null,
          child: Column(
            children: [
              SmartisanSettingsTitleBar(
                palette: p,
                title: _en ? 'Import & export' : '导入与导出',
                onBack: () => Navigator.of(context).maybePop(),
              ),
              Expanded(
                child: SafeArea(
                  top: false,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 16, 12, 30),
                    children: [
                      SmartisanSettingsGroup(
                        isDark: p.isDark,
                        children: [
                          SettingsNavRow(
                            palette: p,
                            title: _en ? 'Import files' : '从文件导入',
                            status: _work == _Work.reading || _work == _Work.importing
                                ? progress
                                : null,
                            showDivider: false,
                            onTap: _pick,
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(6, 9, 6, 22),
                        child: Text(
                          _en
                              ? 'Select multiple files to preview. Existing notes stay unchanged.\nEvernote ENEX, Markdown, TXT, HTML, CSV, TSV, JSON, Office, PDF, images and ZIP.'
                              : '可多选文件，预览后新增，不覆盖已有便签。\n支持印象笔记 ENEX、Markdown、TXT、HTML、CSV、TSV、JSON、Office、PDF、图片和 ZIP。',
                          style: hint,
                        ),
                      ),
                      SmartisanSettingsGroup(
                        isDark: p.isDark,
                        children: [
                          SettingsNavRow(
                            palette: p,
                            title: _en ? 'Export range' : '导出范围',
                            status: _work == _Work.loading ? progress : range,
                            onTap: _scope,
                          ),
                          SettingsNavRow(
                            palette: p,
                            title: _en ? 'File formats' : '文件格式',
                            status: _formats.length == 1
                                ? _format(_formats.single).title
                                : _en
                                ? '${_formats.length} formats'
                                : '${_formats.length} 种格式',
                            showDivider: false,
                            onTap: _chooseFormats,
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(6, 9, 6, 22),
                        child: Text(
                          _en
                              ? 'Locked notes and Trash are excluded. Exported files are unencrypted. Multiple formats are bundled in one ZIP.'
                              : '不含私密便签和回收站。导出文件未经加密，多种格式会合并为一个 ZIP。',
                          style: hint,
                        ),
                      ),
                      Builder(
                        builder: (anchor) => SmartisanLongButton(
                          label: _work == _Work.exporting
                              ? progress
                              : _en
                              ? 'Export notes'
                              : '导出便签',
                          isDark: p.isDark,
                          enabled: _work == null && (_folderId == null || folder != null),
                          onTap: () => _export(anchor),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

typedef _Item = ({String title, String detail});

class _SelectionPage extends StatefulWidget {
  const _SelectionPage({
    required this.palette,
    required this.title,
    required this.confirm,
    required this.items,
    required this.initial,
    this.plan,
    this.formats = false,
  });

  final SmartisanPalette palette;
  final String title;
  final String confirm;
  final List<_Item> items;
  final Set<int> initial;
  final ImportPlan? plan;
  final bool formats;

  @override
  State<_SelectionPage> createState() => _SelectionPageState();
}

class _SelectionPageState extends State<_SelectionPage> {
  late final _selected = Set.of(widget.initial);
  late final _all = List<int>.generate(widget.items.length, (i) => i);
  late List<int> _shown = _all;

  void _filter(String query) {
    final terms = query.trim().toLowerCase().split(RegExp(r'\s+'));
    setState(() {
      _shown = query.trim().isEmpty
          ? _all
          : _all.where((index) {
              final item = widget.items[index];
              final line = '${item.title} ${item.detail}'.toLowerCase();
              return terms.every(line.contains);
            }).toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final en = context.english;
    final plan = widget.plan;
    final all = _shown.isNotEmpty && _shown.every(_selected.contains);
    final secondary = TextStyle(
      fontSize: 13,
      height: 1.4,
      color: p.isDark ? const Color(0xFFA8A8A8) : const Color(0xFF737373),
    );
    final status = [
      if (_all.isNotEmpty)
        en
            ? '${_selected.length} of ${_all.length} selected'
            : '已选 ${_selected.length} / ${_all.length}',
      if (plan != null && plan.duplicates > 0)
        en ? '${plan.duplicates} duplicates' : '重复 ${plan.duplicates}',
      if (plan != null && plan.errors.isNotEmpty)
        en ? '${plan.errors.length} failed' : '失败 ${plan.errors.length}',
    ].join(' · ');
    return Scaffold(
      backgroundColor: p.settingsBg,
      body: Column(
        children: [
          SmartisanSettingsTitleBar(
            palette: p,
            title: widget.title,
            onBack: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  children: [
                    Expanded(
                      child: CustomScrollView(
                        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                        slivers: [
                          if (!widget.formats && _all.isNotEmpty)
                            SliverToBoxAdapter(
                              child: SmartisanSearchField(
                                isDark: p.isDark,
                                hintText: en ? 'Search titles or folders' : '搜索标题或文件夹',
                                padding: const EdgeInsets.only(top: 12),
                                showCancel: false,
                                onChanged: _filter,
                              ),
                            ),
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(6, 0, 6, 0),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(minHeight: 48),
                                child: Row(
                                  children: [
                                    Expanded(child: Text(status, style: secondary)),
                                    if (_all.isNotEmpty)
                                      TextButton(
                                        onPressed: _shown.isEmpty
                                            ? null
                                            : () => setState(() {
                                                if (all) {
                                                  _selected.removeAll(_shown);
                                                } else {
                                                  _selected.addAll(_shown);
                                                }
                                              }),
                                        style: TextButton.styleFrom(
                                          foregroundColor: p.actionBlue,
                                          padding: const EdgeInsets.symmetric(horizontal: 6),
                                        ),
                                        child: Text(
                                          all
                                              ? en
                                                    ? 'Deselect all'
                                                    : '取消全选'
                                              : en
                                              ? 'Select all'
                                              : '全选',
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (_shown.isEmpty)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 28),
                                child: Text(
                                  _all.isEmpty
                                      ? en
                                            ? 'No new notes to import'
                                            : '没有可新增的便签'
                                      : en
                                      ? 'No results'
                                      : '没有找到便签',
                                  style: secondary,
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ),
                          SliverList.builder(
                            itemCount: _shown.length,
                            itemBuilder: (context, i) {
                              final index = _shown[i];
                              final item = widget.items[index];
                              final checked = _selected.contains(index);
                              return Semantics(
                                checked: checked,
                                child: Material(
                                  color: p.isDark ? const Color(0xFF1C1A1C) : Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.vertical(
                                      top: i == 0 ? const Radius.circular(10) : Radius.zero,
                                      bottom: i == _shown.length - 1
                                          ? const Radius.circular(10)
                                          : Radius.zero,
                                    ),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    onTap: () => setState(() {
                                      if (!_selected.remove(index)) _selected.add(index);
                                    }),
                                    child: Container(
                                      margin: const EdgeInsets.only(left: 16),
                                      padding: const EdgeInsets.fromLTRB(0, 12, 16, 12),
                                      constraints: const BoxConstraints(minHeight: 60),
                                      decoration: BoxDecoration(
                                        border: i + 1 == _shown.length
                                            ? null
                                            : Border(
                                                bottom: BorderSide(
                                                  width: .6,
                                                  color: p.isDark
                                                      ? const Color(0xFF2D2B2D)
                                                      : const Color(0xFFEAEAEA),
                                                ),
                                              ),
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              mainAxisAlignment: MainAxisAlignment.center,
                                              children: [
                                                Text(
                                                  item.title,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 16,
                                                    color: p.isDark
                                                        ? p.listTitle
                                                        : const Color(0xCC000000),
                                                  ),
                                                ),
                                                if (item.detail.isNotEmpty)
                                                  Text(
                                                    item.detail,
                                                    style: secondary,
                                                    maxLines: widget.formats ? 3 : 1,
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Icon(
                                            checked
                                                ? Icons.check_circle_rounded
                                                : Icons.radio_button_unchecked,
                                            size: 22,
                                            color: checked
                                                ? const Color(0xFF4E7FE8)
                                                : secondary.color,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                          if (plan != null && plan.errors.isNotEmpty) ...[
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(6, 18, 6, 6),
                                child: Text(
                                  en ? 'Could not read' : '无法读取',
                                  style: secondary.copyWith(fontWeight: FontWeight.w600),
                                ),
                              ),
                            ),
                            SliverList.builder(
                              itemCount: plan.errors.length,
                              itemBuilder: (_, i) => Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                child: Text(plan.errors[i], style: secondary),
                              ),
                            ),
                          ],
                          const SliverToBoxAdapter(child: SizedBox(height: 10)),
                        ],
                      ),
                    ),
                    if (_all.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8, bottom: 12),
                        child: SmartisanLongButton(
                          label: widget.confirm,
                          isDark: p.isDark,
                          enabled: _selected.isNotEmpty,
                          onTap: () => Navigator.of(context).pop(Set<int>.of(_selected)),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
