import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../animations/smartisan_transitions.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../widgets/smartisan_dialogs.dart';
import '../ai_assistant/ai_attachments.dart';
import '../editor/rich_block_document.dart';
import 'share_studio_page.dart';

enum _ShareAction { copy, text, image, email, export }

String noteShareText(String markdown) {
  return parseMarkdownToBlocks(markdown)
      .map((block) {
        return switch (block.kind) {
          RichBlockKind.image => block.imageCaption,
          RichBlockKind.divider => '———',
          RichBlockKind.todo => '${block.checked ? '☑' : '☐'} ${block.text}',
          RichBlockKind.bullet => '• ${block.text}',
          _ => block.text,
        };
      })
      .join('\n')
      .trim();
}

Future<void> showNoteShareMenu(
  BuildContext context,
  AppController controller,
  NoteDetailModel note,
) async {
  final text = noteShareText(note.content);
  final dark = controller.paletteFor(context).isDark;
  final choice = await showSmartisanMenuDialog<_ShareAction>(
    context: context,
    isDark: dark,
    title: '请选择操作',
    options: [
      if (text.isNotEmpty) ...[
        const SmartisanMenuOption(label: '复制文字', value: _ShareAction.copy),
        const SmartisanMenuOption(label: '以文字形式分享', value: _ShareAction.text),
      ],
      const SmartisanMenuOption(label: '以图片形式分享', value: _ShareAction.image),
      if (text.isNotEmpty) ...[
        const SmartisanMenuOption(label: '发送邮件', value: _ShareAction.email),
        const SmartisanMenuOption(label: '导出文件', value: _ShareAction.export),
      ],
    ],
  );
  if (!context.mounted || choice == null) return;
  try {
    switch (choice) {
      case _ShareAction.copy:
        await Clipboard.setData(ClipboardData(text: text));
        if (context.mounted) showSmartisanToast(context, '已复制');
      case _ShareAction.text:
        final box = context.findRenderObject()! as RenderBox;
        await SharePlus.instance.share(
          ShareParams(
            text: text,
            subject: note.title,
            sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
          ),
        );
      case _ShareAction.image:
        await Navigator.of(context).push(
          SmartisanPaperRoute<void>(
            builder: (_) => ShareStudioPage(controller: controller, note: note),
          ),
        );
      case _ShareAction.email:
        final uri = Uri(
          scheme: 'mailto',
          query: 'subject=${Uri.encodeComponent(note.title)}&body=${Uri.encodeComponent(text)}',
        );
        if (!await launchUrl(uri, mode: LaunchMode.externalApplication) && context.mounted) {
          showSmartisanToast(context, '未找到邮件应用');
        }
      case _ShareAction.export:
        await exportChatAnswer(context, note.content, dark, title: '导出文件');
    }
  } catch (_) {
    if (context.mounted) {
      showSmartisanToast(context, choice == _ShareAction.email ? '未找到邮件应用' : '分享失败');
    }
  }
}
