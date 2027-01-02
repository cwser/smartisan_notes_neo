import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartisan_notes_neo/bridge/rust_bridge.dart';
import 'package:smartisan_notes_neo/features/ai_assistant/ai_dialogue.dart';
import 'package:smartisan_notes_neo/features/editor/checklist_editor.dart';
import 'package:smartisan_notes_neo/features/editor/editor_overlays.dart';
import 'package:smartisan_notes_neo/features/editor/editor_surfaces.dart';
import 'package:smartisan_notes_neo/features/editor/markdown_preview.dart';
import 'package:smartisan_notes_neo/features/editor/note_editor_page.dart';
import 'package:smartisan_notes_neo/features/editor/outline_editor.dart';
import 'package:smartisan_notes_neo/features/editor/rich_block_document.dart';
import 'package:smartisan_notes_neo/features/settings/settings_page.dart';
import 'package:smartisan_notes_neo/features/share_studio/share_studio_page.dart';
import 'package:smartisan_notes_neo/features/sync/conflict_merge_sheet.dart';
import 'package:smartisan_notes_neo/features/transfer/backup_snapshots_page.dart';
import 'package:smartisan_notes_neo/features/views/calendar_view_page.dart';
import 'package:smartisan_notes_neo/features/views/tags_sheet.dart';
import 'package:smartisan_notes_neo/features/views/todos_hub_page.dart';
import 'package:smartisan_notes_neo/features/workspace/command_palette.dart';
import 'package:smartisan_notes_neo/features/workspace/quick_capture_overlay.dart';
import 'package:smartisan_notes_neo/features/workspace/sticky_note_overlay.dart';
import 'package:smartisan_notes_neo/models/models.dart';
import 'package:smartisan_notes_neo/state/app_controller.dart';
import 'package:smartisan_notes_neo/theme/smartisan_theme.dart';

class _RichFakeCore extends Fake implements RustCore {
  final Map<String, String> settings = {};
  final Map<String, NoteDetailModel> notes = {};
  final Map<String, String> archives = {};
  List<TodoItemModel> todos = [];
  List<TagCountModel> tags = [];
  List<RagMatchModel> ragMatches = [];
  int retrieveCalls = 0;
  List<AiProfileModel> savedProfiles = [];
  String savedActiveProfileId = 'default';
  String backupsPath = '';
  final List<List<Map<String, String>>> sentMessages = [];
  final List<(String, int, bool)> toggledTodos = [];

  @override
  Future<void> init({String? overrideDataDir}) async {}

  @override
  Future<String?> getSetting(String key) async => settings[key];

  @override
  Future<void> setSetting(String key, String value) async {
    settings[key] = value;
  }

  @override
  Future<bool> hasVaultPassphrase() async => false;

  @override
  Future<StatsCounts> statsCounts() async =>
      StatsCounts(all: notes.length, starred: 0, locked: 0, trash: 0);

  @override
  Future<List<FolderModel>> listFolders() async => [
    FolderModel.fromJson({'id': 'f1', 'name': '工作', 'sort_order': 0}),
  ];

  @override
  Future<SyncStatusModel> getSyncStatus() async => SyncStatusModel.fromJson({});

  @override
  Future<List<NoteSummaryModel>> listNotes({
    String? folderId,
    bool starredOnly = false,
    bool lockedOnly = false,
    bool trashOnly = false,
    String? tag,
    String sortBy = 'manual',
  }) async {
    return [
      for (final n in notes.values)
        NoteSummaryModel.fromJson({
          'id': n.id,
          'title': n.title,
          'excerpt': n.content,
          'updated_at': n.updatedAt.toIso8601String(),
          'created_at': n.createdAt.toIso8601String(),
          'folder_id': n.folderId,
        }),
    ];
  }

  @override
  Future<List<NoteSummaryModel>> listFilteredNotes({
    String? folderId,
    bool starredOnly = false,
    bool lockedOnly = false,
    bool trashOnly = false,
    bool hasImagesOnly = false,
    bool hasTodosOnly = false,
    bool updatedTodayOnly = false,
    String? dateYmd,
    String? tag,
    String sortBy = 'manual',
  }) async => listNotes(folderId: folderId, sortBy: sortBy);

  @override
  Future<NoteDetailModel?> getNote(String id) async => notes[id];

  @override
  Future<NoteDetailModel> updateNote(
    String id, {
    String? content,
    String? folderId,
    bool updateFolder = false,
    PaperStyle? paperStyle,
    bool? isPinned,
    bool? isStarred,
  }) async {
    final prev = notes[id]!;
    final next = prev.copyWith(
      content: content ?? prev.content,
      isStarred: isStarred ?? prev.isStarred,
      isPinned: isPinned ?? prev.isPinned,
    );
    notes[id] = next;
    return next;
  }

  @override
  Future<List<NoteSummaryModel>> getBacklinks(String query) async => [];

  @override
  String? cachedAttachmentPath(String hash) => null;

  @override
  Future<NoteDetailModel> createNote({
    String? folderId,
    String content = '',
  }) async {
    final id = 'n_${notes.length + 1}';
    final now = DateTime.now().toIso8601String();
    final firstLine = content.split('\n').first.replaceFirst(RegExp(r'^#+\s*'), '').trim();
    final detail = NoteDetailModel.fromJson({
      'id': id,
      'folder_id': folderId,
      'title': firstLine.isEmpty ? '无标题便签' : firstLine,
      'content': content,
      'created_at': now,
      'updated_at': now,
    });
    notes[id] = detail;
    return detail;
  }

  @override
  Future<List<SearchHitModel>> searchNotes(
    String query, {
    String? folderId,
    bool starredOnly = false,
  }) async {
    final q = query.trim().toLowerCase();
    return [
      for (final n in notes.values)
        if (q.isEmpty ||
            n.title.toLowerCase().contains(q) ||
            n.content.toLowerCase().contains(q))
          SearchHitModel(
            note: NoteSummaryModel.fromJson({
              'id': n.id,
              'title': n.title,
              'excerpt': n.content,
              'updated_at': n.updatedAt.toIso8601String(),
              'created_at': n.createdAt.toIso8601String(),
            }),
            snippet: n.content,
            score: 1.0,
          ),
    ];
  }

  @override
  Future<List<TodoItemModel>> listTodos() async => List.of(todos);

  @override
  Future<NoteDetailModel> toggleTodoItem(String noteId, int lineIndex, bool checked) async {
    toggledTodos.add((noteId, lineIndex, checked));
    todos = [
      for (final t in todos)
        if (t.noteId == noteId && t.lineIndex == lineIndex)
          TodoItemModel(
            noteId: t.noteId,
            noteTitle: t.noteTitle,
            lineIndex: t.lineIndex,
            text: t.text,
            checked: checked,
            indent: t.indent,
            updatedAt: t.updatedAt,
          )
        else
          t,
    ];
    return notes[noteId] ?? NoteDetailModel.fromJson({'id': noteId, 'content': ''});
  }

  @override
  Future<Map<String, int>> listNoteDates(int year, int month) async {
    final ym = '$year-${month.toString().padLeft(2, '0')}';
    return {'$ym-01': 2, '$ym-15': 1};
  }

  @override
  Future<List<TagCountModel>> listTags() async => List.of(tags);

  @override
  Future<DiffHunkModel> computeDiff(String oldText, String newText) async =>
      const DiffHunkModel(
        lines: [
          DiffLineModel(tag: 'equal', content: '共同标题'),
          DiffLineModel(tag: 'delete', content: '另一版内容'),
          DiffLineModel(tag: 'insert', content: '当前版内容'),
        ],
        added: 1,
        removed: 1,
      );

  @override
  Future<void> saveAiProfiles(List<AiProfileModel> profiles, String activeId) async {
    savedProfiles = List.of(profiles);
    savedActiveProfileId = activeId;
  }

  @override
  Future<String?> readChatArchive(String id) async => archives[id];

  @override
  Future<void> writeChatArchive(String id, String data) async => archives[id] = data;

  @override
  Future<List<RagMatchModel>> retrieveNotesForAi(String query, {int limit = 5}) async {
    retrieveCalls++;
    return ragMatches.take(limit).toList();
  }

  @override
  Future<String> getBackupsDir() async => backupsPath;

  @override
  RustStreamHandle startStream(String method, Map<String, dynamic> payload) {
    final messages = (payload['messages'] as List).cast<Map<String, String>>();
    sentMessages.add(messages);
    return RustStreamHandle(
      stream: Stream.fromIterable([
        {'type': 'delta', 'text': '这是 AI 回复'},
        {'type': 'done', 'full_text': '这是 AI 回复'},
      ]),
      cancel: () {},
    );
  }
}

void main() {
  group('清单模式与大纲模式无损解析与交互', () {
    test('清单模式 Markdown 往返序列化保留标题、缩进与勾选状态', () {
      const src = '# 采购清单\n- [ ] 牛奶\n  - [ ] 燕麦奶\n- [x] 面包';
      final parsed = parseMarkdownChecklist(src);
      expect(parsed.header, '采购清单');
      expect(parsed.items.length, 3);
      expect(parsed.items[1].indent, 1);
      expect(parsed.items[2].checked, isTrue);
      final rebuilt = serializeMarkdownChecklist(parsed.header, parsed.items);
      expect(rebuilt, contains('# 采购清单'));
      expect(rebuilt, contains('- [ ] 牛奶'));
      expect(rebuilt, contains('  - [ ] 燕麦奶'));
      expect(rebuilt, contains('- [x] 面包'));
    });

    testWidgets('SmartisanChecklistEditor 对齐信纸行高、支持控制器操作与清理已完成（浅/深色无溢出）', (
      tester,
    ) async {
      for (final isDark in [false, true]) {
        String latest = '# 今日清单\n- [ ] 写测试\n- [x] 做重构';
        final ctrl = ChecklistEditorController();
        addTearDown(ctrl.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: SmartisanChecklistEditor(
                  key: ValueKey('checklist_$isDark'),
                  controller: ctrl,
                  markdown: latest,
                  palette: SmartisanPalette.resolve(isDark: isDark),
                  fontScale: 1.0,
                  readOnly: false,
                  onChanged: (v) => latest = v,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('已完成 1 / 2'), findsOneWidget);
        expect(find.text('清理已完成'), findsOneWidget);
        ctrl.addItem();
        await tester.pumpAndSettle();
        expect(ctrl.doneCount, 1);
        await tester.tap(find.text('清理已完成'));
        await tester.pumpAndSettle();
        expect(latest, isNot(contains('做重构')));
        expect(ctrl.doneCount, 0);
        expect(tester.takeException(), isNull);
      }
    });

    test('大纲模式 Markdown 往返序列化保留标题与多层缩进', () {
      const src = '# 产品规划\n- 编辑器\n  - 清单模式\n  - 大纲模式\n- 同步引擎';
      final parsed = parseMarkdownOutline(src);
      expect(parsed.title, '产品规划');
      expect(parsed.nodes.length, 4);
      expect(parsed.nodes[1].indent, 1);
      final rebuilt = serializeMarkdownOutline(parsed.title, parsed.nodes);
      expect(rebuilt, contains('# 产品规划'));
      expect(rebuilt, contains('  - 清单模式'));
      expect(rebuilt, contains('- 同步引擎'));
    });

    testWidgets('SmartisanOutlineEditor 支持折叠子树与 Zoom-in 聚焦面包屑', (tester) async {
      String latest = '# 构思\n- 主题一\n  - 子点A\n  - 子点B\n- 主题二';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SmartisanOutlineEditor(
              markdown: latest,
              palette: SmartisanPalette.resolve(isDark: false),
              fontScale: 1.0,
              readOnly: false,
              onChanged: (v) => latest = v,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Zoom into 主题一 via dot tap tooltip
      await tester.tap(find.byTooltip('点击聚焦此分支').first);
      await tester.pumpAndSettle();
      expect(find.text('全部大纲'), findsOneWidget);
      // Zoom back out
      await tester.tap(find.text('全部大纲'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('富文本扩展块、Markdown 预览与编辑浮层工具', () {
    test('富文本支持有序列表、代码块、折叠块、缩进与行内高亮往返', () {
      const md =
          '1. 第一步\n```dart\nfinal x = 1;\n```\n<details><summary>更多细节</summary>\n隐藏正文\n</details>';
      final parsed = parseMarkdownToBlocks(md);
      expect(parsed.any((b) => b.kind == RichBlockKind.ordered), isTrue);
      expect(parsed.any((b) => b.kind == RichBlockKind.code), isTrue);
      expect(parsed.any((b) => b.kind == RichBlockKind.toggle), isTrue);
      final p = SmartisanPalette.resolve(isDark: false);
      final nodes = [
        for (var i = 0; i < parsed.length; i++)
          RichBlockNode(
            id: 'b_$i',
            kind: parsed[i].kind,
            centered: parsed[i].centered,
            checked: parsed[i].checked,
            headingLevel: parsed[i].headingLevel,
            indent: parsed[i].indent,
            codeLanguage: parsed[i].codeLanguage,
            textCtrl: RichTextBlockController(
              text: parsed[i].text,
              palette: p,
              fontScale: 1.0,
              kind: parsed[i].kind,
              checked: parsed[i].checked,
              headingLevel: parsed[i].headingLevel,
              boldSpans: parsed[i].boldSpans,
            ),
            toggleBodyCtrl: parsed[i].kind == RichBlockKind.toggle
                ? TextEditingController(text: parsed[i].toggleBody)
                : null,
          ),
      ];
      final serialized = serializeBlocksToMarkdown(nodes);
      for (final n in nodes) {
        n.dispose();
      }
      expect(serialized, contains('1. 第一步'));
      expect(serialized, contains('```dart'));
      expect(serialized, contains('<details>\n<summary>更多细节</summary>'));
      expect(serialized, contains('隐藏正文'));
    });

    testWidgets('NoteMarkdownPreview 渲染代码高亮、GFM mark 高亮、数学公式与可点击 [[双链]]', (tester) async {
      String? tappedWiki;
      const md = '''
# 示例标题

这是一段含 <mark>重点高亮</mark>、公式 \$E = mc^2\$ 和 [[目标便签]] 的正文。

```dart
void main() => print('hi');
```
''';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: NoteMarkdownPreview(
                source: md,
                palette: SmartisanPalette.resolve(isDark: false),
                scale: 1.0,
                attachment: (_) => null,
                onTapWikiLink: (title) => tappedWiki = title,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('DART'), findsOneWidget);
      expect(find.text('[[目标便签]]'), findsOneWidget);
      await tester.tap(find.text('[[目标便签]]'));
      await tester.pumpAndSettle();
      expect(tappedWiki, '目标便签');
      expect(tester.takeException(), isNull);
    });

    testWidgets('SlashCommandBar、EditorFindBar、TOC 提取与冲突合并面板正常工作', (tester) async {
      SlashCommandKind? pickedSlash;
      final headings = extractMarkdownHeadings('# 一级\n正文\n<h2 align="center">居中二级</h2>\n### 三级');
      expect(headings.length, 3);
      expect(headings[0].level, 1);
      expect(headings[1].level, 2);
      expect(headings[1].title, '居中二级');
      expect(headings[2].title, '三级');

      final core = _RichFakeCore();
      final controller = AppController(core: core);
      addTearDown(controller.dispose);
      final p = SmartisanPalette.resolve(isDark: false);

      final findCtrl = TextEditingController(text: '便签');
      final replaceCtrl = TextEditingController(text: '笔记');
      addTearDown(findCtrl.dispose);
      addTearDown(replaceCtrl.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                SlashCommandBar(
                  palette: p,
                  query: '表格',
                  onSelect: (k) => pickedSlash = k,
                  onDismiss: () {},
                ),
                EditorFindBar(
                  palette: p,
                  findController: findCtrl,
                  replaceController: replaceCtrl,
                  matchCount: 3,
                  activeMatchIndex: 1,
                  readOnly: false,
                  onQueryChanged: (_) {},
                  onPrevious: () {},
                  onNext: () {},
                  onReplaceOne: () {},
                  onReplaceAll: () {},
                  onClose: () {},
                ),
                Builder(
                  builder: (ctx) => TextButton(
                    onPressed: () => showConflictMergeSheet(
                      ctx,
                      controller: controller,
                      palette: p,
                      currentNote: NoteDetailModel.fromJson({
                        'id': 'a',
                        'title': '周报',
                        'content': '共同标题\n当前版内容',
                      }),
                      partnerNote: NoteDetailModel.fromJson({
                        'id': 'b',
                        'title': '周报 (冲突副本)',
                        'content': '共同标题\n另一版内容',
                      }),
                    ),
                    child: const Text('打开冲突合并'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('插入表格'), findsOneWidget);
      await tester.tap(find.text('插入表格'));
      expect(pickedSlash, SlashCommandKind.table);
      expect(find.text('2/3'), findsOneWidget);

      await tester.tap(find.text('打开冲突合并'));
      await tester.pumpAndSettle();
      expect(find.text('同步冲突对比合并'), findsOneWidget);
      expect(find.text('保留当前版本'), findsOneWidget);
      expect(find.text('合并保留两边内容'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('智能视图、日历、标签、命令面板与悬浮便签', () {
    testWidgets('TodosHubPage 跨便签勾选待办并按状态筛选', (tester) async {
      final core = _RichFakeCore()
        ..todos = [
          TodoItemModel(
            noteId: 'n1',
            noteTitle: '本周计划',
            lineIndex: 1,
            text: '完成发布验证',
            checked: false,
            indent: 0,
            updatedAt: DateTime.now(),
          ),
        ];
      final controller = AppController(core: core);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: TodosHubPage(controller: controller, onOpenNote: (_) {}),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('完成发布验证'), findsOneWidget);
      await tester.tap(find.text('完成发布验证'));
      await tester.pumpAndSettle();
      expect(core.toggledTodos, [('n1', 1, true)]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('CalendarViewPage 与标签浏览正常加载，零布局异常', (tester) async {
      final core = _RichFakeCore()
        ..tags = [const TagCountModel(tag: '灵感', count: 3)];
      await core.createNote(content: '# 日记\n记录今天');
      final controller = AppController(core: core);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: CalendarViewPage(controller: controller, onOpenNote: (_) {}),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('日历与时间轴'), findsOneWidget);
      expect(find.text('写当日日记'), findsOneWidget);
      expect(tester.takeException(), isNull);

      String? pickedTag;
      final p = SmartisanPalette.resolve(isDark: false);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () async {
                  pickedTag = await showTagsBrowserSheet(ctx, controller, p);
                },
                child: const Text('打开标签'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开标签'));
      await tester.pumpAndSettle();
      expect(find.textContaining('#灵感'), findsOneWidget);
      await tester.tap(find.textContaining('#灵感'));
      await tester.pumpAndSettle();
      expect(pickedTag, '灵感');
      expect(tester.takeException(), isNull);
    });

    testWidgets('CommandPalette、QuickCaptureDialog 与 StickyNoteFloatingCard 交互正常', (
      tester,
    ) async {
      final core = _RichFakeCore();
      final detail = await core.createNote(content: '# 灵感便签\n记下来');
      final controller = AppController(core: core);
      addTearDown(controller.dispose);
      await controller.refreshAll();
      final p = SmartisanPalette.resolve(isDark: false);
      bool ranCmd = false;
      bool jumped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                Builder(
                  builder: (ctx) => Column(
                    children: [
                      TextButton(
                        onPressed: () => showCommandPalette(
                          ctx,
                          controller: controller,
                          palette: p,
                          onOpenNote: (_) {},
                          commands: [
                            PaletteCommand(
                              id: 'test',
                              title: '打开待办中心',
                              subtitle: '测试命令',
                              icon: Icons.task_alt_rounded,
                              keywords: 'todo',
                              onRun: () => ranCmd = true,
                            ),
                          ],
                        ),
                        child: const Text('命令面板'),
                      ),
                      TextButton(
                        onPressed: () => showQuickCaptureDialog(
                          ctx,
                          controller: controller,
                          palette: p,
                        ),
                        child: const Text('快速捕获'),
                      ),
                    ],
                  ),
                ),
                StickyNoteFloatingCard(
                  note: detail,
                  palette: p,
                  onJumpToNote: () => jumped = true,
                  onClose: () {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('灵感便签'), findsOneWidget);
      await tester.tap(find.byTooltip('跳到正文编辑'));
      expect(jumped, isTrue);

      await tester.tap(find.text('命令面板'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('打开待办中心'));
      await tester.pumpAndSettle();
      expect(ranCmd, isTrue);

      await tester.tap(find.text('快速捕获'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '# 快速记录\n内容测试');
      await tester.tap(find.text('存入便签'));
      await tester.pumpAndSettle();
      expect(core.notes.length, 2);
      expect(tester.takeException(), isNull);
    });
  });

  group('多套 AI 方案切换、可选查找便签、本机快照与分享多模板', () {
    testWidgets('AiConfigPage 多套方案切换不会丢失各自的 API Key', (tester) async {
      final core = _RichFakeCore();
      final controller = AppController(core: core)
        ..aiProfiles = [
          AiProfileModel.fromJson({
            'id': 'p1',
            'name': 'DeepSeek',
            'base_url': 'https://api.deepseek.com/v1',
            'api_key': 'secret-ds',
            'chat_model': 'deepseek-chat',
          }),
          AiProfileModel.fromJson({
            'id': 'p2',
            'name': 'OpenAI',
            'base_url': 'https://api.openai.com/v1',
            'api_key': 'secret-oa',
            'chat_model': 'gpt-4o-mini',
          }),
        ]
        ..activeAiProfileId = 'p1';
      addTearDown(controller.dispose);

      await tester.pumpWidget(MaterialApp(home: AiConfigPage(controller: controller)));
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      expect(tester.widget<TextField>(fields.at(1)).controller!.text, 'secret-ds');
      await tester.tap(find.text('OpenAI · gpt-4o-mini'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(fields.at(1)).controller!.text, 'secret-oa');
      await tester.tap(find.text('DeepSeek · deepseek-chat'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(fields.at(1)).controller!.text, 'secret-ds');
      expect(tester.takeException(), isNull);
    });

    testWidgets('AI 对话「查找便签」默认关闭，开启后实时检索并展示可点击参考便签', (tester) async {
      final core = _RichFakeCore()
        ..ragMatches = [
          RagMatchModel(
            id: 'note_ref_1',
            title: '2026 旅行清单',
            excerpt: '护照、充电宝、转换插头',
            content: '# 2026 旅行清单\n- 护照\n- 充电宝',
            score: 12.0,
            updatedAt: DateTime.now(),
          ),
        ];
      final controller = AppController(core: core)
        ..aiProfiles = [
          AiProfileModel.fromJson({
            'api_key': 'k',
            'base_url': 'https://api.deepseek.com/v1',
            'chat_model': 'deepseek-chat',
          }),
        ];
      addTearDown(controller.dispose);
      String? openedId;

      await tester.pumpWidget(
        MaterialApp(
          home: AiDialoguePage(
            controller: controller,
            source: '',
            isSelection: false,
            canSend: () => true,
            onOpenNote: (id) => openedId = id,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default OFF: sending does NOT call retrieveNotesForAi.
      await tester.enterText(find.byType(TextField), '你好');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('发送'));
      await tester.pumpAndSettle();
      expect(core.retrieveCalls, 0);
      expect(find.text('2026 旅行清单'), findsNothing);

      // Toggle ON: AI actively searches notes and renders clickable reference chip.
      await tester.tap(find.text('查找便签'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '我旅行要带什么？');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('发送'));
      await tester.pumpAndSettle();
      expect(core.retrieveCalls, 1);
      expect(core.sentMessages.last.last['content'], contains('2026 旅行清单'));
      expect(find.text('2026 旅行清单'), findsOneWidget);

      await tester.tap(find.text('2026 旅行清单'));
      await tester.pumpAndSettle();
      expect(openedId, 'note_ref_1');
      expect(tester.takeException(), isNull);
    });

    testWidgets('BackupSnapshotsPage 展示历史快照并可切换每日自动备份开关', (tester) async {
      final tmp = Directory.systemTemp.createTempSync('smartisan_snap_test_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final zipFile = File('${tmp.path}/smartisan_snapshot_20261230_120000.zip');
      zipFile.writeAsBytesSync([80, 75, 5, 6, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]);
      final core = _RichFakeCore()..backupsPath = tmp.path;
      final controller = AppController(core: core);
      addTearDown(controller.dispose);

      await tester.pumpWidget(MaterialApp(home: BackupSnapshotsPage(controller: controller)));
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
        if (find.textContaining('smartisan_snapshot_20261230_120000.zip').evaluate().isNotEmpty) {
          break;
        }
      }
      await tester.pumpAndSettle();
      expect(find.text('本机快照备份'), findsOneWidget);
      expect(find.textContaining('smartisan_snapshot_20261230_120000.zip'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ShareStudioPage 保持简洁经典信纸且支持深浅切换与代码/公式渲染（窄屏 320px 零溢出）', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final core = _RichFakeCore();
      final controller = AppController(core: core);
      addTearDown(controller.dispose);
      final note = NoteDetailModel.fromJson({
        'id': 's1',
        'title': '读书摘录',
        'content':
            '# 读书摘录\n> 设计不是看起来像什么，而是它如何运作。\n- [ ] 简洁克制\n- [x] 细节考究\n\n```dart\nfinal a = 1;\n```\n\n\$\$\nE = mc^2\n\$\$',
      });

      await tester.pumpWidget(
        MaterialApp(
          home: ShareStudioPage(controller: controller, note: note),
        ),
      );
      await tester.pumpAndSettle();
      // Classic stationery only — no bloated bottom template studio bar.
      expect(find.text('极简白卡'), findsNothing);
      expect(find.text('黑金夜读'), findsNothing);
      expect(find.text('DART'), findsOneWidget);
      await tester.tap(find.byTooltip('分享与导出'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('切换为深色信纸'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('手机小屏 Markdown 预览全屏切换、宽屏左右分栏，清单与大纲统一底部工具栏', (tester) async {
      final core = _RichFakeCore();
      final mdNote = await core.createNote(content: '# 手机预览\n\n这是 **Markdown** 正文。');
      core.settings['editor.format.${mdNote.id}'] = EditorFormatMode.markdown.name;
      final listNote = await core.createNote(content: '# 采购\n\n- [ ] 牛奶\n- [x] 面包');
      core.settings['editor.format.${listNote.id}'] = EditorFormatMode.checklist.name;
      final outNote = await core.createNote(content: '# 提纲\n\n- 章节一\n  - 小节 A\n- 章节二');
      core.settings['editor.format.${outNote.id}'] = EditorFormatMode.outline.name;

      final controller = AppController(core: core);
      addTearDown(controller.dispose);

      // 1. Compact phone viewport: Markdown preview switches to full-screen preview (no cramped LiveMarkdownPane split).
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: NoteEditorPage(
            controller: controller,
            noteId: mdNote.id,
            onOpenLinkedNote: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('编辑 Markdown'));
      await tester.pumpAndSettle();
      expect(find.byType(FormatToolbar), findsOneWidget);
      await tester.tap(find.byTooltip('实时预览'));
      await tester.pumpAndSettle();
      expect(find.byType(LiveMarkdownPane), findsNothing);
      expect(find.byType(NoteMarkdownPreview), findsOneWidget);
      expect(find.byTooltip('关闭实时预览'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭实时预览'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);

      // 2. Wide desktop viewport: Markdown preview opens side-by-side LiveMarkdownPane.
      await tester.binding.setSurfaceSize(const Size(1000, 720));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('实时预览'));
      await tester.pumpAndSettle();
      expect(find.byType(LiveMarkdownPane), findsOneWidget);

      // 3. Checklist mode uses the exact unified bottom FormatToolbar (including 删除 for Android IME) and Undo restores cleanly.
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpWidget(
        MaterialApp(
          home: NoteEditorPage(
            controller: controller,
            noteId: listNote.id,
            onOpenLinkedNote: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('牛奶'));
      await tester.pumpAndSettle();
      expect(find.byType(FormatToolbar), findsOneWidget);
      expect(find.text('新增'), findsOneWidget);
      expect(find.text('缩进'), findsOneWidget);
      expect(find.text('删除'), findsOneWidget);
      // Delete focused item via bottom toolbar, then Undo must restore it immediately!
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(find.text('牛奶'), findsNothing);
      await tester.tap(find.byTooltip('撤销'));
      await tester.pumpAndSettle();
      expect(find.text('牛奶'), findsOneWidget);
      // Inline 清理已完成 on ruled line also works cleanly.
      await tester.tap(find.text('清理已完成'));
      await tester.pumpAndSettle();
      expect(find.text('面包'), findsNothing);

      // 4. Outline mode uses the exact unified bottom FormatToolbar (新增/缩进/反缩进/折叠/聚焦/删除).
      await tester.pumpWidget(
        MaterialApp(
          home: NoteEditorPage(
            controller: controller,
            noteId: outNote.id,
            onOpenLinkedNote: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('章节一'));
      await tester.pumpAndSettle();
      expect(find.byType(FormatToolbar), findsOneWidget);
      expect(find.text('折叠'), findsOneWidget);
      expect(find.text('聚焦'), findsOneWidget);
      await tester.tap(find.text('聚焦'));
      await tester.pumpAndSettle();
      expect(find.text('全部大纲'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
    test('清单与大纲模式无损保留图片附件，不把图片解析为假待办或假节点', () {
      final img = '![封面](attachment://${'a' * 64})';
      final listDoc = parseMarkdownChecklist('# 清单\n- [ ] 买菜\n\n$img');
      expect(listDoc.items.length, 1);
      expect(listDoc.attachments, [img]);
      final listOut = serializeMarkdownChecklist(
        listDoc.header,
        listDoc.items,
        attachments: listDoc.attachments,
      );
      expect(listOut, contains(img));
      expect(listOut, isNot(contains('- [ ] ![')));

      final outDoc = parseMarkdownOutline('# 大纲\n- 节点一\n\n$img');
      expect(outDoc.nodes.length, 1);
      expect(outDoc.attachments, [img]);
      final outOut = serializeMarkdownOutline(
        outDoc.title,
        outDoc.nodes,
        attachments: outDoc.attachments,
      );
      expect(outOut, contains(img));
      expect(outOut, isNot(contains('- ![')));
    });

    testWidgets('CalendarViewPage 横屏矮屏 640x360 与 TodosHubPage 窄屏 320px 零溢出', (tester) async {
      final core = _RichFakeCore()
        ..todos = [
          TodoItemModel(
            noteId: 'n1',
            noteTitle: '本周计划',
            lineIndex: 1,
            text: '超长窄屏待办测试条目验证不溢出',
            checked: false,
            indent: 0,
            updatedAt: DateTime.now(),
          ),
        ];
      final controller = AppController(core: core);
      addTearDown(controller.dispose);

      await tester.binding.setSurfaceSize(const Size(640, 360));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: CalendarViewPage(controller: controller, onOpenNote: (_) {}),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.binding.setSurfaceSize(const Size(320, 680));
      await tester.pumpWidget(
        MaterialApp(
          home: TodosHubPage(controller: controller, onOpenNote: (_) {}),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('大纲删除父节点自动提升子节点层级且不破坏根缩进，智能视图新建便签自动切回全部', (tester) async {
      final core = _RichFakeCore();
      final controller = AppController(core: core);
      addTearDown(controller.dispose);
      await controller.selectScope(ActiveScopeKind.images);
      await controller.createNewNote(initialContent: '');
      expect(controller.scopeKind, ActiveScopeKind.all);

      String latest = '# 结构\n\n- 父节点\n  - 子节点 A\n    - 孙节点\n- 兄弟节点';
      final ctrl = OutlineEditorController();
      addTearDown(ctrl.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SmartisanOutlineEditor(
                markdown: latest,
                palette: SmartisanPalette.resolve(isDark: false),
                fontScale: 1.0,
                readOnly: false,
                controller: ctrl,
                onChanged: (v) => latest = v,
                onStructuralChanged: (v) => latest = v,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Focus root parent node ("父节点") and delete it.
      await tester.tap(find.text('父节点'));
      await tester.pumpAndSettle();
      ctrl.deleteNode();
      await tester.pumpAndSettle();

      // Child promoted to root (indent 0), grandchild promoted to indent 1 — no orphan indent!
      final parsed = parseMarkdownOutline(latest);
      expect(parsed.nodes.first.text, '子节点 A');
      expect(parsed.nodes.first.indent, 0);
      expect(parsed.nodes[1].text, '孙节点');
      expect(parsed.nodes[1].indent, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Markdown 工具栏居中按钮按 GFM 规范包裹标题/正文/列表且可无损切换', (tester) async {
      final core = _RichFakeCore();
      final note = await core.createNote(content: '# 标题行\n正文段落\n- 列表项');
      core.settings['editor.format.${note.id}'] = EditorFormatMode.markdown.name;
      final controller = AppController(core: core);
      addTearDown(controller.dispose);

      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: NoteEditorPage(
            controller: controller,
            noteId: note.id,
            onOpenLinkedNote: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('编辑 Markdown'));
      await tester.pumpAndSettle();

      final field = tester.widget<TextField>(find.byType(TextField));
      final mdCtrl = field.controller!;

      // 1. Center heading -> <h1 align="center">标题行</h1>
      mdCtrl.selection = const TextSelection.collapsed(offset: 3);
      await tester.pump();
      await tester.tap(find.text('居中'));
      await tester.pumpAndSettle();
      expect(mdCtrl.text.split('\n').first, '<h1 align="center">标题行</h1>');

      // Toggle off -> back to # 标题行
      await tester.tap(find.text('居中'));
      await tester.pumpAndSettle();
      expect(mdCtrl.text.split('\n').first, '# 标题行');

      // 2. Center paragraph -> <p align="center">正文段落</p>
      final pOffset = mdCtrl.text.indexOf('正文段落') + 2;
      mdCtrl.selection = TextSelection.collapsed(offset: pOffset);
      await tester.pump();
      await tester.tap(find.text('居中'));
      await tester.pumpAndSettle();
      expect(mdCtrl.text.split('\n')[1], '<p align="center">正文段落</p>');

      // 3. Center list item -> <div align="center">- 列表项</div>
      final lOffset = mdCtrl.text.indexOf('列表项');
      mdCtrl.selection = TextSelection.collapsed(offset: lOffset);
      await tester.pump();
      await tester.tap(find.text('居中'));
      await tester.pumpAndSettle();
      expect(mdCtrl.text.split('\n')[2], '<div align="center">- 列表项</div>');
      expect(tester.takeException(), isNull);
    });

    test('countVisibleNoteChars 零分配单遍扫描与 GFM/清单/Emoji 字数统计完全精确', () {
      final hash = 'a' * 64;
      final md =
          '<h1 align="center">标题</h1>\n<p align="center">你好 <mark>世界</mark> 🚀</p>\n![图](attachment://$hash)';
      expect(countVisibleNoteChars(md, stripMarkdownTags: true), 7); // 标题你好世界🚀
      expect(
        countVisibleNoteChars('# 清单\n- [ ] 买菜\n  - [x] 拿快递', stripStructuredPrefixes: true),
        7, // 清单买菜拿快递
      );
    });
  });
}
