import 'dart:async';

import 'package:flutter/material.dart';

import '../bridge/rust_bridge.dart';
import '../models/models.dart';
import '../theme/smartisan_theme.dart';

enum ActiveScopeKind { all, starred, locked, trash, folder }

class AppController {
  final RustCore _core = RustCore.instance;

  final ValueNotifier<bool> readyNotifier = ValueNotifier(false);
  final ValueNotifier<int> themeRevision = ValueNotifier(0);
  final ValueNotifier<int> listRevision = ValueNotifier(0);
  final ValueNotifier<bool> syncingNotifier = ValueNotifier(false);
  final ValueNotifier<String?> syncBannerNotifier = ValueNotifier(null);
  final ValueNotifier<String?> selectedNoteIdNotifier = ValueNotifier(null);
  final ValueNotifier<bool> appLockedNotifier = ValueNotifier(false);

  AppThemePreference themePref = AppThemePreference.light;
  PaperStyle lightPaperStyle = PaperStyle.classic;
  EditorFormatMode defaultFormatMode = EditorFormatMode.richText;
  double fontScale = 1.0;
  String shareFooterText = '由锤子便签发送';
  String shareFooterStyle = 'smartisan';
  bool showShareFooter = true;
  bool appLockEnabled = false;

  ActiveScopeKind scopeKind = ActiveScopeKind.all;
  String? activeFolderId;
  String sortBy = 'manual';

  StatsCounts stats = const StatsCounts(all: 0, starred: 0, locked: 0, trash: 0);
  List<FolderModel> folders = const [];
  List<NoteSummaryModel> notes = const [];
  List<SearchHitModel> searchHits = const [];
  String searchQuery = '';

  SyncConfigModel syncConfig = const SyncConfigModel(
    enabled: false,
    serverUrl: 'https://dav.jianguoyun.com/dav/SmartisanNotes/',
    username: '',
    password: '',
    autoSyncIntervalSecs: 60,
  );
  SyncStatusModel syncStatus = const SyncStatusModel(
    lastSyncedAt: null,
    pendingChanges: 0,
    remoteNoteCount: 0,
  );

  List<AiProfileModel> aiProfiles = const [];
  String activeAiProfileId = 'default';

  String? _sessionVaultPassphrase;
  Timer? _syncDebounce;
  Timer? _searchDebounce;

  String? get sessionVaultPassphrase => _sessionVaultPassphrase;
  bool get hasAiConfigured =>
      activeAiProfile.apiKey.trim().isNotEmpty ||
      activeAiProfile.baseUrl.contains('127.0.0.1') ||
      activeAiProfile.baseUrl.contains('localhost');

  bool isDarkForBrightness(Brightness platformBrightness) {
    switch (themePref) {
      case AppThemePreference.light:
        return false;
      case AppThemePreference.dark:
        return true;
      case AppThemePreference.system:
        return platformBrightness == Brightness.dark;
    }
  }

  SmartisanPalette paletteFor(BuildContext context) {
    final dark = isDarkForBrightness(MediaQuery.platformBrightnessOf(context));
    return SmartisanPalette.resolve(isDark: dark, paperStyle: lightPaperStyle);
  }

  String get currentScopeTitle {
    switch (scopeKind) {
      case ActiveScopeKind.all:
        return '全部便签';
      case ActiveScopeKind.starred:
        return '星标便签';
      case ActiveScopeKind.locked:
        return '私密便签';
      case ActiveScopeKind.trash:
        return '回收站';
      case ActiveScopeKind.folder:
        final f = folders.where((e) => e.id == activeFolderId).firstOrNull;
        return f?.name ?? '文件夹';
    }
  }

  String get sortOrderLabel {
    switch (sortBy) {
      case 'updated_desc':
        return '修改时间-倒序排序';
      case 'updated_asc':
        return '修改时间-正序排序';
      case 'created_desc':
        return '创建时间-倒序排序';
      case 'created_asc':
        return '创建时间-正序排序';
      default:
        return '手动拖拽排序';
    }
  }

  Future<void> init({String? overrideDataDir}) async {
    await _core.init(overrideDataDir: overrideDataDir);
    await _loadPreferences();
    await refreshAll();
    readyNotifier.value = true;
    if (syncConfig.enabled && syncConfig.username.isNotEmpty) {
      unawaited(triggerSync(silent: true));
    }
  }

  Future<void> _loadPreferences() async {
    final themeStr = await _core.getSetting('theme_pref');
    if (themeStr != null) themePref = AppThemePreference.fromApi(themeStr);

    final styleStr = await _core.getSetting('app_paper_style');
    if (styleStr != null) {
      final parsed = PaperStyle.fromApi(styleStr);
      if (!parsed.isDark) lightPaperStyle = parsed;
    }

    final fmtStr = await _core.getSetting('default_format_mode');
    if (fmtStr != null) defaultFormatMode = EditorFormatMode.fromApi(fmtStr);

    final scaleStr = await _core.getSetting('font_scale');
    if (scaleStr != null) {
      fontScale = (double.tryParse(scaleStr) ?? 1.0).clamp(0.85, 1.35);
    }

    final footerStr = await _core.getSetting('share_footer_text');
    if (footerStr != null && footerStr.isNotEmpty) shareFooterText = footerStr;

    final footerStyleStr = await _core.getSetting('share_footer_style');
    if (footerStyleStr != null && footerStyleStr.isNotEmpty) {
      shareFooterStyle = footerStyleStr;
    }

    final footerShow = await _core.getSetting('show_share_footer');
    if (footerShow != null) showShareFooter = footerShow != 'false';

    final sortStr = await _core.getSetting('sort_by');
    if (sortStr != null) sortBy = sortStr;

    final appLockStr = await _core.getSetting('app_lock_enabled');
    final hasPass = await _core.hasVaultPassphrase();
    appLockEnabled = (appLockStr == 'true') && hasPass;
    appLockedNotifier.value = appLockEnabled;

    syncConfig = await _core.getSyncConfig();
    final ai = await _core.getAiProfiles();
    aiProfiles = ai.profiles;
    activeAiProfileId = ai.activeId;
    themeRevision.value++;
  }

  Future<void> refreshAll() async {
    final results = await Future.wait([
      _core.statsCounts(),
      _core.listFolders(),
      _core.getSyncStatus(),
      _fetchFilteredNotes(),
    ]);
    stats = results[0] as StatsCounts;
    folders = results[1] as List<FolderModel>;
    syncStatus = results[2] as SyncStatusModel;
    notes = results[3] as List<NoteSummaryModel>;

    final hashes = notes
        .map((n) => n.firstImageHash)
        .whereType<String>()
        .where((h) => _core.cachedAttachmentPath(h) == null)
        .toSet();
    if (hashes.isNotEmpty) {
      await Future.wait(hashes.map(_core.getAttachmentPath));
    }

    if (selectedNoteIdNotifier.value == null && notes.isNotEmpty) {
      selectedNoteIdNotifier.value = notes.first.id;
    }
    listRevision.value++;
  }

  Future<List<NoteSummaryModel>> _fetchFilteredNotes() {
    return _core.listNotes(
      folderId: scopeKind == ActiveScopeKind.folder ? activeFolderId : null,
      starredOnly: scopeKind == ActiveScopeKind.starred,
      lockedOnly: scopeKind == ActiveScopeKind.locked,
      trashOnly: scopeKind == ActiveScopeKind.trash,
      sortBy: sortBy,
    );
  }

  Future<void> selectScope(ActiveScopeKind kind, {String? folderId}) async {
    scopeKind = kind;
    activeFolderId = folderId;
    searchQuery = '';
    searchHits = const [];
    await refreshAll();
  }

  Future<void> setSortBy(String nextSort) async {
    sortBy = nextSort;
    await _core.setSetting('sort_by', nextSort);
    await refreshAll();
  }

  Future<void> toggleSortOrder() async {
    final next = switch (sortBy) {
      'manual' => 'updated_desc',
      'updated_desc' => 'updated_asc',
      'updated_asc' => 'created_desc',
      'created_desc' => 'created_asc',
      _ => 'manual',
    };
    await setSortBy(next);
  }

  Future<void> setThemePreference(AppThemePreference pref) async {
    themePref = pref;
    await _core.setSetting('theme_pref', pref.name);
    themeRevision.value++;
  }

  Future<void> setLightPaperStyle(PaperStyle style) async {
    lightPaperStyle = style;
    await _core.setSetting('app_paper_style', style.apiName);
    themeRevision.value++;
  }

  Future<void> setDefaultFormatMode(EditorFormatMode mode) async {
    defaultFormatMode = mode;
    await _core.setSetting('default_format_mode', mode.name);
    themeRevision.value++;
  }

  Future<void> setFontScale(double value) async {
    fontScale = value.clamp(0.85, 1.35);
    await _core.setSetting('font_scale', fontScale.toStringAsFixed(2));
    themeRevision.value++;
  }

  Future<void> setShareFooter({String? text, bool? show, String? style}) async {
    if (text != null) {
      shareFooterText = text;
      await _core.setSetting('share_footer_text', text);
    }
    if (style != null) {
      shareFooterStyle = style;
      await _core.setSetting('share_footer_style', style);
    }
    if (show != null) {
      showShareFooter = show;
      await _core.setSetting('show_share_footer', show ? 'true' : 'false');
    }
    themeRevision.value++;
  }

  void updateSearchQuery(String q) {
    searchQuery = q;
    _searchDebounce?.cancel();
    if (q.trim().isEmpty) {
      searchHits = const [];
      listRevision.value++;
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 90), () async {
      final hits = await _core.searchNotes(q.trim());
      if (searchQuery == q) {
        searchHits = hits;
        listRevision.value++;
      }
    });
  }

  Future<NoteDetailModel> createNewNote({String initialContent = ''}) async {
    if (scopeKind == ActiveScopeKind.locked || scopeKind == ActiveScopeKind.trash) {
      scopeKind = ActiveScopeKind.all;
      activeFolderId = null;
    }
    final folderId = scopeKind == ActiveScopeKind.folder ? activeFolderId : null;
    var note = await _core.createNote(folderId: folderId, content: initialContent);
    final autoStar = scopeKind == ActiveScopeKind.starred;
    if (lightPaperStyle != PaperStyle.classic || autoStar) {
      note = await _core.updateNote(
        note.id,
        paperStyle: lightPaperStyle != PaperStyle.classic ? lightPaperStyle : null,
        isStarred: autoStar ? true : null,
      );
    }
    selectedNoteIdNotifier.value = note.id;
    await refreshAll();
    scheduleAutoSync();
    return note;
  }

  Future<void> togglePin(NoteSummaryModel note) async {
    await _core.updateNote(note.id, isPinned: !note.isPinned);
    await refreshAll();
    scheduleAutoSync();
  }

  Future<void> toggleStar(NoteSummaryModel note) async {
    await _core.updateNote(note.id, isStarred: !note.isStarred);
    await refreshAll();
    scheduleAutoSync();
  }

  Future<void> softDeleteNote(String id) async {
    await _core.softDeleteNote(id);
    if (selectedNoteIdNotifier.value == id) {
      selectedNoteIdNotifier.value = null;
    }
    await refreshAll();
    scheduleAutoSync();
  }

  Future<void> restoreNote(String id) async {
    await _core.restoreNote(id);
    await refreshAll();
    scheduleAutoSync();
  }

  Future<void> purgeNote(String id) async {
    await _core.purgeNote(id);
    await refreshAll();
  }

  Future<void> emptyTrash() async {
    final trashNotes = await _core.listNotes(trashOnly: true, sortBy: 'updated_desc');
    for (final n in trashNotes) {
      await _core.purgeNote(n.id);
    }
    await refreshAll();
  }

  Future<void> reorderNotes(int oldIndex, int newIndex) async {
    if (sortBy != 'manual') {
      sortBy = 'manual';
      await _core.setSetting('sort_by', 'manual');
    }
    final list = List<NoteSummaryModel>.from(notes);
    final item = list.removeAt(oldIndex);
    list.insert(newIndex, item);
    notes = list;
    listRevision.value++;
    await _core.reorderNotes(list.map((e) => e.id).toList());
    scheduleAutoSync();
  }

  Future<FolderModel> createFolder(String name) async {
    final f = await _core.createFolder(name);
    await refreshAll();
    scheduleAutoSync();
    return f;
  }

  Future<void> renameFolder(String id, String name) async {
    await _core.renameFolder(id, name);
    await refreshAll();
    scheduleAutoSync();
  }

  Future<void> deleteFolder(String id) async {
    await _core.deleteFolder(id);
    if (activeFolderId == id) {
      scopeKind = ActiveScopeKind.all;
      activeFolderId = null;
    }
    await refreshAll();
    scheduleAutoSync();
  }

  Future<void> deleteFolders(Iterable<String> ids) async {
    for (final id in ids) {
      await _core.deleteFolder(id);
      if (activeFolderId == id) {
        scopeKind = ActiveScopeKind.all;
        activeFolderId = null;
      }
    }
    await refreshAll();
    scheduleAutoSync();
  }

  void setSessionVaultPassphrase(String? pass) {
    _sessionVaultPassphrase = pass;
  }

  Future<void> setAppLockEnabled(bool enabled) async {
    appLockEnabled = enabled;
    await _core.setSetting('app_lock_enabled', enabled ? 'true' : 'false');
    if (!enabled) {
      appLockedNotifier.value = false;
    }
    themeRevision.value++;
  }

  void lockAppIfEnabled() {
    if (appLockEnabled) {
      appLockedNotifier.value = true;
    }
  }

  Future<bool> unlockApp(String pin) async {
    final valid = await _core.verifyVaultPassphrase(pin);
    if (valid) {
      _sessionVaultPassphrase = pin;
      appLockedNotifier.value = false;
      return true;
    }
    return false;
  }

  void unlockAppWithBiometric() {
    appLockedNotifier.value = false;
  }

  Future<void> changeMasterPassphrase(String oldPin, String newPin) async {
    if (oldPin == newPin) {
      _sessionVaultPassphrase = newPin;
      return;
    }
    final activeLocked = await _core.listNotes(lockedOnly: true, sortBy: 'updated_desc');
    final trashAll = await _core.listNotes(trashOnly: true, sortBy: 'updated_desc');
    final allLockedIds = <String>{
      ...activeLocked.map((e) => e.id),
      ...trashAll.where((e) => e.isLocked).map((e) => e.id),
    };
    for (final id in allLockedIds) {
      await _core.unlockNotePermanently(id, oldPin);
      await _core.lockNote(id, newPin);
    }
    await _core.setVaultPassphrase(newPin);
    _sessionVaultPassphrase = newPin;
    await refreshAll();
    scheduleAutoSync();
  }

  Future<void> saveSyncConfig(SyncConfigModel config) async {
    syncConfig = config;
    await _core.saveSyncConfig(config);
    listRevision.value++;
  }

  Future<String> testSyncConnection(SyncConfigModel config) {
    return _core.testSyncConnection(config);
  }

  void scheduleAutoSync() {
    if (!syncConfig.enabled || syncConfig.username.isEmpty) return;
    _syncDebounce?.cancel();
    _syncDebounce = Timer(const Duration(seconds: 8), () {
      unawaited(triggerSync(silent: true));
    });
  }

  Future<SyncReportModel?> triggerSync({bool silent = false}) async {
    if (!syncConfig.enabled || syncConfig.username.isEmpty) {
      if (!silent) {
        syncBannerNotifier.value = '尚未配置坚果云 WebDAV，可在设置中绑定';
      }
      return null;
    }
    if (syncingNotifier.value) return null;
    syncingNotifier.value = true;
    if (!silent) syncBannerNotifier.value = '正在与坚果云同步…';
    try {
      final report = await _core.runSync();
      if (report.skippedNoChange) {
        syncBannerNotifier.value = '已是最新';
      } else {
        syncBannerNotifier.value =
            '同步完成：上传 ${report.pushed} · 拉取 ${report.pulled}${report.conflicts > 0 ? ' · 冲突副本 ${report.conflicts}' : ''}';
      }
      await refreshAll();
      return report;
    } catch (e) {
      syncBannerNotifier.value = '同步失败：$e';
      if (!silent) rethrow;
      return null;
    } finally {
      syncingNotifier.value = false;
    }
  }

  Future<void> saveAiProfiles(List<AiProfileModel> profiles, String activeId) async {
    aiProfiles = profiles;
    activeAiProfileId = activeId;
    await _core.saveAiProfiles(profiles, activeId);
    listRevision.value++;
  }

  AiProfileModel get activeAiProfile {
    return aiProfiles.where((e) => e.id == activeAiProfileId).firstOrNull ??
        aiProfiles.firstOrNull ??
        AiProfileModel.fromJson(const {});
  }

  void dispose() {
    _syncDebounce?.cancel();
    _searchDebounce?.cancel();
    readyNotifier.dispose();
    themeRevision.dispose();
    listRevision.dispose();
    syncingNotifier.dispose();
    syncBannerNotifier.dispose();
    selectedNoteIdNotifier.dispose();
    appLockedNotifier.dispose();
  }
}
