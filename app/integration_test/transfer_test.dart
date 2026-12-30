import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:smartisan_notes_neo/bridge/rust_bridge.dart';
import 'package:smartisan_notes_neo/main.dart';
import 'package:smartisan_notes_neo/features/transfer/transfer_archive.dart';
import 'package:smartisan_notes_neo/features/transfer/import_files.dart';
import 'package:smartisan_notes_neo/features/transfer/transfer_data.dart';

class _Selection extends FileSelectorPlatform {
  List<XFile> files = [];
  @override
  Future<List<XFile>> openFiles({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => files;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('混合导入、后台入库、多格式导出及同库去重', (tester) async {
    tester.binding.platformDispatcher.localesTestValue = const [Locale('zh')];
    addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);
    final dir = await Directory.systemTemp.createTemp('neo-transfer-');
    debugPrint('QA output: ${dir.path}');
    final key = GlobalKey();
    final core = RustCore.instance;
    final selection = _Selection();
    final original = FileSelectorPlatform.instance;
    FileSelectorPlatform.instance = selection;
    addTearDown(() => FileSelectorPlatform.instance = original);
    final output = File('${dir.path}/混合格式示例.zip');
    const channel = MethodChannel('dev.fluttercommunity.plus/share');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      final file = File((call.arguments['paths'] as List).single as String);
      await file.copy(output.path);
      return 'test';
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null),
    );
    Future<XFile> item(String name, String text) async =>
        XFile((await File('${dir.path}/$name').writeAsString(text)).path);
    final image = await rootBundle.load('assets/ios/bar_add_note.png');
    final png = await File(
      '${dir.path}/图标草图.png',
    ).writeAsBytes(image.buffer.asUint8List(image.offsetInBytes, image.lengthInBytes));
    selection.files = [
      await item('旅行.md', '# 周末旅行\n\n- [ ] 提前订票\n- [x] 准备相机'),
      await item('记录.txt', '咖啡手记\n水温 92 度，研磨稍细。'),
      await item('读书.csv', '标题,正文,文件夹,星标\n海边的卡夫卡,第三章的摘录,阅读,1\n日常练习,晨间写作,灵感,0'),
      XFile(png.path),
      await item('重复.md', '# 周末旅行\n\n- [ ] 提前订票\n- [x] 准备相机'),
      await item('空白.txt', ''),
    ];
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: SmartisanNotesNeoApp(dataDirectory: dir.path),
      ),
    );
    Future<void> waitFor(Finder f) async {
      for (var i = 0; i < 350 && f.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 80));
      }
      expect(f, findsWidgets);
      await tester.pumpAndSettle();
    }

    Future<void> tap(Finder f) async {
      await waitFor(f);
      await tester.ensureVisible(f.last);
      await tester.pumpAndSettle();
      await tester.tap(f.last);
      await tester.pumpAndSettle();
    }

    Future<void> capture(String name) async {
      await tester.pump(const Duration(milliseconds: 280));
      final surface = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final frame = await surface.toImage(pixelRatio: 2);
      final bytes = await frame.toByteData(format: ui.ImageByteFormat.png);
      await File('${dir.path}/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
      frame.dispose();
    }

    await waitFor(find.text('全部便签'));
    final existing = (await core.listNotes()).map((n) => n.id).toSet();
    await tap(find.byTooltip('设置'));
    await tap(find.text('导入与导出'));
    await tap(find.text('从文件导入'));
    await waitFor(find.text('导入预览'));
    expect(find.textContaining('重复 1 · 失败 1'), findsOneWidget);
    expect((await core.listNotes()).length, existing.length);
    await capture('混合导入预览');
    await tap(find.text('确认导入'));
    await waitFor(find.textContaining('已导入 5 篇'));
    final current = (await core.listNotes()).where((n) => !existing.contains(n.id)).toList();
    expect(current.length, 5);
    final photo = current.singleWhere((n) => n.hasImages);
    final detail = (await core.getNote(photo.id))!;
    final hash = detail.attachmentHashes.single;
    expect(
      await File((await core.getAttachmentPath(hash))!).readAsBytes(),
      await png.readAsBytes(),
    );
    expect(current.singleWhere((n) => n.title == '海边的卡夫卡').isStarred, isTrue);
    await tester.pump(const Duration(seconds: 4));
    await tap(find.text('导出范围'));
    await tap(find.text('选择便签'));
    for (final n in current) {
      await tap(find.text(n.title));
    }
    await capture('多选便签');
    await tap(find.text('完成'));
    await tap(find.text('文件格式'));
    await tap(find.text('全选'));
    await capture('多选导出格式');
    await tap(find.text('完成'));
    await capture('导入与导出');
    await tap(find.text('导出便签'));
    await waitFor(find.text('导出文件已生成'));
    final bundle = openNoteArchive(await output.readAsBytes());
    expect(bundle.length, TransferFormat.values.length + 1);
    final enex = readEnex(bundle['notes.enex']!.readBytes()!);
    expect(enex.length, 5);
    expect(enex.singleWhere((n) => n.images.isNotEmpty).images[hash], await png.readAsBytes());
    expect(enex.singleWhere((n) => n.title == '周末旅行').content, contains('- [x] 准备相机'));
    final copy = parseNoteArchive(bundle['backup.zip']!.readBytes()!);
    expect(copy.length, 5);
    expect(copy.singleWhere((n) => n.images.isNotEmpty).images[hash], await png.readAsBytes());
    expect(copy.singleWhere((n) => n.starred).folder, '阅读');
    expect(copy.singleWhere((n) => n.content.startsWith('# 周末旅行')).mode, 'markdown');
    selection.files = [XFile(output.path)];
    await tap(find.text('从文件导入'));
    await waitFor(find.textContaining('重复 5'));
    expect((await core.listNotes()).length, existing.length + 5);
    expect(tester.takeException(), isNull);
  });
}
