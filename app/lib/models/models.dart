import '../theme/smartisan_theme.dart';

class FolderModel {
  const FolderModel({
    required this.id,
    required this.name,
    required this.icon,
    required this.kind,
    required this.sortOrder,
    required this.noteCount,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String icon;
  final String kind;
  final int sortOrder;
  final int noteCount;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory FolderModel.fromJson(Map<String, dynamic> j) => FolderModel(
    id: j['id'] as String,
    name: j['name'] as String,
    icon: (j['icon'] as String?) ?? 'folder',
    kind: (j['kind'] as String?) ?? 'user',
    sortOrder: (j['sort_order'] as num?)?.toInt() ?? 0,
    noteCount: (j['note_count'] as num?)?.toInt() ?? 0,
    createdAt: DateTime.tryParse(j['created_at'] as String? ?? '') ?? DateTime.now(),
    updatedAt: DateTime.tryParse(j['updated_at'] as String? ?? '') ?? DateTime.now(),
  );
}

class NoteSummaryModel {
  const NoteSummaryModel({
    required this.id,
    required this.folderId,
    required this.title,
    required this.excerpt,
    required this.paperStyle,
    required this.isPinned,
    required this.isStarred,
    required this.isLocked,
    required this.sortOrder,
    required this.wordCount,
    required this.hasImages,
    required this.firstImageHash,
    required this.checklistDone,
    required this.checklistTotal,
    required this.tags,
    required this.createdAt,
    required this.updatedAt,
    required this.deletedAt,
  });

  final String id;
  final String? folderId;
  final String title;
  final String excerpt;
  final PaperStyle paperStyle;
  final bool isPinned;
  final bool isStarred;
  final bool isLocked;
  final double sortOrder;
  final int wordCount;
  final bool hasImages;
  final String? firstImageHash;
  final int checklistDone;
  final int checklistTotal;
  final List<String> tags;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  factory NoteSummaryModel.fromJson(Map<String, dynamic> j) => NoteSummaryModel(
    id: j['id'] as String,
    folderId: j['folder_id'] as String?,
    title: (j['title'] as String?) ?? '无标题便签',
    excerpt: (j['excerpt'] as String?) ?? '',
    paperStyle: PaperStyle.fromApi(j['paper_style'] as String?),
    isPinned: (j['is_pinned'] as bool?) ?? false,
    isStarred: (j['is_starred'] as bool?) ?? false,
    isLocked: (j['is_locked'] as bool?) ?? false,
    sortOrder: (j['sort_order'] as num?)?.toDouble() ?? 0,
    wordCount: (j['word_count'] as num?)?.toInt() ?? 0,
    hasImages: (j['has_images'] as bool?) ?? false,
    firstImageHash: j['first_image_hash'] as String?,
    checklistDone: (j['checklist_done'] as num?)?.toInt() ?? 0,
    checklistTotal: (j['checklist_total'] as num?)?.toInt() ?? 0,
    tags: ((j['tags'] as List?) ?? const []).cast<String>(),
    createdAt: DateTime.tryParse(j['created_at'] as String? ?? '') ?? DateTime.now(),
    updatedAt: DateTime.tryParse(j['updated_at'] as String? ?? '') ?? DateTime.now(),
    deletedAt: j['deleted_at'] != null ? DateTime.tryParse(j['deleted_at'] as String) : null,
  );
}

class NoteDetailModel {
  const NoteDetailModel({
    required this.id,
    required this.folderId,
    required this.title,
    required this.content,
    required this.excerpt,
    required this.paperStyle,
    required this.isPinned,
    required this.isStarred,
    required this.isLocked,
    required this.sortOrder,
    required this.wordCount,
    required this.charCount,
    required this.hasImages,
    required this.checklistDone,
    required this.checklistTotal,
    required this.tags,
    required this.wikiLinks,
    required this.attachmentHashes,
    required this.rev,
    required this.createdAt,
    required this.updatedAt,
    required this.deletedAt,
  });

  final String id;
  final String? folderId;
  final String title;
  final String content;
  final String excerpt;
  final PaperStyle paperStyle;
  final bool isPinned;
  final bool isStarred;
  final bool isLocked;
  final double sortOrder;
  final int wordCount;
  final int charCount;
  final bool hasImages;
  final int checklistDone;
  final int checklistTotal;
  final List<String> tags;
  final List<String> wikiLinks;
  final List<String> attachmentHashes;
  final int rev;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  NoteDetailModel copyWith({
    String? folderId,
    bool clearFolder = false,
    String? content,
    PaperStyle? paperStyle,
    bool? isPinned,
    bool? isStarred,
    bool? isLocked,
  }) {
    return NoteDetailModel(
      id: id,
      folderId: clearFolder ? null : (folderId ?? this.folderId),
      title: title,
      content: content ?? this.content,
      excerpt: excerpt,
      paperStyle: paperStyle ?? this.paperStyle,
      isPinned: isPinned ?? this.isPinned,
      isStarred: isStarred ?? this.isStarred,
      isLocked: isLocked ?? this.isLocked,
      sortOrder: sortOrder,
      wordCount: wordCount,
      charCount: charCount,
      hasImages: hasImages,
      checklistDone: checklistDone,
      checklistTotal: checklistTotal,
      tags: tags,
      wikiLinks: wikiLinks,
      attachmentHashes: attachmentHashes,
      rev: rev,
      createdAt: createdAt,
      updatedAt: updatedAt,
      deletedAt: deletedAt,
    );
  }

  factory NoteDetailModel.fromJson(Map<String, dynamic> j) => NoteDetailModel(
    id: j['id'] as String,
    folderId: j['folder_id'] as String?,
    title: (j['title'] as String?) ?? '无标题便签',
    content: (j['content'] as String?) ?? '',
    excerpt: (j['excerpt'] as String?) ?? '',
    paperStyle: PaperStyle.fromApi(j['paper_style'] as String?),
    isPinned: (j['is_pinned'] as bool?) ?? false,
    isStarred: (j['is_starred'] as bool?) ?? false,
    isLocked: (j['is_locked'] as bool?) ?? false,
    sortOrder: (j['sort_order'] as num?)?.toDouble() ?? 0,
    wordCount: (j['word_count'] as num?)?.toInt() ?? 0,
    charCount: (j['char_count'] as num?)?.toInt() ?? 0,
    hasImages: (j['has_images'] as bool?) ?? false,
    checklistDone: (j['checklist_done'] as num?)?.toInt() ?? 0,
    checklistTotal: (j['checklist_total'] as num?)?.toInt() ?? 0,
    tags: ((j['tags'] as List?) ?? const []).cast<String>(),
    wikiLinks: ((j['wiki_links'] as List?) ?? const []).cast<String>(),
    attachmentHashes: ((j['attachment_hashes'] as List?) ?? const []).cast<String>(),
    rev: (j['rev'] as num?)?.toInt() ?? 1,
    createdAt: DateTime.tryParse(j['created_at'] as String? ?? '') ?? DateTime.now(),
    updatedAt: DateTime.tryParse(j['updated_at'] as String? ?? '') ?? DateTime.now(),
    deletedAt: j['deleted_at'] != null ? DateTime.tryParse(j['deleted_at'] as String) : null,
  );
}

class NoteVersionModel {
  const NoteVersionModel({
    required this.id,
    required this.noteId,
    required this.content,
    required this.wordCount,
    required this.createdAt,
  });

  final String id;
  final String noteId;
  final String content;
  final int wordCount;
  final DateTime createdAt;

  factory NoteVersionModel.fromJson(Map<String, dynamic> j) => NoteVersionModel(
    id: j['id'] as String,
    noteId: j['note_id'] as String,
    content: j['content'] as String,
    wordCount: (j['word_count'] as num?)?.toInt() ?? 0,
    createdAt: DateTime.tryParse(j['created_at'] as String? ?? '') ?? DateTime.now(),
  );
}

class SearchHitModel {
  const SearchHitModel({required this.note, required this.snippet, required this.score});

  final NoteSummaryModel note;
  final String snippet;
  final double score;

  factory SearchHitModel.fromJson(Map<String, dynamic> j) => SearchHitModel(
    note: NoteSummaryModel.fromJson(j['note'] as Map<String, dynamic>),
    snippet: (j['snippet'] as String?) ?? '',
    score: (j['score'] as num?)?.toDouble() ?? 0,
  );
}

class StatsCounts {
  const StatsCounts({
    required this.all,
    required this.starred,
    required this.locked,
    required this.trash,
  });

  final int all;
  final int starred;
  final int locked;
  final int trash;

  factory StatsCounts.fromJson(Map<String, dynamic> j) => StatsCounts(
    all: (j['all'] as num?)?.toInt() ?? 0,
    starred: (j['starred'] as num?)?.toInt() ?? 0,
    locked: (j['locked'] as num?)?.toInt() ?? 0,
    trash: (j['trash'] as num?)?.toInt() ?? 0,
  );
}

class SyncConfigModel {
  const SyncConfigModel({
    required this.enabled,
    required this.serverUrl,
    required this.username,
    required this.password,
    required this.autoSyncIntervalSecs,
    this.automatic = true,
    this.nas = false,
  });

  final bool enabled;
  final String serverUrl;
  final String username;
  final String password;
  final int autoSyncIntervalSecs;
  final bool automatic;
  final bool nas;

  static const nutstoreUrl = 'https://dav.jianguoyun.com/dav/SmartisanNotes/';

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'server_url': serverUrl,
    'username': username,
    'password': password,
    'auto_sync_interval_secs': autoSyncIntervalSecs,
    'automatic': automatic,
    'nas': nas,
  };

  factory SyncConfigModel.fromJson(Map<String, dynamic> j) => SyncConfigModel(
    enabled: (j['enabled'] as bool?) ?? false,
    serverUrl: (j['server_url'] as String?) ?? nutstoreUrl,
    username: (j['username'] as String?) ?? '',
    password: (j['password'] as String?) ?? '',
    autoSyncIntervalSecs: (j['auto_sync_interval_secs'] as num?)?.toInt() ?? 60,
    automatic: j['automatic'] as bool? ?? true,
    nas: j['nas'] as bool? ?? false,
  );
}

class SyncReportModel {
  const SyncReportModel({
    required this.pulled,
    required this.pushed,
    required this.merged,
    required this.conflicts,
    required this.attachmentsUploaded,
    required this.attachmentsDownloaded,
    required this.skippedNoChange,
    required this.syncedAt,
  });

  final int pulled;
  final int pushed;
  final int merged;
  final int conflicts;
  final int attachmentsUploaded;
  final int attachmentsDownloaded;
  final bool skippedNoChange;
  final DateTime syncedAt;

  String get summary {
    if (skippedNoChange) return '便签已同步';
    return [
      '上传 $pushed',
      '拉取 $pulled',
      if (merged > 0) '已合并 $merged',
      if (conflicts > 0) '冲突 $conflicts',
      if (attachmentsUploaded + attachmentsDownloaded > 0)
        '附件 ${attachmentsUploaded + attachmentsDownloaded}',
    ].join(' · ');
  }

  factory SyncReportModel.fromJson(Map<String, dynamic> j) => SyncReportModel(
    pulled: (j['pulled'] as num?)?.toInt() ?? 0,
    pushed: (j['pushed'] as num?)?.toInt() ?? 0,
    merged: (j['merged'] as num?)?.toInt() ?? 0,
    conflicts: (j['conflicts'] as num?)?.toInt() ?? 0,
    attachmentsUploaded: (j['attachments_uploaded'] as num?)?.toInt() ?? 0,
    attachmentsDownloaded: (j['attachments_downloaded'] as num?)?.toInt() ?? 0,
    skippedNoChange: (j['skipped_no_change'] as bool?) ?? false,
    syncedAt: DateTime.tryParse(j['synced_at'] as String? ?? '') ?? DateTime.now(),
  );
}

class SyncStatusModel {
  const SyncStatusModel({
    required this.lastSyncedAt,
    required this.pendingChanges,
    required this.remoteNoteCount,
  });

  final DateTime? lastSyncedAt;
  final int pendingChanges;
  final int remoteNoteCount;

  factory SyncStatusModel.fromJson(Map<String, dynamic> j) => SyncStatusModel(
    lastSyncedAt: j['last_synced_at'] != null
        ? DateTime.tryParse(j['last_synced_at'] as String)
        : null,
    pendingChanges: (j['pending_changes'] as num?)?.toInt() ?? 0,
    remoteNoteCount: (j['remote_note_count'] as num?)?.toInt() ?? 0,
  );
}

enum AiReasoning {
  auto('自动'),
  low('低'),
  medium('中'),
  high('高'),
  max('最高');

  const AiReasoning(this.label);
  final String label;
}

List<AiReasoning> availableReasoning(String address, String kind, String modelId) {
  final model = modelId.trim().toLowerCase();
  final host = Uri.tryParse(address)?.host;
  if (host == 'api.deepseek.com' ||
      (host == 'api.siliconflow.cn' &&
          (model.contains('deepseek-v4') || model.contains('glm-5.2')))) {
    return const [AiReasoning.auto, AiReasoning.high, AiReasoning.max];
  }
  return AiReasoning.values
      .where((e) => e != AiReasoning.max || host == 'api.siliconflow.cn' || kind == 'anthropic')
      .toList();
}

class AiWebSource {
  const AiWebSource({required this.title, required this.url});

  final String title;
  final String url;

  Map<String, dynamic> toJson() => {'title': title, 'url': url};

  factory AiWebSource.fromJson(Map<String, dynamic> j) => AiWebSource(
    title: (j['title'] as String?)?.trim() ?? '',
    url: (j['url'] as String?)?.trim() ?? '',
  );

  static List<AiWebSource> parseList(Object? raw) {
    if (raw is! List) return const [];
    final out = <AiWebSource>[];
    final seen = <String>{};
    for (final item in raw) {
      if (item is! Map) continue;
      final src = AiWebSource.fromJson(item.cast<String, dynamic>());
      final uri = Uri.tryParse(src.url);
      if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) continue;
      if (!seen.add(src.url)) continue;
      out.add(AiWebSource(title: src.title.isEmpty ? uri.host : src.title, url: src.url));
    }
    return out;
  }
}

class AiProfileModel {
  const AiProfileModel({
    required this.id,
    required this.name,
    required this.kind,
    required this.baseUrl,
    required this.apiKey,
    required this.chatModel,
    required this.embeddingModel,
    required this.temperature,
    required this.maxTokens,
    this.reasoning = AiReasoning.auto,
    this.webSearch = false,
    this.contextRounds = 6,
    this.contextTokens = 0,
    this.modelWindow = 0,
    this.autoCompress = true,
  });

  final String id;
  final String name;
  final String kind;
  final String baseUrl;
  final String apiKey;
  final String chatModel;
  bool get isLocal => const {'localhost', '127.0.0.1', '::1'}.contains(Uri.tryParse(baseUrl)?.host);
  final String embeddingModel;
  final double temperature;
  final int maxTokens;
  final AiReasoning reasoning;
  final bool webSearch;
  bool get deepThinking => reasoning != AiReasoning.auto;
  AiReasoning defaultDeepThinkingEffort() {
    final options = availableReasoning(baseUrl, kind, chatModel);
    if (options.contains(AiReasoning.high)) return AiReasoning.high;
    if (options.contains(AiReasoning.medium)) return AiReasoning.medium;
    return options.where((e) => e != AiReasoning.auto).firstOrNull ?? AiReasoning.high;
  }

  final int contextRounds;
  // 0 follows the endpoint, -1 additionally caps history by complete turns.
  final int contextTokens;
  final int modelWindow;
  bool get usesTurns => contextTokens < 0;
  bool get historyEnabled => !usesTurns || contextRounds > 0;
  int get tokenWindow {
    final requested = contextTokens > 0
        ? contextTokens
        : modelWindow > 0
        ? modelWindow
        : 32000;
    return modelWindow > 0 && requested > modelWindow ? modelWindow : requested;
  }

  int get inputBudget {
    final thinking = switch (reasoning) {
      AiReasoning.auto => 0,
      AiReasoning.low => 1024,
      AiReasoning.medium => 4096,
      AiReasoning.high => 8192,
      AiReasoning.max => 16384,
    };
    return tokenWindow * 95 ~/ 100 - maxTokens - thinking;
  }

  final bool autoCompress;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'kind': kind,
    'base_url': baseUrl,
    'api_key': apiKey,
    'chat_model': chatModel,
    'embedding_model': embeddingModel,
    'temperature': temperature,
    'max_tokens': maxTokens,
    'reasoning_effort': reasoning.name,
    'web_search': webSearch,
    'context_rounds': contextRounds,
    'context_tokens': contextTokens,
    'model_window': modelWindow,
    'auto_compress': autoCompress,
  };

  factory AiProfileModel.fromJson(Map<String, dynamic> j) => AiProfileModel(
    id: (j['id'] as String?) ?? 'default',
    name: (j['name'] as String?) ?? 'DeepSeek / OpenAI 兼容',
    kind: (j['kind'] as String?) ?? 'open_ai_compatible',
    baseUrl: (j['base_url'] as String?) ?? 'https://api.deepseek.com/v1',
    apiKey: (j['api_key'] as String?) ?? '',
    chatModel: (j['chat_model'] as String?) ?? 'deepseek-chat',
    embeddingModel: (j['embedding_model'] as String?) ?? '',
    temperature: (j['temperature'] as num?)?.toDouble() ?? 0.7,
    maxTokens: (j['max_tokens'] as num?)?.toInt() ?? 2048,
    reasoning:
        AiReasoning.values.where((e) => e.name == j['reasoning_effort']).firstOrNull ??
        AiReasoning.auto,
    webSearch: j['web_search'] == true,
    contextTokens:
        ((j['context_tokens'] as num?)?.toInt() ?? (j.containsKey('context_rounds') ? -1 : 0))
            .clamp(-1, 100000000),
    modelWindow: ((j['model_window'] as num?)?.toInt() ?? 0).clamp(0, 100000000),
    contextRounds: ((j['context_rounds'] as num?)?.toInt() ?? 6).clamp(0, 32),
    autoCompress: j['auto_compress'] != false,
  );
}

class DiffLineModel {
  const DiffLineModel({required this.tag, required this.content});

  final String tag;
  final String content;

  factory DiffLineModel.fromJson(Map<String, dynamic> j) => DiffLineModel(
    tag: (j['tag'] as String?) ?? 'equal',
    content: (j['content'] as String?) ?? '',
  );
}

class DiffHunkModel {
  const DiffHunkModel({required this.lines, required this.added, required this.removed});

  final List<DiffLineModel> lines;
  final int added;
  final int removed;

  factory DiffHunkModel.fromJson(Map<String, dynamic> j) => DiffHunkModel(
    lines: ((j['lines'] as List?) ?? const [])
        .map((e) => DiffLineModel.fromJson(e as Map<String, dynamic>))
        .toList(),
    added: (j['added'] as num?)?.toInt() ?? 0,
    removed: (j['removed'] as num?)?.toInt() ?? 0,
  );
}

class TagCountModel {
  const TagCountModel({required this.tag, required this.count});

  final String tag;
  final int count;

  factory TagCountModel.fromJson(Map<String, dynamic> j) => TagCountModel(
    tag: (j['tag'] as String?) ?? '',
    count: (j['count'] as num?)?.toInt() ?? 0,
  );
}

class TodoItemModel {
  const TodoItemModel({
    required this.noteId,
    required this.noteTitle,
    required this.lineIndex,
    required this.text,
    required this.checked,
    required this.indent,
    required this.updatedAt,
  });

  final String noteId;
  final String noteTitle;
  final int lineIndex;
  final String text;
  final bool checked;
  final int indent;
  final DateTime updatedAt;

  factory TodoItemModel.fromJson(Map<String, dynamic> j) => TodoItemModel(
    noteId: j['note_id'] as String,
    noteTitle: (j['note_title'] as String?) ?? '无标题便签',
    lineIndex: (j['line_index'] as num?)?.toInt() ?? 0,
    text: (j['text'] as String?) ?? '',
    checked: (j['checked'] as bool?) ?? false,
    indent: (j['indent'] as num?)?.toInt() ?? 0,
    updatedAt: DateTime.tryParse(j['updated_at'] as String? ?? '') ?? DateTime.now(),
  );
}

class RagMatchModel {
  const RagMatchModel({
    required this.id,
    required this.title,
    required this.excerpt,
    required this.content,
    required this.score,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final String excerpt;
  final String content;
  final double score;
  final DateTime updatedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'excerpt': excerpt,
    'score': score,
  };

  factory RagMatchModel.fromJson(Map<String, dynamic> j) => RagMatchModel(
    id: (j['id'] as String?) ?? '',
    title: (j['title'] as String?) ?? '无标题便签',
    excerpt: (j['excerpt'] as String?) ?? '',
    content: (j['content'] as String?) ?? '',
    score: (j['score'] as num?)?.toDouble() ?? 0.0,
    updatedAt: DateTime.tryParse(j['updated_at'] as String? ?? '') ?? DateTime.now(),
  );
}
