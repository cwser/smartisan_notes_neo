import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:path_provider/path_provider.dart';

import '../models/models.dart';
import '../theme/smartisan_theme.dart';

typedef _InitNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _InitDart = Pointer<Utf8> Function(Pointer<Utf8>);

typedef _CallNative = Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _CallDart = Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>);

typedef _StreamCbNative = Void Function(Pointer<Utf8>);
typedef _StreamStartNative = Uint64 Function(
  Pointer<Utf8>,
  Pointer<Utf8>,
  Pointer<NativeFunction<_StreamCbNative>>,
);
typedef _StreamStartDart = int Function(
  Pointer<Utf8>,
  Pointer<Utf8>,
  Pointer<NativeFunction<_StreamCbNative>>,
);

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
        mainPort.send([id, jsonEncode({'ok': false, 'error': e.toString()})]);
      } finally {
        calloc.free(dirPtr);
      }
      return;
    }

    final method = message[2] as String;
    final payloadJson = message[3] as String;
    final mPtr = method.toNativeUtf8();
    final pPtr = payloadJson.toNativeUtf8();
    try {
      final resPtr = callFn(mPtr, pPtr);
      try {
        mainPort.send([id, resPtr.toDartString()]);
      } finally {
        freeFn(resPtr);
      }
    } catch (e) {
      mainPort.send([id, jsonEncode({'ok': false, 'error': e.toString()})]);
    } finally {
      calloc.free(mPtr);
      calloc.free(pPtr);
    }
  });
}

class RustStreamHandle {
  RustStreamHandle({
    required this.stream,
    required this.cancel,
  });

  final Stream<Map<String, dynamic>> stream;
  final void Function() cancel;
}

class RustCore {
  RustCore._();

  static final RustCore instance = RustCore._();

  bool _initialized = false;
  late final DynamicLibrary _mainLib;
  late final _StreamStartDart _streamStartFn;
  late final _StreamCancelDart _streamCancelFn;
  late final _FreeDart _freeFn;

  SendPort? _workerPort;
  ReceivePort? _mainReceive;
  final Map<int, Completer<String>> _pending = {};
  final Map<String, String> _attachmentPathCache = {};
  int _nextReqId = 1;

  Future<void> init({String? overrideDataDir}) async {
    if (_initialized) return;

    _mainLib = _openRustLib();
    _streamStartFn = _mainLib.lookupFunction<_StreamStartNative, _StreamStartDart>('sn_stream_start');
    _streamCancelFn =
        _mainLib.lookupFunction<_StreamCancelNative, _StreamCancelDart>('sn_stream_cancel');
    _freeFn = _mainLib.lookupFunction<_FreeNative, _FreeDart>('sn_free_string');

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

    await Isolate.spawn(_rustWorkerEntry, _mainReceive!.sendPort, debugName: 'SmartisanRustWorker');
    _workerPort = await readyCompleter.future;

    final dataDir = overrideDataDir ??
        '${(await getApplicationDocumentsDirectory()).path}/smartisan_notes_neo';
    final raw = await _sendToWorker('init', dataDir, '');
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    if (decoded['ok'] != true) {
      throw StateError(decoded['error']?.toString() ?? 'Rust core init failed');
    }
    _initialized = true;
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
    final encoded = payload == null ? '{}' : jsonEncode(payload);
    final raw = await _sendToWorker('call', method, encoded);
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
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
        if (!controller.isClosed) {
          controller.add(event);
        }
        final type = event['type'] as String?;
        if (type == 'done' || type == 'error') {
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
    final pPtr = jsonEncode(payload).toNativeUtf8();
    try {
      streamId = _streamStartFn(mPtr, pPtr, callable.nativeFunction);
    } finally {
      calloc.free(mPtr);
      calloc.free(pPtr);
    }

    return RustStreamHandle(
      stream: controller.stream,
      cancel: () {
        if (streamId > 0) {
          _streamCancelFn(streamId);
        }
        closeResources();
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
    final data = await call('notes.list', {
      'folder_id': folderId,
      'starred_only': starredOnly,
      'locked_only': lockedOnly,
      'trash_only': trashOnly,
      'tag': tag,
      'sort_by': sortBy,
    }) as List<dynamic>;
    return data.map((e) => NoteSummaryModel.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<NoteDetailModel?> getNote(String id) async {
    final data = await call('notes.get', {'id': id});
    if (data == null) return null;
    return NoteDetailModel.fromJson(data as Map<String, dynamic>);
  }

  Future<NoteDetailModel> createNote({String? folderId, String content = ''}) async {
    final data = await call('notes.create', {
      'folder_id': folderId,
      'content': content,
    }) as Map<String, dynamic>;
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

  Future<List<SearchHitModel>> searchNotes(String query) async {
    final data = await call('notes.search', {'query': query, 'limit': 50}) as List<dynamic>;
    return data.map((e) => SearchHitModel.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<NoteVersionModel>> listVersions(String noteId) async {
    final data = await call('notes.versions', {'id': noteId}) as List<dynamic>;
    return data.map((e) => NoteVersionModel.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<NoteDetailModel> restoreVersion(String noteId, String versionId) async {
    final data = await call('notes.restore_version', {
      'note_id': noteId,
      'version_id': versionId,
    }) as Map<String, dynamic>;
    return NoteDetailModel.fromJson(data);
  }

  Future<DiffHunkModel> computeDiff(String oldText, String newText) async {
    final data = await call('notes.diff', {
      'old_text': oldText,
      'new_text': newText,
    }) as Map<String, dynamic>;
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
    final data = await call('vault.verify_passphrase', {'passphrase': passphrase})
        as Map<String, dynamic>;
    return (data['valid'] as bool?) ?? false;
  }

  Future<NoteDetailModel> lockNote(String id, String passphrase) async {
    final data = await call('notes.lock', {'id': id, 'passphrase': passphrase})
        as Map<String, dynamic>;
    return NoteDetailModel.fromJson(data);
  }

  Future<String> decryptLockedNote(String id, String passphrase) async {
    final data = await call('notes.decrypt', {'id': id, 'passphrase': passphrase})
        as Map<String, dynamic>;
    return data['content'] as String;
  }

  Future<NoteDetailModel> unlockNotePermanently(String id, String passphrase) async {
    final data = await call('notes.unlock_permanently', {'id': id, 'passphrase': passphrase})
        as Map<String, dynamic>;
    return NoteDetailModel.fromJson(data);
  }

  Future<NoteDetailModel> updateLockedNote(String id, String passphrase, String content) async {
    final data = await call('notes.update_locked', {
      'id': id,
      'passphrase': passphrase,
      'content': content,
    }) as Map<String, dynamic>;
    return NoteDetailModel.fromJson(data);
  }

  Future<Map<String, dynamic>> saveAttachmentBytes(
    List<int> bytes, {
    String mimeType = 'image/jpeg',
  }) async {
    final data = await call('attachments.save_base64', {
      'base64': base64Encode(bytes),
      'mime_type': mimeType,
    }) as Map<String, dynamic>;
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
    final data = await call('sync.get_config') as Map<String, dynamic>;
    return SyncConfigModel.fromJson(data);
  }

  Future<void> saveSyncConfig(SyncConfigModel config) async {
    await call('sync.save_config', config.toJson());
  }

  Future<String> testSyncConnection(SyncConfigModel config) async {
    final data = await call('sync.test_connection', config.toJson()) as Map<String, dynamic>;
    return data['message'] as String;
  }

  Future<SyncReportModel> runSync() async {
    final data = await call('sync.run') as Map<String, dynamic>;
    return SyncReportModel.fromJson(data);
  }

  Future<SyncStatusModel> getSyncStatus() async {
    final data = await call('sync.status') as Map<String, dynamic>;
    return SyncStatusModel.fromJson(data);
  }

  Future<({List<AiProfileModel> profiles, String activeId})> getAiProfiles() async {
    final data = await call('ai.get_profiles') as Map<String, dynamic>;
    final profiles = ((data['profiles'] as List?) ?? const [])
        .map((e) => AiProfileModel.fromJson(e as Map<String, dynamic>))
        .toList();
    return (profiles: profiles, activeId: (data['active_id'] as String?) ?? '');
  }

  Future<void> saveAiProfiles(List<AiProfileModel> profiles, String activeId) async {
    await call('ai.save_profiles', {
      'profiles': profiles.map((p) => p.toJson()).toList(),
      'active_id': activeId,
    });
  }
}
