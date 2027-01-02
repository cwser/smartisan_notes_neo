import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/strings.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_assets.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_dialogs.dart';

Future<NoteDetailModel?> showQuickCaptureDialog(
  BuildContext context, {
  required AppController controller,
  required SmartisanPalette palette,
}) async {
  return showSmartisanPopup<NoteDetailModel>(
    context: context,
    builder: (ctx) => _QuickCaptureDialog(controller: controller, palette: palette),
  );
}

class _QuickCaptureDialog extends StatefulWidget {
  const _QuickCaptureDialog({required this.controller, required this.palette});

  final AppController controller;
  final SmartisanPalette palette;

  @override
  State<_QuickCaptureDialog> createState() => _QuickCaptureDialogState();
}

class _QuickCaptureDialogState extends State<_QuickCaptureDialog> {
  final _ctrl = TextEditingController();
  String? _folderId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _folderId = widget.controller.scopeKind == ActiveScopeKind.folder
        ? widget.controller.activeFolderId
        : null;
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty || _saving) return;
    setState(() => _saving = true);
    try {
      final created = await widget.controller.core.createNote(
        folderId: _folderId,
        content: text,
      );
      await widget.controller.refreshAll();
      widget.controller.scheduleAutoSync();
      if (mounted) {
        Navigator.pop(context, created);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        showSmartisanToast(context, '保存失败，请重试');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final folders = widget.controller.folders;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 36),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Container(
          decoration: BoxDecoration(
            color: p.isDark ? const Color(0xFF262426) : const Color(0xFFFFFCF6),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.dividerDark, width: .9),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: p.isDark ? .55 : .22),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.enter, meta: true): _submit,
              const SingleActivator(LogicalKeyboardKey.enter, control: true): _submit,
              const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.pop(context),
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 46,
                  decoration: BoxDecoration(
                    image: DecorationImage(
                      image: AssetImage(SmartisanAssets.path('dialog_title_bg', isDark: p.isDark)),
                      fit: BoxFit.fill,
                    ),
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Text(
                        context.tr('快速捕获灵感'),
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: p.isDark ? const Color(0xFFA8A8A8) : const Color(0xFF666666),
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: IconButton(
                          tooltip: context.tr('关闭'),
                          icon: Image.asset(
                            'assets/ios/icon_navbar_close.png',
                            width: 28,
                            height: 28,
                            color: p.isDark ? Colors.white54 : const Color(0xFF858585),
                          ),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: p.dividerDark),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                  child: TextField(
                    controller: _ctrl,
                    autofocus: true,
                    minLines: 4,
                    maxLines: 9,
                    cursorColor: p.cursorColor,
                    style: TextStyle(color: p.bodyText, fontSize: 15, height: 1.55),
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      hintText: context.tr('记下此刻的想法、待办或链接，可用 #标签 分类…'),
                      hintStyle: TextStyle(color: p.timeText, fontSize: 14),
                    ),
                  ),
                ),
                Divider(height: 1, color: p.dividerDark),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 12, 10),
                  child: Row(
                    children: [
                      if (folders.isNotEmpty)
                        Flexible(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () async {
                              final picked = await showSmartisanMenuDialog<String>(
                                context: context,
                                isDark: p.isDark,
                                title: '保存到文件夹',
                                options: [
                                  const SmartisanMenuOption(label: '全部便签', value: ''),
                                  for (final f in folders)
                                    SmartisanMenuOption(label: f.name, value: f.id),
                                ],
                              );
                              if (picked != null && mounted) {
                                setState(() => _folderId = picked.isEmpty ? null : picked);
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: p.isDark ? const Color(0xFF1F1D1F) : const Color(0xFFF6EFE2),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: p.dividerDark, width: .7),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.folder_outlined, size: 14, color: p.quoteText),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      folders
                                              .where((f) => f.id == _folderId)
                                              .firstOrNull
                                              ?.name ??
                                          context.tr('全部便签'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 12.5, color: p.quoteText),
                                    ),
                                  ),
                                  const SizedBox(width: 3),
                                  Icon(Icons.keyboard_arrow_down_rounded, size: 15, color: p.timeText),
                                ],
                              ),
                            ),
                          ),
                        ),
                      const Spacer(),
                      Text(
                        defaultTargetPlatform == TargetPlatform.macOS ? '⌘↵' : 'Ctrl+↵',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: p.timeText,
                          fontFamily: 'monospace',
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 112,
                        child: SmartisanLongButton(
                          isDark: p.isDark,
                          primary: true,
                          enabled: !_saving,
                          label: _saving ? '保存中…' : '存入便签',
                          onTap: _submit,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
