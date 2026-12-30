import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:smartisan_notes_neo/bridge/rust_bridge.dart';
import 'package:smartisan_notes_neo/main.dart';
import 'package:smartisan_notes_neo/widgets/smartisan_dialogs.dart';

/// Deliberately ignores conditional PUT and returns an unchanged ETag.
class _Dav {
  final collections = <String>{'/dav/'};
  final objects = <String, List<int>>{};
  int ignored = 0;
  int writes = 0;

  Future<void> handle(HttpRequest r) async {
    final path = r.uri.path;
    final bytes = await r.fold<List<int>>([], (data, part) => data..addAll(part));
    final response = r.response;
    switch (r.method) {
      case 'PROPFIND':
        response.statusCode = collections.contains(path) ? 207 : 404;
      case 'GET':
      case 'HEAD':
        final body = objects[path];
        if (body == null) {
          response.statusCode = 404;
        } else {
          response.headers.set('ETag', '"unchanged"');
          if (r.method == 'GET') response.add(body);
        }
      case 'PUT':
        if (path.endsWith('manifest.json')) {
          if (!collections.contains('/dav/neo-manifest-write-lock/')) {
            response.statusCode = 409;
            break;
          }
          writes++;
        }
        final replacing = objects.containsKey(path);
        if (replacing && r.headers.value('if-none-match') == '*') ignored++;
        objects[path] = bytes;
        response.statusCode = replacing ? 204 : 201;
      case 'MKCOL':
        response.statusCode = collections.add(path) ? 201 : 405;
      case 'DELETE':
        response.statusCode = (collections.remove(path) || objects.remove(path) != null)
            ? 204
            : 404;
      default:
        response.statusCode = 405;
    }
    await response.close();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('iOS 菜单、页脚、侧滑、新建和忽略条件请求的 WebDAV', (tester) async {
    tester.binding.platformDispatcher.localesTestValue = const [Locale('zh')];
    addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);
    FlutterSecureStorage.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('neo-alignment-');
    debugPrint('QA output: ${dir.path}');
    final root = GlobalKey();
    final core = RustCore.instance;
    final dav = _Dav();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(dav.handle);
    addTearDown(() => server.close(force: true));
    await tester.pumpWidget(
      RepaintBoundary(
        key: root,
        child: SmartisanNotesNeoApp(dataDirectory: dir.path),
      ),
    );
    Future<void> wait(Finder f) async {
      for (var i = 0; i < 200 && f.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 80));
      }
      expect(f, findsWidgets);
      await tester.pumpAndSettle();
    }

    Future<void> shot(String name) async {
      await tester.pump(const Duration(milliseconds: 380));
      final surface = root.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await surface.toImage(pixelRatio: 2.0);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('${dir.path}/$name.png').writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    }

    Future<void> tap(Finder f) async {
      await wait(f);
      await tester.ensureVisible(f.last);
      await tester.pumpAndSettle();
      await tester.tap(f.last);
      await tester.pumpAndSettle();
    }

    Future<void> edge() async {
      await tester.timedDragFrom(
        const Offset(4, 220),
        const Offset(92, 0),
        const Duration(milliseconds: 104),
      );
      await tester.pumpAndSettle();
    }

    await wait(find.text('全部便签'));
    debugPrint('Motion start');
    await tester.pump(const Duration(milliseconds: 1400));
    await tap(find.byTooltip('设置'));
    await shot('设置');
    await tap(find.text('WebDAV 同步'));
    await tap(find.byType(SmartisanSwitch));
    await shot('坚果云设置');
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'http://127.0.0.1:${server.port}/dav/');
    await tester.enterText(fields.at(1), 'demo');
    await tester.enterText(fields.at(2), 'sample');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tap(find.text('同步方式'));
    await tap(find.text('仅手动同步'));
    await tap(find.text('保存并测试'));
    await wait(find.textContaining('已启用兼容同步'));
    expect(dav.ignored, 1);
    expect(dav.objects, isEmpty);
    expect(dav.collections, {'/dav/'});
    await shot('兼容同步测试');
    await tap(find.text('立即同步'));
    await wait(find.textContaining('上传 3'));
    expect(dav.writes, 1);
    expect(dav.collections.contains('/dav/neo-manifest-write-lock/'), isFalse);
    await edge();
    await wait(find.text('便签分享时的页脚显示'));
    await tap(find.text('便签分享时的页脚显示'));
    for (final text in ['山海之间', '']) {
      await tap(find.byTooltip('编辑页脚'));
      await tester.enterText(fields.last, text);
      await tester.pumpAndSettle();
      await tap(find.text('保存'));
      await tester.pump(const Duration(milliseconds: 250));
      final value = jsonDecode((await core.getSetting('share_footer'))!);
      expect(value['text'], text);
      expect(value['show'], text.isNotEmpty);
    }
    await shot('清空页脚');
    await edge();
    await wait(find.text('WebDAV 同步'));
    await edge();
    await wait(find.byTooltip('新建便签'));
    await tap(find.text('欢迎使用锤子便签'));
    await tap(find.byTooltip('分享'));
    await wait(find.text('以文字形式分享'));
    await shot('分享菜单');
    await tap(find.text('取消'));
    await tap(find.byKey(const ValueKey('editor_more_actions_btn')));
    await wait(find.text('时光机历史版本'));
    await shot('更多操作');
    await tap(find.text('取消'));
    await edge();
    await wait(find.byTooltip('新建便签'));
    await tap(find.byTooltip('新建便签'));
    await wait(find.byTooltip('完成'));
    await tester.enterText(fields.first, '周末去看海');
    await tester.pump(const Duration(milliseconds: 80));
    await edge();
    await wait(find.text('周末去看海'));
    final n = (await core.listNotes()).singleWhere((n) => n.title == '周末去看海');
    expect((await core.getNote(n.id))!.content, '周末去看海');
    final report = await core.runSync();
    expect(report.pushed, 1);
    expect(dav.writes, 2);
    expect(dav.collections.contains('/dav/neo-manifest-write-lock/'), isFalse);
    expect((await core.runSync()).skippedNoChange, isTrue);
    expect(dav.writes, 2);
    expect(tester.takeException(), isNull);
    debugPrint('Motion finished');
  });
}
