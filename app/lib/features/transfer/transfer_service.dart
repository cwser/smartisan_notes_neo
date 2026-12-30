import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:file_selector/file_selector.dart';
import 'package:share_plus/share_plus.dart';

import '../../state/app_controller.dart';
import 'transfer_batch.dart';
import 'transfer_data.dart';

typedef TransferProgress = void Function(int done, int total);

Future<ImportPlan> readTransferFiles(List<XFile> files, List<dynamic> keys, SendPort port) =>
    Isolate.run(() => readTransferBatch(files, keys, port));

Future<Uint8List> packTransferFiles(
  List<TransferNote> notes,
  Set<TransferFormat> formats,
  SendPort port,
) => Isolate.run(() => encodeTransferBatch(notes, formats, progress: port));

class TransferService {
  TransferService(this._app, {TransferProgress? onProgress}) : _progress = onProgress;
  final AppController _app;
  final TransferProgress? _progress;

  Future<ImportPlan?> pick() async {
    final files = await openFiles(
      acceptedTypeGroups: [
        const XTypeGroup(
          label: 'Notes',
          extensions: transferExtensions,
          uniformTypeIdentifiers: ['public.data'],
        ),
      ],
    );
    if (files.isEmpty) return null;
    final keys = await _app.core.call('notes.transfer_keys') as List;
    final port = ReceivePort()..listen((i) => _progress?.call(i as int, files.length));
    try {
      return await readTransferFiles(files, keys, port.sendPort);
    } finally {
      port.close();
    }
  }

  Future<ImportResult> apply(ImportPlan plan) async {
    if (_app.syncingNotifier.value) throw TransferException.busy;
    final core = _app.core;
    final images = <String, Uint8List>{for (final note in plan.notes) ...note.images};
    final saved = <String>{};
    var done = 0;
    final total = images.length + plan.notes.length;
    for (final entry in images.entries) {
      try {
        final result = await core.saveAttachmentBytes(
          entry.value,
          mimeType: imageMime(entry.value) ?? 'application/octet-stream',
        );
        if (result['meta']?['sha256'] == entry.key) saved.add(entry.key);
      } catch (_) {
        // Only notes using a failed attachment should be withheld.
      }
      _progress?.call(++done, total);
    }
    var imported = 0;
    var skipped = plan.duplicates;
    var failed = plan.errors.length;
    // Creating a note puts it at the top, so process the visible order backwards.
    final batch = <Map<String, Object?>>[];
    var size = 0;
    Future<void> flush() async {
      if (batch.isEmpty) return;
      try {
        final result = await core.call('notes.import', {'notes': batch});
        final count = result['imported'] as int;
        imported += count;
        skipped += batch.length - count;
      } catch (_) {
        failed += batch.length;
      }
      done += batch.length;
      _progress?.call(done, total);
      batch.clear();
      size = 0;
    }

    for (final n in plan.notes.reversed) {
      if (!saved.containsAll(n.images.keys)) {
        failed++;
        done++;
        continue;
      }
      batch.add(transferFields(n));
      size += n.content.length;
      if (batch.length >= 100 || size >= 512 * 1024) await flush();
    }
    await flush();
    if (imported > 0) {
      await _app.refreshAll();
      _app.scheduleAutoSync();
    }
    return ImportResult(imported: imported, skipped: skipped, failed: failed);
  }

  Future<List<TransferNote>> _collect(
    Set<TransferFormat> formats,
    String? folderId,
    Set<String>? noteIds,
  ) async {
    final core = _app.core;
    final List rows;
    try {
      rows =
          await core.call('notes.export', {'folder_id': folderId, 'ids': noteIds?.toList()})
              as List;
    } on StateError catch (e) {
      if (e.message.contains('transfer_too_large')) throw TransferException.tooLarge;
      rethrow;
    }
    if (rows.isEmpty) throw TransferException.empty;
    final includeImages = formats.any(
      const {
        TransferFormat.backup,
        TransferFormat.markdown,
        TransferFormat.html,
        TransferFormat.enex,
      }.contains,
    );
    final cache = <String, Uint8List>{};
    var remaining = 64 * 1024 * 1024;
    final notes = <TransferNote>[];
    final watch = Stopwatch()..start();
    for (final row in rows) {
      final refs = <String, Uint8List>{};
      if (includeImages) {
        for (final hash in (row['images'] as List).cast<String>()) {
          if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(hash)) throw TransferException.missingImage;
          if (!cache.containsKey(hash)) {
            final path = await core.getAttachmentPath(hash);
            if (path == null) throw TransferException.missingImage;
            final file = File(path);
            if (!await file.exists()) throw TransferException.missingImage;
            final length = await file.length();
            if (length > 16 * 1024 * 1024 || (remaining -= length) < 0) {
              throw TransferException.tooLarge;
            }
            cache[hash] = await file.readAsBytes();
          }
          refs[hash] = cache[hash]!;
        }
      }
      notes.add(
        TransferNote(
          content: row['content'] as String,
          folder: row['folder'] as String?,
          mode: row['mode'] as String? ?? _app.defaultFormatMode.name,
          starred: row['starred'] as bool,
          pinned: row['pinned'] as bool,
          images: refs,
        ),
      );
      if (watch.elapsedMilliseconds >= 80) {
        _progress?.call(notes.length, rows.length);
        watch.reset();
      }
    }
    return notes;
  }

  Future<bool> export(
    Set<TransferFormat> formats, {
    String? folderId,
    Set<String>? noteIds,
    required Rect origin,
  }) async {
    if (formats.isEmpty) throw TransferException.empty;
    final notes = await _collect(formats, folderId, noteIds);
    final type = formats.length == 1 ? formats.single : null;
    final (extension, mime) = switch (type) {
      TransferFormat.enex => ('enex', 'application/xml'),
      TransferFormat.csv => ('csv', 'text/csv'),
      TransferFormat.json => ('json', 'application/json'),
      _ => ('zip', 'application/zip'),
    };
    final stamp = DateTime.now().toIso8601String().substring(0, 19).replaceAll(':', '-');
    final name = 'Notes-${type?.name ?? "mixed"}-$stamp.$extension';
    String? path;
    if (!Platform.isIOS && !Platform.isAndroid) {
      path = (await getSaveLocation(suggestedName: name))?.path;
      if (path == null) return false;
    }
    final port = ReceivePort()..listen((i) => _progress?.call(i as int, formats.length));
    final Uint8List data;
    try {
      data = await packTransferFiles(notes, formats, port.sendPort);
    } finally {
      port.close();
    }
    if (path != null) {
      await File(path).writeAsBytes(data, flush: true);
      return true;
    }
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(data, mimeType: mime, name: name)],
        fileNameOverrides: [name],
        sharePositionOrigin: origin,
      ),
    );
    return result.status != ShareResultStatus.dismissed;
  }

  /// Creates a lossless local backup snapshot `.zip` in [backupsDir] and keeps
  /// at most [maxSnapshots] recent automatic/manual snapshots.
  Future<File> createLocalSnapshot(String backupsDir, {int maxSnapshots = 10}) async {
    final dir = Directory(backupsDir);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final notes = await _collect(const {TransferFormat.backup}, null, null);
    final port = ReceivePort()..listen((i) => _progress?.call(i as int, 1));
    final Uint8List data;
    try {
      data = await packTransferFiles(notes, const {TransferFormat.backup}, port.sendPort);
    } finally {
      port.close();
    }
    final now = DateTime.now();
    String p2(int n) => n.toString().padLeft(2, '0');
    final stamp =
        '${now.year}${p2(now.month)}${p2(now.day)}_${p2(now.hour)}${p2(now.minute)}${p2(now.second)}';
    final file = File('${dir.path}/smartisan_snapshot_$stamp.zip');
    await file.writeAsBytes(data, flush: true);

    // Prune older snapshots beyond maxSnapshots.
    final entries = <File>[];
    await for (final entity in dir.list()) {
      if (entity is File && entity.path.endsWith('.zip')) {
        entries.add(entity);
      }
    }
    entries.sort((a, b) => b.path.compareTo(a.path));
    if (entries.length > maxSnapshots) {
      for (final old in entries.skip(maxSnapshots)) {
        try {
          await old.delete();
        } catch (_) {}
      }
    }
    return file;
  }

  /// Restores notes and images from a local snapshot `.zip` archive safely
  /// (deduplicating unchanged notes via existing transfer import logic).
  Future<ImportResult> restoreLocalSnapshot(File zipFile) async {
    final keys = await _app.core.call('notes.transfer_keys') as List;
    final port = ReceivePort()..listen((i) => _progress?.call(i as int, 1));
    final ImportPlan plan;
    try {
      plan = await readTransferFiles([XFile(zipFile.path)], keys, port.sendPort);
    } finally {
      port.close();
    }
    return apply(plan);
  }
}
