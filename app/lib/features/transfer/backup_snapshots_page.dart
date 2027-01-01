import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../l10n/strings.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/settings_controls.dart';
import '../../widgets/smartisan_app_bar.dart';
import '../../widgets/smartisan_dialogs.dart';
import 'transfer_data.dart';
import 'transfer_service.dart';

class _SnapshotEntry {
  const _SnapshotEntry({
    required this.file,
    required this.name,
    required this.modifiedAt,
    required this.bytes,
  });

  final File file;
  final String name;
  final DateTime modifiedAt;
  final int bytes;
}

class BackupSnapshotsPage extends StatefulWidget {
  const BackupSnapshotsPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<BackupSnapshotsPage> createState() => _BackupSnapshotsPageState();
}

class _BackupSnapshotsPageState extends State<BackupSnapshotsPage> {
  String _backupsDir = '';
  List<_SnapshotEntry> _entries = const [];
  bool _loading = true;
  bool _busy = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _loadSnapshots();
  }

  Future<void> _loadSnapshots() async {
    setState(() => _loading = true);
    try {
      final dirPath = await widget.controller.core.getBackupsDir();
      final dir = Directory(dirPath);
      final list = <_SnapshotEntry>[];
      if (await dir.exists()) {
        await for (final entity in dir.list()) {
          if (entity is File && entity.path.toLowerCase().endsWith('.zip')) {
            final stat = await entity.stat();
            final name = entity.path.split(Platform.pathSeparator).last;
            list.add(
              _SnapshotEntry(
                file: entity,
                name: name,
                modifiedAt: stat.modified,
                bytes: stat.size,
              ),
            );
          }
        }
      }
      list.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
      if (mounted) {
        setState(() {
          _backupsDir = dirPath;
          _entries = list;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _statusMessage = '读取本机快照目录失败';
        });
      }
    }
  }

  Future<void> _createNow() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _statusMessage = '正在创建本机完整快照…';
    });
    try {
      final dir = _backupsDir.isEmpty
          ? await widget.controller.core.getBackupsDir()
          : _backupsDir;
      await TransferService(widget.controller).createLocalSnapshot(dir);
      await _loadSnapshots();
      if (mounted) {
        setState(() => _statusMessage = '已创建新快照');
        showSmartisanToast(context, '本机快照创建成功');
      }
    } on TransferException catch (e) {
      if (mounted) {
        final msg = switch (e) {
          TransferException.empty => '当前没有可备份的普通便签',
          TransferException.tooLarge => '便签与图片体积超出单次备份上限',
          TransferException.missingImage => '部分图片缺失，无法完成备份',
          TransferException.busy => '正在同步中，请稍后再试',
        };
        setState(() => _statusMessage = msg);
        showSmartisanToast(context, msg);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _statusMessage = '创建快照失败，请检查存储空间');
        showSmartisanToast(context, '创建快照失败，请检查存储空间');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreSnapshot(_SnapshotEntry entry) async {
    if (_busy) return;
    final p = widget.controller.paletteFor(context);
    final ok = await showSmartisanDialog(
      context: context,
      isDark: p.isDark,
      title: '恢复此快照？',
      message: '将从该备份安全增量导入缺失或已删除的便签与图片，不会覆盖现有较新内容。',
      confirmText: '开始恢复',
    );
    if (ok != true || !mounted) return;
    setState(() {
      _busy = true;
      _statusMessage = '正在从快照恢复…';
    });
    try {
      final res = await TransferService(widget.controller).restoreLocalSnapshot(entry.file);
      if (mounted) {
        final msg = context.english
            ? 'Restored ${res.imported} notes (${res.skipped} skipped)'
            : '已恢复 ${res.imported} 条便签（跳过已存在 ${res.skipped} 条）';
        setState(() => _statusMessage = msg);
        showSmartisanToast(context, msg);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _statusMessage = '恢复快照失败，请检查文件完整性');
        showSmartisanToast(context, '恢复快照失败，请检查文件完整性');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportSnapshot(_SnapshotEntry entry) async {
    if (_busy) return;
    try {
      if (!Platform.isIOS && !Platform.isAndroid) {
        final loc = await getSaveLocation(suggestedName: entry.name);
        if (loc == null) return;
        await entry.file.copy(loc.path);
        if (mounted) showSmartisanToast(context, '快照已导出');
      } else {
        final box = context.findRenderObject() as RenderBox?;
        final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(entry.file.path)],
            sharePositionOrigin: origin,
          ),
        );
      }
    } catch (_) {
      if (mounted) showSmartisanToast(context, '导出快照失败');
    }
  }

  Future<void> _deleteSnapshot(_SnapshotEntry entry) async {
    if (_busy) return;
    final p = widget.controller.paletteFor(context);
    final ok = await showSmartisanDialog(
      context: context,
      isDark: p.isDark,
      title: '删除此快照？',
      message: '仅删除该本地备份压缩包，不影响当前便签数据。',
      confirmText: '删除',
      destructive: true,
    );
    if (ok != true || !mounted) return;
    try {
      await entry.file.delete();
      await _loadSnapshots();
      if (mounted) showSmartisanToast(context, '已删除快照');
    } catch (_) {
      if (mounted) showSmartisanToast(context, '删除快照失败');
    }
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ValueListenableBuilder<int>(
      valueListenable: c.themeRevision,
      builder: (ctx, _, __) {
        final p = c.paletteFor(ctx);
        final isDark = p.isDark;
        final hintColor = isDark ? const Color(0xFF9C9A98) : const Color(0xFF767A82);
        return Scaffold(
          backgroundColor: p.settingsBg,
          body: Column(
            children: [
              SmartisanSettingsTitleBar(
                palette: p,
                title: '本机快照备份',
                onBack: () => Navigator.of(ctx).maybePop(),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(12, 16, 12, 32),
                  children: [
                    SmartisanSettingsGroup(
                      isDark: isDark,
                      children: [
                        SizedBox(
                          height: 60,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    context.tr('每日自动本机快照'),
                                    style: TextStyle(
                                      fontSize: SmartisanMetrics.settingItemTextSize,
                                      color: isDark ? p.listTitle : const Color(0xCC000000),
                                    ),
                                  ),
                                ),
                                SmartisanSwitch(
                                  isDark: isDark,
                                  value: c.autoBackupEnabled,
                                  onChanged: (v) async {
                                    await c.setAutoBackupEnabled(v);
                                    if (mounted) setState(() {});
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 10, 8, 16),
                      child: Text(
                        context.tr(
                          '开启后，启动应用时若距上次快照超过 24 小时会自动生成一份完整 ZIP 备份（含普通便签、文件夹与图片），自动保留最近 10 份。',
                        ),
                        style: TextStyle(fontSize: 12.5, height: 1.5, color: hintColor),
                      ),
                    ),
                    SmartisanLongButton(
                      isDark: isDark,
                      primary: true,
                      enabled: !_busy,
                      label: _busy ? '处理中…' : '立即创建本机快照',
                      onTap: _createNow,
                    ),
                    if (_statusMessage != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 10, 8, 4),
                        child: Text(
                          context.tr(_statusMessage!),
                          style: TextStyle(
                            fontSize: 13,
                            color: isDark ? const Color(0xFFE3D1AF) : const Color(0xFF755538),
                          ),
                        ),
                      ),
                    const SizedBox(height: 18),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              context.english
                                  ? 'Saved snapshots (${_entries.length})'
                                  : '历史快照（${_entries.length}）',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: hintColor,
                              ),
                            ),
                          ),
                          if (_backupsDir.isNotEmpty)
                            Flexible(
                              child: Text(
                                _backupsDir,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11, color: hintColor.withValues(alpha: 0.7)),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: CircularProgressIndicator.adaptive()),
                      )
                    else if (_entries.isEmpty)
                      SmartisanSettingsGroup(
                        isDark: isDark,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
                            child: Center(
                              child: Text(
                                context.tr('暂无本机快照，点击上方按钮立即备份'),
                                style: TextStyle(fontSize: 13.5, color: hintColor),
                              ),
                            ),
                          ),
                        ],
                      )
                    else
                      SmartisanSettingsGroup(
                        isDark: isDark,
                        children: [
                          for (var i = 0; i < _entries.length; i++) ...[
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.inventory_2_outlined,
                                    size: 20,
                                    color: isDark ? const Color(0xFFD1AF85) : p.titleBarColor,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          DateFormat('yyyy-MM-dd HH:mm:ss')
                                              .format(_entries[i].modifiedAt),
                                          style: TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w600,
                                            color: isDark ? p.listTitle : const Color(0xCC000000),
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${_entries[i].name} · ${_formatSize(_entries[i].bytes)}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(fontSize: 12, color: hintColor),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: context.tr('恢复快照'),
                                    icon: Icon(Icons.restore_rounded, size: 19, color: p.actionBlue),
                                    constraints: const BoxConstraints.tightFor(width: 34, height: 34),
                                    padding: EdgeInsets.zero,
                                    onPressed: _busy ? null : () => _restoreSnapshot(_entries[i]),
                                  ),
                                  IconButton(
                                    tooltip: context.tr('导出快照'),
                                    icon: Icon(Icons.ios_share_rounded, size: 18, color: hintColor),
                                    constraints: const BoxConstraints.tightFor(width: 34, height: 34),
                                    padding: EdgeInsets.zero,
                                    onPressed: _busy ? null : () => _exportSnapshot(_entries[i]),
                                  ),
                                  IconButton(
                                    tooltip: context.tr('删除快照'),
                                    icon: Icon(Icons.delete_outline_rounded, size: 19, color: p.warningRed),
                                    constraints: const BoxConstraints.tightFor(width: 34, height: 34),
                                    padding: EdgeInsets.zero,
                                    onPressed: _busy ? null : () => _deleteSnapshot(_entries[i]),
                                  ),
                                ],
                              ),
                            ),
                            if (i < _entries.length - 1)
                              Container(
                                height: 0.6,
                                margin: const EdgeInsets.only(left: 16),
                                color: isDark ? const Color(0xFF2D2B2D) : const Color(0xFFEAEAEA),
                              ),
                          ],
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
