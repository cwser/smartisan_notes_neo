import 'package:flutter/material.dart';
import '../../models/models.dart';
import '../../l10n/strings.dart';
import '../../state/app_controller.dart';
import '../../widgets/smartisan_dialogs.dart';

Future<NoteDetailModel?> previewAiEdit(
  BuildContext context,
  AppController controller,
  List<NoteDetailModel> notes,
  String answer,
) async {
  final p = controller.paletteFor(context);
  final dark = p.isDark;
  final target = notes.length == 1
      ? notes.first
      : await showSmartisanActionSheet<NoteDetailModel>(
          context: context,
          isDark: dark,
          title: '选择要修改的便签',
          actions: [
            for (final n in notes) SmartisanSheetAction(label: n.title, translate: false, value: n),
          ],
        );
  if (target == null || !context.mounted) return null;
  bool append = true;
  final approved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: p.paperBg,
    showDragHandle: true,
    useSafeArea: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) => SafeArea(
        child: FractionallySizedBox(
          heightFactor: .78,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  target.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                SegmentedButton<bool>(
                  style: SegmentedButton.styleFrom(
                    foregroundColor: p.bodyText,
                    selectedBackgroundColor: p.titleBarColor,
                    selectedForegroundColor: p.titleBarText,
                    side: BorderSide(color: p.quoteText),
                  ),
                  segments: [
                    ButtonSegment(value: true, label: Text(ctx.tr('追加到末尾'))),
                    ButtonSegment(value: false, label: Text(ctx.tr('替换正文'))),
                  ],
                  selected: {append},
                  onSelectionChanged: (s) => update(() => append = s.first),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    children: [
                      Text(ctx.tr('原文'), style: Theme.of(ctx).textTheme.labelMedium),
                      const SizedBox(height: 8),
                      Text(
                        target.content,
                        style: TextStyle(
                          decoration: append ? null : TextDecoration.lineThrough,
                          color: append ? null : Colors.redAccent,
                          height: 1.5,
                        ),
                      ),
                      const Divider(height: 28),
                      Text(ctx.tr('新内容'), style: Theme.of(ctx).textTheme.labelMedium),
                      const SizedBox(height: 8),
                      SelectableText(answer, style: TextStyle(color: p.bodyText, height: 1.6)),
                    ],
                  ),
                ),
                Text(
                  ctx.tr('原文将保留在时光机历史版本中'),
                  textAlign: TextAlign.center,
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: p.titleBarColor,
                    foregroundColor: p.titleBarText,
                  ),
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(ctx.tr(append ? '确认追加' : '确认替换')),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  if (approved != true || !context.mounted) return null;
  if (controller.appLockedNotifier.value) throw StateError('请先解锁');
  final updated = NoteDetailModel.fromJson(
    await controller.core.call('notes.apply_ai_edit', {
          'id': target.id,
          'rev': target.rev,
          'original': target.content,
          'content': append ? '${target.content}\n\n$answer' : answer,
        })
        as Map<String, dynamic>,
  );
  controller.scheduleAutoSync();
  return updated;
}
