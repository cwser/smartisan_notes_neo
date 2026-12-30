import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../theme/smartisan_assets.dart';
import '../theme/smartisan_theme.dart';

class SmartisanOptionPill extends StatelessWidget {
  const SmartisanOptionPill({
    super.key,
    required this.label,
    required this.selected,
    required this.isDark,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = selected
        ? const Color(0xFF4E7FE8)
        : (isDark ? const Color(0xFF222022) : Colors.white);
    final fg = selected
        ? Colors.white
        : (isDark ? const Color(0xFFCFCFCF) : const Color(0xFF454A5C));
    final border = selected
        ? const Color(0xFF3E6ED2)
        : (isDark ? const Color(0xFF343234) : const Color(0xFFDADADA));

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 13),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: border, width: 0.7),
        ),
        child: Center(
          widthFactor: 1,
          child: Text(
            context.tr(label),
            style: TextStyle(fontSize: 13, color: fg, fontWeight: FontWeight.w500),
          ),
        ),
      ),
    );
  }
}

class SmartisanSettingsGroup extends StatelessWidget {
  const SmartisanSettingsGroup({super.key, required this.isDark, required this.children});

  final bool isDark;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        boxShadow: const [BoxShadow(color: Color(0x0D000000), offset: Offset(0, 1), blurRadius: 2)],
      ),
      child: Material(
        color: isDark ? const Color(0xFF1C1A1C) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: isDark ? const Color(0xFF2D2D2D) : const Color(0x1A000000),
            width: 0.67,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}

class SettingsNavRow extends StatelessWidget {
  const SettingsNavRow({
    super.key,
    required this.palette,
    required this.title,
    required this.onTap,
    this.status,
    this.statusColor,
    this.showDivider = true,
  });

  final SmartisanPalette palette;
  final String title;
  final String? status;
  final Color? statusColor;
  final VoidCallback onTap;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 60,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 12, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      context.tr(title),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: SmartisanMetrics.settingItemTextSize,
                        letterSpacing: 0,
                        height: 1.2,
                        leadingDistribution: TextLeadingDistribution.even,
                        color: palette.isDark ? palette.listTitle : const Color(0xCC000000),
                      ),
                    ),
                  ),
                  if (status != null)
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: (MediaQuery.sizeOf(context).width * .39).clamp(88.0, 265.0),
                      ),
                      child: Text(
                        context.tr(status!),
                        textAlign: TextAlign.right,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0,
                          height: 1.2,
                          leadingDistribution: TextLeadingDistribution.even,
                          color: statusColor ?? palette.settingsValueColor,
                        ),
                      ),
                    ),
                  Image(
                    image: SmartisanAssets.imageProvider(
                      'setting_item_arrow',
                      isDark: false,
                      scale: 3.0,
                    ),
                    width: 28,
                    height: 36,
                    color: palette.isDark ? const Color(0xFF7A7A7A) : null,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (showDivider)
          Container(
            height: 0.6,
            margin: const EdgeInsets.only(left: 16),
            color: palette.isDark ? const Color(0xFF2D2B2D) : const Color(0xFFEAEAEA),
          ),
      ],
    );
  }
}
