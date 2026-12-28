import 'dart:async';

import 'package:flutter/material.dart';

import '../bridge/rust_bridge.dart';
import '../models/models.dart';
import '../theme/smartisan_theme.dart';

enum ActiveScopeKind { all, starred, locked, trash, folder, tag }

class AppController extends ChangeNotifier {
  final RustCore _core = RustCore.instance;

  bool ready = false;
  bool loading = false;
  bool syncing = false;
  String? lastSyncBanner;

  PaperStyle appPaperStyle = PaperStyle.classic;
  double fontScale = 1.0;
  bool showPaperLines = true;
  String shareFooterText = '发自锤子便签 Neo';
  bool showShareFooter = true;

  ActiveScopeKind scopeKind = ActiveScopeKind.all;
  String? activeFolderId;
  String? activeTag;
  String sortBy = 'manual';

  StatsCounts stats = const StatsCounts(all: 0, starred: 0, locked: 0, trash: 0);
  List<FolderModel> folders = const [];
  List<TagCountModel> tags = const [];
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

  String? selectedNoteId;
  String? _sessionVaultPassphrase;
  Timer? _syncDebounce;
  Timer? _searchDebounce;

  SmartisanPalette get palette => SmartisanPalette.forPaper(appPaperStyle);
  String? get sessionVaultPassphrase => _sessionVaultPassphrase;

  String get currentScopeTitle {
    switch (scopeKind) {
      case ActiveScopeKind.all:
        return '全部便签';
      case ActiveScopeKind.starred:
        return '星标便签';
      case ActiveScopeKind.locked:
        return '加密保险箱';
      case ActiveScopeKind.trash:
        return '回收站';
      case ActiveScopeKind.tag:
        return '#${activeTag ?? ''}';
      case ActiveScopeKind.folder:
        final f = folders.where((e) => e.id == activeFolderId).firstOrNull;
        return f?.name ?? '文件夹';
    }
  }

  Future<void> init({String? overrideDataDir}) async {
    await _core.init(overrideDataDir: overrideDataDir);
    await _loadPreferences();
    await refreshAll();
    ready = true;
    notifyListeners();
    if (syncConfig.enabled && syncConfig.username.isNotEmpty) {
      unawaited(triggerSync(silent: true));
    }
  }

  Future<void> _loadPreferences() async {
    final styleStr = await _core.getSetting('app_paper_style');
    if (styleStr != null) appPaperStyle = PaperStyle.fromApi(styleStr);

    final scaleStr = await _core.getSetting('font_scale');
    if (scaleStr != null) {
      fontScale = (double.tryParse(scaleStr) ?? 1.0).clamp(0.85, 1.35);
    }

    final linesStr = await _core.getSetting('show_paper_lines');
    if (linesStr != null) showPaperLines = linesStr != 'false';

    final footerStr = await _core.getSetting('share_footer_text');
    if (footerStr != null && footerStr.isNotEmpty) shareFooterText = footerStr;

    final footerShow = await _core.getSetting('show_share_footer');
    if (footerShow != null) showShareFooter = footerShow != 'false';

    final sortStr = await _core.getSetting('sort_by');
    if (sortStr != null) sortBy = sortStr;

    syncConfig = await _core.getSyncConfig();
    final ai = await _core.getAiProfiles();
    aiProfiles = ai.profiles;
    activeAiProfileId = ai.activeId;
  }

  Future<void> refreshAll() async {
    loading = true;
    notifyListeners();
    try {
      final results = await Future.wait([
        _core.statsCounts(),
        _core.listFolders(),
        _core.listTags(),
        _core.getSyncStatus(),
        _fetchFilteredNotes(),
      ]);
      stats = results[0] as StatsCounts;
      folders = results[1] as List<FolderModel>;
      tags = results[2] as List<TagCountModel>;
      syncStatus = results[3] as SyncStatusModel;
      notes = results[4] as List<NoteSummaryModel>;
      if (selectedNoteId == null && notes.isNotEmpty) {
        selectedNoteId = notes.first.id;
      }
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<List<NoteSummaryModel>> _fetchFilteredNotes() {
    return _core.listNotes(
      folderId: scopeKind == ActiveScopeKind.folder ? activeFolderId : null,
      starredOnly: scopeKind == ActiveScopeKind.starred,
      lockedOnly: scopeKind == ActiveScopeKind.locked,
      trashOnly: scopeKind == ActiveScopeKind.trash,
      tag: scopeKind == ActiveScopeKind.tag ? activeTag : null,
      sortBy: sortBy,
    );
  }

  Future<void> selectScope(
    ActiveScopeKind kind, {
    String? folderId,
    String? tag,
  }) async {
    scopeKind = kind;
    activeFolderId = folderId;
    activeTag = tag;
    searchQuery = '';
    searchHits = const [];
    await refreshAll();
  }

  Future<void> setSortBy(String nextSort) async {
    sortBy = nextSort;
    await _core.setSetting('sort_by', nextSort);
    await refreshAll();
  }

  Future<void> setAppPaperStyle(PaperStyle style) async {
    appPaperStyle = style;
    await _core.setSetting('app_paper_style', style.apiName);
    notifyListeners();
  }

  Future<void> setFontScale(double value) async {
    fontScale = value.clamp(0.85, 1.35);
    await _core.setSetting('font_scale', fontScale.toStringAsFixed(2));
    notifyListeners();
  }

  Future<void> setShowPaperLines(bool show) async {
    showPaperLines = show;
    await _core.setSetting('show_paper_lines', show ? 'true' : 'false');
    notifyListeners();
  }

  Future<void> setShareFooter({String? text, bool? show}) async {
    if (text != null) {
      shareFooterText = text;
      await _core.setSetting('share_footer_text', text);
    }
    if (show != null) {
      showShareFooter = show;
      await _core.setSetting('show_share_footer', show ? 'true' : 'false');
    }
    notifyListeners();
  }

  void updateSearchQuery(String q) {
    searchQuery = q;
    _searchDebounce?.cancel();
    if (q.trim().isEmpty) {
      searchHits = const [];
      notifyListeners();
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 110), () async {
      final hits = await _core.searchNotes(q.trim());
      if (searchQuery == q) {
        searchHits = hits;
        notifyListeners();
      }
    });
  }

  Future<NoteDetailModel> createNewNote({String initialContent = ''}) async {
    final folderId = scopeKind == ActiveScopeKind.folder ? activeFolderId : null;
    final note = await _core.createNote(folderId: folderId, content: initialContent);
    selectedNoteId = note.id;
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
    if (selectedNoteId == id) selectedNoteId = null;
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

  Future<void> reorderNotes(int oldIndex, int newIndex) async {
    if (sortBy != 'manual') {
      sortBy = 'manual';
      await _core.setSetting('sort_by', 'manual');
    }
    final list = List<NoteSummaryModel>.from(notes);
    final item = list.removeAt(oldIndex);
    list.insert(newIndex, item);
    notes = list;
    notifyListeners();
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

  void setSessionVaultPassphrase(String? pass) {
    _sessionVaultPassphrase = pass;
    notifyListeners();
  }

  Future<void> saveSyncConfig(SyncConfigModel config) async {
    syncConfig = config;
    await _core.saveSyncConfig(config);
    notifyListeners();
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
    if (syncing) return null;
    syncing = true;
    if (!silent) lastSyncBanner = '正在与坚果云增量同步…';
    notifyListeners();
    try {
      final report = await _core.runSync();
      if (report.skippedNoChange) {
        lastSyncBanner = '已是最新（零流量校验）';
      } else {
        lastSyncBanner =
            '同步完成：上传 ${report.pushed} · 拉取 ${report.pulled}${report.merged > 0 ? ' · 智能合并 ${report.merged}' : ''}${report.conflicts > 0 ? ' · 冲突副本 ${report.conflicts}' : ''}';
      }
      await refreshAll();
      return report;
    } catch (e) {
      lastSyncBanner = '同步失败：$e';
      notifyListeners();
      if (!silent) rethrow;
      return null;
    } finally {
      syncing = false;
      notifyListeners();
    }
  }

  Future<void> saveAiProfiles(List<AiProfileModel> profiles, String activeId) async {
    aiProfiles = profiles;
    activeAiProfileId = activeId;
    await _core.saveAiProfiles(profiles, activeId);
    notifyListeners();
  }

  AiProfileModel get activeAiProfile {
    return aiProfiles.where((e) => e.id == activeAiProfileId).firstOrNull ??
        aiProfiles.firstOrNull ??
        AiProfileModel.fromJson(const {});
  }

  @override
  void dispose() {
    _syncDebounce?.cancel();
    _searchDebounce?.cancel();
    super.dispose();
  }
}
