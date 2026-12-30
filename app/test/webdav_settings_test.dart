import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartisan_notes_neo/bridge/rust_bridge.dart';
import 'package:smartisan_notes_neo/features/settings/settings_page.dart';
import 'package:smartisan_notes_neo/models/models.dart';
import 'package:smartisan_notes_neo/state/app_controller.dart';
import 'package:smartisan_notes_neo/widgets/smartisan_dialogs.dart';

class _Backend extends Fake implements RustCore {
  final attempts = <SyncConfigModel>[];
  final saved = <SyncConfigModel>[];
  bool fail = true;
  int runs = 0;

  @override
  Future<SyncReportModel> runSync() async {
    runs++;
    throw StateError('测试错误');
  }

  @override
  Future<void> saveSyncConfig(SyncConfigModel config) async {
    saved.add(config);
  }

  @override
  Future<String> testSyncConnection(SyncConfigModel config) async {
    attempts.add(config);
    if (fail) throw StateError('认证失败');
    return '连接成功';
  }
}

void main() {
  testWidgets('默认仅本机，查看同步设置或取消配置均不发请求、不写入凭据', (tester) async {
    final backend = _Backend();
    final controller = AppController(core: backend);
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(home: SettingsPage(controller: controller)));
    expect(find.text('仅本机'), findsOneWidget);
    expect(find.text('未配置'), findsOneWidget);
    await tester.tap(find.text('WebDAV 同步'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('立即同步'), findsNothing);
    await tester.tap(find.byType(SmartisanSwitch));
    await tester.pumpAndSettle();
    expect(find.text('用户名'), findsOneWidget);
    expect(controller.syncConfig.enabled, isFalse);
    await tester.tap(find.byType(SmartisanSwitch));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(backend.attempts, isEmpty);
    expect(backend.saved, isEmpty);
  });

  testWidgets('更换 WebDAV 服务器或用户名后不转发旧密码，测试失败保留可用配置', (tester) async {
    final backend = _Backend();
    final controller = AppController(core: backend)
      ..syncConfig = const SyncConfigModel(
        enabled: true,
        serverUrl: 'https://old.example/dav/',
        username: 'original',
        password: 'old-secret',
        autoSyncIntervalSecs: 90,
      );
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(home: SettingsPage(controller: controller)));
    await tester.tap(find.text('WebDAV 同步'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    Future<void> save() async {
      await tester.ensureVisible(find.text('保存并测试'));
      await tester.tap(find.text('保存并测试'));
      await tester.pumpAndSettle();
    }

    await tester.enterText(fields.at(0), 'https://new.example/dav/');
    expect(tester.widget<TextField>(fields.at(2)).controller!.text, isEmpty);
    await save();
    expect(backend.attempts, isEmpty);
    await tester.enterText(fields.at(2), 'new-secret');
    await save();
    expect(backend.attempts.single.password, 'new-secret');
    expect(backend.saved, isEmpty);
    expect(controller.syncConfig.serverUrl, 'https://old.example/dav/');
    backend.fail = false;
    await save();
    expect(backend.saved.single.serverUrl, 'https://new.example/dav/');
    expect(backend.saved.single.autoSyncIntervalSecs, 90);
    await tester.enterText(fields.at(1), 'new-user');
    expect(tester.widget<TextField>(fields.at(2)).controller!.text, isEmpty);
  });

  testWidgets('切换坚果云、NAS 和自定义目录会清除凭据，手动同步方式保存后不自动联网', (tester) async {
    final backend = _Backend()..fail = false;
    final controller = AppController(core: backend);
    addTearDown(controller.dispose);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: SettingsPage(controller: controller)));
    Future<void> tap(String title) async {
      final element = find.text(title).last;
      await tester.ensureVisible(element);
      await tester.tap(element);
      await tester.pumpAndSettle();
    }

    await tap('WebDAV 同步');
    await tester.tap(find.byType(SmartisanSwitch));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    String field(int i) => tester.widget<TextField>(fields.at(i)).controller!.text;
    expect(field(0), SyncConfigModel.nutstoreUrl);
    await tester.enterText(fields.at(1), 'account');
    await tester.enterText(fields.at(2), 'private');
    await tap('同步服务');
    await tap('其他 WebDAV');
    expect([field(0), field(1), field(2)], ['', '', '']);
    await tap('同步服务');
    await tap('坚果云');
    expect(field(0), SyncConfigModel.nutstoreUrl);
    await tap('同步服务');
    await tap('NAS');
    expect(find.textContaining(':5006/'), findsWidgets);
    await tester.enterText(fields.at(0), 'https://nas.example.com:5006/共享文件夹/便签/');
    await tester.enterText(fields.at(1), 'nas-user');
    await tester.enterText(fields.at(2), 'nas-password');
    await tap('同步方式');
    await tap('仅手动同步');
    expect(backend.saved, isEmpty);
    expect(backend.attempts, isEmpty);
    await tap('保存并测试');
    final config = SyncConfigModel.fromJson(backend.saved.single.toJson());
    expect(config.automatic, isFalse);
    expect(config.nas, isTrue);
    expect(config.serverUrl, 'https://nas.example.com:5006/共享文件夹/便签/');
    expect(backend.attempts.single.password, 'nas-password');
    expect(find.text('尚未同步'), findsOneWidget);
    controller.readyNotifier.value = true;
    controller.syncOnResume();
    controller.scheduleAutoSync();
    await tester.pump(const Duration(minutes: 2));
    expect(backend.runs, 0);
    await tap('立即同步');
    expect(backend.runs, 1);
    expect(find.text('同步失败：测试错误'), findsOneWidget);
  });

  testWidgets('更换同步账号后，清除原目录状态且不允许同步中切换账号', (tester) async {
    final backend = _Backend();
    final controller = AppController(core: backend)
      ..syncStatus = SyncStatusModel(
        lastSyncedAt: DateTime.now(),
        pendingChanges: 3,
        remoteNoteCount: 100,
      );
    addTearDown(controller.dispose);
    final config = SyncConfigModel.fromJson({
      'enabled': true,
      'username': 'user',
      'password': 'pw',
    });
    expect(config.automatic, isTrue);
    controller.syncingNotifier.value = true;
    await expectLater(controller.saveSyncConfig(config), throwsStateError);
    expect(backend.saved, isEmpty);
    controller.syncingNotifier.value = false;
    await controller.saveSyncConfig(config);
    expect(controller.syncStatus.lastSyncedAt, isNull);
    expect(controller.syncStatus.remoteNoteCount, 0);
    expect(controller.syncStatus.pendingChanges, 3);
  });
}
