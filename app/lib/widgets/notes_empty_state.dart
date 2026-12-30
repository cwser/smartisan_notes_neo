import 'package:flutter/material.dart';

import '../theme/smartisan_assets.dart';

class NotesEmptyState extends StatelessWidget {
  const NotesEmptyState({super.key, required this.isDark, required this.title, this.subtitle});

  final bool isDark;
  final String title;
  final String? subtitle;

  static TextStyle textStyle(bool isDark) {
    final color = isDark ? const Color(0xFF777777) : const Color(0xFFC4A47C);
    return TextStyle(color: color, fontSize: 15, height: 1.4, fontWeight: FontWeight.w500);
  }

  @override
  Widget build(BuildContext context) {
    final style = textStyle(isDark);
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 42),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image(
              image: SmartisanAssets.imageProvider('note_empty', isDark: isDark, scale: 3),
              width: 139,
              height: 147,
            ),
            const SizedBox(height: 8),
            Text(title, textAlign: TextAlign.center, style: style),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(subtitle!, textAlign: TextAlign.center, style: style),
            ],
          ],
        ),
      ),
    );
  }
}
