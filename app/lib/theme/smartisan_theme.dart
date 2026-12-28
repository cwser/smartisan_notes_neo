import 'package:flutter/material.dart';

enum PaperStyle {
  classic,
  light,
  warm,
  vintage,
  dark,
  obsidian;

  String get apiName => name;

  String get displayName {
    switch (this) {
      case PaperStyle.classic:
        return '经典米黄';
      case PaperStyle.light:
        return '素雅宣白';
      case PaperStyle.warm:
        return '暖棕复古';
      case PaperStyle.vintage:
        return '羊皮旧纸';
      case PaperStyle.dark:
        return '暗夜石墨';
      case PaperStyle.obsidian:
        return '曜石纯黑';
    }
  }

  bool get isDark => this == PaperStyle.dark || this == PaperStyle.obsidian;

  static PaperStyle fromApi(String? raw) {
    switch ((raw ?? '').toLowerCase()) {
      case 'light':
        return PaperStyle.light;
      case 'warm':
        return PaperStyle.warm;
      case 'vintage':
        return PaperStyle.vintage;
      case 'dark':
        return PaperStyle.dark;
      case 'obsidian':
        return PaperStyle.obsidian;
      default:
        return PaperStyle.classic;
    }
  }
}

class SmartisanPalette {
  const SmartisanPalette({
    required this.isDark,
    required this.windowBg,
    required this.paperBg,
    required this.cardBg,
    required this.surfaceElevated,
    required this.titleBarTop,
    required this.titleBarBottom,
    required this.titleBarBorder,
    required this.titleBarText,
    required this.titleBarShadow,
    required this.deleteWoodBg,
    required this.listTitle,
    required this.bodyText,
    required this.quoteText,
    required this.timeText,
    required this.folderText,
    required this.cursorColor,
    required this.selectionBg,
    required this.dividerDark,
    required this.dividerLight,
    required this.markdownAccent,
    required this.markdownAccentPressed,
    required this.searchMatch,
    required this.favStar,
    required this.favStarMuted,
    required this.linkBlue,
    required this.warningRed,
    required this.successGreen,
    required this.grainStrength,
  });

  final bool isDark;
  final Color windowBg;
  final Color paperBg;
  final Color cardBg;
  final Color surfaceElevated;
  final Color titleBarTop;
  final Color titleBarBottom;
  final Color titleBarBorder;
  final Color titleBarText;
  final Color titleBarShadow;
  final Color deleteWoodBg;
  final Color listTitle;
  final Color bodyText;
  final Color quoteText;
  final Color timeText;
  final Color folderText;
  final Color cursorColor;
  final Color selectionBg;
  final Color dividerDark;
  final Color dividerLight;
  final Color markdownAccent;
  final Color markdownAccentPressed;
  final Color searchMatch;
  final Color favStar;
  final Color favStarMuted;
  final Color linkBlue;
  final Color warningRed;
  final Color successGreen;
  final double grainStrength;

  static SmartisanPalette forPaper(PaperStyle style) {
    if (style.isDark) {
      final isObsidian = style == PaperStyle.obsidian;
      return SmartisanPalette(
        isDark: true,
        windowBg: isObsidian ? const Color(0xFF121112) : const Color(0xFF1C1A1C),
        paperBg: isObsidian ? const Color(0xFF121112) : const Color(0xFF1C1A1C),
        cardBg: isObsidian ? const Color(0xFF191719) : const Color(0xFF232123),
        surfaceElevated: const Color(0xFF2B292B),
        titleBarTop: const Color(0xFF2A272A),
        titleBarBottom: const Color(0xFF1D1B1D),
        titleBarBorder: const Color(0xFF111011),
        titleBarText: const Color(0xFFCFCFCF),
        titleBarShadow: const Color(0xFF000000),
        deleteWoodBg: const Color(0xFF4A2C1A),
        listTitle: const Color(0xFFD8D5D2),
        bodyText: const Color(0xFFCFCFCF),
        quoteText: const Color(0xFF9C9895),
        timeText: const Color(0xFF727072),
        folderText: const Color(0xFF8A878A),
        cursorColor: const Color(0xFFEDEDED),
        selectionBg: const Color(0x44AB8A72),
        dividerDark: const Color(0xFF2E2C2E),
        dividerLight: const Color(0x14FFFFFF),
        markdownAccent: const Color(0xFF98BF6F),
        markdownAccentPressed: const Color(0xFF7FA854),
        searchMatch: const Color(0xFFE65C53),
        favStar: const Color(0xFFFDB92A),
        favStarMuted: const Color(0xFF4A474A),
        linkBlue: const Color(0xFF6B9DFF),
        warningRed: const Color(0xFFFF5D52),
        successGreen: const Color(0xFF79AD31),
        grainStrength: 0.022,
      );
    }

    final Color paper = switch (style) {
      PaperStyle.light => const Color(0xFFF7F3EB),
      PaperStyle.warm => const Color(0xFFF7EEDD),
      PaperStyle.vintage => const Color(0xFFEBDEC9),
      _ => const Color(0xFFF8F3E9),
    };

    final Color card = switch (style) {
      PaperStyle.light => const Color(0xFFFCFBF7),
      PaperStyle.warm => const Color(0xFFFAF3E6),
      PaperStyle.vintage => const Color(0xFFF2E7D5),
      _ => const Color(0xFFFBF8F1),
    };

    return SmartisanPalette(
      isDark: false,
      windowBg: paper,
      paperBg: paper,
      cardBg: card,
      surfaceElevated: const Color(0xFFFDFBF6),
      titleBarTop: const Color(0xFF846D5C),
      titleBarBottom: const Color(0xFF6D5849),
      titleBarBorder: const Color(0xFF514034),
      titleBarText: const Color(0xFFFFFFFF),
      titleBarShadow: const Color(0xFF453D3B),
      deleteWoodBg: const Color(0xFF613B24),
      listTitle: const Color(0xFF5C3C2A),
      bodyText: const Color(0xFF66523D),
      quoteText: const Color(0xFF9E836C),
      timeText: const Color(0x705C3C2A),
      folderText: const Color(0xA85C3C2A),
      cursorColor: const Color(0xFFAB8A72),
      selectionBg: const Color(0x335C3C2A),
      dividerDark: const Color(0x185C3C2A),
      dividerLight: const Color(0x88FFFFFF),
      markdownAccent: const Color(0xFF95AC3E),
      markdownAccentPressed: const Color(0xFF7D9812),
      searchMatch: const Color(0xFFE65C53),
      favStar: const Color(0xFFFDB92A),
      favStarMuted: const Color(0xFFDBCFC0),
      linkBlue: const Color(0xFF5C89F2),
      warningRed: const Color(0xFFCC3E39),
      successGreen: const Color(0xFF79AD31),
      grainStrength: 0.028,
    );
  }
}

class SmartisanMotion {
  static const Duration listAdjust = Duration(milliseconds: 200);
  static const Duration pageTransit3D = Duration(milliseconds: 300);
  static const Duration bottomSheet = Duration(milliseconds: 160);
  static const Duration navTransit = Duration(milliseconds: 150);
  static const Duration quickTap = Duration(milliseconds: 90);

  static const Curve decelerateExpo = Cubic(0.16, 1.0, 0.3, 1.0);
  static const Curve decelerateQuint = Cubic(0.22, 1.0, 0.36, 1.0);
  static const Curve fastOutSlowIn = Curves.fastOutSlowIn;
}

class SmartisanMetrics {
  static const double titleBarHeight = 50.0;
  static const double detailPaddingLeft = 28.0;
  static const double detailPaddingRight = 20.0;
  static const double listTitleSize = 16.5;
  static const double detailTitleSize = 20.0;
  static const double detailBodySize = 16.0;
  static const double detailQuoteSize = 14.5;
  static const double detailCaptionSize = 14.0;
}

ThemeData buildSmartisanThemeData(SmartisanPalette p, {double fontScale = 1.0}) {
  final base = p.isDark ? ThemeData.dark(useMaterial3: true) : ThemeData.light(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: p.windowBg,
    colorScheme: base.colorScheme.copyWith(
      primary: p.titleBarBottom,
      secondary: p.markdownAccent,
      surface: p.surfaceElevated,
      error: p.warningRed,
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: p.cursorColor,
      selectionColor: p.selectionBg,
      selectionHandleColor: p.cursorColor,
    ),
    dividerColor: p.dividerDark,
    textTheme: base.textTheme.apply(
      bodyColor: p.bodyText,
      displayColor: p.listTitle,
      fontSizeFactor: fontScale,
    ),
  );
}
