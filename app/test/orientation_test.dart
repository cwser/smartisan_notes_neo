import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartisan_notes_neo/bridge/rust_bridge.dart';
import 'package:smartisan_notes_neo/features/settings/settings_page.dart';
import 'package:smartisan_notes_neo/l10n/strings.dart';
import 'package:smartisan_notes_neo/state/app_controller.dart';

class _Preferences extends Fake implements RustCore {
  final settings = <String, String>{};
  bool fail = false;

  @override
  Future<void> init({String? overrideDataDir}) async {}
  @override
  Future<String?> getSetting(String key) async => settings[key];
  @override
  Future<void> setSetting(String key, String value) async {
    if (fail) throw StateError('storage unavailable');
    settings[key] = value;
  }

  @override
  Future<bool> hasVaultPassphrase() async => false;
}

class _Controller extends AppController {
  _Controller(_Preferences core) : super(core: core);

  @override
  Future<void> refreshAll() async {}
}

void main() {
  testWidgets('方向选择立即应用、重启恢复、支持取消和解除锁定，写入失败复原', (tester) async {
    final core = _Preferences();
    final requested = <List<dynamic>>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemChrome.setPreferredOrientations') {
        requested.add(call.arguments as List);
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final controller = _Controller(core);
    addTearDown(controller.dispose);
    await controller.init();
    await tester.pumpWidget(MaterialApp(home: SettingsPage(controller: controller)));
    Future<void> tap(String label) async {
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    await tap('屏幕方向');
    await tap('取消');
    expect(requested, isEmpty);
    await tap('屏幕方向');
    await tap('锁定横屏');
    expect(requested.single, [
      'DeviceOrientation.landscapeLeft',
      'DeviceOrientation.landscapeRight',
    ]);
    expect(find.text('锁定横屏'), findsOneWidget);
    final restored = _Controller(core);
    addTearDown(restored.dispose);
    await restored.init();
    expect(requested.last, requested.first);
    expect(requested.length, 2);
    expect(restored.screenOrientation, ScreenOrientation.landscape);
    await tap('屏幕方向');
    await tap('锁定竖屏');
    expect(requested.last, ['DeviceOrientation.portraitUp']);
    core.fail = true;
    await expectLater(controller.setScreenOrientation(ScreenOrientation.system), throwsStateError);
    expect(requested.last, ['DeviceOrientation.portraitUp']);
    expect(controller.screenOrientation, ScreenOrientation.portrait);
    core.fail = false;
    await tap('屏幕方向');
    await tap('跟随系统');
    expect(requested.last, isEmpty);
    expect(core.settings['screen_orientation'], 'system');
  }, variant: TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS}));

  testWidgets('桌面不显示方向控制', (tester) async {
    final c = _Controller(_Preferences());
    addTearDown(c.dispose);
    await tester.pumpWidget(MaterialApp(home: SettingsPage(controller: c)));
    expect(find.text('屏幕方向'), findsNothing);
  }, variant: TargetPlatformVariant.desktop());

  testWidgets('English landscape selection', (tester) async {
    final c = _Controller(_Preferences());
    addTearDown(c.dispose);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(844, 390);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [NotesLanguage()],
        home: SettingsPage(controller: c),
      ),
    );
    await tester.drag(find.byType(ListView), const Offset(0, -460));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Screen orientation'));
    await tester.pumpAndSettle();
    expect(find.text('Lock portrait'), findsOneWidget);
    expect(find.text('Lock landscape'), findsOneWidget);
  });
}
