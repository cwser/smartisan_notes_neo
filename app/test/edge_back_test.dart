import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartisan_notes_neo/animations/smartisan_transitions.dart';

import 'package:smartisan_notes_neo/main.dart';
import 'package:smartisan_notes_neo/bridge/rust_bridge.dart';
import 'package:smartisan_notes_neo/features/editor/note_editor_page.dart';
import 'package:smartisan_notes_neo/models/models.dart';
import 'package:smartisan_notes_neo/state/app_controller.dart';
import 'package:smartisan_notes_neo/theme/smartisan_theme.dart';

void main() {
  _workspaceTests();
  testWidgets('设置主页及子页从第一次有效移动起跟手，短距离甩动返回', (tester) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        home: const Scaffold(body: Text('首页')),
      ),
    );
    nav.currentState!.push(
      SmartisanSettingsRoute<void>(
        builder: (_) => const Scaffold(body: Center(child: Text('设置'))),
      ),
    );
    await tester.pumpAndSettle();
    nav.currentState!.push(
      SmartisanPaperRoute<void>(
        builder: (_) => const Scaffold(body: Center(child: Text('子页'))),
      ),
    );
    await tester.pumpAndSettle();

    for (final label in ['子页', '设置']) {
      final page = find.text(label);
      final initial = tester.getCenter(page);
      final gesture = await tester.startGesture(const Offset(5, 130));
      await gesture.moveBy(const Offset(10, 0));
      await tester.pump();
      expect(tester.getCenter(page).dx, closeTo(initial.dx + 10, .01));
      expect(tester.getCenter(page).dy, initial.dy);
      await gesture.moveBy(const Offset(33, 0));
      await tester.pump();
      expect(tester.getCenter(page).dx, closeTo(initial.dx + 43, .01));
      expect(tester.getCenter(page).dy, initial.dy);
      if (label == '子页') {
        expect(tester.getCenter(find.text('设置')).dx, closeTo(-initial.dx + 43, .1));
      }
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(tester.getCenter(page), initial);
      expect(nav.currentState!.userGestureInProgress, isFalse);
      await tester.timedDragFrom(
        const Offset(5, 120),
        const Offset(64, 0),
        const Duration(milliseconds: 88),
      );
      await tester.pumpAndSettle();
      expect(page, findsNothing);
    }
    expect(find.text('首页'), findsOneWidget);
  });

  testWidgets('慢速短拖回弹，反向甩动取消，慢速拖动约三分之一返回', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: nav, home: const Scaffold()));
    nav.currentState!.push(
      SmartisanPaperRoute<void>(
        builder: (_) => const Scaffold(body: Center(child: Text('详情'))),
      ),
    );
    await tester.pumpAndSettle();
    final page = find.text('详情');
    final before = tester.getCenter(page);
    await tester.timedDragFrom(
      const Offset(5, 120),
      const Offset(52, 0),
      const Duration(milliseconds: 500),
    );
    await tester.pumpAndSettle();
    expect(tester.getCenter(page), before);
    final gesture = await tester.startGesture(const Offset(5, 120));
    await gesture.moveBy(const Offset(245, 0), timeStamp: const Duration(milliseconds: 800));
    for (var i = 1; i <= 5; i++) {
      await gesture.moveBy(const Offset(-13, 0), timeStamp: Duration(milliseconds: 800 + i * 12));
      await tester.pump(const Duration(milliseconds: 12));
    }
    await gesture.up(timeStamp: const Duration(milliseconds: 861));
    await tester.pumpAndSettle();
    expect(tester.getCenter(page), before);
    await tester.timedDragFrom(
      const Offset(5, 120),
      const Offset(135, 0),
      const Duration(milliseconds: 680),
    );
    await tester.pumpAndSettle();
    expect(page, findsNothing);
  });
}

class _Store extends Fake implements RustCore {
  int creates = 0;
  String content = '';
  bool fail = false;
  bool deleted = false;

  @override
  Future<NoteDetailModel> createNote({String? folderId, String content = ''}) async {
    creates++;
    return NoteDetailModel.fromJson({'id': 'draft', 'content': content});
  }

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
    if (fail) throw StateError('storage unavailable');
    this.content = content!;
    return NoteDetailModel.fromJson({'id': id, 'content': content});
  }

  @override
  Future<void> purgeNote(String id) async {
    deleted = true;
  }
}

class _Controller extends AppController {
  _Controller(this.store) : super(core: store);
  final _Store store;
  int refreshes = 0;
  @override
  Future<void> refreshAll() async {
    refreshes++;
    notes = [
      if (!store.deleted)
        NoteSummaryModel.fromJson({
          'id': 'draft',
          'title': store.content.isEmpty ? '新建空白卡片' : store.content,
        }),
    ];
    listRevision.value++;
  }
}

void _workspaceTests() {
  Future<_Controller> create(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ctrl = _Controller(_Store());
    addTearDown(ctrl.dispose);
    await tester.pumpWidget(MaterialApp(home: WorkspaceShell(controller: ctrl)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('新建便签'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 140));
    expect(ctrl.store.creates, 1);
    expect(ctrl.refreshes, 0);
    expect(find.text('新建空白卡片'), findsNothing);
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    return ctrl;
  }

  Future<void> swipe(WidgetTester tester) async {
    await tester.timedDragFrom(
      const Offset(4, 320),
      const Offset(68, 0),
      const Duration(milliseconds: 90),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('手机新建时列表中不插入空白卡片，进场后才唤起键盘，空便签可直接右滑退出', (tester) async {
    final ctrl = await create(tester);
    await swipe(tester);
    expect(find.byType(NoteEditorPage), findsNothing);
    expect(ctrl.store.deleted, isTrue);
    expect(find.text('新建空白卡片'), findsNothing);
  });
  testWidgets('编辑过程中右滑按起点平移，取消保留键盘，保存失败原位恢复并可重试', (tester) async {
    final ctrl = await create(tester);
    final page = find.byType(NoteEditorPage);
    final input = find.descendant(of: page, matching: find.byType(TextField)).first;
    final origin = tester.getCenter(page);
    ctrl.store.fail = true;
    await tester.enterText(input, '还在编辑');
    final g = await tester.startGesture(const Offset(4, 320));
    await g.moveBy(const Offset(12, 0));
    await tester.pump();
    expect(tester.getCenter(page).dx, closeTo(origin.dx + 12, .1));
    await g.cancel();
    await tester.pumpAndSettle();
    expect(tester.getCenter(page), origin);
    expect(tester.testTextInput.isVisible, isTrue);
    await swipe(tester);
    expect(tester.getCenter(page), origin);
    expect(tester.widget<TextField>(input).controller!.text, '还在编辑');
    expect(tester.testTextInput.isVisible, isTrue);
    expect(find.text('便签保存失败，请重试'), findsOneWidget);
    ctrl.store.fail = false;
    await swipe(tester);
    expect(page, findsNothing);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(ctrl.store.content, '还在编辑');
    expect(ctrl.store.deleted, isFalse);
    expect(find.text('还在编辑'), findsOneWidget);
  });
}
