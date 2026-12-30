import 'package:flutter/material.dart';

import '../../l10n/strings.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../widgets/smartisan_dialogs.dart';

Future<void> showFolderNameDialog(
  BuildContext context,
  AppController controller, {
  FolderModel? folder,
}) async {
  final isDark = controller.paletteFor(context).isDark;
  await showSmartisanPopup<void>(
    context: context,
    builder: (_) => _FolderNameDialog(controller: controller, folder: folder, isDark: isDark),
  );
}

class _FolderNameDialog extends StatefulWidget {
  const _FolderNameDialog({required this.controller, required this.folder, required this.isDark});

  final AppController controller;
  final FolderModel? folder;
  final bool isDark;

  @override
  State<_FolderNameDialog> createState() => _FolderNameDialogState();
}

class _FolderNameDialogState extends State<_FolderNameDialog> {
  late final TextEditingController _input;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _input = TextEditingController(text: widget.folder?.name ?? '');
    _input.selection = TextSelection(baseOffset: 0, extentOffset: _input.text.length);
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _input.text.trim();
    if (name.isEmpty || _saving) return;
    final folder = widget.folder;
    final controller = widget.controller;
    if (controller.folders.any((f) => f.id != folder?.id && f.name == name)) {
      setState(() => _error = '文件夹已存在');
      return;
    }
    setState(() => _saving = true);
    try {
      if (folder == null) {
        await controller.createFolder(name);
      } else if (folder.name != name) {
        await controller.renameFolder(folder.id, name);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        showSmartisanToast(context, '无法保存文件夹，请重试');
      }
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final creating = widget.folder == null;
    return PopScope(
      canPop: !_saving,
      child: SmartisanDialogFrame(
        isDark: widget.isDark,
        title: creating ? '新建文件夹' : '重命名文件夹',
        confirmText: creating ? '确定' : '保存',
        onCancel: _saving ? null : () => Navigator.pop(context),
        onConfirm: _saving || _input.text.trim().isEmpty ? null : _submit,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            SmartisanDialogInput(
              isDark: widget.isDark,
              controller: _input,
              readOnly: _saving,
              hintText: '文件夹名称',
              onChanged: (_) => setState(() => _error = null),
              onSubmitted: _submit,
            ),
            if (_error != null)
              Positioned(
                top: 39,
                left: 0,
                right: 0,
                child: Text(
                  context.tr(_error!),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xffd34f49), fontSize: 12),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
