import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:smartisan_notes_neo/bridge/rust_bridge.dart';
import 'package:smartisan_notes_neo/main.dart';
import 'package:smartisan_notes_neo/widgets/smartisan_dialogs.dart';

class _Files extends FileSelectorPlatform {
  _Files(this.dir);
  final Directory dir;
  @override
  Future<List<XFile>> openFiles({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async {
    final bytes = await rootBundle.load('assets/ios/bar_add_note.png');
    final photo = await File(
      '${dir.path}/sample.png',
    ).writeAsBytes(bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes));
    final csv = await File('${dir.path}/costs.csv').writeAsString('项目,金额\n火车票,125');
    return [XFile(photo.path), XFile(csv.path)];
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('离线新建、立即切换、重新打开，再用回环服务验证流式写作', (tester) async {
    tester.binding.platformDispatcher.localesTestValue = const [Locale('zh')];
    addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);
    final dir = await Directory.systemTemp.createTemp('neo-local-');
    debugPrint('QA output: ${dir.path}');
    final key = GlobalKey();
    final core = RustCore.instance;
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: SmartisanNotesNeoApp(dataDirectory: dir.path),
      ),
    );
    Future<void> waitFor(Finder finder) async {
      for (var i = 0; i < 250 && finder.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 80));
      }
      expect(finder, findsWidgets);
      await tester.pumpAndSettle();
    }

    Future<void> capture(String name) async {
      await tester.pump(const Duration(milliseconds: 300));
      final boundary = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('${dir.path}/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    }

    await waitFor(find.text('全部便签'));
    final wide = tester.getSize(find.byKey(key)).width >= 820;
    await waitFor(find.text('欢迎使用锤子便签'));
    await capture('notes');
    expect((await core.getSyncConfig()).enabled, isFalse);
    expect((await core.getAiProfiles()).profiles.first.apiKey, isEmpty);
    await tester.tap(find.byTooltip('新建便签'));
    await waitFor(find.byTooltip('完成'));
    final editable = find.byWidgetPredicate((w) => w is EditableText && w.focusNode.hasFocus);
    await waitFor(editable);
    const title = '周六去看海';
    const content = '$title\n记得带上相机和水。';
    await tester.enterText(editable.first, content);
    await tester.pump();
    if (wide) {
      await tester.tap(find.text('欢迎使用锤子便签').first);
    } else {
      await tester.tap(find.byTooltip('返回'));
    }
    await tester.pumpAndSettle();
    await waitFor(find.text(title));
    final saved = (await core.listNotes()).singleWhere((n) => n.title == title);
    expect((await core.getNote(saved.id))!.content, content);
    await tester.tap(find.text(title).first);
    await waitFor(find.widgetWithText(TextField, '记得带上相机和水。'));
    await capture('editor');
    if (!wide) {
      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byTooltip('设置'));
    await waitFor(find.text('AI 写作接口配置'));
    expect(find.text('仅本机'), findsOneWidget);
    expect(find.text('未配置'), findsOneWidget);
    await capture('settings');
    await tester.tap(find.text('语言'));
    await waitFor(find.text('English'));
    await tester.tap(find.text('English'));
    await waitFor(find.text('Settings'));
    expect(await core.getSetting('language'), 'en');
    expect(
      MaterialLocalizations.of(tester.element(find.text('Settings'))).copyButtonLabel.toLowerCase(),
      'copy',
    );
    await capture('english');
    await tester.tap(find.text('Language'));
    await waitFor(find.text('System default'));
    await tester.tap(find.text('System default'));
    await waitFor(find.text('设置'));
    expect(MaterialLocalizations.of(tester.element(find.text('设置'))).copyButtonLabel, '复制');
    await tester.tap(find.text('WebDAV 同步'));
    await waitFor(find.text('启用 WebDAV 同步'));
    expect(find.text('用户名'), findsNothing);
    await capture('local-only');
    await tester.tap(find.byType(SmartisanSwitch).first);
    await waitFor(find.text('坚果云'));
    await capture('nutstore');
    await tester.tap(find.text('同步服务'));
    await waitFor(find.text('NAS'));
    await tester.tap(find.text('NAS'));
    await tester.pumpAndSettle();
    await capture('nas');
    Navigator.pop(tester.element(find.text('启用 WebDAV 同步')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AI 写作接口配置'));
    await waitFor(find.text('本地 Ollama'));
    await tester.tap(find.text('本地 Ollama'));
    await tester.pumpAndSettle();
    await capture('local-ai');
    await tester.drag(find.byType(ListView).last, const Offset(0, -400));
    await tester.pumpAndSettle();
    await capture('context');
    await tester.drag(find.byType(ListView).last, const Offset(0, 500));
    await tester.pumpAndSettle();

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final received = <String>[];
    final finishReply = Completer<void>();
    addTearDown(() {
      if (!finishReply.isCompleted) finishReply.complete();
    });
    const preview = '## 周末计划\n\n- **周六** 去看海，带好相机和水。\n- **周日** 买咖啡豆，读完第三章。';
    const reply = '周六去看海，周日购物和阅读。';
    final modelRequests = <String>[];
    server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      if (request.uri.path == '/v1/models') {
        modelRequests.add(body);
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          '{"data":[{"id":"test-model"},{"id":"notes-reasoner","context_length":1000000}]}',
        );
        await request.response.close();
        return;
      }
      received.add(body);
      request.response.headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8');
      void delta(String text) {
        final event = jsonEncode({
          'choices': [
            {
              'delta': {'content': text},
            },
          ],
        });
        request.response.write('data: $event\n\n');
      }

      if (body.contains('data:image/jpeg')) {
        request.response.bufferOutput = false;
        delta(preview);
        await request.response.flush();
        await finishReply.future;
        delta('\n\n| 项目 | 金额 |\n| --- | ---: |\n| 火车票 | 125 元 |');
      } else if (body.contains('精简一点')) {
        delta(reply);
      } else if (body.contains('仅压缩')) {
        delta('计划周六去看海，周日购物和阅读。');
      } else {
        delta('海风🌊');
      }
      request.response.write('data: [DONE]\n\n');
      await request.response.close();
    });
    final endpoint = 'http://127.0.0.1:${server.port}/v1';
    await tester.enterText(find.byType(TextField).first, endpoint);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('拉取模型'));
    await tester.tap(find.text('拉取模型'));
    await waitFor(find.text('test-model'));
    expect(modelRequests, ['']);
    await capture('models');
    await tester.tap(find.text('test-model'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存配置'));
    await waitFor(find.text('配置已保存'));
    final profile = (await core.getAiProfiles()).profiles.first;
    expect(profile.baseUrl, endpoint);
    expect(profile.chatModel, 'test-model');
    expect(received, isEmpty);
    final ai = core.startStream('ai.stream_write', {'action': 'polish', 'selected_text': title});
    final events = await ai.stream.toList().timeout(const Duration(seconds: 10));
    expect(events.last['full_text'], '海风🌊', reason: events.toString());
    expect(received.single, contains(title));
    expect(received.single, isNot(contains('相机')));
    final aborted = core.startStream('ai.stream_write', {
      'action': 'polish',
      'selected_text': '取消',
    });
    aborted.cancel();
    await aborted.stream.drain<void>().timeout(const Duration(seconds: 10));
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('AI 对话'));
    await waitFor(find.text('引用便签'));
    await waitFor(find.text(title));
    await tester.enterText(find.byType(TextField).last, '周看海');
    await tester.pump(const Duration(milliseconds: 300));
    for (int i = 0; i < 100 && find.text('周末购物与阅读清单').evaluate().isNotEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    expect(find.text('周末购物与阅读清单'), findsNothing);
    expect(find.text(title), findsOneWidget);
    await capture('reference-search');
    await tester.tap(find.text('取消'));
    await waitFor(find.text('周末购物与阅读清单'));
    await tester.tap(find.text(title).last);
    await tester.tap(find.text('周末购物与阅读清单').last);
    await tester.pumpAndSettle();
    await capture('references');
    await tester.tap(find.text('引用 2 篇便签开始对话'));
    await waitFor(find.text('AI 对话'));
    await capture('empty-chat');
    await tester.tap(find.byTooltip('更多操作'));
    await waitFor(find.text('对话设置'));
    await tester.tap(find.text('模型'));
    await waitFor(find.text('notes-reasoner'));
    await tester.tap(find.text('notes-reasoner'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('高'));
    await tester.tap(find.text('上下文长度'));
    await waitFor(find.text('500K'));
    await capture('context-choices');
    await tester.ensureVisible(find.text('500K'));
    await tester.tap(find.text('500K'));
    await tester.pumpAndSettle();
    await capture('chat-controls');
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    for (
      var i = 0;
      i < 80 && (await core.getAiProfiles()).profiles.first.chatModel != 'notes-reasoner';
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    final choice = (await core.getAiProfiles()).profiles.first;
    expect(choice.chatModel, 'notes-reasoner');
    expect(choice.reasoning.name, 'high');
    expect(choice.tokenWindow, 500000);
    expect(choice.modelWindow, 1000000);
    final previous = FileSelectorPlatform.instance;
    FileSelectorPlatform.instance = _Files(dir);
    addTearDown(() => FileSelectorPlatform.instance = previous);
    await tester.tap(find.byTooltip('添加附件'));
    await waitFor(find.text('选择文件'));
    await capture('pick');
    await tester.tap(find.text('选择文件'));
    await waitFor(find.text('costs.csv'));
    await capture('attachments');
    await tester.enterText(find.byType(TextField).last, '列出周末计划');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('发送'));
    final heading = find.text('周末计划', findRichText: true);
    for (int i = 0; i < 100 && heading.evaluate().isEmpty; ++i) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    expect(heading, findsWidgets);
    expect(find.byTooltip('停止生成'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 260));
    expect(find.text('costs.csv'), findsNothing);
    expect(find.byTooltip('导出回答'), findsNothing);
    await capture('streaming');
    finishReply.complete();
    await waitFor(find.byTooltip('存为新便签'));
    expect(received.last, contains('火车票,125'));
    expect(received.last, contains('data:image/jpeg;base64,/9j/'));
    expect(received.last, contains('相机'));
    expect(received.last, contains('咖啡豆'));
    expect(received.last, isNot(contains('欢迎使用锤子便签')));
    await capture('chat');
    expect(find.text('压缩上下文'), findsNothing);
    await tester.tap(find.byTooltip('更多操作'));
    await waitFor(find.text('压缩上下文'));
    expect(received.last, contains('notes-reasoner'));
    await capture('more-chat');
    await tester.ensureVisible(find.text('压缩上下文'));
    await tester.tap(find.text('压缩上下文'));
    await waitFor(find.text('压缩'));
    await tester.tap(find.text('压缩'));
    await waitFor(find.text('已压缩，原对话仍可查看'));
    expect(find.text('查看摘要'), findsNothing);
    expect(received.last, contains('列出周末计划'));
    final followup = find.byType(TextField).last;
    await tester.tap(followup);
    await tester.pumpAndSettle();
    await tester.enterText(followup, '精简一点');
    await tester.pumpAndSettle();
    await capture('question');
    expect(tester.widget<TextField>(followup).controller!.text, '精简一点');
    await tester.tap(find.byTooltip('发送'));
    await tester.pump(const Duration(milliseconds: 250));
    await capture('followup');
    for (var i = 0; i < 100 && find.byTooltip('存为新便签').evaluate().length < 2; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    await capture('compressed');
    expect(find.byTooltip('存为新便签'), findsNWidgets(2));
    expect(received.last, contains('历史摘要'));
    expect(received.last, contains('精简一点'));
    expect(received.last, isNot(contains('列出周末计划')));
    expect(received.last, isNot(contains('data:image/jpeg')));
    await tester.tap(find.byTooltip('返回'));
    await waitFor(find.byTooltip('AI 对话'));
    await tester.tap(find.byTooltip('AI 对话'));
    await waitFor(find.text('引用便签'));
    await waitFor(find.text(title));
    await tester.tap(find.text('周末购物与阅读清单').last);
    await tester.tap(find.text(title).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('引用 2 篇便签开始对话'));
    await waitFor(find.byTooltip('导出回答'));
    expect(find.byTooltip('导出回答'), findsNWidgets(2));
    await tester.tap(find.byTooltip('更多操作'));
    await waitFor(find.text('新对话'));
    await tester.tap(find.text('新对话'));
    await waitFor(find.text('想怎样处理便签？'));
    await tester.tap(find.byTooltip('更多操作'));
    await waitFor(find.text('历史对话'));
    await tester.tap(find.text('历史对话'));
    await waitFor(find.text('列出周末计划'));
    await capture('history');
    await tester.tap(find.text('列出周末计划'));
    await waitFor(find.byTooltip('导出回答'));
    await tester.tap(find.byTooltip('导出回答').last);
    await waitFor(find.textContaining('xlsx'));
    await capture('exports');
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('修改便签').last);
    await waitFor(find.text('选择要修改的便签'));
    await tester.tap(find.text(title).last);
    await waitFor(find.text('确认追加'));
    await capture('edit-preview');
    await tester.tap(find.text('确认追加'));
    await waitFor(find.text('便签已更新'));
    final edited = (await core.getNote(saved.id))!;
    expect(edited.content, '$content\n\n$reply');
    expect((await core.listVersions(saved.id)).any((v) => v.content == content), isTrue);
    await expectLater(
      core.call('notes.apply_ai_edit', {
        'id': saved.id,
        'original': content,
        'rev': edited.rev - 1,
        'content': '旧版本覆盖',
      }),
      throwsStateError,
    );
    expect((await core.getNote(saved.id))!.content, edited.content);
    await tester.ensureVisible(find.byTooltip('存为新便签').last);
    await tester.tap(find.byTooltip('存为新便签').last);
    await waitFor(find.widgetWithText(TextField, reply));
    expect((await core.listNotes()).any((n) => n.title.contains('周日购物')), isTrue);
    expect(tester.takeException(), isNull);
  });
}
