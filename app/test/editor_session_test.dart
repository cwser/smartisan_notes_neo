import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:smartisan_notes_neo/bridge/rust_bridge.dart';
import 'package:smartisan_notes_neo/features/editor/note_editor_page.dart';
import 'package:smartisan_notes_neo/models/models.dart';
import 'package:smartisan_notes_neo/state/app_controller.dart';
import 'package:smartisan_notes_neo/theme/smartisan_theme.dart';

const photoPaths = ['assets/ios_editor/detail_button_all.png', 'assets/ios/note_bg.png'];

class _Photos extends Fake implements ImagePicker {
  @override
  Future<List<XFile>> pickMultiImage({
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    int? limit,
    bool requestFullMetadata = true,
  }) async => [for (final path in photoPaths) XFile(path)];
}

class _Store extends Fake implements RustCore {
  final settings = <String, String>{};
  @override
  Future<String?> getSetting(String key) async => settings[key];
  @override
  Future<void> setSetting(String key, String value) async => settings[key] = value;
  final writes = <(String, String)>[];
  final encrypted = <(String, String, String)>[];
  Map<String, dynamic>? aiRequest;
  @override
  RustStreamHandle startStream(String method, Map<String, dynamic> payload) {
    aiRequest = payload;
    return RustStreamHandle(
      stream: Stream.value({'type': 'done', 'full_text': '好天气'}),
      cancel: () {},
    );
  }

  Future<NoteDetailModel?>? synced;
  @override
  Future<NoteDetailModel?> getNote(String id) => synced!;

  final attachments = <String, String>{};
  @override
  String? cachedAttachmentPath(String sha256) => attachments[sha256];
  @override
  Future<String?> getAttachmentPath(String sha256) async => attachments[sha256];
  @override
  Future<Map<String, dynamic>> saveAttachmentBytes(
    List<int> bytes, {
    String mimeType = 'image/jpeg',
  }) async {
    final hash = (attachments.isEmpty ? 'a' : 'b') * 64;
    attachments[hash] = photoPaths[attachments.length];
    return {
      'meta': {'sha256': hash},
    };
  }

  bool fail = false;
  Completer<void>? pause;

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
    if (fail) throw StateError('disk full');
    writes.add((id, content!));
    await pause?.future;
    return _note(id, content);
  }

  @override
  Future<String> decryptLockedNote(String id, String passphrase) async => '私密正文';

  @override
  Future<NoteDetailModel> updateLockedNote(String id, String passphrase, String content) async {
    encrypted.add((id, passphrase, content));
    return _note(id, '', locked: true);
  }
}

NoteDetailModel _note(String id, String content, {bool locked = false}) =>
    NoteDetailModel.fromJson({'id': id, 'content': content, 'is_locked': locked});

class _Controller extends AppController {
  _Controller(_Store store) : super(core: store);
  @override
  bool hasAiConfigured = true;
  int refreshes = 0;
  final purged = <String>[];
  final trashed = <String>[];

  @override
  Future<void> softDeleteNote(String id) async {
    trashed.add(id);
  }

  @override
  Future<void> refreshAll() async {
    refreshes++;
  }

  @override
  Future<void> purgeNote(String id) async {
    purged.add(id);
  }
}

String? Function() mockClipboard(WidgetTester tester, {String? initial, bool denied = false}) {
  var text = initial;
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
    call,
  ) async {
    if (denied && (call.method == 'Clipboard.setData' || call.method == 'Clipboard.getData')) {
      throw PlatformException(code: 'denied');
    }
    if (call.method == 'Clipboard.setData') {
      text = call.arguments['text'] as String?;
    }
    if (call.method == 'Clipboard.getData') return {'text': text};
    if (call.method == 'Clipboard.hasStrings') return {'value': text != null};
    return null;
  });
  return () => text;
}

void main() {
  late NoteEditorHandle handle;
  late _Controller controller;
  late _Store store;
  setUp(() {
    handle = NoteEditorHandle();
    store = _Store();
    controller = _Controller(store);
  });
  tearDown(() {
    controller.dispose();
    handle.dispose();
  });

  Future<void> open(
    WidgetTester tester,
    String id,
    String content, {
    bool locked = false,
    bool isNew = false,
    bool keyed = true,
    ImagePicker? picker,
    Future<NoteDetailModel?>? prefetch,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: NoteEditorPage(
          key: keyed ? ValueKey(id) : null,
          noteId: id,
          embedded: true,
          handle: handle,
          imagePicker: picker,
          isNewNote: isNew,
          prefetchedNote: prefetch ?? Future.value(_note(id, content, locked: locked)),
          controller: controller,
          onOpenLinkedNote: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> chord(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  Future<void> editSource(WidgetTester tester) async {
    await tester.tap(find.byTooltip('编辑 Markdown'));
    await tester.pumpAndSettle();
  }

  testWidgets('Markdown 阅读渲染，点段落编辑，实时预览不抢焦点，完成保留源码', (tester) async {
    controller.defaultFormatMode = EditorFormatMode.markdown;
    const source = '# 春天\n\n**桃花**\n\n| 日期 | 地点 |\n| --- | --- |\n| 今天 | 西湖 |';
    await open(tester, 'a', source);
    expect(find.byType(Table), findsOneWidget);
    expect(find.text('春天', findRichText: true), findsOneWidget);
    expect(find.text('# 春天'), findsNothing);
    await tester.tap(find.text('桃花', findRichText: true));
    await tester.pumpAndSettle();
    final ctrl = tester.widget<TextField>(find.byType(TextField)).controller!;
    expect(ctrl.text, source);
    expect(
      ctrl.selection.extentOffset,
      inInclusiveRange(source.indexOf('桃花'), source.indexOf('桃花') + 2),
    );
    final selection = ctrl.selection;
    double editorHeight() => tester.getSize(find.byType(SingleChildScrollView).last).height;
    final fullHeight = editorHeight();
    await tester.tap(find.byTooltip('实时预览'));
    await tester.pump();
    expect(editorHeight(), closeTo(fullHeight, .01));
    await tester.pump(const Duration(milliseconds: 80));
    final midway = editorHeight();
    expect(midway, lessThan(fullHeight));
    await tester.pumpAndSettle();
    final splitHeight = editorHeight();
    expect(splitHeight, lessThan(midway));
    expect(ctrl.selection, selection);
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.enterText(find.byType(TextField), '## 修改后\n\n> 你好');
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
    expect(editorHeight(), closeTo(splitHeight, .01));
    expect(find.text('修改后', findRichText: true), findsOneWidget);
    expect(find.byType(Table), findsNothing);
    await tester.tap(find.byTooltip('关闭实时预览'));
    await tester.pump();
    expect(editorHeight(), closeTo(splitHeight, .01));
    await tester.pump(const Duration(milliseconds: 80));
    expect(editorHeight(), inExclusiveRange(splitHeight, fullHeight));
    await tester.pumpAndSettle();
    expect(editorHeight(), closeTo(fullHeight, .01));
    expect(tester.testTextInput.isVisible, isTrue);
    await handle.doneEdit();
    await tester.pumpAndSettle();
    expect(find.text('修改后', findRichText: true), findsOneWidget);
    expect(store.writes.last.$2, '## 修改后\n\n> 你好');
    expect(find.byType(TextField), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Markdown 代码围栏内保留原文，拼音组字不清除其他段落的格式和链接', (tester) async {
    controller.defaultFormatMode = EditorFormatMode.markdown;
    const source = '#### 小标题\n```dart\n# **不应加粗**\n```\n[便签](https://example.org) 拼音';
    await open(tester, 'a', source);
    await editSource(tester);
    final field = tester.widget<TextField>(find.byType(TextField));
    final ctrl = field.controller!;
    ctrl.value = ctrl.value.copyWith(
      composing: TextRange(start: source.length - 2, end: source.length),
    );
    final span = ctrl.buildTextSpan(
      context: tester.element(find.byType(TextField)),
      withComposing: true,
    );
    expect(span.toPlainText(), source);
    TextStyle? style(String target) =>
        span.children!.whereType<TextSpan>().singleWhere((s) => s.text == target).style;
    expect(style('小标题')?.fontWeight, FontWeight.w700);
    expect(style('# **不应加粗**')?.fontFamily, 'monospace');
    expect(style('[便签](https://example.org)')?.decoration, TextDecoration.underline);
    expect(style('拼音')?.decoration, TextDecoration.underline);
  });

  testWidgets('Markdown 列表回车保留缩进及编号，空项目结束，代码块内不续写', (tester) async {
    controller.defaultFormatMode = EditorFormatMode.markdown;
    final cases = {
      '  09. 方案': '  09. 方案\n  10. ',
      '* [X] 已完成': '* [X] 已完成\n* [ ] ',
      '1. 项目\n2. ': '1. 项目\n',
      '~~~\n- 文本': '~~~\n- 文本\n',
    };
    for (final c in cases.entries) {
      await open(tester, c.key, c.key);
      await editSource(tester);
      await tester.enterText(find.byType(TextField), '${c.key}\n');
      await handle.prepareClose();
      expect(store.writes.last.$2, c.value);
    }
  });

  testWidgets('全选时系统拒绝剪贴板访问，剪切和粘贴都保留原文', (tester) async {
    mockClipboard(tester, denied: true);
    await open(tester, 'a', '甲\n乙');
    await tester.tap(find.widgetWithText(TextField, '乙'));
    await tester.pumpAndSettle();
    await chord(tester, LogicalKeyboardKey.keyA);
    for (final key in [LogicalKeyboardKey.keyX, LogicalKeyboardKey.keyV]) {
      await chord(tester, key);
      expect(find.text('无法访问剪贴板，请检查系统权限'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(find.byType(TextField), findsNWidgets(2));
      expect(store.writes, isEmpty);
    }
  });

  testWidgets('全选后统一设置引用和粗体，保持焦点，撤销恢复每段原样', (tester) async {
    await open(tester, 'a', '甲\n**乙**');
    await tester.tap(find.widgetWithText(TextField, '乙'));
    await tester.pumpAndSettle();
    await chord(tester, LogicalKeyboardKey.keyA);
    for (final label in ['引用', '粗体']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 450));
    }
    expect(store.writes.last.$2, '> **甲**\n> **乙**');
    expect(tester.testTextInput.isVisible, isTrue);
    handle.undo();
    await tester.pumpAndSettle();
    handle.undo();
    await tester.pumpAndSettle();
    await handle.prepareClose();
    expect(store.writes.last.$2, '甲\n**乙**');
  });

  testWidgets('全选后继续输入替换整篇，点击其他段落取消全选', (tester) async {
    await open(tester, 'a', '# 标题\n乙\n丙');
    await tester.tap(find.widgetWithText(TextField, '乙'));
    await tester.pumpAndSettle();
    await chord(tester, LogicalKeyboardKey.keyA);
    await tester.tap(find.widgetWithText(TextField, '丙'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '丙'), '新末段');
    await tester.pump(const Duration(milliseconds: 450));
    expect(store.writes.last.$2, '# 标题\n乙\n新末段');
    await chord(tester, LogicalKeyboardKey.keyA);
    tester.testTextInput.enterText('新正文');
    await tester.pumpAndSettle();
    await handle.prepareClose();
    expect(store.writes.last.$2, '新正文');
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('时间和右侧留白不触发更多操作，点击省略号仍可进入', (tester) async {
    await open(tester, 'a', '正文');
    final meta = find.byKey(const ValueKey('editor_meta'));
    await tester.tapAt(tester.getTopLeft(meta) + const Offset(12, 16));
    await tester.tapAt(tester.getTopRight(meta) + const Offset(-2, 15));
    await tester.pumpAndSettle();
    expect(find.text('时光机历史版本'), findsNothing);
    expect(handle.barState.value.editing, isFalse);
    await tester.tap(find.byKey(const ValueKey('editor_more_actions_btn')));
    await tester.pumpAndSettle();
    expect(find.text('时光机历史版本'), findsOneWidget);
  });

  testWidgets('长按已选中整段时仍可全选，再复制各段可见正文', (tester) async {
    final clipboard = mockClipboard(tester);
    await open(tester, 'a', '# 甲\n乙\n> 丙**丁**');
    await tester.longPress(find.widgetWithText(TextField, '乙'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle();
    expect(clipboard(), '甲\n乙\n丙丁');
    expect(store.writes, isEmpty);
  });

  testWidgets('键盘从第二段全选并剪切，撤销完整恢复格式，粘贴替换整篇', (tester) async {
    final clipboard = mockClipboard(tester, initial: '第一条\n第二条');
    const original = '# 甲\n**乙**\n> 丙丁';
    await open(tester, 'a', original);
    await tester.tap(find.widgetWithText(TextField, '乙'));
    await tester.pumpAndSettle();
    await chord(tester, LogicalKeyboardKey.keyA);
    await chord(tester, LogicalKeyboardKey.keyV);
    expect(find.byType(TextField), findsNWidgets(2));
    await tester.pump(const Duration(milliseconds: 450));
    expect(store.writes.last.$2, '第一条\n第二条');
    handle.undo();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 450));
    expect(store.writes.last.$2, original);
    await chord(tester, LogicalKeyboardKey.keyA);
    await chord(tester, LogicalKeyboardKey.keyX);
    await tester.pump(const Duration(milliseconds: 450));
    expect(clipboard(), '甲\n乙\n丙丁');
    expect(store.writes.last.$2, '');
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('回收站可全选复制，但不进入编辑，不能剪切粘贴或退格', (tester) async {
    final clipboard = mockClipboard(tester);
    const body = '首段\n尾段';
    await open(
      tester,
      'a',
      body,
      prefetch: Future.value(
        NoteDetailModel.fromJson({
          'id': 'a',
          'content': body,
          'deleted_at': '2026-12-15T00:00:00Z',
        }),
      ),
    );
    await tester.tap(find.widgetWithText(TextField, '尾段'));
    await tester.pumpAndSettle();
    expect(handle.barState.value.editing, isFalse);
    await chord(tester, LogicalKeyboardKey.keyA);
    await chord(tester, LogicalKeyboardKey.keyC);
    expect(clipboard(), body);
    await chord(tester, LogicalKeyboardKey.keyX);
    await chord(tester, LogicalKeyboardKey.keyV);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(2));
    expect(store.writes, isEmpty);
  });
  for (final format in [EditorFormatMode.markdown, EditorFormatMode.richText]) {
    testWidgets('${format.displayName} 光标处按原序插入两张相片，保留两端文字、样式和撤销记录', (tester) async {
      tester.view.physicalSize = const Size(780, 1688);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final rich = format == EditorFormatMode.richText;
      controller.defaultFormatMode = format;
      final original = rich ? '# 前**左右**后\n第二段' : '前左右后\n第二段';
      await open(tester, 'a', original, picker: _Photos());
      if (!rich) await editSource(tester);
      final field = tester.widget<TextField>(find.byType(TextField).first);
      field.focusNode!.requestFocus();
      await tester.pumpAndSettle();
      field.controller!.selection = const TextSelection.collapsed(offset: 2);
      handle.pickImage();
      await tester.pumpAndSettle();
      await tester.tap(find.text('从相册选取'));
      for (var i = 0; i < 100 && store.writes.isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      final links = '![](attachment://${'a' * 64})\n![](attachment://${'b' * 64})';
      expect(
        store.writes.single.$2,
        rich ? '# 前**左**\n$links\n# **右**后\n第二段' : '前左\n$links\n右后\n第二段',
      );
      expect(tester.testTextInput.isVisible, isFalse);
      expect(find.byTooltip('撤销'), findsOneWidget);
      expect(find.byTooltip('插入图片'), findsOneWidget);
      if (rich) {
        final photos = find.byWidgetPredicate((w) => w is Image && w.image is ResizeImage);
        expect(photos, findsNWidgets(2));
        for (final photo in tester.widgetList<Image>(photos)) {
          expect(photo.fit, BoxFit.contain);
        }
        final first = tester.getSize(photos.first);
        final second = tester.getSize(photos.last);
        expect(first.height, lessThan(first.width));
        expect(second.height, greaterThan(first.height));
        final beforeY = tester.getTopLeft(find.byType(TextField).first).dy;
        final afterY = tester.getTopLeft(find.byType(TextField).at(1)).dy;
        expect((afterY - beforeY) % 38, 0);
      }
      handle.undo();
      await tester.pumpAndSettle();
      await handle.prepareClose();
      expect(store.writes.last.$2, original);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('进入编辑时格式栏逐渐上移，收起时不挤动首行', (tester) async {
    await open(tester, 'a', '文字');
    final page = find.byType(SingleChildScrollView).first;
    final height = tester.getSize(page).height;
    final top = tester.getTopLeft(find.byType(TextField));
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 65));
    final partial = height - tester.getSize(page).height;
    expect(partial, greaterThan(0));
    expect(partial, lessThan(SmartisanMetrics.rtfInputBarHeight));
    await tester.pumpAndSettle();
    expect(height - tester.getSize(page).height, SmartisanMetrics.rtfInputBarHeight);
    tester.view.viewInsets = const FakeViewPadding(bottom: 330);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byType(TextField)), top);
    await handle.doneEdit();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 55));
    expect(tester.getSize(page).height, lessThan(height - 110));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(tester.getSize(page).height, height);
    expect(find.text('标题'), findsNothing);
  });

  testWidgets('删除动画途中切换便签，迟到的确认不能误删下一篇', (tester) async {
    await open(tester, 'a', '原便签', keyed: false);
    handle.startDeleteAnim();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 210));
    await open(tester, 'b', '另一篇', keyed: false);
    await handle.softDelete();
    await tester.pumpAndSettle();
    expect(controller.trashed, isEmpty);
    expect(find.widgetWithText(TextField, '另一篇'), findsOneWidget);
  });

  testWidgets('收纸接近垃圾桶时继续向上减速，不提前终止', (tester) async {
    await open(tester, 'a', '待删除');
    final page = find.byType(SingleChildScrollView).first;
    handle.startDeleteAnim();
    await tester.pump();
    final trajectory = <double>[];
    for (final ms in [420, 80, 80, 80]) {
      await tester.pump(Duration(milliseconds: ms));
      trajectory.add(tester.getCenter(page).dy);
      expect(tester.getTopLeft(page).dy, greaterThanOrEqualTo(0));
    }
    final last = trajectory[2] - trajectory[3];
    expect(last, greaterThan(0));
    expect(last, lessThan(trajectory[1] - trajectory[2]));
    expect(trajectory[1] - trajectory[2], lessThan(trajectory[0] - trajectory[1]));
    await tester.pumpAndSettle();
  });

  testWidgets('编辑中段后撤销重做，不滚到最后一段', (tester) async {
    final text = List.generate(30, (i) => '第$i行').join('\n');
    await open(tester, 'a', text);
    final scroll = tester
        .widget<SingleChildScrollView>(find.byType(SingleChildScrollView).first)
        .controller!;
    await tester.enterText(find.widgetWithText(TextField, '第2行'), '修订后的第2行');
    await tester.pumpAndSettle();
    handle.undo();
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.widgetWithText(TextField, '第2行')).focusNode!.hasFocus,
      isTrue,
    );
    expect(scroll.offset, 0);
    handle.redo();
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.widgetWithText(TextField, '修订后的第2行')).focusNode!.hasFocus,
      isTrue,
    );
    expect(scroll.offset, 0);
    await handle.prepareClose();
  });

  testWidgets('删除期间保留同一个纸张和滚动位置，移动与缩小同步执行', (tester) async {
    await open(tester, 'a', List.generate(26, (i) => '第$i段').join('\n'));
    final viewport = find.byType(SingleChildScrollView).first;
    final scroll = tester.widget<SingleChildScrollView>(viewport).controller!;
    scroll.jumpTo(300);
    await tester.pumpAndSettle();
    final textState = tester.state<EditableTextState>(find.byType(EditableText).first);
    final before = tester.getCenter(viewport);
    final paperTop = tester.getTopRight(viewport).dy;
    handle.startDeleteAnim();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 210));
    final during = tester.getCenter(viewport);
    expect(during.dx, greaterThan(before.dx));
    expect(during.dy, lessThan(before.dy));
    expect(tester.getTopRight(viewport).dy, greaterThanOrEqualTo(paperTop - .5));
    expect(scroll.offset, 300);
    expect(tester.state<EditableTextState>(find.byType(EditableText).first), same(textState));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('切换 Markdown 保留中间段的光标，切回带有标题和加粗的段落位置不变', (tester) async {
    await open(tester, 'a', '开头\n# 英**文名字**\n结尾');
    final middle = tester.widget<TextField>(find.byType(TextField).at(1));
    middle.focusNode!.requestFocus();
    await tester.pumpAndSettle();
    middle.controller!.selection = const TextSelection.collapsed(offset: 2);
    await tester.tap(find.byTooltip('排版模式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Markdown 模式'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.selection.extentOffset, 9);
    await tester.tap(find.byTooltip('排版模式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('富文本模式'));
    await tester.pumpAndSettle();
    final restored = tester.widget<TextField>(find.byType(TextField).at(1));
    expect(restored.focusNode!.hasFocus, isTrue);
    expect(restored.controller!.selection.extentOffset, 2);
    expect(store.writes, isEmpty);
  });

  testWidgets('图片菜单返回不滚到末段，修改已有说明时仍然可编辑，取消删除保留原图', (tester) async {
    final image = '![春天](attachment://${'b' * 64})';
    await open(tester, 'a', [image, ...List.generate(30, (i) => '第$i行')].join('\n'));
    final viewport = find.byType(SingleChildScrollView).first;
    final scroll = tester.widget<SingleChildScrollView>(viewport).controller!;
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextField, '第29行'));
    await tester.pumpAndSettle();
    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('长按拖动或点击调整图片位置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(scroll.offset, 0);
    expect(tester.testTextInput.isVisible, isFalse);
    final picture = find.byWidgetPredicate(
      (widget) =>
          widget is Image &&
          widget.image is ExactAssetImage &&
          (widget.image as ExactAssetImage).assetName.endsWith('icon_detail_image_fail.png'),
    );
    await tester.tap(picture);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('图片说明'));
    await tester.pumpAndSettle();
    final caption = tester.widget<TextField>(find.widgetWithText(TextField, '春天'));
    expect(caption.focusNode!.hasFocus, isTrue);
    tester.testTextInput.enterText('桃花');
    await tester.pumpAndSettle();
    await tester.tap(picture);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('删除图片'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '桃花'), findsOneWidget);
    expect(store.writes.last.$2, startsWith('![桃花](attachment://'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('AI 写回只刷新当前便签，不覆盖操作过程中尚未保存的输入', (tester) async {
    await open(tester, 'a', '最初的文本');
    store.synced = Future.value(_note('a', '修订后的文本'));
    await handle.reloadIfSelected('b');
    await tester.pumpAndSettle();
    expect(find.text('最初的文本'), findsOneWidget);
    await handle.reloadIfSelected('a');
    await tester.pumpAndSettle();
    expect(find.text('修订后的文本'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '继续编辑');
    await handle.reloadIfSelected('a');
    await tester.pumpAndSettle();
    expect(find.text('继续编辑'), findsOneWidget);
    await handle.prepareClose();
  });

  testWidgets('每篇便签独立记住排版，切换后不修改正文，不修改其他便签的默认模式', (tester) async {
    await open(tester, 'a', '# 春天');
    await tester.tap(find.byTooltip('排版模式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Markdown 模式'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('编辑 Markdown'), findsOneWidget);
    expect(find.text('春天', findRichText: true), findsOneWidget);
    await handle.prepareClose();
    await open(tester, 'b', '# 夏天');
    expect(find.text('夏天'), findsOneWidget);
    await open(tester, 'a', '# 春天');
    expect(find.byTooltip('编辑 Markdown'), findsOneWidget);
    expect(find.text('春天', findRichText: true), findsOneWidget);
    expect(store.writes, isEmpty);
  });

  testWidgets('引用和标题切换保持同一个输入连接与原始选区', (tester) async {
    await open(tester, 'a', '早春散步');
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    final state = tester.state<EditableTextState>(find.byType(EditableText));
    const sel = TextSelection(baseOffset: 1, extentOffset: 3);
    state.widget.controller.selection = sel;
    for (final label in ['引用', '标题', '标题', '引用']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(tester.state<EditableTextState>(find.byType(EditableText)), same(state));
      expect(state.widget.focusNode.hasFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
      expect(state.widget.controller.selection, sel);
    }
  });

  for (final mode in const [
    EditorFormatMode.plain,
    EditorFormatMode.richText,
    EditorFormatMode.markdown,
  ]) {
    testWidgets('${mode.displayName} 单击下一条空白横线添加一行，再点同一行不重复换行', (tester) async {
      controller.defaultFormatMode = mode;
      await open(tester, 'a', '第一行');
      final line =
          tester.getCenter(
            mode == EditorFormatMode.markdown
                ? find.text('第一行', findRichText: true)
                : find.byType(TextField),
          ) +
          const Offset(0, 38);
      await tester.tapAt(line);
      await tester.pumpAndSettle();
      await tester.tapAt(line);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      await handle.prepareClose();
      expect(store.writes.last, ('a', '第一行\n'));
    });
  }

  testWidgets('打开更多操作后返回，滚动位置不被下方的旧输入框抢走', (tester) async {
    await open(tester, 'a', List.generate(32, (i) => '第$i行').join('\n'));
    final scroll = tester
        .widget<SingleChildScrollView>(find.byType(SingleChildScrollView).first)
        .controller!;
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextField, '第31行'));
    await tester.pumpAndSettle();
    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('editor_more_actions_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(scroll.offset, 0);
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('切换排版时保留键盘，工具栏不吞选区，待办可勾选并撤销', (tester) async {
    tester.view.physicalSize = const Size(960, 1920);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await open(tester, 'a', '今天散步');
    final field = tester.widget<TextField>(find.byType(TextField));
    field.focusNode!.requestFocus();
    await tester.pumpAndSettle();
    field.controller!.selection = const TextSelection(baseOffset: 2, extentOffset: 4);
    await tester.tap(find.text('粗体'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('待办事项'));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.tap(find.bySemanticsLabel('完成待办事项'));
    await tester.pumpAndSettle();
    expect(store.writes.last, ('a', '- [x] 今天**散步**'));
    handle.undo();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('排版模式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Markdown 模式'));
    await tester.pumpAndSettle();
    expect(find.text('- [ ] 今天**散步**'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isTrue);
    expect(find.text('# 标题'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('加粗光标可以在原有粗体中途切回正文', (tester) async {
    await open(tester, 'a', '**甲乙**');
    final field = tester.widget<TextField>(find.byType(TextField));
    field.focusNode!.requestFocus();
    await tester.pumpAndSettle();
    field.controller!.selection = const TextSelection.collapsed(offset: 1);
    await tester.pump();
    await tester.tap(find.text('粗体'));
    await tester.pumpAndSettle();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(text: '甲和乙', selection: TextSelection.collapsed(offset: 2)),
    );
    await tester.pump();
    await handle.prepareClose();
    expect(store.writes.last, ('a', '**甲**和**乙**'));
  });

  testWidgets('长按图片右上角手柄，跨越不等高段落后放下，撤销恢复原位置', (tester) async {
    final image = '![](attachment://${'a' * 64})';
    await open(tester, 'a', '开头\n$image\n中间\n结尾');
    final handleFinder = find.byTooltip('长按拖动或点击调整图片位置');
    final drag = await tester.startGesture(tester.getCenter(handleFinder));
    await tester.pump(const Duration(milliseconds: 550));
    await drag.moveTo(tester.getBottomLeft(find.text('结尾')));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    expect(store.writes.last, ('a', '开头\n中间\n结尾\n$image'));
    handle.undo();
    await tester.pumpAndSettle();
    await handle.prepareClose();
    expect(store.writes.last, ('a', '开头\n$image\n中间\n结尾'));
  });

  testWidgets('同步完成后刷新已打开的便签，等待刷新期间输入的文字不丢失', (tester) async {
    await open(tester, 'a', '旧版');
    controller.syncingNotifier.value = true;
    store.synced = Future.value(_note('a', '更新后的正文'));
    controller.syncingNotifier.value = false;
    await tester.pumpAndSettle();
    expect(find.text('更新后的正文'), findsOneWidget);
    expect(store.writes, isEmpty);
    final pending = Completer<NoteDetailModel?>();
    store.synced = pending.future;
    controller.syncingNotifier.value = true;
    controller.syncingNotifier.value = false;
    await tester.enterText(find.byType(TextField), '正在输入');
    pending.complete(_note('a', '另一次刷新'));
    await tester.pump();
    expect(find.text('正在输入'), findsOneWidget);
    expect(await handle.prepareClose(), isTrue);
    expect(store.writes, [('a', '正在输入')]);
  });

  testWidgets('桌面新建后直接键入，立即返回会保存最后输入', (tester) async {
    await open(tester, 'a', '', isNew: true);
    expect(tester.testTextInput.isVisible, isTrue);
    tester.testTextInput.enterText('一');
    tester.testTextInput.enterText('一篇新便签');
    await tester.pump();
    expect(await handle.prepareClose(), isTrue);
    expect(store.writes, [('a', '一篇新便签')]);
    expect(controller.purged, isEmpty);
  });

  testWidgets('新建后直接返回清理空白，浏览已有便签不重新序列化正文', (tester) async {
    await open(tester, 'a', '', isNew: true);
    expect(await handle.prepareClose(), isTrue);
    expect(controller.purged, ['a']);
    await open(tester, 'b', '***\n- [X] 完成');
    expect(await handle.prepareClose(), isTrue);
    await open(tester, 'c', '');
    expect(store.writes, isEmpty);
    expect(controller.refreshes, 0);
  });

  testWidgets('清空已有正文后立即替换页面也会落盘并刷新列表', (tester) async {
    await open(tester, 'a', '保留标题');
    await tester.enterText(find.byType(TextField), '');
    await open(tester, 'b', '下一篇');
    expect(store.writes, [('a', '')]);
    expect(controller.refreshes, 1);
    expect(find.text('下一篇'), findsOneWidget);
  });

  testWidgets('自动保存尚未完成时立即返回，等待最新的一笔写入', (tester) async {
    await open(tester, 'a', '原文');
    final paused = store.pause = Completer<void>();
    await tester.enterText(find.byType(TextField), '第一笔');
    await tester.pump(const Duration(milliseconds: 370));
    await tester.enterText(find.byType(TextField), '第二笔');
    await tester.enterText(find.byType(TextField), '原文');
    final result = handle.prepareClose();
    await tester.pump();
    expect(store.writes, [('a', '第一笔')]);
    paused.complete();
    expect(await result, isTrue);
    expect(store.writes, [('a', '第一笔'), ('a', '原文')]);
  });

  testWidgets('写入失败时阻止返回，重试成功后才允许返回', (tester) async {
    await open(tester, 'a', '原文');
    store.fail = true;
    await tester.enterText(find.byType(TextField), '待保存');
    expect(await handle.prepareClose(), isFalse);
    await tester.pumpAndSettle();
    expect(find.text('待保存'), findsOneWidget);
    expect(find.text('便签保存失败，请重试'), findsOneWidget);
    store.fail = false;
    expect(await handle.prepareClose(), isTrue);
    expect(store.writes, [('a', '待保存')]);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('旧便签异步返回不覆盖新选中的便签', (tester) async {
    final pending = Completer<NoteDetailModel>();
    await open(tester, 'a', '', keyed: false, prefetch: pending.future);
    await open(tester, 'b', '第二篇', keyed: false);
    pending.complete(_note('a', '第一篇'));
    await tester.pumpAndSettle();
    expect(find.text('第二篇'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '第二篇修改');
    await handle.prepareClose();
    expect(store.writes, [('b', '第二篇修改')]);
  });

  testWidgets('私密便签解锁后禁止 AI，快速切换仍通过加密接口保存', (tester) async {
    controller.setSessionVaultPassphrase('test');
    await open(tester, 'a', '', locked: true, keyed: false);
    expect(find.text('私密正文'), findsOneWidget);
    handle.openAi();
    await tester.pumpAndSettle();
    expect(find.text('私密便签不使用 AI'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '机密');
    await open(tester, 'b', '普通内容', keyed: false);
    expect(store.encrypted, [('a', 'test', '机密')]);
    expect(store.writes, isEmpty);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('富文本粘贴多行后光标保留在插入点，撤销重做可继续键入', (tester) async {
    await open(tester, 'a', '春天');
    await tester.enterText(find.byType(TextField), '春天来了\n桃花盛开');
    await tester.pumpAndSettle();
    final last = tester.widget<TextField>(find.byType(TextField).last);
    expect(last.focusNode!.hasFocus, isTrue);
    expect(last.controller!.selection.extentOffset, 4);
    handle.undo();
    await tester.pumpAndSettle();
    expect(find.text('春天'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isTrue);
    handle.redo();
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    expect(find.text('桃花盛开'), findsOneWidget);
    tester.testTextInput.enterText('桃花盛开！');
    await tester.pump();
    expect(await handle.prepareClose(), isTrue);
    expect(store.writes.last, ('a', '春天来了\n桃花盛开！'));
  });

  for (final mode in [EditorFormatMode.markdown, EditorFormatMode.plain]) {
    testWidgets('${mode.displayName} 中输入换行后只在 Markdown 自动续写列表', (tester) async {
      controller.defaultFormatMode = mode;
      await open(tester, 'a', '- 清单');
      if (mode == EditorFormatMode.markdown) await editSource(tester);
      await tester.enterText(find.byType(TextField), '- 清单\n');
      expect(await handle.prepareClose(), isTrue);
      expect(store.writes.last, ('a', mode == EditorFormatMode.markdown ? '- 清单\n- ' : '- 清单\n'));
    });
  }

  testWidgets('未配置 AI 时显示本机选项，不请求服务', (tester) async {
    controller.hasAiConfigured = false;
    await open(tester, 'a', '仅本机可见的内容');
    handle.openAi();
    await tester.pumpAndSettle();
    await tester.tap(find.text('润色'));
    await tester.pumpAndSettle();
    expect(find.textContaining('本机 Ollama'), findsOneWidget);
    expect(find.text('去配置 AI 接口'), findsOneWidget);
    expect(store.aiRequest, isNull);
  });

  testWidgets('AI 润色只发送并替换选区，保留其余内容及富文本样式', (tester) async {
    await open(tester, 'a', '# 今天**晴朗**，去散步\n另一段私人内容');
    final field = tester.widget<TextField>(find.byType(TextField).first);
    field.focusNode!.requestFocus();
    await tester.pumpAndSettle();
    field.controller!.selection = const TextSelection(baseOffset: 2, extentOffset: 4);
    handle.openAi();
    await tester.pumpAndSettle();
    await tester.tap(find.text('润色'));
    await tester.pumpAndSettle();
    expect(store.aiRequest?['selected_text'], '晴朗');
    expect(store.aiRequest?.containsKey('context'), isFalse);
    expect(store.writes, isEmpty);
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('替换选中文字'));
    await tester.pumpAndSettle();
    expect(store.writes, [('a', '# 今天**好天气**，去散步\n另一段私人内容')]);
    await tester.pump(const Duration(seconds: 3));
  });
}
