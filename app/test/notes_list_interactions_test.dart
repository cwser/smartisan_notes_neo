import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartisan_notes_neo/animations/smartisan_transitions.dart';
import 'package:smartisan_notes_neo/features/notes_list/notes_list_page.dart';
import 'package:smartisan_notes_neo/features/notes_list/smartisan_drag_swipe_list.dart';
import 'package:smartisan_notes_neo/models/models.dart';
import 'package:smartisan_notes_neo/state/app_controller.dart';
import 'package:smartisan_notes_neo/theme/smartisan_theme.dart';
import 'package:smartisan_notes_neo/widgets/smartisan_app_bar.dart';

NoteSummaryModel _note(String id, {bool pinned = false}) =>
    NoteSummaryModel.fromJson({'id': id, 'title': id, 'is_pinned': pinned});

class _LocalController extends AppController {
  final List<(int, int)> moves = [];
  final List<String> purged = [];
  final List<String> deleted = [];

  @override
  Future<void> softDeleteNote(String id) async {
    deleted.add(id);
    notes = notes.where((n) => n.id != id).toList();
    listRevision.value++;
  }

  @override
  Future<void> setSortBy(String nextSort) async {
    sortBy = nextSort;
    listRevision.value++;
  }

  @override
  Future<FolderModel> createFolder(String name) async {
    final folder = FolderModel.fromJson({'id': name, 'name': name});
    folders = [...folders, folder];
    listRevision.value++;
    return folder;
  }

  Completer<void>? refresh;
  int refreshes = 0;
  Completer<void>? syncGate;
  int syncs = 0;

  @override
  Future<void> refreshAll() async {
    refreshes++;
    await refresh?.future;
  }

  @override
  Future<SyncReportModel?> triggerSync({bool silent = false}) async {
    syncs++;
    if (!silent) setSyncBanner('正在同步…');
    await syncGate?.future;
    setSyncBanner('便签已同步', autoDismiss: const Duration(milliseconds: 1600));
    return null;
  }

  @override
  void updateSearchQuery(String q) {
    searchQuery = q;
    searchHits = [
      for (final note in notes)
        if (note.title.contains(q)) SearchHitModel(note: note, snippet: '【$q】', score: 1.0),
    ];
    listRevision.value++;
  }

  @override
  Future<void> reorderNotes(int oldIndex, int newIndex) async {
    moves.add((oldIndex, newIndex));
  }

  @override
  Future<void> purgeNote(String id) async {
    purged.add(id);
    notes = notes.where((n) => n.id != id).toList();
    listRevision.value++;
  }
}

Future<_LocalController> _pumpList(
  WidgetTester tester, {
  bool trash = false,
  bool desktop = false,
  Future<bool> Function()? beforeChange,
  ValueChanged<String>? onOpen,
}) async {
  final controller = _LocalController()
    ..notes = [_note('置顶', pinned: true), _note('第二条'), _note('第三条')]
    ..scopeKind = trash ? ActiveScopeKind.trash : ActiveScopeKind.all;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 360,
          child: NotesListView(
            controller: controller,
            palette: SmartisanPalette.resolve(isDark: false),
            onOpenNote: (n) => onOpen?.call(n.id),
            onCreateNote: () {},
            onOpenSettings: () {},
            externalTitleBar: !desktop,
            isSplitPane: desktop,
            onBeforeChange: beforeChange,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

void main() {
  testWidgets('纸张随页面滑入时先缩小，平移完成后才从中心上浮，边缘返回不重复播放', (tester) async {
    final page = AnimationController(vsync: tester);
    addTearDown(page.dispose);
    const key = ValueKey('paper');
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SmartisanPaperEntrance(
            page: page,
            child: const SizedBox(key: key, width: 300, height: 500),
          ),
        ),
      ),
    );
    final paper = find.byKey(key);
    double width() => tester.getTopRight(paper).dx - tester.getTopLeft(paper).dx;
    final center = tester.getCenter(paper);
    page.value = .5;
    await tester.pump(const Duration(milliseconds: 300));
    expect(width(), closeTo(300 * .933, .01));
    page.value = 1;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(width(), closeTo(300 * .933, .01));
    await tester.pump(const Duration(milliseconds: 85));
    expect(width(), inExclusiveRange(290, 300));
    expect(tester.getCenter(paper), center);
    await tester.pump(const Duration(milliseconds: 85));
    expect(width(), 300);
    page.value = .4;
    await tester.pump();
    expect(width(), 300);
    page.value = 1;
    await tester.pump();
    expect(width(), 300);
  });

  testWidgets('取消搜索收起键盘并清除查询，清空按钮保留焦点', (tester) async {
    final c = await _pumpList(tester);
    final field = find.byType(TextField);
    await tester.enterText(field, '第二条');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('search_clear')));
    await tester.pumpAndSettle();
    expect(c.searchQuery, isEmpty);
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.enterText(field, '第二条');
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(c.searchQuery, isEmpty);
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('点击便签打开对应内容，取消滑动不会展开删除按钮', (tester) async {
    String? opened;
    await _pumpList(tester, onOpen: (id) => opened = id);
    final first = find.byType(SmartisanSwipeNoteCard).first;
    final center = tester.getCenter(first);
    await tester.tapAt(center + const Offset(0, 23));
    expect(opened, '置顶');
    final swipe = await tester.startGesture(center);
    await swipe.moveBy(const Offset(24, 0));
    await swipe.moveBy(const Offset(90, 0));
    await tester.pump();
    await swipe.cancel();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('slide_delete_btn_置顶')), findsNothing);
  });

  testWidgets('长按半秒才提起，移动时纸张不缩放且不越过末行', (tester) async {
    await _pumpList(tester);
    final row = find.byKey(const ValueKey('card_第二条'));
    final size = tester.getSize(row);
    final lastY = tester.getCenter(find.byKey(const ValueKey('card_第三条'))).dy;
    final card = find.byKey(const ValueKey('floating_drag_card'));
    final g = await tester.startGesture(tester.getCenter(row));
    await tester.pump(const Duration(milliseconds: 420));
    expect(card, findsNothing);
    await tester.pump(const Duration(milliseconds: 100));
    expect(card, findsOneWidget);
    final clips = [for (var i = 0; i < 3; i++) find.byKey(ValueKey('board_clip_$i'))];
    final before = clips.map(tester.getRect).toList();
    await g.moveBy(const Offset(0, 240));
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.getCenter(card).dy, closeTo(lastY, 0.1));
    expect(tester.getRect(card).size, size);
    expect(clips.map(tester.getRect).toList(), before);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is ExactAssetImage &&
            (widget.image as ExactAssetImage).assetName.endsWith('clip_p.png'),
      ),
      findsNWidgets(3),
    );
    await g.cancel();
    await tester.pumpAndSettle();
    expect(card, findsNothing);
  });

  testWidgets('从纸张边缘长按后首次移动不跳到手指中心', (tester) async {
    await _pumpList(tester);
    final row = find.byKey(const ValueKey('card_第二条'));
    final g = await tester.startGesture(tester.getCenter(row) - const Offset(0, 21));
    await tester.pump(const Duration(milliseconds: 550));
    final card = find.byKey(const ValueKey('floating_drag_card'));
    final start = tester.getTopLeft(card);
    await g.moveBy(const Offset(0, 6));
    await tester.pump();
    expect(tester.getTopLeft(card).dy, closeTo(start.dy + 6, .1));
    await g.cancel();
    await tester.pumpAndSettle();
  });

  testWidgets('搜索键盘弹出时木纹的原点和绘制尺寸不动', (tester) async {
    await _pumpList(tester, desktop: true);
    final grain = find.byKey(const ValueKey('wood_grain'));
    final before = tester.getRect(grain);
    await tester.tap(find.byType(TextField));
    addTearDown(tester.view.resetViewInsets);
    tester.view.viewInsets = const FakeViewPadding(bottom: 170);
    await tester.pumpAndSettle();
    expect(tester.getRect(grain), before);
  });

  testWidgets('设置以全屏方式从下方进场，返回时向下退出', (tester) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: nav, home: const Scaffold()));
    final frame = tester.getRect(find.byType(Scaffold));
    nav.currentState!.push(
      SmartisanSettingsRoute<void>(
        builder: (_) => const Scaffold(body: Center(child: Text('设置'))),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final point = tester.getCenter(find.text('设置'));
    expect(point.dx, closeTo(frame.center.dx, .1));
    expect(point.dy, greaterThan(frame.center.dy));
    await tester.pumpAndSettle();
    nav.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 170));
    expect(tester.getCenter(find.text('设置')).dy, greaterThan(frame.center.dy));
    await tester.pumpAndSettle();
  });

  testWidgets('拖拽不能打乱置顶分组，普通便签仍可重排', (tester) async {
    final c = await _pumpList(tester);
    Future<void> drag(double distance) async {
      final g = await tester.startGesture(tester.getCenter(find.text('第二条')));
      await tester.pump(const Duration(milliseconds: 550));
      await g.moveBy(Offset(0, distance));
      await tester.pump(const Duration(milliseconds: 220));
      await g.up();
      await tester.pumpAndSettle();
    }

    await drag(-85);
    expect(c.moves, isEmpty);
    await drag(85);
    expect(c.moves, [(1, 2)]);
  });

  testWidgets('拖拽中刷新列表，松开时不操作其他便签', (tester) async {
    final c = await _pumpList(tester);
    final g = await tester.startGesture(tester.getCenter(find.text('第二条')));
    await tester.pump(const Duration(milliseconds: 550));
    await g.moveBy(const Offset(0, 85));
    await tester.pump();
    c.notes = [_note('新置顶', pinned: true), ...c.notes];
    c.listRevision.value++;
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(c.moves, isEmpty);
    expect(find.text('新置顶'), findsOneWidget);
  });

  testWidgets('搜索结果改变时保持输入，切换文件夹后同步清空搜索框', (tester) async {
    final c = await _pumpList(tester);
    final field = find.byType(TextField);
    await tester.enterText(field, '第');
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    tester.testTextInput.enterText('第六');
    await tester.pumpAndSettle();
    expect(find.textContaining('未找到'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isTrue);
    c.searchQuery = '';
    c.scopeKind = ActiveScopeKind.starred;
    c.listRevision.value++;
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, '');
  });

  testWidgets('桌面右键展开操作，草稿保存失败时保留选中项并阻止删除和切换', (tester) async {
    var saves = 0;
    final c = await _pumpList(
      tester,
      desktop: true,
      beforeChange: () async {
        saves++;
        return false;
      },
    );
    c.selectedNoteIdNotifier.value = '第二条';
    await tester.pumpAndSettle();
    final selectedCard = find.ancestor(
      of: find.text('第二条'),
      matching: find.byWidgetPredicate((w) => w is Semantics && w.properties.selected == true),
    );
    expect(selectedCard, findsOneWidget);
    final click = await tester.startGesture(
      tester.getCenter(find.text('第二条')),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await click.up();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('slide_delete_btn_第二条')));
    await tester.pumpAndSettle();
    expect(find.text('确认删除'), findsNothing);
    expect(saves, 1);
    expect(c.deleted, isEmpty);
    expect(tester.getCenter(find.text('第二条')).dx, lessThan(360));
    await tester.tap(find.text('全部便签'));
    await tester.pumpAndSettle();
    expect(saves, 2);
    expect(find.textContaining('回收站'), findsNothing);
    expect(selectedCard, findsOneWidget);
  });

  testWidgets('首页侧滑点删除直接移入回收站，无确认框且可撤销', (tester) async {
    final c = await _pumpList(tester);
    await tester.drag(find.text('第二条'), const Offset(120, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('slide_delete_btn_第二条')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('确认删除'), findsNothing);
    await tester.pumpAndSettle();
    expect(c.deleted, ['第二条']);
    expect(find.text('第二条'), findsNothing);
    expect(find.text('撤销'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('编辑器垃圾桶须确认后启动且在动画结束后才删除', (tester) async {
    var starts = 0;
    var deletes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SmartisanTrashAnimButton(
            isDark: false,
            onDeleteStart: () => starts++,
            onDeleteConfirmed: () async {
              deletes++;
            },
          ),
        ),
      ),
    );
    final button = find.byTooltip('删除便签');
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('确认删除此条便签？'), findsOneWidget);
    expect(tester.getCenter(find.text('确认删除')).dy, greaterThan(450));
    await tester.tapAt(const Offset(200, 120));
    await tester.pumpAndSettle();
    expect(find.text('确认删除'), findsNothing);
    expect([starts, deletes], [0, 0]);
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect([starts, deletes], [0, 0]);
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认删除'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pump(const Duration(milliseconds: 300));
    expect([starts, deletes], [1, 0]);
    await tester.pumpAndSettle();
    expect([starts, deletes], [1, 1]);
  });

  testWidgets('文件夹弹层按左右边距排版，新建文件夹校验空白和重名输入', (tester) async {
    final c = await _pumpList(tester, desktop: true);
    await c.createFolder('已有');
    await tester.tap(find.text('全部便签'));
    await tester.pumpAndSettle();
    final first = find
        .ancestor(of: find.textContaining('星标便签'), matching: find.byType(InkWell))
        .first;
    expect(tester.getSize(first), const Size(298, 44));
    await tester.tap(find.byTooltip('新建文件夹'));
    await tester.pumpAndSettle();
    final field = find.byType(TextField).last;
    await tester.enterText(field, '   ');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(c.folders.length, 1);
    await tester.enterText(field, '已有');
    await tester.pump();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.text('文件夹已存在'), findsOneWidget);
    await tester.enterText(field, ' 新增 ');
    await tester.pump();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(c.folders.map((f) => f.name), ['已有', '新增']);
    expect(find.text('新建文件夹'), findsNothing);
  });

  testWidgets('首页排序按钮显示当前顺序，五种图标轮流切换', (tester) async {
    await _pumpList(tester, desktop: true);
    expect(find.byKey(const ValueKey('sort_manual')), findsOneWidget);
    for (final order in ['updated_desc', 'updated_asc', 'created_desc', 'created_asc', 'manual']) {
      await tester.tap(find.byTooltip('切换排序'));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('sort_$order')), findsOneWidget);
    }
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('回收站跳过全局搜索，永久删除必须经过二次确认', (tester) async {
    final c = await _pumpList(tester, trash: true);
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('第二条'));
    await tester.pumpAndSettle();
    final purge = find.byKey(const ValueKey('slide_purge_btn_第二条'));
    await tester.tap(purge);
    await tester.pumpAndSettle();
    expect(c.purged, isEmpty);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('第二条'), findsOneWidget);
    await tester.tap(purge);
    await tester.pumpAndSettle();
    await tester.tap(find.text('永久删除'));
    await tester.pumpAndSettle();
    expect(c.purged, ['第二条']);
    expect(find.text('第二条'), findsNothing);
  });

  testWidgets('本地下拉只刷新本地列表，刷新期间保留进度和留白', (tester) async {
    final c = await _pumpList(tester);
    c.refresh = Completer();
    final initialY = tester.getTopLeft(find.byType(TextField)).dy;
    await tester.drag(find.text('第二条'), const Offset(0, 220));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(c.refreshes, 1);
    expect(c.syncBannerNotifier.value, isNull);
    expect(find.text('正在刷新…'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(TextField)).dy,
      closeTo(initialY + SmartisanMetrics.pullSyncHeaderHeight, 1),
    );
    c.refresh!.complete();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byType(TextField)).dy, closeTo(initialY, .1));
  });

  testWidgets('两页在 300 毫秒内同步等宽平移进入和退出', (tester) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: nav, home: const Scaffold()));
    final width = tester.getSize(find.byType(Scaffold)).width;
    nav.currentState!.push(
      SmartisanPaperRoute<void>(
        builder: (_) => const Scaffold(body: Center(child: Text('旧页'))),
      ),
    );
    await tester.pumpAndSettle();
    nav.currentState!.push(
      SmartisanPaperRoute<void>(
        builder: (_) => const Scaffold(body: Center(child: Text('新页'))),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.getCenter(find.text('新页')).dx, closeTo(width, 1));
    expect(tester.getCenter(find.text('旧页')).dx, closeTo(0, 1));
    await tester.pumpAndSettle();
    nav.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.getCenter(find.text('新页')).dx, closeTo(width, 1));
    expect(tester.getCenter(find.text('旧页')).dx, closeTo(0, 1));
    await tester.pumpAndSettle();
    expect(find.text('旧页'), findsOneWidget);
  });

  for (final allowBack in [false, true]) {
    testWidgets('边缘返回尊重页面限制，取消时复位（canPop=$allowBack）', (tester) async {
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(navigatorKey: nav, home: const Scaffold()));
      nav.currentState!.push(
        SmartisanPaperRoute<void>(
          builder: (_) => PopScope(
            canPop: allowBack,
            child: const Scaffold(body: Center(child: Text('详情'))),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final origin = tester.getCenter(find.text('详情'));
      final g = await tester.startGesture(const Offset(6, 90));
      await g.moveBy(const Offset(24, 0));
      await g.moveBy(const Offset(350, 0));
      await tester.pump();
      if (allowBack) {
        expect(tester.getCenter(find.text('详情')).dx, greaterThan(origin.dx + 300));
        await g.cancel();
      } else {
        await g.up();
      }
      await tester.pumpAndSettle();
      expect(nav.currentState!.userGestureInProgress, isFalse);
      expect(find.text('详情'), findsOneWidget);
      expect(tester.getCenter(find.text('详情')), origin);
      if (allowBack) {
        await tester.timedDragFrom(
          const Offset(6, 90),
          const Offset(440, 0),
          const Duration(milliseconds: 300),
        );
        await tester.pumpAndSettle();
        expect(find.text('详情'), findsNothing);
      }
    });
  }

  testWidgets('全局悬停气泡延迟触发，避免鼠标滑过瞬间遮挡界面', (tester) async {
    final lightTheme = buildSmartisanThemeData(SmartisanPalette.resolve(isDark: false));
    final darkTheme = buildSmartisanThemeData(SmartisanPalette.resolve(isDark: true));
    expect(lightTheme.tooltipTheme.waitDuration, const Duration(milliseconds: 900));
    expect(darkTheme.tooltipTheme.waitDuration, const Duration(milliseconds: 900));

    await tester.pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: Scaffold(
          body: Center(
            child: Tooltip(
              message: '新建便签',
              child: const SizedBox(width: 48, height: 48),
            ),
          ),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.byType(Tooltip)));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('新建便签'), findsNothing);
    await tester.pump(const Duration(milliseconds: 750));
    expect(find.text('新建便签'), findsOneWidget);
  });

  testWidgets('同步成功提示浮层展示不挤压列表，下拉云同步在头部平滑收尾，失败或冲突提示持续保留直到关闭', (tester) async {
    final c = await _pumpList(tester);
    final restSearchY = tester.getTopLeft(find.byType(TextField)).dy;

    c.setSyncBanner('便签已同步', autoDismiss: const Duration(milliseconds: 2400));
    await tester.pumpAndSettle();
    expect(find.text('便签已同步'), findsOneWidget);
    // Floating sync capsule must NOT shift the search bar or note list down.
    expect(tester.getTopLeft(find.byType(TextField)).dy, closeTo(restSearchY, 0.1));

    await tester.pump(const Duration(milliseconds: 1200));
    expect(find.text('便签已同步'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pumpAndSettle();
    expect(find.text('便签已同步'), findsNothing);

    c.setSyncBanner('上传 2 · 拉取 1', autoDismiss: const Duration(milliseconds: 2400));
    await tester.pumpAndSettle();
    await tester.tap(find.text('上传 2 · 拉取 1'));
    await tester.pumpAndSettle();
    expect(find.text('上传 2 · 拉取 1'), findsNothing);

    // Pull-to-refresh with WebDAV enabled shows "便签已同步" inside the pull header and retracts smoothly.
    c.syncConfig = const SyncConfigModel(
      enabled: true,
      serverUrl: SyncConfigModel.nutstoreUrl,
      username: 'tester',
      password: 'secret',
      autoSyncIntervalSecs: 300,
    );
    c.syncGate = Completer();
    await tester.drag(find.text('第二条'), const Offset(0, 220));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(c.syncs, 1);
    expect(find.text('正在同步便签…'), findsOneWidget);
    c.syncGate!.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 550));
    expect(find.text('便签已同步'), findsOneWidget);
    expect(c.syncBannerNotifier.value, isNull);
    await tester.pumpAndSettle();
    expect(find.text('便签已同步'), findsNothing);
    expect(tester.getTopLeft(find.byType(TextField)).dy, closeTo(restSearchY, 0.1));

    c.setSyncBanner('同步失败：网络中断');
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('同步失败：网络中断'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(find.text('同步失败：网络中断'), findsNothing);

    c.setSyncBanner('上传 1 · 拉取 1 · 冲突 1');
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('上传 1 · 拉取 1 · 冲突 1'), findsOneWidget);
  });
}
