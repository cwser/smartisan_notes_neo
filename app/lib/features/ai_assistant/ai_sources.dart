import 'dart:async';
import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../l10n/strings.dart';
import '../../widgets/smartisan_search_field.dart';
import '../../widgets/note_search_result.dart';
import '../../state/app_controller.dart';
import '../../widgets/smartisan_app_bar.dart';
import '../../widgets/notes_empty_state.dart';
import '../../widgets/smartisan_dialogs.dart';

class AiSourcesPage extends StatefulWidget {
  const AiSourcesPage({super.key, required this.controller});
  final AppController controller;

  @override
  State<AiSourcesPage> createState() => _AiSourcesPageState();
}

class _AiSourcesPageState extends State<AiSourcesPage> {
  final _selected = <String>{};
  late final _notes = widget.controller.core
      .listNotes(sortBy: 'updated_desc')
      .then((rows) => [for (final note in rows) SearchHitModel(note: note, snippet: '', score: 0)]);
  String _query = '';
  Timer? _debounce;
  Future<List<SearchHitModel>>? _matches;

  void _search(String value) {
    _debounce?.cancel();
    final q = value.trim();
    if (q.isEmpty) {
      setState(() {
        _query = '';
        _matches = null;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 110), () {
      setState(() {
        _query = q;
        _matches = widget.controller.core.searchNotes(q);
      });
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  bool _loading = false;

  Future<void> _continue() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final docs = <NoteDetailModel>[];
      for (final id in _selected.toList()) {
        final doc = await widget.controller.core.getNote(id);
        if (!mounted) return;
        if (doc == null || doc.isLocked || doc.deletedAt != null) {
          _selected.remove(id);
          showSmartisanToast(context, '已移除不可用的便签，请确认后再继续');
          return;
        }
        docs.add(doc);
      }
      if (mounted) Navigator.pop(context, docs);
    } catch (_) {
      if (mounted) showSmartisanToast(context, '无法读取所选便签，请重试');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.paletteFor(context);
    return Scaffold(
      backgroundColor: p.windowBg,
      body: SmartisanWoodBackground(
        isDark: p.isDark,
        child: Column(
          children: [
            SmartisanTitleBar(
              palette: p,
              title: context.tr('引用便签'),
              leading: SmartisanTitleBarIconButton(
                isDark: p.isDark,
                assetKey: 'btn_back',
                tooltip: '返回',
                onTap: () => Navigator.maybePop(context),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SmartisanSearchField(
                      isDark: p.isDark,
                      padding: EdgeInsets.zero,
                      onChanged: _search,
                      hintText: context.tr('搜索便签'),
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: FutureBuilder<List<SearchHitModel>>(
                        future: _matches ?? _notes,
                        builder: (context, snapshot) {
                          if (snapshot.hasError) {
                            return Center(child: Text(context.tr('无法读取便签，仍可直接提问')));
                          }
                          if (!snapshot.hasData) {
                            return const Center(child: CircularProgressIndicator.adaptive());
                          }
                          final notes = snapshot.requireData
                              .where((h) => !h.note.isLocked && h.note.deletedAt == null)
                              .toList();
                          if (notes.isEmpty) {
                            return LayoutBuilder(
                              builder: (context, bounds) => Center(
                                child: SingleChildScrollView(
                                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                                  child: bounds.maxHeight < 220
                                      ? Text(
                                          context.tr(_query.isEmpty ? '没有可引用的便签' : '没有匹配的便签'),
                                          style: NotesEmptyState.textStyle(p.isDark),
                                        )
                                      : NotesEmptyState(
                                          isDark: p.isDark,
                                          title: context.tr(
                                            _query.isEmpty ? '没有可引用的便签' : '没有匹配的便签',
                                          ),
                                        ),
                                ),
                              ),
                            );
                          }
                          return Material(
                            color: p.paperBg,
                            borderRadius: BorderRadius.circular(10),
                            clipBehavior: Clip.antiAlias,
                            child: ListView.separated(
                              padding: EdgeInsets.zero,
                              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                              itemCount: notes.length,
                              separatorBuilder: (_, _) =>
                                  Divider(height: 1, indent: 15, color: p.dividerDark),
                              itemBuilder: (context, i) {
                                final hit = notes[i];
                                final n = hit.note;
                                return CheckboxListTile(
                                  title: NoteSearchResult(
                                    note: n,
                                    snippet: hit.snippet,
                                    palette: p,
                                  ),
                                  contentPadding: const EdgeInsets.fromLTRB(16, 6, 10, 6),
                                  activeColor: p.isDark ? p.quoteText : p.titleBarColor,
                                  value: _selected.contains(n.id),
                                  onChanged: _loading
                                      ? null
                                      : (v) => setState(() {
                                          if (v == true) {
                                            _selected.add(n.id);
                                          } else {
                                            _selected.remove(n.id);
                                          }
                                        }),
                                );
                              },
                            ),
                          );
                        },
                      ),
                    ),
                    SafeArea(
                      top: false,
                      minimum: const EdgeInsets.symmetric(vertical: 12),
                      child: SmartisanLongButton(
                        isDark: p.isDark,
                        primary: false,
                        label: _selected.isEmpty
                            ? '直接对话'
                            : context.english
                            ? 'Chat with ${_selected.length} notes'
                            : '引用 ${_selected.length} 篇便签开始对话',
                        enabled: !_loading,
                        onTap: _continue,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
