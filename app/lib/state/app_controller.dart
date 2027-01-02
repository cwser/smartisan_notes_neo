import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../bridge/rust_bridge.dart';
import '../features/transfer/transfer_service.dart';
import '../models/models.dart';
import '../theme/smartisan_theme.dart';

enum ActiveScopeKind { all, starred, locked, trash, folder, images, todos, today, tag }

enum NoteListDensity {
  classic('经典双行'),
  compact('紧凑单行'),
  grid('网格卡片');

  const NoteListDensity(this.label);
  final String label;

  static NoteListDensity fromApi(String? raw) {
    return NoteListDensity.values.where((e) => e.name == raw).firstOrNull ??
        NoteListDensity.classic;
  }
}

enum ScreenOrientation {
  system('跟随系统', []),
  portrait('锁定竖屏', [DeviceOrientation.portraitUp]),
  landscape('锁定横屏', [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);

  const ScreenOrientation(this.label, this.orientations);
  final String label;
  final List<DeviceOrientation> orientations;

  static bool get available =>
      defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.android;

  Future<void> apply() => SystemChrome.setPreferredOrientations(orientations);
}

class AppController {
  AppController({RustCore? core}) : _core = core ?? RustCore.instance;

  final RustCore _core;
  RustCore get core => _core;
  String? newNoteId;
  int _refreshId = 0;
  bool _disposed = false;
  bool _syncAgain = false;
  bool _savingSyncConfig = false;
  DateTime? _lastSyncAttempt;

  final ValueNotifier<bool> readyNotifier = ValueNotifier(false);
  final ValueNotifier<int> themeRevision = ValueNotifier(0);
  final ValueNotifier<int> listRevision = ValueNotifier(0);
  final ValueNotifier<bool> syncingNotifier = ValueNotifier(false);
  final ValueNotifier<String?> syncBannerNotifier = ValueNotifier(null);
  final ValueNotifier<String?> selectedNoteIdNotifier = ValueNotifier(null);
  final ValueNotifier<bool> appLockedNotifier = ValueNotifier(false);
  final ValueNotifier<bool> batchSelectNotifier = ValueNotifier(false);

  Locale? locale;
  ScreenOrientation screenOrientation = ScreenOrientation.system;
  AppThemePreference themePref = AppThemePreference.light;
  PaperStyle lightPaperStyle = PaperStyle.classic;
  EditorFormatMode defaultFormatMode = EditorFormatMode.richText;
  double fontScale = 1.0;
  static const maxShareFooterLength = 40;
  String shareFooterText = '';
  String shareFooterStyle = 'smartisan';
  bool showShareFooter = true;
  bool appLockEnabled = false;
  bool autoBackupEnabled = false;

  ActiveScopeKind scopeKind = ActiveScopeKind.all;
  String? activeFolderId;
  String? activeTag;
  String sortBy = 'manual';
  bool foldersByName = false;
  NoteListDensity listDensity = NoteListDensity.classic;
  List<String> recentSearches = const [];
  double splitPaneWidth = 360.0;

  StatsCounts stats = const StatsCounts(all: 0, starred: 0, locked: 0, trash: 0);
  List<FolderModel> folders = const [];
  List<NoteSummaryModel> notes = const [];
  List<SearchHitModel> searchHits = const [];
  String searchQuery = '';

  SyncConfigModel syncConfig = const SyncConfigModel(
    enabled: false,
    serverUrl: SyncConfigModel.nutstoreUrl,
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
  Timer? _syncBannerTimer;

  String? get sessionVaultPassphrase => _sessionVaultPassphrase;
  bool get hasAiConfigured => activeAiProfile.apiKey.trim().isNotEmpty || activeAiProfile.isLocal;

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
      case ActiveScopeKind.images:
        return '带图便签';
      case ActiveScopeKind.todos:
        return '含待办便签';
      case ActiveScopeKind.today:
        return '今日更新';
      case ActiveScopeKind.tag:
        return '#${activeTag ?? ""}';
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
    syncOnResume();
    unawaited(runAutoBackupIfDue());
  }

  Future<void> setAutoBackupEnabled(bool enabled) async {
    autoBackupEnabled = enabled;
    await _core.setSetting('auto_backup_enabled', enabled ? 'true' : 'false');
    themeRevision.value++;
  }

  Future<void> runAutoBackupIfDue() async {
    if (!autoBackupEnabled || _disposed || notes.isEmpty) return;
    try {
      final raw = await _core.getSetting('last_auto_backup_at');
      final last = raw == null ? null : DateTime.tryParse(raw);
      if (last != null && DateTime.now().difference(last) < const Duration(hours: 24)) {
        return;
      }
      final backupsDir = await _core.getBackupsDir();
      await TransferService(this).createLocalSnapshot(backupsDir);
      await _core.setSetting('last_auto_backup_at', DateTime.now().toIso8601String());
    } catch (_) {
      // Never disturb app startup if background local backup fails.
    }
  }

  Future<void> _loadPreferences() async {
    if (ScreenOrientation.available) {
      final saved = await _core.getSetting('screen_orientation');
      final choice = ScreenOrientation.values.where((e) => e.name == saved).firstOrNull;
      if (choice != null && choice != ScreenOrientation.system) {
        try {
          await choice.apply();
          screenOrientation = choice;
        } on PlatformException {
          // A rejected orientation request must not prevent opening local notes.
        } on MissingPluginException {
          // The current host does not implement orientation requests.
        }
      }
    }
    final language = await _core.getSetting('language');
    if (language == 'en' || language == 'zh') locale = Locale(language!);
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

    await _loadShareFooter();

    foldersByName = await _core.getSetting('folder_sort') == 'name';
    final sortStr = await _core.getSetting('sort_by');
    if (sortStr != null) sortBy = sortStr;

    final densityStr = await _core.getSetting('list_density');
    if (densityStr != null) listDensity = NoteListDensity.fromApi(densityStr);

    final widthStr = await _core.getSetting('split_pane_width');
    if (widthStr != null) {
      splitPaneWidth = (double.tryParse(widthStr) ?? 360.0).clamp(260.0, 520.0);
    }

    try {
      final recRaw = await _core.getSetting('recent_searches_v1');
      if (recRaw != null && recRaw.isNotEmpty) {
        recentSearches = (jsonDecode(recRaw) as List).cast<String>().take(8).toList();
      }
    } catch (_) {}

    final appLockStr = await _core.getSetting('app_lock_enabled');
    final hasPass = await _core.hasVaultPassphrase();
    appLockEnabled = (appLockStr == 'true') && hasPass;
    appLockedNotifier.value = appLockEnabled;

    autoBackupEnabled = await _core.getSetting('auto_backup_enabled') == 'true';

    try {
      syncConfig = await _core.getSyncConfig();
    } catch (_) {
      setSyncBanner('无法读取同步凭据，已暂停同步，请在设置中检查');
    }
    try {
      final ai = await _core.getAiProfiles();
      aiProfiles = ai.profiles;
      activeAiProfileId = ai.activeId;
    } catch (_) {
      setSyncBanner('无法读取 AI 凭据，请在设置中检查');
    }
    themeRevision.value++;
  }

  Future<void> refreshAll() async {
    final generation = ++_refreshId;
    final query = searchQuery.trim();
    final results = await Future.wait([
      _core.statsCounts(),
      _core.listFolders(),
      _core.getSyncStatus(),
      _fetchFilteredNotes(),
      if (query.isNotEmpty) _searchScope(query),
    ]);
    if (generation != _refreshId || _disposed) return;
    if (query.isNotEmpty && query == searchQuery.trim()) {
      searchHits = results[4] as List<SearchHitModel>;
    }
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

    if (generation != _refreshId || _disposed) return;
    final selected = selectedNoteIdNotifier.value;
    if (newNoteId != null && selected != newNoteId) newNoteId = null;
    if (!notes.any((note) => note.id == selected) &&
        !searchHits.any((hit) => hit.note.id == selected)) {
      selectedNoteIdNotifier.value = scopeKind == ActiveScopeKind.trash
          ? null
          : notes.firstOrNull?.id;
    }
    listRevision.value++;
  }

  Future<List<NoteSummaryModel>> _fetchFilteredNotes() {
    if (scopeKind == ActiveScopeKind.images ||
        scopeKind == ActiveScopeKind.todos ||
        scopeKind == ActiveScopeKind.today) {
      return _core.listFilteredNotes(
        hasImagesOnly: scopeKind == ActiveScopeKind.images,
        hasTodosOnly: scopeKind == ActiveScopeKind.todos,
        updatedTodayOnly: scopeKind == ActiveScopeKind.today,
        sortBy: sortBy,
      );
    }
    return _core.listNotes(
      folderId: scopeKind == ActiveScopeKind.folder ? activeFolderId : null,
      starredOnly: scopeKind == ActiveScopeKind.starred,
      lockedOnly: scopeKind == ActiveScopeKind.locked,
      trashOnly: scopeKind == ActiveScopeKind.trash,
      tag: scopeKind == ActiveScopeKind.tag ? activeTag : null,
      sortBy: sortBy,
    );
  }

  Future<void> selectScope(ActiveScopeKind kind, {String? folderId, String? tag}) async {
    scopeKind = kind;
    activeFolderId = folderId;
    activeTag = tag;
    _searchDebounce?.cancel();
    searchQuery = '';
    searchHits = const [];
    await refreshAll();
  }

  Future<void> setListDensity(NoteListDensity next) async {
    if (listDensity == next) return;
    listDensity = next;
    listRevision.value++;
    try {
      await _core.setSetting('list_density', next.name);
    } catch (_) {}
  }

  Future<NoteListDensity> cycleListDensity() async {
    final values = NoteListDensity.values;
    final next = values[(listDensity.index + 1) % values.length];
    await setListDensity(next);
    return next;
  }

  Future<void> setSplitPaneWidth(double width, {bool persist = false}) async {
    splitPaneWidth = width.clamp(260.0, 520.0);
    if (persist) {
      try {
        await _core.setSetting('split_pane_width', splitPaneWidth.toStringAsFixed(1));
      } catch (_) {}
    }
  }

  Future<void> recordSearchHistory(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;
    final next = [q, ...recentSearches.where((e) => e != q)].take(8).toList();
    recentSearches = next;
    listRevision.value++;
    try {
      await _core.setSetting('recent_searches_v1', jsonEncode(next));
    } catch (_) {}
  }

  Future<void> clearSearchHistory() async {
    recentSearches = const [];
    listRevision.value++;
    try {
      await _core.setSetting('recent_searches_v1', '[]');
    } catch (_) {}
  }

  Future<int> batchUpdateNotes(
    List<String> ids, {
    String? folderId,
    bool updateFolder = false,
    bool? isPinned,
    bool? isStarred,
    bool softDelete = false,
  }) async {
    final count = await _core.batchUpdateNotes(
      ids,
      folderId: folderId,
      updateFolder: updateFolder,
      isPinned: isPinned,
      isStarred: isStarred,
      softDelete: softDelete,
    );
    await refreshAll();
    scheduleAutoSync();
    return count;
  }

  Future<NoteDetailModel> mergeSelectedNotes(List<String> ids) async {
    final folderId = scopeKind == ActiveScopeKind.folder ? activeFolderId : null;
    final merged = await _core.mergeNotes(ids, folderId: folderId);
    selectedNoteIdNotifier.value = merged.id;
    await refreshAll();
    scheduleAutoSync();
    return merged;
  }

  Future<void> setSortBy(String nextSort) async {
    sortBy = nextSort;
    await _core.setSetting('sort_by', nextSort);
    await refreshAll();
  }

  Future<void> toggleFolderSort() async {
    foldersByName = !foldersByName;
    listRevision.value++;
    await _core.setSetting('folder_sort', foldersByName ? 'name' : 'time');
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

  Future<void> setScreenOrientation(ScreenOrientation next) async {
    if (!ScreenOrientation.available || next == screenOrientation) return;
    await next.apply();
    try {
      await _core.setSetting('screen_orientation', next.name);
    } catch (_) {
      await screenOrientation.apply();
      rethrow;
    }
    screenOrientation = next;
  }

  Future<void> setLanguage(String code) async {
    await _core.setSetting('language', code);
    locale = code == 'system' ? null : Locale(code);
    themeRevision.value++;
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

  static String normalizeFooter(String text) =>
      text.replaceAll(RegExp(r'[\x00-\x1f\u2028\u2029]+'), ' ').trim();

  Future<void> _loadShareFooter() async {
    final raw = await _core.getSetting('share_footer');
    String? text;
    String? style;
    bool? visible;
    if (raw != null) {
      try {
        if (jsonDecode(raw) case {'text': String t, 'style': String s, 'show': bool v}) {
          text = t;
          style = s;
          visible = v;
        }
      } on FormatException {
        // Retain access to notes and fall back to the earlier independent settings.
      }
    }
    text ??= await _core.getSetting('share_footer_text') ?? '';
    style ??= await _core.getSetting('share_footer_style') ?? 'smartisan';
    visible ??= await _core.getSetting('show_share_footer') != 'false';
    shareFooterText = normalizeFooter(text).characters.take(maxShareFooterLength).toString();
    shareFooterStyle = switch (style) {
      'some' => 'some',
      'custom' when shareFooterText.isNotEmpty => 'custom',
      _ => 'smartisan',
    };
    showShareFooter = visible;
  }

  Future<void> setShareFooter({String? text, bool? show, String? style}) async {
    final nextText = text == null ? shareFooterText : normalizeFooter(text);
    final requestedStyle = style ?? shareFooterStyle;
    // Deleting an active signature must not silently replace it with branding.
    final clearing = requestedStyle == 'custom' && nextText.isEmpty && shareFooterText.isNotEmpty;
    final nextStyle = clearing ? 'smartisan' : requestedStyle;
    final nextShow = clearing ? false : (show ?? showShareFooter);
    if (!const {'smartisan', 'some', 'custom'}.contains(nextStyle) ||
        (nextStyle == 'custom' && nextText.isEmpty) ||
        nextText.characters.length > maxShareFooterLength) {
      throw const FormatException('页脚保存失败，请重试');
    }
    // Visibility is independent of the chosen style. Write the complete choice atomically.
    await _core.setSetting(
      'share_footer',
      jsonEncode({'text': nextText, 'show': nextShow, 'style': nextStyle}),
    );
    shareFooterText = nextText;
    shareFooterStyle = nextStyle;
    showShareFooter = nextShow;
    if (!_disposed) themeRevision.value++;
  }

  Future<List<SearchHitModel>> _searchScope(String query) => _core.searchNotes(
    query,
    folderId: scopeKind == ActiveScopeKind.folder ? activeFolderId : null,
    starredOnly: scopeKind == ActiveScopeKind.starred,
  );

  void updateSearchQuery(String q) {
    searchQuery = q;
    _searchDebounce?.cancel();
    if (q.trim().isEmpty) {
      searchHits = const [];
      listRevision.value++;
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 90), () async {
      final generation = _refreshId;
      final hits = await _searchScope(q.trim());
      if (!_disposed && searchQuery == q && generation == _refreshId) {
        searchHits = hits;
        listRevision.value++;
      }
    });
  }

  Future<NoteDetailModel> createNewNote({
    String initialContent = '',
    bool deferEmptyDraft = false,
  }) async {
    if (searchQuery.isNotEmpty) updateSearchQuery('');
    if (scopeKind == ActiveScopeKind.locked ||
        scopeKind == ActiveScopeKind.trash ||
        scopeKind == ActiveScopeKind.images ||
        scopeKind == ActiveScopeKind.todos ||
        scopeKind == ActiveScopeKind.tag) {
      scopeKind = ActiveScopeKind.all;
      activeFolderId = null;
      activeTag = null;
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
    newNoteId = note.id;
    selectedNoteIdNotifier.value = note.id;
    // On a phone, keep the outgoing list intact. The first save or empty
    // draft discard publishes the resulting list and schedules sync.
    if (!deferEmptyDraft || initialContent.isNotEmpty) {
      await refreshAll();
      scheduleAutoSync();
    }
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
    scheduleAutoSync();
  }

  Future<void> emptyTrash() async {
    final trashNotes = await _core.listNotes(trashOnly: true, sortBy: 'updated_desc');
    for (final n in trashNotes) {
      await _core.purgeNote(n.id);
    }
    await refreshAll();
    scheduleAutoSync();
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
    await _core.setSetting('app_lock_enabled', enabled ? 'true' : 'false');
    appLockEnabled = enabled;
    if (!enabled) {
      appLockedNotifier.value = false;
    }
    themeRevision.value++;
  }

  void lockAppIfEnabled() {
    if (appLockEnabled) {
      _sessionVaultPassphrase = null;
      appLockedNotifier.value = true;
    }
  }

  Future<bool> unlockApp(String pin) async {
    final valid = await _core.verifyVaultPassphrase(pin);
    if (valid) {
      _sessionVaultPassphrase = pin;
      appLockedNotifier.value = false;
      syncOnResume();
      return true;
    }
    return false;
  }

  Future<void> changeMasterPassphrase(String oldPin, String newPin) async {
    await _core.call('vault.change_passphrase', {'old': oldPin, 'new': newPin});
    _sessionVaultPassphrase = newPin;
    await refreshAll();
    scheduleAutoSync();
  }

  Future<void> saveSyncConfig(SyncConfigModel config) async {
    if (_savingSyncConfig || syncingNotifier.value) {
      throw StateError('正在同步或保存设置，请稍后再试');
    }
    _savingSyncConfig = true;
    try {
      await _core.saveSyncConfig(config);
      if (_disposed) return;
      _syncDebounce?.cancel();
      _syncAgain = false;
      _lastSyncAttempt = null;
      if (syncConfig.serverUrl != config.serverUrl || syncConfig.username != config.username) {
        syncStatus = SyncStatusModel(
          lastSyncedAt: null,
          pendingChanges: syncStatus.pendingChanges,
          remoteNoteCount: 0,
        );
      }
      syncConfig = config;
      dismissSyncBanner();
      listRevision.value++;
    } finally {
      _savingSyncConfig = false;
    }
  }

  Future<String> testSyncConnection(SyncConfigModel config) {
    return _core.testSyncConnection(config);
  }

  bool get _canAutoSync =>
      !_disposed &&
      syncConfig.enabled &&
      syncConfig.automatic &&
      syncConfig.username.isNotEmpty &&
      !appLockedNotifier.value;

  void syncOnResume() {
    if (!readyNotifier.value || !_canAutoSync) return;
    final last = _lastSyncAttempt;
    if (last == null ||
        DateTime.now().difference(last).inSeconds >= syncConfig.autoSyncIntervalSecs) {
      unawaited(triggerSync(silent: true));
    }
  }

  void scheduleAutoSync() {
    if (!_canAutoSync) return;
    _syncDebounce?.cancel();
    _syncDebounce = Timer(const Duration(seconds: 8), () {
      unawaited(triggerSync(silent: true));
    });
  }

  void setSyncBanner(String? message, {Duration? autoDismiss}) {
    _syncBannerTimer?.cancel();
    _syncBannerTimer = null;
    if (_disposed) return;
    syncBannerNotifier.value = message;
    if (message != null && autoDismiss != null) {
      scheduleSyncBannerDismiss(autoDismiss);
    }
  }

  void scheduleSyncBannerDismiss(Duration delay) {
    _syncBannerTimer?.cancel();
    _syncBannerTimer = null;
    final current = syncBannerNotifier.value;
    if (_disposed || current == null) return;
    _syncBannerTimer = Timer(delay, () {
      _syncBannerTimer = null;
      if (!_disposed && syncBannerNotifier.value == current) {
        syncBannerNotifier.value = null;
      }
    });
  }

  void dismissSyncBanner() => setSyncBanner(null);

  Future<SyncReportModel?> triggerSync({bool silent = false}) async {
    if (_savingSyncConfig || _disposed || (silent && !_canAutoSync)) return null;
    if (!syncConfig.enabled || syncConfig.username.isEmpty) {
      if (!silent) {
        setSyncBanner(
          '当前仅保存在本机，可在设置中启用 WebDAV 同步',
          autoDismiss: const Duration(milliseconds: 3200),
        );
      }
      return null;
    }
    if (syncingNotifier.value) {
      if (silent) _syncAgain = true;
      return null;
    }
    _syncDebounce?.cancel();
    _lastSyncAttempt = DateTime.now();
    syncingNotifier.value = true;
    if (!silent) setSyncBanner('正在同步…');
    try {
      final report = await _core.runSync();
      if (_disposed) return report;
      if (silent && report.conflicts == 0) {
        dismissSyncBanner();
      } else if (report.conflicts == 0) {
        setSyncBanner(report.summary, autoDismiss: const Duration(milliseconds: 1600));
      } else {
        setSyncBanner(report.summary);
      }
      await refreshAll();
      return report;
    } catch (e) {
      if (_disposed) return null;
      setSyncBanner('同步失败：${e is StateError ? e.message : e}');
      if (!silent) rethrow;
      return null;
    } finally {
      if (!_disposed) {
        syncingNotifier.value = false;
        if (_syncAgain) {
          _syncAgain = false;
          scheduleAutoSync();
        }
      }
    }
  }

  Future<void> saveAiProfiles(List<AiProfileModel> profiles, String activeId) async {
    await _core.saveAiProfiles(profiles, activeId);
    aiProfiles = profiles;
    activeAiProfileId = activeId;
    listRevision.value++;
  }

  AiProfileModel get activeAiProfile {
    return aiProfiles.where((e) => e.id == activeAiProfileId).firstOrNull ??
        aiProfiles.firstOrNull ??
        AiProfileModel.fromJson(const {});
  }

  void dispose() {
    _disposed = true;
    _syncDebounce?.cancel();
    _searchDebounce?.cancel();
    _syncBannerTimer?.cancel();
    readyNotifier.dispose();
    themeRevision.dispose();
    listRevision.dispose();
    syncingNotifier.dispose();
    syncBannerNotifier.dispose();
    selectedNoteIdNotifier.dispose();
    appLockedNotifier.dispose();
    batchSelectNotifier.dispose();
  }
}
