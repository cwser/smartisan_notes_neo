import 'package:flutter/material.dart';

import '../models/models.dart';
import '../theme/smartisan_theme.dart';

class NoteSearchResult extends StatelessWidget {
  const NoteSearchResult({
    super.key,
    required this.note,
    required this.snippet,
    required this.palette,
  });
  final NoteSummaryModel note;
  final String snippet;
  final SmartisanPalette palette;

  @override
  Widget build(BuildContext context) {
    final marked = RegExp(r'【([^【】]+)】').firstMatch(snippet);
    final term = marked?.group(1) ?? '';
    final offset = term.isEmpty ? -1 : note.title.indexOf(term);
    final inTitle = offset >= 0;
    final detail = inTitle || snippet.isEmpty ? note.excerpt : snippet;
    Widget line(String value, TextStyle style, {int? start, int? end}) {
      if (start == null || end == null) {
        return Text(value, style: style, maxLines: 1, overflow: TextOverflow.ellipsis);
      }
      return Text.rich(
        TextSpan(
          children: [
            TextSpan(text: value.substring(0, start)),
            TextSpan(
              text: term,
              style: TextStyle(color: palette.searchMatch, fontWeight: FontWeight.w600),
            ),
            TextSpan(text: value.substring(end)),
          ],
        ),
        style: style,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        line(
          note.title,
          TextStyle(
            color: palette.listTitle,
            fontSize: 15.5,
            fontWeight: FontWeight.w500,
            height: 1.1,
          ),
          start: inTitle ? offset : null,
          end: inTitle ? offset + term.length : null,
        ),
        if (detail.isNotEmpty) ...[
          const SizedBox(height: 2),
          line(
            detail,
            TextStyle(color: palette.quoteText, fontSize: 12, height: 1.1),
            start: inTitle ? null : marked?.start,
            end: inTitle ? null : marked?.end,
          ),
        ],
      ],
    );
  }
}
