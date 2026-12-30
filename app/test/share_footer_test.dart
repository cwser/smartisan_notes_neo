import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartisan_notes_neo/bridge/rust_bridge.dart';
import 'package:smartisan_notes_neo/features/settings/settings_page.dart';
import 'package:smartisan_notes_neo/features/share_studio/share_studio_page.dart';
import 'package:smartisan_notes_neo/models/models.dart';
import 'package:smartisan_notes_neo/l10n/strings.dart';
import 'package:smartisan_notes_neo/state/app_controller.dart';

class _FooterCore extends Fake implements RustCore {
  final values = <String, String>{};
  bool fail = false;
  @override
  Future<void> init({String? overrideDataDir}) async {}
  @override
  Future<String?> getSetting(String key) async => values[key];
  @override
  Future<void> setSetting(String key, String value) async {
    if (fail) throw StateError('no space');
    values[key] = value;
  }

  @override
  Future<bool> hasVaultPassphrase() async => false;
  @override
  Future<StatsCounts> statsCounts() async =>
      const StatsCounts(all: 0, starred: 0, locked: 0, trash: 0);
  @override
  Future<List<FolderModel>> listFolders() async => [];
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
  }) async => [];
}

void main() {
  test('页脚的文字、可见性和风格一次保存。切换预设保留文字，写入失败时不更改当前选择', () async {
    final core = _FooterCore();
    final c = AppController(core: core);
    addTearDown(c.dispose);
    await c.setShareFooter(text: '我的\n便签\t落款', style: 'custom', show: true);
    expect(c.shareFooterText, '我的 便签 落款');
    await c.setShareFooter(show: false);
    final restored = AppController(core: core);
    addTearDown(restored.dispose);
    await restored.init();
    expect(restored.showShareFooter, isFalse);
    expect(restored.shareFooterStyle, 'custom');
    expect(restored.shareFooterText, '我的 便签 落款');
    await restored.setShareFooter(show: true, style: 'smartisan');
    expect(restored.shareFooterText, '我的 便签 落款');
    await expectLater(c.setShareFooter(text: 'x' * 41, style: 'custom'), throwsFormatException);
    await c.setShareFooter(text: '  ', style: 'custom');
    expect(c.shareFooterText, isEmpty);
    expect(c.showShareFooter, isFalse);
    expect(c.shareFooterStyle, 'smartisan');
    await expectLater(c.setShareFooter(style: 'custom'), throwsFormatException);
    core.fail = true;
    await expectLater(restored.setShareFooter(show: false, style: 'some'), throwsStateError);
    expect(restored.showShareFooter, isTrue);
    expect(restored.shareFooterStyle, 'smartisan');
  });

  test('旧版关闭状态可恢复为标准落款', () async {
    final core = _FooterCore()
      ..values.addAll({'show_share_footer': 'false', 'share_footer_style': 'none'});
    final c = AppController(core: core);
    addTearDown(c.dispose);
    await c.init();
    expect(c.showShareFooter, isFalse);
    await c.setShareFooter(show: true);
    expect(c.shareFooterStyle, 'smartisan');
  });

  testWidgets('自定义落款限制 40 个字符，取消编辑保留原文，在窄屏长图实际显示且可隐藏恢复', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final core = _FooterCore();
    final c = AppController(core: core);
    addTearDown(c.dispose);
    Future<void> tap(String label) async {
      final target = find.text(label).last;
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(MaterialApp(home: SettingsPage(controller: c)));
    await tap('便签分享时的页脚显示');
    await tap('自定义页脚');
    await tester.enterText(find.byType(TextField), '  ');
    await tester.pump();
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, '保存')).onPressed, isNull);
    final text = '我的日记' * 10;
    await tester.enterText(find.byType(TextField), '$text!');
    await tester.pumpAndSettle();
    await tap('保存');
    expect(c.shareFooterText, text);
    await tester.tap(find.byTooltip('编辑页脚'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '不保存');
    await tap('取消');
    await tap('不显示页脚');
    expect(c.showShareFooter, isFalse);
    await tap('自定义页脚');
    expect(c.showShareFooter, isTrue);
    expect(c.shareFooterText, text);
    await tester.pumpWidget(const SizedBox.shrink());
    final restored = AppController(core: core);
    addTearDown(restored.dispose);
    await restored.init();
    final note = NoteDetailModel.fromJson({'id': 'local', 'content': '周末计划'});
    await tester.pumpWidget(
      MaterialApp(
        home: ShareStudioPage(controller: restored, note: note),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(text), findsOneWidget);
    final render = tester.renderObject<RenderRepaintBoundary>(
      find.ancestor(of: find.text(text), matching: find.byType(RepaintBoundary)).first,
    );
    final height = render.size.height;
    expect(tester.getRect(find.text(text)).right, lessThan(320));
    await tester.tap(find.byTooltip('分享与导出'));
    await tester.pumpAndSettle();
    await tap('隐藏页脚落款');
    expect(find.text(text), findsNothing);
    expect(render.size.height, lessThan(height));
    await tester.tap(find.byTooltip('分享与导出'));
    await tester.pumpAndSettle();
    await tap('显示页脚落款');
    expect(find.text(text), findsOneWidget);
    expect(render.size.height, height);
    expect(tester.takeException(), isNull);
  });

  test('清除备用落款不更换当前预设，写入失败也不丢失原先的文字', () async {
    final core = _FooterCore();
    final c = AppController(core: core);
    addTearDown(c.dispose);
    await c.setShareFooter(text: '旧落款', style: 'custom');
    await c.setShareFooter(style: 'some');
    core.fail = true;
    await expectLater(c.setShareFooter(text: ''), throwsStateError);
    expect(c.shareFooterText, '旧落款');
    core.fail = false;
    await c.setShareFooter(text: '');
    final restored = AppController(core: core);
    addTearDown(restored.dispose);
    await restored.init();
    expect(restored.shareFooterText, isEmpty);
    expect(restored.shareFooterStyle, 'some');
    expect(restored.showShareFooter, isTrue);
  });

  for (final en in [false, true]) {
    testWidgets('清空自定义页脚保存，重开不添加默认落款 ${en ? "EN" : "中文"}', (tester) async {
      final core = _FooterCore();
      final controller = AppController(core: core);
      addTearDown(controller.dispose);
      await controller.setShareFooter(text: '旧落款', style: 'custom');
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: [if (en) const NotesLanguage()],
          home: SettingsPage(controller: controller),
        ),
      );
      await tester.tap(find.text(en ? 'Sharing footer' : '便签分享时的页脚显示'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(en ? 'Edit footer' : '编辑页脚'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), en ? '  ' : '');
      await tester.pump();
      if (en) {
        await tester.testTextInput.receiveAction(TextInputAction.done);
      } else {
        await tester.tap(find.text('保存'));
      }
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.text('旧落款'), findsNothing);
      final reopened = AppController(core: core);
      addTearDown(reopened.dispose);
      await reopened.init();
      expect(reopened.showShareFooter, isFalse);
      expect(reopened.shareFooterText, isEmpty);
      await tester.tap(find.byTooltip(en ? 'Edit footer' : '编辑页脚'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
      await tester.tap(find.text(en ? 'Cancel' : '取消'));
      await tester.pumpAndSettle();
    });
  }
}
