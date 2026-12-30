import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartisan_notes_neo/features/notes_list/smartisan_drag_swipe_list.dart';
import 'package:smartisan_notes_neo/models/models.dart';
import 'package:smartisan_notes_neo/theme/smartisan_theme.dart';
import 'package:smartisan_notes_neo/widgets/smartisan_app_bar.dart';

class _PaintProbe extends CustomPainter {
  int paints = 0;
  @override
  void paint(Canvas canvas, Size size) {
    paints++;
  }

  @override
  bool shouldRepaint(_PaintProbe oldDelegate) => false;
}

void main() {
  testWidgets('拖动越过相邻行时复用卡片内容，停留在列表中央时不持续请求帧，移到边缘继续滚动', (tester) async {
    final notes = List.generate(
      80,
      (i) => NoteSummaryModel.fromJson({'id': '$i', 'title': '便签 $i'}),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SmartisanDragSwipeList(
            notes: notes,
            header: const SizedBox(height: 43),
            palette: SmartisanPalette.resolve(isDark: false),
            slidOpenNoteId: null,
            collapsingIds: const {},
            onSlideChanged: (_) {},
            onTapNote: (_) {},
            onToggleStar: (_) {},
            onTogglePin: (_) {},
            onDeleteNote: (_) {},
            onReorderNotes: (_, _) async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(tester.getCenter(find.text('便签 2')));
    await tester.pump(const Duration(milliseconds: 550));
    await tester.pump(const Duration(milliseconds: 200));
    final previous = [
      for (final i in [0, 1, 3, 4, 5, 6]) tester.widget<Text>(find.text('便签 $i')),
    ];
    final adjacent = find.text('便签 3');
    final origin = tester.getCenter(adjacent);
    await gesture.moveBy(const Offset(0, 75));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.getCenter(adjacent).dy, closeTo(origin.dy - 75, .01));
    final rebuilt = previous
        .where((t) => !identical(t, tester.widget<Text>(find.text(t.data!))))
        .length;
    final idle = !tester.binding.hasScheduledFrame;
    await gesture.moveTo(const Offset(300, 596));
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tester.getCenter(find.text('便签 1')).dy, lessThan(145));
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect((rebuilt, idle), (0, true));
  });

  testWidgets('侧滑只移动纸张，复用删除区域并可取消', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SmartisanSwipeNoteCard(
            note: NoteSummaryModel.fromJson({'id': '1', 'title': '第一篇'}),
            palette: SmartisanPalette.resolve(isDark: false),
            isTrash: false,
            slidOpen: false,
            onSlideChanged: (_) {},
            onTap: () {},
            onToggleStar: () {},
            onTogglePin: () {},
            onDelete: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final title = find.text('第一篇');
    final origin = tester.getCenter(title);
    final gesture = await tester.startGesture(origin);
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(10, 0));
    await tester.pump();
    final delete = tester.widget<Text>(find.text('删除'));
    await gesture.moveBy(const Offset(15, 0));
    await tester.pump();
    expect(tester.widget<Text>(find.text('删除')), same(delete));
    expect(tester.getCenter(title).dx, greaterThan(origin.dx));
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(tester.getCenter(title), origin);
    expect(find.text('删除'), findsNothing);
  });

  testWidgets('导航按钮随页面移动，动画帧不重绘按钮内容', (tester) async {
    final page = AnimationController(vsync: tester);
    addTearDown(page.dispose);
    final probe = _PaintProbe();
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SmartisanTitleBar(
            palette: SmartisanPalette.resolve(isDark: false),
            title: '全部便签',
            detailProgress: page,
            leading: CustomPaint(key: key, painter: probe, size: const Size(36, 36)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final first = tester.getCenter(find.byKey(key));
    final paints = probe.paints;
    for (var i = 1; i <= 6; i++) {
      page.value = i / 10;
      await tester.pump();
    }
    expect(tester.getCenter(find.byKey(key)).dx, closeTo(first.dx - 36, .01));
    expect(probe.paints, paints);
  });
}
