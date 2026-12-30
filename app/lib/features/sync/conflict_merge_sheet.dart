import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/strings.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_assets.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_dialogs.dart';

/// Detect whether [note] has a sync conflict sibling in [allNotes].
NoteSummaryModel? findConflictSibling(NoteDetailModel note, List<NoteSummaryModel> allNotes) {
  final title = note.title.trim();
  if (title.isEmpty) return null;
  const markers = [' (冲突副本', '（冲突副本', ' (Conflict'];
  for (final marker in markers) {
    final idx = title.indexOf(marker);
    if (idx > 0) {
      final base = title.substring(0, idx).trim();
      for (final other in allNotes) {
        if (other.id != note.id &&
            !other.isLocked &&
            other.deletedAt == null &&
            other.title.trim() == base) {
          return other;
        }
      }
    }
  }
  for (final other in allNotes) {
    if (other.id == note.id || other.isLocked || other.deletedAt != null) continue;
    for (final marker in markers) {
      if (other.title.startsWith('$title$marker') || other.title.startsWith('$title $marker'.trim())) {
        return other;
      }
    }
  }
  return null;
}

class ConflictMergeResult {
  const ConflictMergeResult({
    required this.mergedContent,
    required this.deletePartner,
  });

  final String mergedContent;
  final bool deletePartner;
}

Future<ConflictMergeResult?> showConflictMergeSheet(
  BuildContext context, {
  required AppController controller,
  required SmartisanPalette palette,
  required NoteDetailModel currentNote,
  required NoteDetailModel partnerNote,
}) async {
  DiffHunkModel? diff;
  try {
    diff = await controller.core.computeDiff(partnerNote.content, currentNote.content);
  } catch (_) {
    diff = null;
  }
  if (!context.mounted) return null;
  var deletePartner = true;
  return showModalBottomSheet<ConflictMergeResult>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: palette.isDark ? const Color(0xFF1C1A1C) : const Color(0xFFF7F7F7),
    barrierColor: Colors.black.withValues(alpha: palette.isDark ? 0.56 : 0.34),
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
      maxWidth: 680,
      maxHeight: MediaQuery.sizeOf(context).height * .85,
    ),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final p = palette;
        final isDark = p.isDark;
        final titleColor = isDark ? const Color(0xFFA8A8A8) : const Color(0xFF666666);
        final addBg = p.isDark ? const Color(0x3347A65E) : const Color(0x283A8F4E);
        final delBg = p.isDark ? const Color(0x33CC4B4B) : const Color(0x24C73A3A);
        return SafeArea(
          top: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: 48,
                decoration: BoxDecoration(
                  image: DecorationImage(
                    image: AssetImage(SmartisanAssets.path('dialog_title_bg', isDark: isDark)),
                    fit: BoxFit.fill,
                  ),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Text(
                      ctx.tr('同步冲突对比合并'),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: titleColor,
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
                          color: isDark ? Colors.white54 : const Color(0xFF858585),
                        ),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                child: Text(
                  '${currentNote.title}  ↔  ${partnerNote.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: p.quoteText),
                ),
              ),
              if (diff != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                  child: Row(
                    children: [
                      Text(
                        '+${diff.added} ${ctx.tr("行新增")}   -${diff.removed} ${ctx.tr("行差异")}',
                        style: TextStyle(fontSize: 12.5, color: p.quoteText),
                      ),
                    ],
                  ),
                ),
              Divider(height: 1, color: p.dividerDark),
              Expanded(
                child: diff == null
                    ? SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: Text(partnerNote.content, style: TextStyle(color: p.bodyText)),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        itemCount: diff.lines.length,
                        itemBuilder: (_, i) {
                          final line = diff!.lines[i];
                          final bg = switch (line.tag) {
                            'insert' => addBg,
                            'delete' => delBg,
                            _ => Colors.transparent,
                          };
                          final prefix = switch (line.tag) {
                            'insert' => '+ ',
                            'delete' => '- ',
                            _ => '  ',
                          };
                          return Container(
                            color: bg,
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
                            child: Text(
                              '$prefix${line.content}',
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 13,
                                height: 1.45,
                                color: p.bodyText,
                              ),
                            ),
                          );
                        },
                      ),
              ),
              Divider(height: 1, color: p.dividerDark),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Row(
                  children: [
                    SmartisanSwitch(
                      isDark: p.isDark,
                      value: deletePartner,
                      onChanged: (v) => setState(() => deletePartner = v),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        ctx.tr('合并完成后将另一份冲突副本移入回收站'),
                        style: TextStyle(fontSize: 13, color: p.quoteText),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: SmartisanLongButton(
                            isDark: isDark,
                            primary: false,
                            label: '保留当前版本',
                            onTap: () {
                              HapticFeedback.selectionClick();
                              Navigator.pop(
                                ctx,
                                ConflictMergeResult(
                                  mergedContent: currentNote.content,
                                  deletePartner: deletePartner,
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: SmartisanLongButton(
                            isDark: isDark,
                            primary: false,
                            label: '采用另一版本',
                            onTap: () {
                              HapticFeedback.selectionClick();
                              Navigator.pop(
                                ctx,
                                ConflictMergeResult(
                                  mergedContent: partnerNote.content,
                                  deletePartner: deletePartner,
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SmartisanLongButton(
                      isDark: isDark,
                      primary: true,
                      label: '合并保留两边内容',
                      onTap: () {
                        HapticFeedback.selectionClick();
                        final combined =
                            '${currentNote.content.trimRight()}\n\n---\n\n${partnerNote.content.trim()}';
                        Navigator.pop(
                          ctx,
                          ConflictMergeResult(
                            mergedContent: combined,
                            deletePartner: deletePartner,
                          ),
                        );
                      },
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
}
