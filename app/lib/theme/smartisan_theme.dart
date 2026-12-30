import 'package:flutter/material.dart';

enum AppThemePreference {
  system,
  light,
  dark;

  String get displayName {
    switch (this) {
      case AppThemePreference.system:
        return '跟随系统';
      case AppThemePreference.light:
        return '浅色';
      case AppThemePreference.dark:
        return '深色';
    }
  }

  static AppThemePreference fromApi(String? raw) {
    switch ((raw ?? '').toLowerCase()) {
      case 'light':
        return AppThemePreference.light;
      case 'dark':
        return AppThemePreference.dark;
      default:
        return AppThemePreference.system;
    }
  }
}

enum PaperStyle {
  light,
  classic,
  warm,
  vintage,
  dark,
  obsidian;

  String get apiName => name;

  String get displayName {
    switch (this) {
      case PaperStyle.light:
        return '浅';
      case PaperStyle.classic:
        return '默认';
      case PaperStyle.warm:
        return '深';
      case PaperStyle.vintage:
        return '最深';
      case PaperStyle.dark:
        return '暗夜';
      case PaperStyle.obsidian:
        return '纯黑';
    }
  }

  bool get isDark => this == PaperStyle.dark || this == PaperStyle.obsidian;

  String get headerAssetKey {
    switch (this) {
      case PaperStyle.light:
        return 'paper_light_header';
      case PaperStyle.warm:
        return 'paper_warm_header';
      case PaperStyle.vintage:
        return 'paper_vintage_header';
      default:
        return 'paper_classic_header';
    }
  }

  String get itemAssetKey {
    switch (this) {
      case PaperStyle.light:
        return 'paper_light_item';
      case PaperStyle.warm:
        return 'paper_warm_item';
      case PaperStyle.vintage:
        return 'paper_vintage_item';
      default:
        return 'paper_classic_item';
    }
  }

  String get footerAssetKey {
    switch (this) {
      case PaperStyle.light:
        return 'paper_light_footer';
      case PaperStyle.warm:
        return 'paper_warm_footer';
      case PaperStyle.vintage:
        return 'paper_vintage_footer';
      default:
        return 'paper_classic_footer';
    }
  }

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

enum EditorFormatMode {
  plain,
  richText,
  markdown,
  checklist,
  outline;

  String get displayName {
    switch (this) {
      case EditorFormatMode.plain:
        return '无';
      case EditorFormatMode.richText:
        return '富文本模式';
      case EditorFormatMode.markdown:
        return 'Markdown 模式';
      case EditorFormatMode.checklist:
        return '清单模式';
      case EditorFormatMode.outline:
        return '大纲模式';
    }
  }

  static EditorFormatMode fromApi(String? raw) {
    switch ((raw ?? '').toLowerCase()) {
      case 'plain':
        return EditorFormatMode.plain;
      case 'markdown':
        return EditorFormatMode.markdown;
      case 'checklist':
        return EditorFormatMode.checklist;
      case 'outline':
        return EditorFormatMode.outline;
      default:
        return EditorFormatMode.richText;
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
    required this.settingsBg,
    required this.settingsCardBg,
    required this.settingsBarBg,
    required this.titleBarColor,
    required this.titleBarText,
    required this.titleBarShadow,
    required this.deleteWoodBg,
    required this.listTitle,
    required this.bodyText,
    required this.quoteText,
    required this.timeText,
    required this.detailTimeText,
    required this.folderText,
    required this.cursorColor,
    required this.selectionBg,
    required this.dividerDark,
    required this.dividerLight,
    required this.markdownAccent,
    required this.markdownAccentPressed,
    required this.searchMatch,
    required this.favStar,
    required this.linkBlue,
    required this.warningRed,
    required this.successGreen,
    required this.pullRefreshText,
  });

  final bool isDark;
  final Color windowBg;
  final Color paperBg;
  final Color cardBg;
  final Color surfaceElevated;
  final Color settingsBg;
  final Color settingsCardBg;
  final Color settingsBarBg;
  final Color titleBarColor;
  final Color titleBarText;
  final Color titleBarShadow;
  final Color deleteWoodBg;
  final Color listTitle;
  final Color bodyText;
  final Color quoteText;
  final Color timeText;
  final Color detailTimeText;
  final Color folderText;
  final Color cursorColor;
  final Color selectionBg;
  final Color dividerDark;
  final Color dividerLight;
  final Color markdownAccent;
  final Color markdownAccentPressed;
  final Color searchMatch;
  final Color favStar;
  final Color linkBlue;

  static Color actionBlueFor(bool dark) => dark ? const Color(0xFF6B9DFF) : const Color(0xFF3965CC);
  Color get actionBlue => actionBlueFor(isDark);
  Color get settingsValueColor => isDark ? const Color(0xFF696969) : actionBlue;
  Color get activeSyncColor => isDark ? const Color(0xFF4274D6) : actionBlue;
  Color get inactiveSyncColor => isDark ? const Color(0x4DCFCFCF) : const Color(0x66000000);
  final Color warningRed;
  final Color successGreen;
  final Color pullRefreshText;

  static SmartisanPalette resolve({
    required bool isDark,
    PaperStyle paperStyle = PaperStyle.classic,
  }) {
    if (isDark) {
      return const SmartisanPalette(
        isDark: true,
        windowBg: Color(0xFF121112),
        paperBg: Color(0xFF1C1A1C),
        cardBg: Color(0xFF211F21),
        surfaceElevated: Color(0xFF272527),
        settingsBg: Color(0xFF121112),
        settingsCardBg: Color(0xFF1E1C1E),
        settingsBarBg: Color(0xFF1C1A1C),
        titleBarColor: Color(0xFF201E20),
        titleBarText: Color(0xFFCFCFCF),
        titleBarShadow: Color(0xFF000000),
        deleteWoodBg: Color(0xFF4A2C1A),
        listTitle: Color(0xFFCFCFCF),
        bodyText: Color(0xFFCFCFCF),
        quoteText: Color(0xFFACACAC),
        timeText: Color(0xFF696969),
        detailTimeText: Color(0xFF696969),
        folderText: Color(0xFF828282),
        cursorColor: Color(0xFFEDEDED),
        selectionBg: Color(0xFF2E2B2E),
        dividerDark: Color(0xFF333133),
        dividerLight: Color(0x0DFFFFFF),
        markdownAccent: Color(0xFF98BF6F),
        markdownAccentPressed: Color(0xFF7FA854),
        searchMatch: Color(0xFFFF5D52),
        favStar: Color(0xFFFDB92A),
        linkBlue: Color(0xFF6B9DFF),
        warningRed: Color(0xFFFF5D52),
        successGreen: Color(0xFF79AD31),
        pullRefreshText: Color(0xFF727272),
      );
    }

    final Color paper = switch (paperStyle) {
      PaperStyle.light => const Color(0xFFFCFBF7),
      PaperStyle.warm => const Color(0xFFF7EEDD),
      PaperStyle.vintage => const Color(0xFFEBDEC9),
      _ => const Color(0xFFF9F5EC),
    };

    return SmartisanPalette(
      isDark: false,
      windowBg: const Color(0xFFF5E6C8),
      paperBg: paper,
      cardBg: const Color(0xFFFBF8F1),
      surfaceElevated: const Color(0xFFFAFAFA),
      settingsBg: const Color(0xFFE6E6E6),
      settingsCardBg: const Color(0xFFFFFFFF),
      settingsBarBg: const Color(0xFFF5F5F5),
      titleBarColor: const Color(0xFF786353),
      titleBarText: const Color(0xFFFFFFFF),
      titleBarShadow: const Color(0xFF453D3B),
      deleteWoodBg: const Color(0xFF613B24),
      listTitle: const Color(0xFF6E432F),
      bodyText: const Color(0xFF734F2C),
      quoteText: const Color(0xFF9E836C),
      timeText: const Color(0xFFB9A691),
      detailTimeText: const Color(0xFFB9A691),
      folderText: const Color(0xA85C3C2A),
      cursorColor: const Color(0xFFAB8A72),
      selectionBg: const Color(0x335C3C2A),
      dividerDark: const Color(0x185C3C2A),
      dividerLight: const Color(0x88FFFFFF),
      markdownAccent: const Color(0xFF95AC3E),
      markdownAccentPressed: const Color(0xFF7D9812),
      searchMatch: const Color(0xFFD16D62),
      favStar: const Color(0xFFFDB92A),
      linkBlue: const Color(0xFF295ACC),
      warningRed: const Color(0xFFCC3E39),
      successGreen: const Color(0xFF79AD31),
      pullRefreshText: const Color(0xFFB9A691),
    );
  }
}

class _SmartisanDecelerateCurve extends Curve {
  const _SmartisanDecelerateCurve(this.factor);

  final double factor;

  @override
  double transformInternal(double t) {
    final inv = 1.0 - t;
    double p = 1.0;
    final exp = (factor * 2).round();
    for (var i = 0; i < exp; i++) {
      p *= inv;
    }
    return 1.0 - p;
  }
}

class SmartisanMotion {
  static const Duration listAdjust = Duration(milliseconds: 200);
  static const Duration pageTransit = Duration(milliseconds: 300);
  static const Duration pageReverse = Duration(milliseconds: 280);
  static const Duration popupEnter = Duration(milliseconds: 150);
  static const Duration popupExit = Duration(milliseconds: 150);
  static const Duration bottomSheet = Duration(milliseconds: 300);
  static const Duration navTransit = Duration(milliseconds: 150);
  static const Duration slideReveal = Duration(milliseconds: 130);

  static const Curve pageCurve = _SmartisanDecelerateCurve(1.0);
  static const Curve decelerateExpo = _SmartisanDecelerateCurve(3.0);
  static const Curve decelerateQuint = _SmartisanDecelerateCurve(2.0);
}

class SmartisanMetrics {
  static const double titleBarHeight = 44.0;
  static const double detailHeaderHeight = 39.0;
  static const double quickInputBarHeight = 40.0;
  static const double rtfInputBarHeight = 49.0;
  static const double pullSyncHeaderHeight = 60.0;
  static const double detailPaddingLeft = 31.0;
  static const double detailPaddingRight = 9.0;
  static const double listTitleSize = 16.5;
  static const double detailBodySize = 16.0;
  static const double detailQuoteSize = 14.0;
  static const double detailCaptionSize = 14.5;
  static const double settingItemTextSize = 17.0;
}

ThemeData buildSmartisanThemeData(SmartisanPalette p, {double fontScale = 1.0}) {
  final base = p.isDark ? ThemeData.dark(useMaterial3: true) : ThemeData.light(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: p.windowBg,
    splashFactory: NoSplash.splashFactory,
    colorScheme: base.colorScheme.copyWith(
      primary: p.titleBarColor,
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
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 900),
      showDuration: const Duration(milliseconds: 2500),
      verticalOffset: 16,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      textStyle: TextStyle(
        color: p.isDark ? const Color(0xFFF3EFE8) : const Color(0xFFFAF6EE),
        fontSize: 12,
        height: 1.3,
      ),
      decoration: BoxDecoration(
        color: p.isDark ? const Color(0xEB2F2B28) : const Color(0xEB3B2C20),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: p.isDark ? const Color(0x33FFFFFF) : const Color(0x26000000),
          width: 0.5,
        ),
        boxShadow: const [
          BoxShadow(color: Color(0x2E000000), blurRadius: 8, offset: Offset(0, 3)),
        ],
      ),
    ),
    textTheme: base.textTheme.apply(
      bodyColor: p.bodyText,
      displayColor: p.listTitle,
      fontSizeFactor: fontScale,
    ),
  );
}
