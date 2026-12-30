import 'package:flutter_test/flutter_test.dart';
import 'package:smartisan_notes_neo/bridge/rust_bridge.dart';
import 'package:smartisan_notes_neo/models/models.dart';
import 'package:smartisan_notes_neo/state/app_controller.dart';

class _LocalCore extends Fake implements RustCore {
  int syncCalls = 0;

  @override
  Future<void> init({String? overrideDataDir}) async {}
  @override
  Future<String?> getSetting(String key) async => null;
  @override
  Future<bool> hasVaultPassphrase() async => false;

  @override
  Future<SyncConfigModel> getSyncConfig() async => throw StateError('keychain unavailable');
  @override
  Future<({List<AiProfileModel> profiles, String activeId})> getAiProfiles() async =>
      throw StateError('keychain unavailable');
  @override
  Future<SyncReportModel> runSync() async {
    syncCalls++;
    throw StateError('unexpected network request');
  }

  @override
  Future<StatsCounts> statsCounts() async =>
      const StatsCounts(all: 1, starred: 0, locked: 0, trash: 0);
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
  }) async => [
    NoteSummaryModel.fromJson({'id': 'local', 'title': '仍可离线阅读'}),
  ];
}

void main() {
  testWidgets('设备凭据库不可用时，仍可打开本机便签，启动、恢复和修改均不联网', (tester) async {
    final core = _LocalCore();
    final controller = AppController(core: core);
    addTearDown(controller.dispose);
    await controller.init();
    expect(controller.readyNotifier.value, isTrue);
    expect(controller.notes.single.title, '仍可离线阅读');
    expect(controller.hasAiConfigured, isFalse);
    expect(controller.syncConfig.enabled, isFalse);
    controller.syncOnResume();
    controller.scheduleAutoSync();
    await tester.pump(const Duration(minutes: 2));
    expect(core.syncCalls, 0);
  });
}
