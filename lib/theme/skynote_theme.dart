import 'package:material_ui/material_ui.dart';

/// Exact physical & logical (pt / dp) specifications for supported iPad and Galaxy Tab devices.
enum TabletSpec {
  nativeFull(
    id: 'native',
    label: '현재 화면 (전체)',
    shortLabel: 'Native',
    brand: 'System',
    inches: 0,
    portraitWidth: 0,
    portraitHeight: 0,
    aspectLabel: 'Auto',
  ),
  ipadMini83(
    id: 'ipad_mini_8_3',
    label: 'iPad mini (8.3")',
    shortLabel: 'iPad mini 8.3"',
    brand: 'Apple',
    inches: 8.3,
    portraitWidth: 744,
    portraitHeight: 1133,
    aspectLabel: '3:2 (pt)',
  ),
  ipadPro11(
    id: 'ipad_pro_11',
    label: 'iPad Air / Pro 11"',
    shortLabel: 'iPad 11"',
    brand: 'Apple',
    inches: 11.0,
    portraitWidth: 834,
    portraitHeight: 1210,
    aspectLabel: '4:3 (pt)',
  ),
  ipadPro13(
    id: 'ipad_pro_13',
    label: 'iPad Pro 13" (M4)',
    shortLabel: 'iPad 13"',
    brand: 'Apple',
    inches: 13.0,
    portraitWidth: 1032,
    portraitHeight: 1376,
    aspectLabel: '4:3 (pt)',
  ),
  galaxyTabS9(
    id: 'galaxy_tab_s9',
    label: 'Galaxy Tab S9 (11.0")',
    shortLabel: 'Tab S9 11"',
    brand: 'Samsung',
    inches: 11.0,
    portraitWidth: 800,
    portraitHeight: 1280,
    aspectLabel: '16:10 (dp)',
  ),
  galaxyTabS9Plus(
    id: 'galaxy_tab_s9_plus',
    label: 'Galaxy Tab S9+ / S10+ (12.4")',
    shortLabel: 'Tab S9+ 12.4"',
    brand: 'Samsung',
    inches: 12.4,
    portraitWidth: 876,
    portraitHeight: 1400,
    aspectLabel: '16:10 (dp)',
  ),
  galaxyTabS9Ultra(
    id: 'galaxy_tab_s9_ultra',
    label: 'Galaxy Tab S9 / S10 Ultra (14.6")',
    shortLabel: 'Tab Ultra 14.6"',
    brand: 'Samsung',
    inches: 14.6,
    portraitWidth: 924,
    portraitHeight: 1480,
    aspectLabel: '16:10 (dp)',
  );

  const TabletSpec({
    required this.id,
    required this.label,
    required this.shortLabel,
    required this.brand,
    required this.inches,
    required this.portraitWidth,
    required this.portraitHeight,
    required this.aspectLabel,
  });

  final String id;
  final String label;
  final String shortLabel;
  final String brand;
  final double inches;
  final double portraitWidth;
  final double portraitHeight;
  final String aspectLabel;

  Size logicalSize({required bool landscape}) {
    if (this == TabletSpec.nativeFull) return Size.zero;
    return landscape
        ? Size(portraitHeight, portraitWidth)
        : Size(portraitWidth, portraitHeight);
  }
}

enum LayoutTier {
  compact, // < 820 dp/pt (iPad mini portrait, Tab S9 portrait)
  medium, // 820 - 1023 dp/pt (iPad 11" portrait, Tab S9+/Ultra portrait)
  expanded, // 1024 - 1349 dp/pt (iPad 13", iPad 11" landscape, Tab S9 landscape)
  ultra, // >= 1350 dp/pt (iPad 13" landscape, Tab S9+/Ultra landscape)
}

class TabletLayoutMetrics {
  const TabletLayoutMetrics({
    required this.size,
    required this.tier,
    required this.isWide16x10,
    required this.isLandscape,
  });

  final Size size;
  final LayoutTier tier;
  final bool isWide16x10;
  final bool isLandscape;

  factory TabletLayoutMetrics.fromSize(Size size) {
    final w = size.width;
    final h = size.height;
    final landscape = w >= h;
    final longSide = landscape ? w : h;
    final shortSide = landscape ? h : w;
    final ratio = shortSide > 0 ? longSide / shortSide : 1.33;
    final isWide = ratio >= 1.52; // 16:10 Galaxy Tab vs 4:3 iPad

    final LayoutTier tier;
    if (w >= 1350) {
      tier = LayoutTier.ultra;
    } else if (w >= 1024) {
      tier = LayoutTier.expanded;
    } else if (w >= 820) {
      tier = LayoutTier.medium;
    } else {
      tier = LayoutTier.compact;
    }

    return TabletLayoutMetrics(
      size: size,
      tier: tier,
      isWide16x10: isWide,
      isLandscape: landscape,
    );
  }

  bool get showPersistentThumbnailRail => tier == LayoutTier.ultra;
  bool get showDockedCopilotPanel =>
      tier == LayoutTier.expanded || tier == LayoutTier.ultra;
  double get copilotPanelWidth => tier == LayoutTier.ultra ? 340 : 300;
  double get libraryRailWidth =>
      tier == LayoutTier.compact ? 0 : (tier == LayoutTier.medium ? 220 : 256);
  int get libraryGridColumns {
    switch (tier) {
      case LayoutTier.compact:
        return 2;
      case LayoutTier.medium:
        return 3;
      case LayoutTier.expanded:
        return isWide16x10 ? 4 : 3;
      case LayoutTier.ultra:
        return 4;
    }
  }
}

class HandwritingPreset {
  const HandwritingPreset({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.sampleText,
    required this.defaultSlantDeg,
    required this.defaultLetterSpacing,
    required this.defaultFontSizeScale,
    required this.isCustomProfile,
  });

  final String id;
  final String name;
  final String subtitle;
  final String sampleText;
  final double defaultSlantDeg;
  final double defaultLetterSpacing;
  final double defaultFontSizeScale;
  final bool isCustomProfile;

  static const List<HandwritingPreset> presets = [
    HandwritingPreset(
      id: 'my_handwriting',
      name: '내 필기체 (AI 맞춤)',
      subtitle: '캘리브레이션된 나의 기울기·자간·획 굵기 반영',
      sampleText: '핵심: 학습률(α)이 너무 크면 발산 주의!',
      defaultSlantDeg: -3.5,
      defaultLetterSpacing: 0.4,
      defaultFontSizeScale: 1.05,
      isCustomProfile: true,
    ),
    HandwritingPreset(
      id: 'neat_student',
      name: '정갈한 대학생 노트체',
      subtitle: '복습 가독성이 가장 뛰어난 또박또박 손글씨',
      sampleText: '시험 출제 포인트 → 수렴 조건 2가지 비교',
      defaultSlantDeg: -1.5,
      defaultLetterSpacing: 0.3,
      defaultFontSizeScale: 1.08,
      isCustomProfile: false,
    ),
    HandwritingPreset(
      id: 'soft_pen',
      name: '부드러운 만년필체',
      subtitle: '자연스러운 필기 흐름이 살아있는 감성 손글씨',
      sampleText: 'Convex 함수에서는 Local Min = Global Min',
      defaultSlantDeg: -5.0,
      defaultLetterSpacing: 0.2,
      defaultFontSizeScale: 1.22,
      isCustomProfile: false,
    ),
    HandwritingPreset(
      id: 'sharp_pencil',
      name: '샤프 요약 필기체',
      subtitle: '여백에 촘촘하게 적기 좋은 경쾌한 손글씨',
      sampleText: '※ 예외: 안장점(Saddle Point)에서 기울기 0',
      defaultSlantDeg: -2.0,
      defaultLetterSpacing: 0.1,
      defaultFontSizeScale: 1.0,
      isCustomProfile: false,
    ),
    HandwritingPreset(
      id: 'clean_gothic_hand',
      name: '깔끔한 반듯 손글씨',
      subtitle: '수식·영어 혼용 강의에 최적화된 고가독성 스타일',
      sampleText: 'θ ← θ - α · ∇J(θ)  (반복 갱신식)',
      defaultSlantDeg: 0.0,
      defaultLetterSpacing: 0.2,
      defaultFontSizeScale: 0.96,
      isCustomProfile: false,
    ),
  ];

  static HandwritingPreset byId(String id) {
    return presets.firstWhere(
      (p) => p.id == id,
      orElse: () => presets.first,
    );
  }
}

class SkyNoteColors {
  static const Color paperLight = Color(0xFFFAF9F6);
  static const Color surfaceLight = Color(0xFFFFFFFF);
  static const Color chromeLight = Color(0xFFF2F1EC);
  static const Color inkPrimaryLight = Color(0xFF1E2430);
  static const Color inkSecondaryLight = Color(0xFF5B6475);

  static const Color paperDark = Color(0xFF17191E);
  static const Color surfaceDark = Color(0xFF1F222A);
  static const Color chromeDark = Color(0xFF121418);
  static const Color inkPrimaryDark = Color(0xFFECEFF4);

  static const Color ghostIndigo = Color(0xFF4F46E5);
  static const Color ghostSurfaceLight = Color(0xFFEEF2FF);
  static const Color ghostSurfaceDark = Color(0xFF232544);

  static const Color examAmber = Color(0xFFD97706);
  static const Color examSurfaceLight = Color(0xFFFEF3C7);
  static const Color recordingRed = Color(0xFFDC2626);
  static const Color successEmerald = Color(0xFF059669);

  static const List<Color> penPalette = [
    Color(0xFF1E2430), // Deep Charcoal Ink
    Color(0xFF1D4ED8), // Cobalt Pen Blue
    Color(0xFFDC2626), // Exam Crimson Red
    Color(0xFF059669), // Emerald Green
    Color(0xFF7C3AED), // Violet
    Color(0xFFD97706), // Warm Amber
    Color(0xFF0F766E), // Deep Teal
  ];

  static const Map<String, List<Color>> colorCollections = {
    '기본 필기': [
      Color(0xFF1E2430),
      Color(0xFF1D4ED8),
      Color(0xFFDC2626),
      Color(0xFF059669),
      Color(0xFF7C3AED),
      Color(0xFFD97706),
      Color(0xFF0F766E),
      Color(0xFF64748B),
    ],
    '만화 · 일러스트': [
      Color(0xFF0B0D12), // Sumi India Black
      Color(0xFF3F2E21), // Sepia Manga Ink
      Color(0xFF1E3A5F), // Prussian Lineart Blue
      Color(0xFF9F1239), // Crimson Accent
      Color(0xFF0E7490), // Non-Photo Draft Cyan
      Color(0xFFB45309), // Ochre Sketch
      Color(0xFF4C1D95), // Shadow Indigo
      Color(0xFFFFFFFF), // Pure White Highlight
    ],
    '파스텔 감성': [
      Color(0xFFF472B6),
      Color(0xFFA78BFA),
      Color(0xFF60A5FA),
      Color(0xFF34D399),
      Color(0xFFFBBF24),
      Color(0xFFFB923C),
      Color(0xFF94A3B8),
      Color(0xFFF9A8D4),
    ],
    '네온 · 다크': [
      Color(0xFF38BDF8),
      Color(0xFF4ADE80),
      Color(0xFFFACC15),
      Color(0xFFF43F5E),
      Color(0xFFC084FC),
      Color(0xFF2DD4BF),
      Color(0xFFFB7185),
      Color(0xFFF8FAFC),
    ],
  };

  static const List<Color> highlighterPalette = [
    Color(0xFFFDE047), // Classic Yellow
    Color(0xFF86EFAC), // Mint Green
    Color(0xFF93C5FD), // Sky Blue
    Color(0xFFF9A8D4), // Rose Pink
    Color(0xFFFDBA74), // Peach Orange
    Color(0xFFC4B5FD), // Soft Lavender
    Color(0xFF5EEAD4), // Aqua Teal
  ];
}

class SkyNoteTheme {
  static TextStyle handwritingTextStyle({
    required String presetId,
    required Color color,
    required double fontSize,
    double? customLetterSpacing,
    FontWeight fontWeight = FontWeight.w500,
  }) {
    final preset = HandwritingPreset.byId(presetId);
    final scaled = fontSize * preset.defaultFontSizeScale;
    final spacing = customLetterSpacing ?? preset.defaultLetterSpacing;

    final String fontFamily;
    final double lineHeight;
    switch (preset.id) {
      case 'my_handwriting':
        fontFamily = 'Gaegu';
        lineHeight = 1.28;
        break;
      case 'neat_student':
        fontFamily = 'HiMelody';
        lineHeight = 1.26;
        break;
      case 'soft_pen':
        fontFamily = 'NanumPenScript';
        lineHeight = 1.20;
        break;
      case 'sharp_pencil':
        fontFamily = 'PoorStory';
        lineHeight = 1.28;
        break;
      case 'clean_gothic_hand':
      default:
        fontFamily = 'GowunDodum';
        lineHeight = 1.32;
        break;
    }

    return TextStyle(
      fontFamily: fontFamily,
      color: color,
      fontSize: scaled,
      letterSpacing: spacing,
      height: lineHeight,
      fontWeight: fontWeight,
    );
  }

  static ThemeData light() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      fontFamily: 'GowunDodum',
      colorScheme: ColorScheme.fromSeed(
        seedColor: SkyNoteColors.ghostIndigo,
        brightness: Brightness.light,
        surface: SkyNoteColors.surfaceLight,
      ),
      scaffoldBackgroundColor: SkyNoteColors.chromeLight,
    );
    return base.copyWith(
      textTheme: _safeUiTextTheme(base.textTheme, SkyNoteColors.inkPrimaryLight),
      cardTheme: CardThemeData(
        color: SkyNoteColors.surfaceLight,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: Colors.black.withValues(alpha: 0.08)),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: SkyNoteColors.surfaceLight,
        foregroundColor: SkyNoteColors.inkPrimaryLight,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
    );
  }

  static ThemeData dark() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: 'GowunDodum',
      colorScheme: ColorScheme.fromSeed(
        seedColor: SkyNoteColors.ghostIndigo,
        brightness: Brightness.dark,
        surface: SkyNoteColors.surfaceDark,
      ),
      scaffoldBackgroundColor: SkyNoteColors.chromeDark,
    );
    return base.copyWith(
      textTheme: _safeUiTextTheme(base.textTheme, SkyNoteColors.inkPrimaryDark),
      cardTheme: CardThemeData(
        color: SkyNoteColors.surfaceDark,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.09)),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: SkyNoteColors.surfaceDark,
        foregroundColor: SkyNoteColors.inkPrimaryDark,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
    );
  }

  static TextTheme _safeUiTextTheme(TextTheme base, Color textColor) {
    return base.apply(bodyColor: textColor, displayColor: textColor);
  }
}
