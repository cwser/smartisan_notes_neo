import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:smartisan_notes_neo/main.dart';
import 'package:smartisan_notes_neo/widgets/smartisan_dialogs.dart';
import 'package:smartisan_notes_neo/bridge/rust_bridge.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy =
      LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('设置、搜索、换位、刷新、打开与删除当前便签后回到列表', (tester) async {
    tester.binding.platformDispatcher.localesTestValue = const [Locale('zh')];
    addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);
    final dir = await Directory.systemTemp.createTemp('neo-motion-');
    await tester.pumpWidget(SmartisanNotesNeoApp(dataDirectory: dir.path));
    Future<void> pause(int ms) => tester.pump(Duration(milliseconds: ms));
    Future<void> tap(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle(const Duration(milliseconds: 16));
      await pause(400);
    }

    for (int i = 0; i < 200 && find.text('全部便签').evaluate().isEmpty; ++i) {
      await pause(80);
    }
    await tester.pumpAndSettle();
    final notes = await RustCore.instance.listNotes();
    final moving = notes.firstWhere((n) => n.title == '周末购物与阅读清单');
    final other = notes.firstWhere((n) => n.title == '排版与快捷手势说明');
    final card = find.text(moving.title);
    debugPrint('Motion start');
    await pause(2300);
    await tap(find.byTooltip('设置'));
    expect(find.text('外观与背景'), findsOneWidget);
    await tap(find.text('WebDAV 同步'));
    final toggle = find.byType(SmartisanSwitch);
    final position = tester.getRect(toggle);
    await tap(toggle);
    expect(tester.getRect(toggle), position);
    expect(find.text('立即同步'), findsOneWidget);
    await pause(700);
    await tap(toggle);
    expect(tester.getRect(toggle), position);
    expect(find.text('立即同步'), findsNothing);
    await tap(find.byTooltip('返回'));
    await tap(find.byTooltip('返回'));
    final grain = find.byKey(const ValueKey('wood_grain'));
    final beforeSearch = tester.getRect(grain);
    await tester.tap(find.byType(TextField));
    await pause(350);
    await tester.enterText(find.byType(TextField), '购物');
    await pause(800);
    expect(tester.getRect(grain), beforeSearch);
    expect(find.text(other.title), findsNothing);
    await tap(find.text('取消'));
    final gesture = await tester.startGesture(tester.getCenter(card));
    await pause(600);
    expect(find.byKey(const ValueKey('floating_drag_card')), findsOneWidget);
    for (var step = 0; step < 19; step++) {
      await gesture.moveBy(const Offset(0, 4));
      await pause(20);
    }
    await pause(220);
    await gesture.up();
    await tester.pumpAndSettle(const Duration(milliseconds: 16));
    await pause(550);
    expect(tester.getCenter(card).dy, greaterThan(tester.getCenter(find.text(other.title)).dy));
    final refresh = await tester.startGesture(tester.getCenter(card));
    for (var step = 0; step < 30; step++) {
      await refresh.moveBy(const Offset(0, 9));
      await pause(16);
    }
    await pause(350);
    expect(find.text('松开即可刷新'), findsOneWidget);
    await refresh.up();
    await pause(750);
    await tester.pumpAndSettle();
    await tap(card);
    final trash = find.byTooltip('删除便签');
    expect(trash, findsOneWidget);
    await pause(600);
    await tester.tap(trash);
    await tester.pumpAndSettle();
    expect((await RustCore.instance.getNote(moving.id))?.deletedAt, isNull);
    await pause(650);
    expect(find.text('确认删除此条便签？'), findsOneWidget);
    await tester.tapAt(const Offset(140, 180));
    await tester.pumpAndSettle();
    expect(find.text('确认删除'), findsNothing);
    expect((await RustCore.instance.getNote(moving.id))?.deletedAt, isNull);
    await pause(700);
    await tester.tap(trash);
    await tester.pumpAndSettle();
    await pause(400);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect((await RustCore.instance.getNote(moving.id))?.deletedAt, isNull);
    await pause(400);
    await tester.tap(trash);
    await tester.pumpAndSettle();
    await pause(550);
    await tester.tap(find.text('确认删除'));
    await tester.pumpAndSettle(const Duration(milliseconds: 16));
    for (int i = 0; i < 100 && find.text('全部便签').evaluate().isEmpty; i++) {
      await pause(50);
    }
    await tester.pumpAndSettle();
    expect(find.byTooltip('新建便签'), findsOneWidget);
    expect(card, findsNothing);
    expect((await RustCore.instance.getNote(moving.id))?.deletedAt, isNotNull);
    expect((await RustCore.instance.getNote(other.id))?.deletedAt, isNull);
    await pause(650);
    await tester.timedDrag(
      find.text(other.title),
      const Offset(135, 0),
      const Duration(milliseconds: 250),
    );
    await tester.pumpAndSettle();
    await pause(450);
    await tester.tap(find.byKey(ValueKey('slide_delete_btn_${other.id}')));
    await pause(100);
    expect(find.text('确认删除'), findsNothing);
    for (int i = 0; i < 100 && find.text('撤销').evaluate().isEmpty; ++i) {
      await pause(50);
    }
    expect(find.text(other.title), findsNothing);
    expect((await RustCore.instance.getNote(other.id))?.deletedAt, isNotNull);
    await pause(950);
    await tester.tap(find.text('撤销'));
    for (int i = 0; i < 100 && find.text(other.title).evaluate().isEmpty; ++i) {
      await pause(50);
    }
    await tester.pumpAndSettle();
    expect(find.text(other.title), findsOneWidget);
    expect((await RustCore.instance.getNote(other.id))?.deletedAt, isNull);
    await pause(500);
    debugPrint('Motion finished');
    await pause(1100);
  });
}
