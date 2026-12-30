import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:path_provider/path_provider.dart';

import '../models/models.dart';
import '../theme/smartisan_theme.dart';
import 'private_settings.dart';
import 'chat_storage.dart';

typedef _InitNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _InitDart = Pointer<Utf8> Function(Pointer<Utf8>);

typedef _CallNative = Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _CallDart = Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>);

typedef _StreamCbNative = Void Function(Pointer<Utf8>);
typedef _StreamStartNative =
    Uint64 Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<NativeFunction<_StreamCbNative>>);
typedef _StreamStartDart =
    int Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<NativeFunction<_StreamCbNative>>);

typedef _StreamCancelNative = Void Function(Uint64);
typedef _StreamCancelDart = void Function(int);

typedef _FreeNative = Void Function(Pointer<Utf8>);
typedef _FreeDart = void Function(Pointer<Utf8>);

DynamicLibrary _openRustLib() {
  if (Platform.isIOS || Platform.isMacOS) {
    return DynamicLibrary.process();
  }
  if (Platform.isAndroid || Platform.isLinux) {
    return DynamicLibrary.open('libsmartisan_ffi.so');
  }
  if (Platform.isWindows) {
    return DynamicLibrary.open('smartisan_ffi.dll');
  }
  throw UnsupportedError('Unsupported platform: ${Platform.operatingSystem}');
}

String _nativeCall(_CallDart call, _FreeDart free, String method, String payload) {
  final m = method.toNativeUtf8();
  final p = payload.toNativeUtf8();
  try {
    final result = call(m, p);
    try {
      return result.toDartString();
    } finally {
      free(result);
    }
  } finally {
    calloc.free(m);
    calloc.free(p);
  }
}

Future<String> _networkCall(String method, String payload) => Isolate.run(() {
  final lib = _openRustLib();
  return _nativeCall(
    lib.lookupFunction<_CallNative, _CallDart>('sn_call'),
    lib.lookupFunction<_FreeNative, _FreeDart>('sn_free_string'),
    method,
    payload,
  );
});

void _rustWorkerEntry(SendPort mainPort) {
  final lib = _openRustLib();
  final initFn = lib.lookupFunction<_InitNative, _InitDart>('sn_init');
  final callFn = lib.lookupFunction<_CallNative, _CallDart>('sn_call');
  final freeFn = lib.lookupFunction<_FreeNative, _FreeDart>('sn_free_string');

  final workerReceive = ReceivePort();
  mainPort.send(workerReceive.sendPort);

  workerReceive.listen((dynamic message) {
    if (message is! List<Object?>) return;
    final id = message[0] as int;
    final kind = message[1] as String;

    if (kind == 'init') {
      final dir = message[2] as String;
      final dirPtr = dir.toNativeUtf8();
      try {
        final resPtr = initFn(dirPtr);
        try {
          mainPort.send([id, resPtr.toDartString()]);
        } finally {
          freeFn(resPtr);
        }
      } catch (e) {
        mainPort.send([
          id,
          jsonEncode({'ok': false, 'error': e.toString()}),
        ]);
      } finally {
        calloc.free(dirPtr);
      }
      return;
    }

    try {
      mainPort.send([id, _nativeCall(callFn, freeFn, message[2] as String, message[3] as String)]);
    } catch (e) {
      mainPort.send([
        id,
        jsonEncode({'ok': false, 'error': e.toString()}),
      ]);
    }
  });
}

class RustStreamHandle {
  RustStreamHandle({required this.stream, required this.cancel});

  final Stream<Map<String, dynamic>> stream;
  final void Function() cancel;
}

class RustCore {
  RustCore._();

  static final RustCore instance = RustCore._();

  bool _initialized = false;
  late final PrivateSettings _private = PrivateSettings(getSetting, setSetting);
  SyncConfigModel? _syncConfig;
  AiProfileModel? _activeProfile;
  late final _chats = ChatStorage(_private);
  Future<String?> readChatArchive(String id) => _chats.read(id);
  Future<void> writeChatArchive(String id, String data) => _chats.write(id, data);
  late final DynamicLibrary _mainLib = _openRustLib();
  late final _streamStartFn = _mainLib.lookupFunction<_StreamStartNative, _StreamStartDart>(
    'sn_stream_start',
  );
  late final _streamCancelFn = _mainLib.lookupFunction<_StreamCancelNative, _StreamCancelDart>(
    'sn_stream_cancel',
  );
  late final _freeFn = _mainLib.lookupFunction<_FreeNative, _FreeDart>('sn_free_string');

  SendPort? _workerPort;
  ReceivePort? _mainReceive;
  final Map<int, Completer<String>> _pending = {};
  final Map<String, String> _attachmentPathCache = {};
  int _nextReqId = 1;

  Future<void> init({String? overrideDataDir}) async {
    if (_initialized) return;

    if (_workerPort == null) await _startWorker();
    final dataDir =
        overrideDataDir ?? '${(await getApplicationDocumentsDirectory()).path}/smartisan_notes_neo';
    final raw = await _sendToWorker('init', dataDir, '');
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    if (decoded['ok'] != true) {
      throw StateError(decoded['error']?.toString() ?? 'Rust core init failed');
    }
    _initialized = true;
  }

  Future<void> _startWorker() async {
    final readyCompleter = Completer<SendPort>();
    _mainReceive = ReceivePort();
    _mainReceive!.listen((dynamic message) {
      if (message is SendPort) {
        if (!readyCompleter.isCompleted) readyCompleter.complete(message);
        return;
      }
      if (message is List<Object?> && message.length == 2) {
        final id = message[0] as int;
        final raw = message[1] as String;
        final c = _pending.remove(id);
        c?.complete(raw);
      }
    });

    final errors = ReceivePort();
    errors.listen((details) {
      final error = StateError('本地引擎异常：$details');
      if (!readyCompleter.isCompleted) readyCompleter.completeError(error);
      for (final pending in _pending.values) {
        pending.completeError(error);
      }
      _pending.clear();
      _workerPort = null;
      _initialized = false;
      _mainReceive?.close();
      errors.close();
    });
    await Isolate.spawn(
      _rustWorkerEntry,
      _mainReceive!.sendPort,
      onError: errors.sendPort,
      debugName: 'SmartisanRustWorker',
    );
    _workerPort = await readyCompleter.future;
  }

  Future<String> _sendToWorker(String kind, String arg1, String arg2) {
    final port = _workerPort;
    if (port == null) {
      throw StateError('Rust worker not ready');
    }
    final id = _nextReqId++;
    final completer = Completer<String>();
    _pending[id] = completer;
    if (kind == 'init') {
      port.send([id, 'init', arg1]);
    } else {
      port.send([id, 'call', arg1, arg2]);
    }
    return completer.future;
  }

  Future<dynamic> call(String method, [Map<String, dynamic>? payload]) async {
    final bulk = method == 'notes.import' || method == 'attachments.save_base64';
    final encoded = payload == null
        ? '{}'
        : bulk
        ? await Isolate.run(() => jsonEncode(payload))
        : jsonEncode(payload);
    final raw = const {
      'sync.run',
      'sync.test_connection',
      'ai.model_catalog',
      'web.fetch_title',
      'attachments.download_remote',
      'ai.ocr_image',
      'ai.transcribe_audio',
      'ai.retrieve_notes',
    }.contains(method)
        ? await _networkCall(method, encoded)
        : await _sendToWorker('call', method, encoded);
    final decoded =
        (raw.length > 128 * 1024 ? await Isolate.run(() => jsonDecode(raw)) : jsonDecode(raw))
            as Map<String, dynamic>;
    if (decoded['ok'] != true) {
      throw StateError(decoded['error']?.toString() ?? 'Unknown core error');
    }
    return decoded['data'];
  }

  RustStreamHandle startStream(String method, Map<String, dynamic> payload) {
    final controller = StreamController<Map<String, dynamic>>();
    late final NativeCallable<_StreamCbNative> callable;
    var streamId = 0;
    var closed = false;
    var cancelled = false;

    void closeResources() {
      if (closed) return;
      closed = true;
      callable.close();
      if (!controller.isClosed) {
        controller.close();
      }
    }

    callable = NativeCallable<_StreamCbNative>.listener((Pointer<Utf8> ptr) {
      try {
        final raw = ptr.toDartString();
        final event = jsonDecode(raw) as Map<String, dynamic>;
        if (!cancelled && !controller.isClosed) {
          controller.add(event);
        }
        final type = event['type'] as String?;
        if (type == 'done' || type == 'error' || type == 'cancelled') {
          closeResources();
        }
      } catch (e) {
        if (!controller.isClosed) {
          controller.add({'type': 'error', 'message': e.toString()});
        }
        closeResources();
      } finally {
        _freeFn(ptr);
      }
    });

    final mPtr = method.toNativeUtf8();
    final pPtr = jsonEncode({...payload, 'profile': _activeProfile?.toJson()}).toNativeUtf8();
    try {
      streamId = _streamStartFn(mPtr, pPtr, callable.nativeFunction);
    } finally {
      calloc.free(mPtr);
      calloc.free(pPtr);
    }

    return RustStreamHandle(
      stream: controller.stream,
      cancel: () {
        if (closed || cancelled) return;
        cancelled = true;
        // Rust acknowledges cancellation after the last possible callback.
        if (streamId > 0) _streamCancelFn(streamId);
      },
    );
  }

  String? cachedAttachmentPath(String sha256) => _attachmentPathCache[sha256];

  Future<String?> getAttachmentPath(String sha256) async {
    final cached = _attachmentPathCache[sha256];
    if (cached != null) return cached;
    final data = await call('attachments.path', {'sha256': sha256}) as Map<String, dynamic>;
    if (data['exists'] == true) {
      final path = data['path'] as String;
      _attachmentPathCache[sha256] = path;
      return path;
    }
    return null;
  }

  Future<StatsCounts> statsCounts() async {
    final data = await call('stats.counts') as Map<String, dynamic>;
    return StatsCounts.fromJson(data);
  }

  Future<List<FolderModel>> listFolders() async {
    final data = await call('folders.list') as List<dynamic>;
    return data.map((e) => FolderModel.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<FolderModel> createFolder(String name) async {
    final data = await call('folders.create', {'name': name}) as Map<String, dynamic>;
    return FolderModel.fromJson(data);
  }

  Future<void> renameFolder(String id, String name) async {
    await call('folders.rename', {'id': id, 'name': name});
  }

  Future<void> deleteFolder(String id) async {
    await call('folders.delete', {'id': id});
  }

  Future<List<NoteSummaryModel>> listNotes({
    String? folderId,
    bool starredOnly = false,
    bool lockedOnly = false,
    bool trashOnly = false,
    String? tag,
    String sortBy = 'manual',
  }) async {
    final data =
        await call('notes.list', {
              'folder_id': folderId,
              'starred_only': starredOnly,
              'locked_only': lockedOnly,
              'trash_only': trashOnly,
              'tag': tag,
              'sort_by': sortBy,
            })
            as List<dynamic>;
    return data.map((e) => NoteSummaryModel.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<NoteSummaryModel>> listFilteredNotes({
    String? folderId,
    bool starredOnly = false,
    bool lockedOnly = false,
    bool trashOnly = false,
    bool hasImagesOnly = false,
    bool hasTodosOnly = false,
    bool updatedTodayOnly = false,
    String? dateYmd,
    String? tag,
    String sortBy = 'manual',
  }) async {
    final data =
        await call('notes.list', {
              'folder_id': folderId,
              'starred_only': starredOnly,
              'locked_only': lockedOnly,
              'trash_only': trashOnly,
              'has_images_only': hasImagesOnly,
              'has_todos_only': hasTodosOnly,
              'updated_today_only': updatedTodayOnly,
              if (dateYmd != null) 'date_ymd': dateYmd,
              'tag': tag,
              'sort_by': sortBy,
            })
            as List<dynamic>;
    return data.map((e) => NoteSummaryModel.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<TagCountModel>> listTags() async {
    final data = await call('tags.list') as List<dynamic>;
    return data.map((e) => TagCountModel.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<NoteSummaryModel>> getBacklinks(String title) async {
    final data = await call('notes.backlinks', {'title': title}) as List<dynamic>;
    return data.map((e) => NoteSummaryModel.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<TodoItemModel>> listTodos() async {
    final data = await call('todos.list') as List<dynamic>;
    return data.map((e) => TodoItemModel.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<NoteDetailModel> toggleTodoItem(String noteId, int lineIndex, bool checked) async {
    final data =
        await call('todos.toggle', {
              'note_id': noteId,
              'line_index': lineIndex,
              'checked': checked,
            })
            as Map<String, dynamic>;
    return NoteDetailModel.fromJson(data);
  }

  Future<Map<String, int>> listNoteDates(int year, int month) async {
    final data = await call('notes.dates', {'year': year, 'month': month}) as Map<String, dynamic>;
    return data.map((k, v) => MapEntry(k, (v as num).toInt()));
  }

  Future<int> batchUpdateNotes(
    List<String> ids, {
    String? folderId,
    bool updateFolder = false,
    bool? isPinned,
    bool? isStarred,
    bool softDelete = false,
  }) async {
    final data =
        await call('notes.batch_update', {
              'ids': ids,
              'update_folder': updateFolder,
              if (updateFolder) 'folder_id': folderId,
              if (isPinned != null) 'is_pinned': isPinned,
              if (isStarred != null) 'is_starred': isStarred,
              'soft_delete': softDelete,
            })
            as Map<String, dynamic>;
    return (data['updated'] as num?)?.toInt() ?? 0;
  }

  Future<NoteDetailModel> mergeNotes(List<String> ids, {String? folderId}) async {
    final data =
        await call('notes.merge', {'ids': ids, 'folder_id': folderId}) as Map<String, dynamic>;
    return NoteDetailModel.fromJson(data);
  }

  Future<String> getBackupsDir() async {
    final data = await call('backups.dir') as Map<String, dynamic>;
    return data['path'] as String;
  }

  Future<String> fetchPageTitle(String url) async {
    final data = await call('web.fetch_title', {'url': url}) as Map<String, dynamic>;
    return (data['title'] as String?) ?? url;
  }

  Future<Map<String, dynamic>> downloadRemoteImage(String url) async {
    final data = await call('attachments.download_remote', {'url': url}) as Map<String, dynamic>;
    final meta = data['meta'] as Map<String, dynamic>?;
    final path = data['path'] as String?;
    if (meta != null && path != null) {
      final hash = meta['sha256'] as String?;
      if (hash != null) _attachmentPathCache[hash] = path;
    }
    return data;
  }

  Future<String> ocrImage(String imageBase64) async {
    final data =
        await call('ai.ocr_image', {
              'profile': _activeProfile?.toJson(),
              'image_base64': imageBase64,
            })
            as Map<String, dynamic>;
    return (data['text'] as String?) ?? '';
  }

  Future<String> transcribeAudio(List<int> audioBytes, String filename, {String? model}) async {
    final data =
        await call('ai.transcribe_audio', {
              'profile': _activeProfile?.toJson(),
              'audio_base64': await Isolate.run(() => base64Encode(audioBytes)),
              'filename': filename,
              if (model != null && model.isNotEmpty) 'model': model,
            })
            as Map<String, dynamic>;
    return (data['text'] as String?) ?? '';
  }

  Future<List<RagMatchModel>> retrieveNotesForAi(String query, {int limit = 5}) async {
    final data =
        await call('ai.retrieve_notes', {
              'query': query,
              'limit': limit,
              if (_activeProfile != null) 'profile': _activeProfile!.toJson(),
            })
            as List<dynamic>;
    return data.map((e) => RagMatchModel.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<NoteDetailModel?> getNote(String id) async {
    final data = await call('notes.get', {'id': id});
    if (data == null) return null;
    return NoteDetailModel.fromJson(data as Map<String, dynamic>);
  }

  Future<NoteDetailModel> createNote({String? folderId, String content = ''}) async {
    final data =
        await call('notes.create', {'folder_id': folderId, 'content': content})
            as Map<String, dynamic>;
    return NoteDetailModel.fromJson(data);
  }

  Future<NoteDetailModel> updateNote(
    String id, {
    String? content,
    String? folderId,
    bool updateFolder = false,
    PaperStyle? paperStyle,
    bool? isPinned,
    bool? isStarred,
  }) async {
    final payload = <String, dynamic>{'id': id};
    if (content != null) payload['content'] = content;
    if (updateFolder) payload['folder_id'] = folderId;
    if (paperStyle != null) payload['paper_style'] = paperStyle.apiName;
    if (isPinned != null) payload['is_pinned'] = isPinned;
    if (isStarred != null) payload['is_starred'] = isStarred;
    final data = await call('notes.update', payload) as Map<String, dynamic>;
    return NoteDetailModel.fromJson(data);
  }

  Future<void> reorderNotes(List<String> ids) async {
    await call('notes.reorder', {'ids': ids});
  }

  Future<void> softDeleteNote(String id) async {
    await call('notes.soft_delete', {'id': id});
  }

  Future<void> restoreNote(String id) async {
    await call('notes.restore', {'id': id});
  }

  Future<void> purgeNote(String id) async {
    await call('notes.purge', {'id': id});
  }

  Future<List<SearchHitModel>> searchNotes(
    String query, {
    String? folderId,
    bool starredOnly = false,
  }) async {
    final data =
        await call('notes.search', {
              'query': query,
              'limit': 200,
              'folder_id': folderId,
              'starred_only': starredOnly,
            })
            as List<dynamic>;
    return data.map((e) => SearchHitModel.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<NoteVersionModel>> listVersions(String noteId) async {
    final data = await call('notes.versions', {'id': noteId}) as List<dynamic>;
    return data.map((e) => NoteVersionModel.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<NoteDetailModel> restoreVersion(String noteId, String versionId) async {
    final data =
        await call('notes.restore_version', {'note_id': noteId, 'version_id': versionId})
            as Map<String, dynamic>;
    return NoteDetailModel.fromJson(data);
  }

  Future<DiffHunkModel> computeDiff(String oldText, String newText) async {
    final data =
        await call('notes.diff', {'old_text': oldText, 'new_text': newText})
            as Map<String, dynamic>;
    return DiffHunkModel.fromJson(data);
  }

  Future<bool> hasVaultPassphrase() async {
    final data = await call('vault.has_passphrase') as Map<String, dynamic>;
    return (data['configured'] as bool?) ?? false;
  }

  Future<void> setVaultPassphrase(String passphrase) async {
    await call('vault.set_passphrase', {'passphrase': passphrase});
  }

  Future<bool> verifyVaultPassphrase(String passphrase) async {
    final data =
        await call('vault.verify_passphrase', {'passphrase': passphrase}) as Map<String, dynamic>;
    return (data['valid'] as bool?) ?? false;
  }

  Future<NoteDetailModel> lockNote(String id, String passphrase) async {
    final data =
        await call('notes.lock', {'id': id, 'passphrase': passphrase}) as Map<String, dynamic>;
    return NoteDetailModel.fromJson(data);
  }

  Future<String> decryptLockedNote(String id, String passphrase) async {
    final data =
        await call('notes.decrypt', {'id': id, 'passphrase': passphrase}) as Map<String, dynamic>;
    return data['content'] as String;
  }

  Future<NoteDetailModel> unlockNotePermanently(String id, String passphrase) async {
    final data =
        await call('notes.unlock_permanently', {'id': id, 'passphrase': passphrase})
            as Map<String, dynamic>;
    return NoteDetailModel.fromJson(data);
  }

  Future<NoteDetailModel> updateLockedNote(String id, String passphrase, String content) async {
    final data =
        await call('notes.update_locked', {'id': id, 'passphrase': passphrase, 'content': content})
            as Map<String, dynamic>;
    return NoteDetailModel.fromJson(data);
  }

  Future<Map<String, dynamic>> saveAttachmentBytes(
    List<int> bytes, {
    String mimeType = 'image/jpeg',
  }) async {
    final data =
        await call('attachments.save_base64', {
              'base64': bytes.length > 128 * 1024
                  ? await Isolate.run(() => base64Encode(bytes))
                  : base64Encode(bytes),
              'mime_type': mimeType,
            })
            as Map<String, dynamic>;
    final meta = data['meta'] as Map<String, dynamic>?;
    final path = data['path'] as String?;
    if (meta != null && path != null) {
      final hash = meta['sha256'] as String?;
      if (hash != null) _attachmentPathCache[hash] = path;
    }
    return data;
  }

  Future<String?> getSetting(String key) async {
    final data = await call('settings.get', {'key': key}) as Map<String, dynamic>;
    return data['value'] as String?;
  }

  Future<void> setSetting(String key, String value) async {
    await call('settings.set', {'key': key, 'value': value});
  }

  Future<SyncConfigModel> getSyncConfig() async {
    final data = await _private.read('sync_config') as Map<String, dynamic>?;
    return _syncConfig = SyncConfigModel.fromJson(data ?? const {});
  }

  Future<void> saveSyncConfig(SyncConfigModel config) async {
    await _private.write('sync_config', config.toJson());
    _syncConfig = config;
  }

  Future<String> testSyncConnection(SyncConfigModel config) async {
    final data = await call('sync.test_connection', config.toJson()) as Map<String, dynamic>;
    return data['message'] as String;
  }

  Future<SyncReportModel> runSync() async {
    final config = _syncConfig;
    if (config == null || !config.enabled) throw StateError('尚未启用同步');
    final data = await call('sync.run', config.toJson()) as Map<String, dynamic>;
    return SyncReportModel.fromJson(data);
  }

  Future<SyncStatusModel> getSyncStatus() async {
    final config = _syncConfig;
    final data =
        await call('sync.status', {
              if (config != null) ...{'server_url': config.serverUrl, 'username': config.username},
            })
            as Map<String, dynamic>;
    return SyncStatusModel.fromJson(data);
  }

  Future<({List<AiProfileModel> profiles, String activeId})> getAiProfiles() async {
    final data = await _private.read('ai_profiles');
    final List<dynamic> list = data is List
        ? data
        : (data?['profiles'] as List? ?? const [<String, dynamic>{}]);
    final profiles = list.map((e) => AiProfileModel.fromJson(e as Map<String, dynamic>)).toList();
    final activeId = data is List
        ? await getSetting('ai_active_profile_id')
        : data?['active_id'] as String?;
    _activeProfile = profiles.where((p) => p.id == activeId).firstOrNull ?? profiles.firstOrNull;
    return (profiles: profiles, activeId: _activeProfile?.id ?? 'default');
  }

  Future<Map<String, int?>> listAiModels(AiProfileModel profile) async {
    final data = await call('ai.model_catalog', profile.toJson()) as Map<String, dynamic>;
    return data.cast<String, int?>();
  }

  Future<void> saveAiProfiles(List<AiProfileModel> profiles, String activeId) async {
    final active = profiles.firstWhere((p) => p.id == activeId);
    await _private.write('ai_profiles', {
      'profiles': profiles.map((p) => p.toJson()).toList(),
      'active_id': activeId,
    });
    _activeProfile = active;
  }
}
