import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/strings.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_assets.dart';
import '../../theme/smartisan_theme.dart';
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
  var append = true;
  final approved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: dark ? const Color(0xFF1C1A1C) : const Color(0xFFF7F7F7),
    barrierColor: Colors.black.withValues(alpha: dark ? 0.56 : 0.34),
    sheetAnimationStyle: const AnimationStyle(
      duration: SmartisanMotion.bottomSheet,
      reverseDuration: SmartisanMotion.bottomSheet,
      curve: SmartisanMotion.decelerateExpo,
      reverseCurve: SmartisanMotion.decelerateQuint,
    ),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
    ),
    clipBehavior: Clip.antiAlias,
    constraints: BoxConstraints(
      maxWidth: 640,
      maxHeight: MediaQuery.sizeOf(context).height * .82,
    ),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) {
        final titleColor = dark ? const Color(0xFFA8A8A8) : const Color(0xFF666666);
        final accent = dark ? const Color(0xFFD1AF85) : p.titleBarColor;
        Widget modeBtn(bool isAppend, String label) {
          final active = append == isAppend;
          return Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.selectionClick();
                update(() => append = isAppend);
              },
              child: AnimatedContainer(
                duration: SmartisanMotion.listAdjust,
                curve: SmartisanMotion.decelerateQuint,
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: active ? accent : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  ctx.tr(label),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    color: active ? p.paperBg : p.listTitle,
                  ),
                ),
              ),
            ),
          );
        }

        return SafeArea(
          top: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: 48,
                decoration: BoxDecoration(
                  image: DecorationImage(
                    image: AssetImage(SmartisanAssets.path('dialog_title_bg', isDark: dark)),
                    fit: BoxFit.fill,
                  ),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 48),
                      child: Text(
                        target.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: titleColor,
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: IconButton(
                        tooltip: ctx.tr('关闭'),
                        icon: Image.asset(
                          'assets/ios/icon_navbar_close.png',
                          width: 28,
                          height: 28,
                          color: dark ? Colors.white54 : const Color(0xFF858585),
                        ),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: p.dividerDark),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: dark ? const Color(0xFF282628) : const Color(0xFFECE6DA),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: p.dividerDark, width: .6),
                  ),
                  child: Row(
                    children: [
                      modeBtn(true, '追加到末尾'),
                      modeBtn(false, '替换正文'),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
                  children: [
                    Text(
                      ctx.tr('原文'),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: p.quoteText,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      target.content,
                      style: TextStyle(
                        decoration: append ? null : TextDecoration.lineThrough,
                        decorationColor: p.warningRed,
                        color: append ? p.bodyText : p.warningRed,
                        fontSize: 14.5,
                        height: 1.55,
                      ),
                    ),
                    Divider(height: 28, color: p.dividerDark),
                    Text(
                      ctx.tr('新内容'),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: p.quoteText,
                      ),
                    ),
                    const SizedBox(height: 6),
                    SelectableText(
                      answer,
                      style: TextStyle(color: p.bodyText, fontSize: 14.5, height: 1.6),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: p.dividerDark),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      ctx.tr('原文将保留在时光机历史版本中'),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: p.timeText),
                    ),
                    const SizedBox(height: 10),
                    SmartisanLongButton(
                      isDark: dark,
                      primary: true,
                      label: append ? '确认追加' : '确认替换',
                      onTap: () => Navigator.pop(ctx, true),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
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
