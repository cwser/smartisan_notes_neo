import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/strings.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_assets.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/settings_controls.dart';

Future<String?> showTagsBrowserSheet(
  BuildContext context,
  AppController controller,
  SmartisanPalette palette,
) async {
  List<TagCountModel> tags = const [];
  try {
    tags = await controller.core.listTags();
  } catch (_) {}
  if (!context.mounted) return null;
  final isDark = palette.isDark;
  return showModalBottomSheet<String>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: isDark ? const Color(0xFF1C1A1C) : const Color(0xFFF7F7F7),
    barrierColor: Colors.black.withValues(alpha: isDark ? 0.56 : 0.34),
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
      maxWidth: 540,
      maxHeight: MediaQuery.sizeOf(context).height * .65,
    ),
    builder: (ctx) {
      final p = palette;
      final titleColor = isDark ? const Color(0xFFA8A8A8) : const Color(0xFF666666);
      final divider = isDark ? const Color(0xFF2E2C2E) : const Color(0x14000000);
      return SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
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
                    ctx.tr('标签浏览'),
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
                      onPressed: () => Navigator.pop(ctx),
                      icon: Image.asset(
                        'assets/ios/icon_navbar_close.png',
                        width: 28,
                        height: 28,
                        color: isDark ? Colors.white54 : const Color(0xFF858585),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(height: 0.7, color: divider),
            if (tags.isEmpty)
              Padding(
                padding: const EdgeInsets.all(28),
                child: Center(
                  child: Text(
                    ctx.tr('暂无标签（在便签正文中输入 #标签 即可自动归类）'),
                    style: TextStyle(color: p.timeText, fontSize: 14),
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            else
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final t in tags)
                        SmartisanOptionPill(
                          label: '#${t.tag}  ${t.count}',
                          selected: controller.scopeKind == ActiveScopeKind.tag &&
                              controller.activeTag == t.tag,
                          isDark: isDark,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            Navigator.pop(ctx, t.tag);
                          },
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}
