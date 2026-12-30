import 'dart:async';

/// Each editor session owns its own write queue. A pending write keeps its
/// original note and encryption credentials even when the view is replaced.
class NoteDraft {
  NoteDraft(String initial, {required this.write}) : _persisted = initial, content = initial;

  final Future<void> Function(String) write;
  String _persisted;
  String content;
  Future<bool>? _saving;

  bool get hasUnsavedChanges => _saving != null || content != _persisted;

  bool get pristineEmpty => _saving == null && _persisted.trim().isEmpty && content.trim().isEmpty;

  Future<bool> flush() {
    if (_saving != null) return _saving!;
    if (content == _persisted) return Future.value(true);
    return _saving = _drain();
  }

  Future<bool> _drain() async {
    try {
      while (content != _persisted) {
        final snapshot = content;
        await write(snapshot);
        _persisted = snapshot;
      }
      return true;
    } catch (_) {
      return false;
    } finally {
      _saving = null;
    }
  }
}
