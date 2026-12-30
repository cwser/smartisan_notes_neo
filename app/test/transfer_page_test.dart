import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartisan_notes_neo/bridge/rust_bridge.dart';
import 'package:smartisan_notes_neo/features/settings/settings_page.dart';
import 'package:smartisan_notes_neo/features/transfer/transfer_data.dart';
import 'package:smartisan_notes_neo/features/transfer/transfer_page.dart';
import 'package:smartisan_notes_neo/features/transfer/transfer_service.dart';
import 'package:smartisan_notes_neo/l10n/strings.dart';
import 'package:smartisan_notes_neo/models/models.dart';
import 'package:smartisan_notes_neo/state/app_controller.dart';

class _Core extends Fake implements RustCore {
  @override
  Future<List<NoteSummaryModel>> listNotes({
    String? folderId,
    bool starredOnly = false,
    bool lockedOnly = false,
    bool trashOnly = false,
    String? tag,
    String sortBy = 'manual',
  }) async => [
    NoteSummaryModel.fromJson({'id': 'n1', 'title': '购物清单'}),
    NoteSummaryModel.fromJson({'id': 'n2', 'title': '海边日落', 'folder_id': '1'}),
    NoteSummaryModel.fromJson({'id': 'n3', 'title': '已加密', 'is_locked': true}),
    NoteSummaryModel.fromJson({'id': 'n4', 'title': '已删除', 'deleted_at': '2026-01-01'}),
  ];
}

class _Files extends Fake implements TransferService {
  ImportPlan? plan = const ImportPlan(
    notes: [
      TransferNote(content: '周末计划\n散步'),
      TransferNote(content: '# 旅行日记', folder: '出游'),
    ],
    duplicates: 2,
    errors: ['损坏.pdf'],
  );
  ImportPlan? confirmed;
  Set<TransferFormat>? sent;
  String? folder;
  Set<String>? notes;
  TransferException? error;

  @override
  Future<ImportPlan?> pick() async => plan;

  @override
  Future<ImportResult> apply(ImportPlan plan) async {
    confirmed = plan;
    return ImportResult(
      imported: plan.notes.length,
      skipped: plan.duplicates,
      failed: plan.errors.length,
    );
  }

  @override
  Future<bool> export(
    Set<TransferFormat> formats, {
    String? folderId,
    Set<String>? noteIds,
    required Rect origin,
  }) async {
    if (error != null) throw error!;
    sent = formats;
    folder = folderId;
    notes = noteIds;
    return true;
  }
}

void main() {
  late _Files files;
  late AppController controller;
  setUp(() {
    files = _Files();
    controller = AppController(core: _Core())
      ..folders = [
        FolderModel.fromJson({'id': '1', 'name': '出游'}),
      ];
    addTearDown(controller.dispose);
  });

  Future<void> show(WidgetTester tester, {bool english = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 680);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: [if (english) const NotesLanguage()],
        home: TransferPage(controller: controller, service: files),
      ),
    );
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label).last;
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets('从设置进入导入与导出', (tester) async {
    await tester.pumpWidget(MaterialApp(home: SettingsPage(controller: controller)));
    await tap(tester, '导入与导出');
    expect(find.text('从文件导入'), findsOneWidget);
    expect(find.text('导出便签'), findsOneWidget);
  });

  testWidgets('混合导入仅写入勾选项，搜索不丢选择，重复和失败可见', (tester) async {
    await show(tester);
    await tap(tester, '从文件导入');
    expect(files.confirmed, isNull);
    expect(find.text('导入预览'), findsOneWidget);
    expect(find.textContaining('重复 2 · 失败 1'), findsOneWidget);
    expect(find.text('损坏.pdf'), findsOneWidget);
    await tap(tester, '取消全选');
    await tap(tester, '确认导入');
    expect(files.confirmed, isNull);
    await tester.enterText(find.byType(TextField), '出游');
    await tester.pumpAndSettle();
    expect(find.text('周末计划'), findsNothing);
    await tap(tester, '全选');
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(find.textContaining('已选 1 / 2'), findsOneWidget);
    await tap(tester, '确认导入');
    expect(files.confirmed!.notes.single.content, '# 旅行日记');
    expect(find.text('已导入 1 篇 · 跳过 2 篇 · 失败 1 项'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('预览取消和空预览不执行导入，英文窄屏', (tester) async {
    await show(tester, english: true);
    await tap(tester, 'Import files');
    expect(find.text('Import preview'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    files.plan = const ImportPlan(notes: [], duplicates: 2, errors: ['image.png']);
    await tap(tester, 'Import files');
    expect(find.text('No new notes to import'), findsOneWidget);
    expect(find.text('Import'), findsNothing);
    expect(files.confirmed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('文件夹和多篇范围互斥，可批量混合导出，私密与回收站不参与', (tester) async {
    await show(tester);
    final top = tester.getTopLeft(find.text('导出便签'));
    await tap(tester, '导出范围');
    await tap(tester, '出游');
    await tap(tester, '导出便签');
    expect(files.folder, '1');
    expect(files.notes, isNull);
    expect(files.sent, {TransferFormat.backup});
    await tester.pump(const Duration(seconds: 3));
    await tap(tester, '导出范围');
    await tap(tester, '选择便签');
    expect(find.text('已加密'), findsNothing);
    expect(find.text('已删除'), findsNothing);
    await tap(tester, '海边日落');
    await tap(tester, '完成');
    await tap(tester, '文件格式');
    await tap(tester, 'Markdown');
    await tap(tester, 'CSV');
    await tap(tester, '印象笔记 ENEX');
    await tap(tester, '完成');
    expect(find.text('4 种格式'), findsOneWidget);
    expect(tester.getTopLeft(find.text('导出便签')), top);
    await tap(tester, '导出便签');
    expect(files.folder, isNull);
    expect(files.notes, {'n2'});
    expect(files.sent, {
      TransferFormat.backup,
      TransferFormat.markdown,
      TransferFormat.csv,
      TransferFormat.enex,
    });
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('导出错误可见，取消文件选择不影响原选择', (tester) async {
    await show(tester);
    files.plan = null;
    await tap(tester, '从文件导入');
    expect(find.text('导入预览'), findsNothing);
    files.error = TransferException.missingImage;
    await tap(tester, '导出便签');
    expect(find.text('缺少图片，请先下载原图'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(files.sent, isNull);
  });
}
