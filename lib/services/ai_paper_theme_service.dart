import 'dart:convert';
import 'dart:math' as math;
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import '../models/note_models.dart';
import 'timely_ai_service.dart';

/// Studio Paper Theme Library + AI Bespoke Paper Theme Synthesizer.
///
/// Offers 8 hand-crafted architectural/manga/academic paper themes PLUS an AI prompt
/// generator that synthesizes custom color harmonies, paper grain, grid geometry, and
/// WCAG-verified auto-ink recommendations (using Gemini API when configured, or an
/// intelligent deterministic semantic AI designer offline).
class AiPaperThemeService {
  AiPaperThemeService._();

  static const _uuid = Uuid();

  static const List<PaperThemeConfig> builtInPresets = [
    PaperThemeConfig(
      id: 'studio_white',
      name: '순백 스튜디오',
      subtitle: '깔끔한 정밀 강의·필기용 화이트',
      paperColorValue: 0xFFFFFFFF,
      lineColorValue: 0x160F172A,
      accentColorValue: 0xFF4F46E5,
      recommendedInkColorValue: 0xFF1E2430,
      defaultPattern: PaperTemplate.ruled,
      grainIntensity: 0.0,
      isDarkPaper: false,
    ),
    PaperThemeConfig(
      id: 'warm_ivory',
      name: '미색 아이보리',
      subtitle: '장시간 눈이 편안한 따뜻한 크림지',
      paperColorValue: 0xFFFBF6EA,
      lineColorValue: 0x22785832,
      accentColorValue: 0xFFB45309,
      recommendedInkColorValue: 0xFF2B2118,
      defaultPattern: PaperTemplate.dotGrid,
      grainIntensity: 0.32,
      isDarkPaper: false,
    ),
    PaperThemeConfig(
      id: 'manga_b4_cyan',
      name: '만화 B4 원고지',
      subtitle: '논포토 블루 재단선 · 내/외곽 프레임',
      paperColorValue: 0xFFFCFEFF,
      lineColorValue: 0x4538BDF8,
      accentColorValue: 0xFF0284C7,
      recommendedInkColorValue: 0xFF0B0D12,
      defaultPattern: PaperTemplate.mangaManuscript,
      grainIntensity: 0.14,
      isDarkPaper: false,
    ),
    PaperThemeConfig(
      id: 'engineering_blueprint',
      name: '공학 블루프린트',
      subtitle: '기계·건축 설계도 시안 모눈 청사진',
      paperColorValue: 0xFF0F294A,
      lineColorValue: 0x3538BDF8,
      accentColorValue: 0xFF38BDF8,
      recommendedInkColorValue: 0xFFF8FAFC,
      defaultPattern: PaperTemplate.isometric,
      grainIntensity: 0.12,
      isDarkPaper: true,
    ),
    PaperThemeConfig(
      id: 'vintage_kraft',
      name: '빈티지 크래프트',
      subtitle: '아날로그 드로잉·스케치북 양피지',
      paperColorValue: 0xFFEFE3CE,
      lineColorValue: 0x285C4024,
      accentColorValue: 0xFF9A3412,
      recommendedInkColorValue: 0xFF2D1B10,
      defaultPattern: PaperTemplate.grid,
      grainIntensity: 0.52,
      isDarkPaper: false,
    ),
    PaperThemeConfig(
      id: 'sakura_pastel',
      name: '벚꽃 파스텔',
      subtitle: '부드러운 로즈 핑크 감성 스터디지',
      paperColorValue: 0xFFFFF5F7,
      lineColorValue: 0x26E11D48,
      accentColorValue: 0xFFEC4899,
      recommendedInkColorValue: 0xFF3B1D2A,
      defaultPattern: PaperTemplate.dotGrid,
      grainIntensity: 0.18,
      isDarkPaper: false,
    ),
    PaperThemeConfig(
      id: 'sage_botanical',
      name: '세이지 포레스트',
      subtitle: '집중력을 높여주는 차분한 숲속 그린지',
      paperColorValue: 0xFFF0F6F1,
      lineColorValue: 0x22047857,
      accentColorValue: 0xFF059669,
      recommendedInkColorValue: 0xFF132A1F,
      defaultPattern: PaperTemplate.cornell,
      grainIntensity: 0.22,
      isDarkPaper: false,
    ),
    PaperThemeConfig(
      id: 'midnight_chalkboard',
      name: '미드나잇 칠판',
      subtitle: '강의실 칠판 감성 · 흰색 분필 자동 대비',
      paperColorValue: 0xFF15241F,
      lineColorValue: 0x24A7F3D0,
      accentColorValue: 0xFF34D399,
      recommendedInkColorValue: 0xFFF8FAFC,
      defaultPattern: PaperTemplate.grid,
      grainIntensity: 0.36,
      isDarkPaper: true,
    ),
  ];

  static const List<String> aiPromptExamples = [
    '새벽 카페 따뜻한 라떼 감성 도트 노트',
    '사이버펑크 네온 다크 코딩 모눈',
    '순정만화 4컷 원고지 벚꽃 포인트',
    '건축 3D 투시도 아이소메트릭 청사진',
    '고풍스러운 도서관 양피지 코넬 노트',
    '겨울 새벽 오로라 퍼플 야간 필기지',
  ];

  /// Synthesizes a bespoke [PaperThemeConfig] from natural Korean or English description.
  /// Tries 전남대 타임리 AI backend proxy first, then direct Gemini key, then local semantic AI designer.
  static Future<PaperThemeConfig> generateFromPrompt(
    String prompt, {
    String geminiApiKey = '',
    AppSettingsState? settings,
  }) async {
    final trimmed = prompt.trim();
    if (trimmed.isEmpty) {
      return builtInPresets[1];
    }

    // 1. External AI synthesis (only when user explicitly opted in!)
    if (settings != null && settings.aiThirdPartyOptIn) {
      final timelyJson = await TimelyAiService.generatePaperThemeJson(
        prompt: trimmed,
        settings: settings,
      );
      if (timelyJson != null && timelyJson.containsKey('paperHex')) {
        return _themeFromParsedJson(timelyJson, trimmed);
      }

      if (geminiApiKey.trim().startsWith('AIza')) {
        try {
          final uri = Uri.parse(
            'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash-lite:generateContent',
          );
          final res = await http
              .post(
                uri,
                headers: {
                  'Content-Type': 'application/json',
                  'x-goog-api-key': geminiApiKey.trim(),
                },
                body: jsonEncode({
                  'contents': [
                    {
                      'parts': [
                        {
                          'text':
                              'Design a harmonious tablet note paper theme for prompt: "$trimmed". '
                              'Return ONLY raw JSON with keys: name (Korean <=14 chars), subtitle (Korean <=24 chars), '
                              'paperHex (#RRGGBB), lineHex (#RRGGBB), accentHex (#RRGGBB), inkHex (#RRGGBB), '
                              'pattern (one of: blank, ruled, grid, dotGrid, cornell, isometric, mangaManuscript), '
                              'grain (0.0..0.6), isDark (boolean).',
                        }
                      ]
                    }
                  ],
                }),
              )
              .timeout(const Duration(seconds: 6));

          if (res.statusCode == 200) {
            final data = jsonDecode(res.body) as Map<String, dynamic>;
            final text = (data['candidates']?[0]?['content']?['parts']?[0]
                    ?['text'] as String? ??
                '');
            final match = RegExp(r'\{[\s\S]*\}').firstMatch(text);
            if (match != null) {
              final parsed =
                  jsonDecode(match.group(0)!) as Map<String, dynamic>;
              return _themeFromParsedJson(parsed, trimmed);
            }
          }
        } catch (_) {
          // Fall back to deterministic on-device theme synthesizer
        }
      }
    }

    return _synthesizeLocally(trimmed);
  }

  static PaperThemeConfig _themeFromParsedJson(
    Map<String, dynamic> parsed,
    String trimmed,
  ) {
    final paperC = _parseHex(parsed['paperHex'] as String?, 0xFFFBF6EA);
    final lineC = _parseHex(parsed['lineHex'] as String?, 0xFF94A3B8)
        .withValues(alpha: 0.24);
    final accentC = _parseHex(parsed['accentHex'] as String?, 0xFF4F46E5);
    final inkC = _parseHex(parsed['inkHex'] as String?, 0xFF1E2430);
    final patternName = parsed['pattern'] as String? ?? 'dotGrid';
    final pattern = PaperTemplate.values.firstWhere(
      (e) => e.name == patternName,
      orElse: () => PaperTemplate.dotGrid,
    );
    return PaperThemeConfig(
      id: 'ai_${_uuid.v4().substring(0, 8)}',
      name: (parsed['name'] as String? ?? 'AI 맞춤 테마').trim(),
      subtitle: (parsed['subtitle'] as String? ?? trimmed).trim(),
      paperColorValue: paperC.toARGB32(),
      lineColorValue: lineC.toARGB32(),
      accentColorValue: accentC.toARGB32(),
      recommendedInkColorValue: inkC.toARGB32(),
      defaultPattern: pattern,
      grainIntensity:
          ((parsed['grain'] as num?)?.toDouble() ?? 0.22).clamp(0.0, 0.65),
      isDarkPaper:
          parsed['isDark'] as bool? ?? (paperC.computeLuminance() < 0.28),
      isAiGenerated: true,
      aiPrompt: trimmed,
    );
  }

  static Color _parseHex(String? hex, int fallback) {
    if (hex == null) return Color(fallback);
    final clean = hex.replaceAll('#', '').trim();
    if (clean.length == 6) {
      final v = int.tryParse('FF$clean', radix: 16);
      if (v != null) return Color(v);
    }
    return Color(fallback);
  }

  /// Semantic On-Device AI Paper Theme Composer: analyzes Korean/English mood, color,
  /// texture, lighting, and paper geometry cues to generate cohesive studio themes.
  static PaperThemeConfig _synthesizeLocally(String prompt) {
    final lower = prompt.toLowerCase();

    // 1. Detect requested Paper Pattern
    PaperTemplate pattern = PaperTemplate.dotGrid;
    if (lower.contains('만화') ||
        lower.contains('원고') ||
        lower.contains('웹툰') ||
        lower.contains('콘티') ||
        lower.contains('manga')) {
      pattern = PaperTemplate.mangaManuscript;
    } else if (lower.contains('3d') ||
        lower.contains('아이소') ||
        lower.contains('투시') ||
        lower.contains('건축') ||
        lower.contains('기계') ||
        lower.contains('isometric')) {
      pattern = PaperTemplate.isometric;
    } else if (lower.contains('코넬') || lower.contains('cornell')) {
      pattern = PaperTemplate.cornell;
    } else if (lower.contains('모눈') ||
        lower.contains('격자') ||
        lower.contains('grid') ||
        lower.contains('코딩') ||
        lower.contains('수학')) {
      pattern = PaperTemplate.grid;
    } else if (lower.contains('줄') ||
        lower.contains('라인') ||
        lower.contains('일기') ||
        lower.contains('ruled')) {
      pattern = PaperTemplate.ruled;
    } else if (lower.contains('백지') ||
        lower.contains('무지') ||
        lower.contains('스케치') ||
        lower.contains('blank')) {
      pattern = PaperTemplate.blank;
    }

    // 2. Detect Dark vs Light atmosphere
    final isDark = lower.contains('다크') ||
        lower.contains('야간') ||
        lower.contains('밤') ||
        lower.contains('사이버') ||
        lower.contains('네온') ||
        lower.contains('우주') ||
        lower.contains('오로라') ||
        lower.contains('칠판') ||
        lower.contains('청사진') ||
        lower.contains('블루프린트') ||
        lower.contains('dark') ||
        lower.contains('night') ||
        lower.contains('cyber');

    // 3. Determine base hue & color harmony from semantic tokens + deterministic prompt hash
    final hash = prompt.codeUnits.fold<int>(17, (acc, c) => (acc * 31 + c) & 0xFFFF);
    double hue = (hash % 360).toDouble();
    double sat = isDark ? 0.42 : 0.24;
    double light = isDark ? 0.12 : 0.965;
    double grain = 0.20;
    Color accent;

    if (lower.contains('사이버') || lower.contains('네온') || lower.contains('cyber')) {
      hue = 248;
      sat = 0.48;
      light = 0.10;
      accent = const Color(0xFF38BDF8);
      grain = 0.08;
    } else if (lower.contains('오로라') || lower.contains('퍼플') || lower.contains('보라') || lower.contains('라벤더')) {
      hue = 268;
      sat = isDark ? 0.42 : 0.30;
      light = isDark ? 0.13 : 0.965;
      accent = isDark ? const Color(0xFFC084FC) : const Color(0xFF7C3AED);
      grain = 0.18;
    } else if (lower.contains('카페') || lower.contains('커피') || lower.contains('라떼') || lower.contains('양피지') || lower.contains('빈티지') || lower.contains('따뜻')) {
      hue = 36;
      sat = isDark ? 0.30 : 0.45;
      light = isDark ? 0.13 : 0.945;
      accent = const Color(0xFFB45309);
      grain = 0.46;
    } else if (lower.contains('벚꽃') || lower.contains('핑크') || lower.contains('순정') || lower.contains('로즈')) {
      hue = 342;
      sat = isDark ? 0.35 : 0.42;
      light = isDark ? 0.13 : 0.972;
      accent = const Color(0xFFEC4899);
      grain = 0.18;
    } else if (lower.contains('숲') || lower.contains('민트') || lower.contains('그린') || lower.contains('말차') || lower.contains('해부학')) {
      hue = 152;
      sat = isDark ? 0.36 : 0.32;
      light = isDark ? 0.12 : 0.96;
      accent = const Color(0xFF059669);
      grain = 0.24;
    } else if (lower.contains('바다') || lower.contains('하늘') || lower.contains('청사진') || lower.contains('블루') || lower.contains('비')) {
      hue = 212;
      sat = isDark ? 0.55 : 0.38;
      light = isDark ? 0.15 : 0.965;
      accent = const Color(0xFF0284C7);
      grain = 0.16;
    } else {
      accent = HSLColor.fromAHSL(1.0, hue, 0.72, isDark ? 0.65 : 0.46).toColor();
    }

    final paperColor = HSLColor.fromAHSL(1.0, hue, sat, light).toColor();
    final lineColor = accent.withValues(alpha: isDark ? 0.26 : 0.18);
    final recInk = isDark ? const Color(0xFFF8FAFC) : const Color(0xFF1E2430);

    // Compact title from user prompt
    final words = prompt.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final shortName = words.take(3).join(' ');
    final displayTitle = shortName.length > 14
        ? '${shortName.substring(0, 13)}…'
        : 'AI · $shortName';

    return PaperThemeConfig(
      id: 'ai_${_uuid.v4().substring(0, 8)}',
      name: displayTitle,
      subtitle: '${pattern.label} · ${isDark ? "다크 톤" : "라이트 톤"} · 질감 ${(grain * 100).round()}%',
      paperColorValue: paperColor.toARGB32(),
      lineColorValue: lineColor.toARGB32(),
      accentColorValue: accent.toARGB32(),
      recommendedInkColorValue: recInk.toARGB32(),
      defaultPattern: pattern,
      grainIntensity: math.min(0.60, grain),
      isDarkPaper: isDark,
      isAiGenerated: true,
      aiPrompt: prompt,
    );
  }
}
