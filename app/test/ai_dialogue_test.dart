import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartisan_notes_neo/bridge/rust_bridge.dart';
import 'package:smartisan_notes_neo/features/ai_assistant/ai_dialogue.dart';
import 'package:smartisan_notes_neo/features/ai_assistant/ai_sources.dart';
import 'package:smartisan_notes_neo/models/models.dart';
import 'package:smartisan_notes_neo/state/app_controller.dart';

class _AiBackend extends Fake implements RustCore {
  @override
  Future<List<NoteSummaryModel>> listNotes({
    String? folderId,
    bool starredOnly = false,
    bool lockedOnly = false,
    bool trashOnly = false,
    String? tag,
    String sortBy = 'manual',
  }) async => [];
  @override
  Future<List<SearchHitModel>> searchNotes(
    String query, {
    String? folderId,
    bool starredOnly = false,
  }) async => [];
  final saved = <String, String>{};
  @override
  Future<String?> readChatArchive(String id) async => saved[id];
  @override
  Future<void> writeChatArchive(String id, String data) async => saved[id] = data;
  @override
  Future<void> saveAiProfiles(List<AiProfileModel> profiles, String activeId) async {}
  @override
  Future<Map<String, int?>> listAiModels(AiProfileModel profile) async => {
    'first-model': null,
    'second-model': 500000,
  };
  final sent = <List<Map<String, String>>>[];
  final payloads = <Map<String, dynamic>>[];
  bool failNext = false;
  RustStreamHandle? pending;
  @override
  RustStreamHandle startStream(String method, Map<String, dynamic> payload) {
    expect(method, 'ai.stream_chat');
    payloads.add(payload);
    final messages = payload['messages'] as List<Map<String, String>>;
    sent.add(messages);
    if (pending != null) return pending!;
    final summary = messages.first['content']!.startsWith('仅压缩');
    final event = failNext
        ? {'type': 'error', 'message': '请求失败'}
        : {'type': 'done', 'full_text': summary ? '摘要完成' : '回答${sent.length}'};
    failNext = false;
    return RustStreamHandle(
      stream: Stream.fromIterable([
        if (event['type'] == 'done') {'type': 'delta', 'text': '正在生成'},
        event,
      ]),
      cancel: () {},
    );
  }
}

void main() {
  test('新配置与缺省字段启用自动压缩，显式关闭后重读仍关闭，零轮次不压缩', () {
    for (final data in [
      <String, dynamic>{},
      {'context_rounds': 1},
      {'auto_compress': false},
    ]) {
      final profile = AiProfileModel.fromJson(data);
      expect(profile.autoCompress, data['auto_compress'] != false);
      expect(AiProfileModel.fromJson(profile.toJson()).autoCompress, profile.autoCompress);
    }
    for (final n in [0, 1]) {
      final chat = AiConversation(AiProfileModel.fromJson({'context_rounds': n}));
      chat.turns.addAll([(question: '1', answer: '1'), (question: '2', answer: '2')]);
      expect(chat.compressionCount('3', '', 0), n == 0 ? 0 : 2);
    }
  });

  test('按模型窗口控制完整历史，超长输入保留原文并拒绝发送', () {
    final profile = AiProfileModel.fromJson({
      'model_window': 8000,
      'context_tokens': 500000,
      'max_tokens': 1024,
      'auto_compress': true,
    });
    expect(profile.tokenWindow, 8000);
    final chat = AiConversation(profile);
    for (int i = 0; i < 10; i++) {
      chat.turns.add((question: '提问$i', answer: '甲' * 600));
    }
    final sent = chat.request('追问', '');
    expect(sent.length, isIn([12, 14]));
    expect(sent[1]['content'], isNot('提问0'));
    expect(sent[sent.length - 3]['content'], '提问9');
    expect(chat.request('追问', '', images: 2).length, lessThan(sent.length));
    final count = chat.compressionCount('追问', '', 0);
    expect(count, greaterThan(0));
    expect(chat.compressionBatch(count), lessThan(count));
    expect(() => chat.request('回答', '字' * 6000), throwsStateError);
    expect(chat.turns.length, 10);
    chat.clearContext();
    expect(chat.compressionCount('追问', '', 0), 0);
    expect(chat.request('追问', ''), hasLength(2));
  });

  test('未提供模型容量时自动估算，切换长上下文不再截断至六轮', () {
    final fallback = AiProfileModel.fromJson({});
    expect(fallback.tokenWindow, 32000);
    final chat = AiConversation(
      AiProfileModel.fromJson({'model_window': 1000000, 'context_tokens': 300000}),
    );
    for (int i = 0; i < 40; i++) {
      chat.turns.add((question: '提问$i', answer: '甲' * 100));
    }
    expect(chat.request('下一问', ''), hasLength(82));
    expect(chat.profile.tokenWindow, 300000);
    expect(AiProfileModel.fromJson({'context_rounds': 3}).usesTurns, isTrue);
  });

  testWidgets('没有可引用的便签时，窄屏搜索唤起键盘也能进入直接对话', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = AppController(core: _AiBackend());
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(home: AiSourcesPage(controller: controller)));
    await tester.pumpAndSettle();
    expect(find.text('没有可引用的便签'), findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding(bottom: 275);
    await tester.enterText(find.byType(TextField), '旅行');
    await tester.pump(const Duration(milliseconds: 125));
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的便签'), findsOneWidget);
    expect(find.text('直接对话').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('仅带最近的完整轮次，关闭上下文后不带历史', () {
    for (final n in [0, 1, 2]) {
      final chat = AiConversation(AiProfileModel.fromJson({'context_rounds': n}));
      chat.turns.addAll([(question: '旧提问', answer: '旧回答'), (question: '新提问', answer: '新回答')]);
      final messages = chat.request('追问', '选区');
      expect(messages.length, 2 + 2 * n);
      expect(messages.toString().contains('旧回答'), n == 2);
      expect(messages.toString().contains('新回答'), n >= 1);
      expect(messages.last['content'], contains('选区'));
      expect(messages.last['content'], contains('追问'));
    }
  });

  testWidgets('分段回复未结束时就展示排版，停止后恢复输入且不带入下一轮', (tester) async {
    final stream = StreamController<Map<String, dynamic>>();
    var stopped = false;
    final backend = _AiBackend()
      ..pending = RustStreamHandle(
        stream: stream.stream,
        cancel: () {
          stopped = true;
          stream.close();
        },
      );
    final controller = AppController(core: backend)
      ..aiProfiles = [
        AiProfileModel.fromJson({
          'api_key': 'test',
          'context_rounds': 4,
          'chat_model': 'test-model',
        }),
      ];
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: AiDialoguePage(
          controller: controller,
          source: '',
          isSelection: false,
          canSend: () => true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('压缩上下文'), findsNothing);
    expect(find.text('test-model'), findsNothing);
    expect(find.text('离开对话后清空记录'), findsNothing);
    await tester.enterText(find.byType(TextField), '待发送的问题');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('发送'));
    await tester.pump();
    expect(backend.sent, hasLength(1));
    stream.add({'type': 'delta', 'text': '## 途中'});
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.text('途中', findRichText: true), findsWidgets);
    expect(find.text('## 途中', findRichText: true), findsNothing);
    stream.add({'type': 'delta', 'text': '\n\n- 下一段'});
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.text('下一段', findRichText: true), findsWidgets);
    expect(find.byTooltip('导出回答'), findsNothing);
    await tester.tap(find.byTooltip('停止生成'));
    await tester.pumpAndSettle();
    expect(stopped, isTrue);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '待发送的问题');
    backend.pending = null;
    await tester.tap(find.byTooltip('发送'));
    await tester.pumpAndSettle();
    expect(backend.sent.last, hasLength(2));
    expect(backend.sent.last.toString(), isNot(contains('途中')));
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  test('上下文关闭时不带摘要，清除后压缩不重新包含旧消息，引用顺序不改变对话', () {
    final profile = AiProfileModel.fromJson({'context_rounds': 0, 'api_key': 'not-stored'});
    final chat = AiConversation(profile);
    chat.turns.add((question: '此前的问', answer: '此前的答'));
    chat.summary = '摘要已生成';
    expect(chat.request('当前问题', '').toString(), isNot(contains('摘要已生成')));
    chat.clearContext();
    chat.turns.add((question: '新提问', answer: '新答'));
    final raw = chat.toJson();
    expect(raw.toString(), isNot(contains('not-stored')));
    final restored = AiConversation.restore(profile, raw);
    expect(restored.compressionRequest(1).toString(), isNot(contains('此前')));
    expect(restored.turns, hasLength(2));
    final a = chatArchiveId(profile, references: ['a', 'b']);
    expect(a, chatArchiveId(profile, references: ['b', 'a']));
    expect(a, isNot(chatArchiveId(profile, references: ['b'])));
    expect(
      a,
      isNot(
        chatArchiveId(
          AiProfileModel.fromJson({'base_url': 'https://company.test'}),
          references: ['a', 'b'],
        ),
      ),
    );
  });

  testWidgets('对话控制面板调整模型、推理和容量，重新打开保留历史并允许另开一轮', (tester) async {
    final backend = _AiBackend();
    final controller = AppController(core: backend)
      ..aiProfiles = [
        AiProfileModel.fromJson({'api_key': 'test', 'base_url': 'https://example.org/v1'}),
      ];
    addTearDown(controller.dispose);
    tester.view.physicalSize = const Size(320, 580);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<void> open() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        MaterialApp(
          home: AiDialoguePage(
            key: UniqueKey(),
            controller: controller,
            source: '',
            isSelection: false,
            canSend: () => true,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(Finder where) async {
      await tester.ensureVisible(where);
      await tester.pumpAndSettle();
      await tester.tap(where);
      await tester.pumpAndSettle();
    }

    await open();
    final more = find.byTooltip('更多操作');
    await tap(more);
    await tap(find.text('模型'));
    await tap(find.text('second-model'));
    await tap(find.text('高'));
    await tap(find.text('上下文长度'));
    expect(find.text('1M'), findsNothing);
    await tap(find.text('300K'));
    await tap(find.text('完成'));
    expect(controller.activeAiProfile.chatModel, 'second-model');
    expect(controller.activeAiProfile.reasoning, AiReasoning.high);
    expect(controller.activeAiProfile.tokenWindow, 300000);
    expect(controller.activeAiProfile.modelWindow, 500000);
    await tester.enterText(find.byType(TextField), '历史里的问题');
    await tap(find.byTooltip('发送'));
    await tester.enterText(find.byType(TextField), '草稿');
    await open();
    expect(find.text('历史里的问题'), findsOneWidget);
    expect(find.text('草稿'), findsOneWidget);
    await tap(more);
    await tap(find.text('清除上下文'));
    await tap(find.text('清除'));
    await tap(find.byTooltip('发送'));
    expect(backend.sent.last, hasLength(2));
    expect(backend.sent.last.toString(), isNot(contains('历史里的问题')));
    await tap(more);
    await tap(find.text('新对话'));
    expect(find.text('历史里的问题'), findsNothing);
    await open();
    expect(find.text('历史里的问题'), findsNothing);
    await tap(more);
    await tap(find.text('历史对话'));
    await tap(find.text('历史里的问题'));
    expect(find.byTooltip('导出回答'), findsNWidgets(2));
    await tap(more);
    await tap(find.text('历史对话'));
    await tap(find.byTooltip('删除对话'));
    await tap(find.text('删除'));
    await open();
    expect(find.text('历史里的问题'), findsNothing);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('压缩失败时保留原提问，重试后只发送摘要和最新问题', (tester) async {
    final backend = _AiBackend();
    final controller = AppController(core: backend)
      ..aiProfiles = [
        AiProfileModel.fromJson({'api_key': 'test', 'context_rounds': 1, 'auto_compress': true}),
      ];
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: AiDialoguePage(
          controller: controller,
          source: '选区',
          isSelection: true,
          canSend: () => true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> send(String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('发送'));
      await tester.pumpAndSettle();
    }

    await send('第一问');
    await send('第二问');
    expect(backend.sent[1][2]['content'], '回答1');
    backend.failNext = true;
    await send('第三问');
    expect(find.text('请求失败'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '第三问');
    expect(backend.sent.length, 3);
    await tester.tap(find.byTooltip('发送'));
    await tester.pumpAndSettle();
    expect(backend.sent[3].toString(), contains('第一问'));
    expect(backend.sent[3].toString(), contains('第二问'));
    expect(backend.sent[3].toString(), isNot(contains('第三问')));
    expect(backend.sent[4].length, 2);
    expect(backend.sent[4].last['content'], contains('摘要完成'));
    expect(backend.sent[4].last['content'], contains('第三问'));
    expect(backend.sent[4].last['content'], isNot(contains('第二问')));
    expect(find.textContaining('已压缩前'), findsNothing);
    expect(find.text('压缩上下文'), findsNothing);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('查看摘要'));
    await tester.tap(find.text('查看摘要'));
    await tester.pumpAndSettle();
    expect(find.text('摘要完成'), findsOneWidget);
    await tester.tapAt(const Offset(30, 100));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('压缩上下文'));
    await tester.tap(find.text('压缩上下文'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('压缩'));
    await tester.pumpAndSettle();
    expect(backend.sent.last.toString(), contains('第三问'));
    expect(backend.sent.last.toString(), contains('摘要完成'));
    expect(find.textContaining('已压缩前'), findsNothing);
    await send('手动压缩后的追问');
    expect(backend.sent.last, hasLength(2));
    final followup = backend.sent.last.last['content']!;
    expect(followup, contains('摘要完成'));
    expect(followup, contains('手动压缩后的追问'));
    expect(followup, isNot(contains('第三问')));
    expect(backend.sent, hasLength(7));
    expect(backend.payloads[3]['web_search'], isFalse);
    expect(backend.payloads[3]['reasoning_effort'], 'auto');
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('对话底部快捷开关支持一键切换深度思考与联网搜索，流式展示思考过程与联网参考并持久化', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 580);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final stream = StreamController<Map<String, dynamic>>();
    final backend = _AiBackend()
      ..pending = RustStreamHandle(stream: stream.stream, cancel: () => stream.close());
    final controller = AppController(core: backend)
      ..aiProfiles = [
        AiProfileModel.fromJson({
          'api_key': 'test',
          'base_url': 'https://api.deepseek.com/v1',
          'chat_model': 'deepseek-chat',
        }),
      ];
    addTearDown(controller.dispose);

    Future<void> open() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        MaterialApp(
          home: AiDialoguePage(
            key: UniqueKey(),
            controller: controller,
            source: '',
            isSelection: false,
            canSend: () => true,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await open();
    expect(controller.activeAiProfile.deepThinking, isFalse);
    expect(controller.activeAiProfile.webSearch, isFalse);

    await tester.tap(find.text('深度思考'));
    await tester.pumpAndSettle();
    expect(controller.activeAiProfile.deepThinking, isTrue);
    expect(controller.activeAiProfile.reasoning, AiReasoning.high);

    await tester.tap(find.text('联网搜索'));
    await tester.pumpAndSettle();
    expect(controller.activeAiProfile.webSearch, isTrue);

    await tester.enterText(find.byType(TextField), '今天有什么技术动态');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('发送'));
    await tester.pump();

    stream.add({'type': 'status', 'text': '正在联网搜索…'});
    await tester.pump();
    expect(find.text('正在联网搜索…'), findsOneWidget);

    stream.add({
      'type': 'sources',
      'sources': [
        {'title': '官方发布日志', 'url': 'https://example.com/release'},
        {'title': '非法链接', 'url': 'javascript:alert(1)'},
      ],
    });
    stream.add({'type': 'thinking', 'text': '先比对最新发布说明'});
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.text('深度思考中…'), findsOneWidget);
    expect(find.text('先比对最新发布说明'), findsOneWidget);
    expect(find.text('官方发布日志'), findsOneWidget);
    expect(find.text('非法链接'), findsNothing);

    stream.add({'type': 'delta', 'text': '这是最新动态总结。'});
    stream.add({
      'type': 'done',
      'full_text': '这是最新动态总结。',
      'thinking': '先比对最新发布说明',
      'sources': [
        {'title': '官方发布日志', 'url': 'https://example.com/release'},
      ],
    });
    await stream.close();
    await tester.pumpAndSettle();

    // Completed turn collapses thinking by default and expands when tapped.
    expect(find.text('深度思考过程'), findsOneWidget);
    expect(find.text('先比对最新发布说明'), findsNothing);
    await tester.tap(find.text('深度思考过程'));
    await tester.pumpAndSettle();
    expect(find.text('先比对最新发布说明'), findsOneWidget);
    expect(find.text('官方发布日志'), findsOneWidget);

    // Reopen preserves thinking and sources, and next turn does not leak thinking into history.
    await open();
    expect(find.text('深度思考过程'), findsOneWidget);
    expect(find.text('官方发布日志'), findsOneWidget);
    backend.pending = null;
    await tester.enterText(find.byType(TextField), '继续追问');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('发送'));
    await tester.pumpAndSettle();
    expect(backend.sent.last.toString(), contains('这是最新动态总结。'));
    expect(backend.sent.last.toString(), isNot(contains('先比对最新发布说明')));

    // Toggling off resets deep thinking to Auto and disables web search.
    await tester.tap(find.text('深度思考'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('联网搜索'));
    await tester.pumpAndSettle();
    expect(controller.activeAiProfile.reasoning, AiReasoning.auto);
    expect(controller.activeAiProfile.webSearch, isFalse);
    expect(tester.takeException(), isNull);
  });
}
