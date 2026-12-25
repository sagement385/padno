import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import '../models/note_models.dart';
import '../services/ai_paper_theme_service.dart';
import '../services/handwriting_recognizer_service.dart';
import '../services/timely_ai_service.dart';
import '../theme/skynote_theme.dart';
import 'atelier_chrome.dart';

/// 1. HSV custom color and opacity picker dialog.
Future<void> showCustomColorStudioDialog({
  required BuildContext context,
  required Color initialColor,
  required double initialOpacity,
  required List<int> savedCustomColors,
  required bool darkTheme,
  required void Function(Color color, double opacity, bool pinToPalette) onApply,
}) async {
  var hsv = HSVColor.fromColor(initialColor);
  var opacity = initialOpacity.clamp(0.10, 1.0);
  var pin = true;

  final fg = darkTheme ? Colors.white : const Color(0xFF141821);
  final muted = darkTheme
      ? Colors.white.withValues(alpha: 0.62)
      : const Color(0xFF64748B);

  await showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.28),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        final curColor = hsv.toColor();
        final hex =
            '#${(curColor.toARGB32() & 0xFFFFFF).toRadixString(16).toUpperCase().padLeft(6, '0')}';

        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: AtelierSurface(
              darkTheme: darkTheme,
              borderRadius: 26,
              opacity: darkTheme ? 0.96 : 0.97,
              padding: const EdgeInsets.all(20),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: curColor.withValues(alpha: opacity),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: muted.withValues(alpha: 0.4),
                              width: 1.5,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '색상 · 불투명도',
                                style: TextStyle(
                                  color: fg,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                '$hex · 불투명도 ${(opacity * 100).round()}%',
                                style: TextStyle(color: muted, fontSize: 11.5),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: Icon(Icons.close_rounded, color: muted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // 2D Saturation × Brightness Canvas Picker
                    LayoutBuilder(
                      builder: (_, box) {
                        final w = box.maxWidth;
                        const h = 148.0;
                        void pickSV(Offset local) {
                          final s = (local.dx / w).clamp(0.0, 1.0);
                          final v = (1.0 - local.dy / h).clamp(0.0, 1.0);
                          setLocal(
                            () => hsv = hsv.withSaturation(s).withValue(v),
                          );
                        }

                        return GestureDetector(
                          onPanDown: (d) => pickSV(d.localPosition),
                          onPanUpdate: (d) => pickSV(d.localPosition),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: SizedBox(
                              width: w,
                              height: h,
                              child: Stack(
                                children: [
                                  Container(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: [
                                          Colors.white,
                                          HSVColor.fromAHSV(1, hsv.hue, 1, 1)
                                              .toColor(),
                                        ],
                                      ),
                                    ),
                                  ),
                                  Container(
                                    decoration: const BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          Colors.transparent,
                                          Colors.black,
                                        ],
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    left: (hsv.saturation * w - 9)
                                        .clamp(0.0, w - 18),
                                    top: ((1.0 - hsv.value) * h - 9)
                                        .clamp(0.0, h - 18),
                                    child: Container(
                                      width: 18,
                                      height: 18,
                                      decoration: BoxDecoration(
                                        color: curColor,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: Colors.white,
                                          width: 2.5,
                                        ),
                                        boxShadow: const [
                                          BoxShadow(
                                            color: Colors.black38,
                                            blurRadius: 4,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 12),

                    // Hue Rainbow Bar
                    Text(
                      '색상환 (Hue ${hsv.hue.round()}°)',
                      style: TextStyle(
                        color: fg,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Stack(
                      alignment: Alignment.center,
                      children: [
                        Container(
                          height: 14,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            gradient: const LinearGradient(
                              colors: [
                                Color(0xFFFF0000),
                                Color(0xFFFFFF00),
                                Color(0xFF00FF00),
                                Color(0xFF00FFFF),
                                Color(0xFF0000FF),
                                Color(0xFFFF00FF),
                                Color(0xFFFF0000),
                              ],
                            ),
                          ),
                        ),
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 14,
                            activeTrackColor: Colors.transparent,
                            inactiveTrackColor: Colors.transparent,
                            thumbColor: Colors.white,
                            overlayShape: SliderComponentShape.noOverlay,
                          ),
                          child: Slider(
                            value: hsv.hue,
                            min: 0,
                            max: 360,
                            onChanged: (h) =>
                                setLocal(() => hsv = hsv.withHue(h)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Opacity Slider + Quick Chips
                    Row(
                      children: [
                        Text(
                          '불투명도 (Opacity)',
                          style: TextStyle(
                            color: fg,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '${(opacity * 100).round()}%',
                          style: const TextStyle(
                            color: SkyNoteColors.ghostIndigo,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    Slider(
                      value: opacity,
                      min: 0.10,
                      max: 1.0,
                      activeColor: curColor,
                      onChanged: (v) => setLocal(() => opacity = v),
                    ),

                    // Saved custom swatches
                    if (savedCustomColors.isNotEmpty) ...[
                      Text(
                        '저장된 내 색상',
                        style: TextStyle(
                          color: muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: savedCustomColors.map((argb) {
                          final c = Color(argb);
                          return InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () =>
                                setLocal(() => hsv = HSVColor.fromColor(c)),
                            child: Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                color: c,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: muted.withValues(alpha: 0.3),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 10),
                    ],

                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: pin,
                      title: Text(
                        '내 커스텀 팔레트에 저장',
                        style: TextStyle(color: fg, fontSize: 12),
                      ),
                      onChanged: (v) => setLocal(() => pin = v ?? true),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          child: const Text('취소'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: SkyNoteColors.ghostIndigo,
                          ),
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            onApply(curColor, opacity, pin);
                          },
                          child: const Text('잉크 적용'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// 2. Photo / Reference Image Insert Studio (Web FilePicker + Mobile Gallery + Built-in Studio Samples).
Future<void> showPhotoInsertStudioDialog({
  required BuildContext context,
  required bool darkTheme,
  required void Function(String imageBase64, String label, double aspectRatio)
      onPhotoSelected,
}) async {
  final fg = darkTheme ? Colors.white : const Color(0xFF141821);
  final muted = darkTheme
      ? Colors.white.withValues(alpha: 0.62)
      : const Color(0xFF64748B);
  final tileBg = darkTheme
      ? Colors.white.withValues(alpha: 0.07)
      : const Color(0xFFF3F4F8);

  await showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.28),
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: AtelierSurface(
          darkTheme: darkTheme,
          borderRadius: 26,
          opacity: darkTheme ? 0.96 : 0.97,
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.add_photo_alternate_rounded,
                      color: SkyNoteColors.ghostIndigo,
                      size: 22,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '사진 삽입',
                        style: TextStyle(
                          color: fg,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: Icon(Icons.close_rounded, color: muted),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '삽입한 사진은 이동, 크기 조절, 회전, 투명도 변경을 지원합니다.',
                  style: TextStyle(color: muted, fontSize: 11.5, height: 1.4),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: SkyNoteColors.ghostIndigo,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                    onPressed: () async {
                      try {
                        final file = await FilePicker.pickFile(
                          type: FileType.image,
                        );
                        if (file == null) return;
                        final bytes = await file.readAsBytes();
                        if (bytes.isEmpty) return;
                        final processed = _compressUploadedImage(bytes);
                        if (!ctx.mounted) return;
                        Navigator.of(ctx).pop();
                        onPhotoSelected(
                          processed.$1,
                          file.name,
                          processed.$2,
                        );
                      } catch (_) {}
                    },
                    icon: const Icon(Icons.upload_file_rounded, size: 19),
                    label: const Text(
                      '기기 사진첩 / 파일에서 사진 불러오기',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  '또는 학습·만화 참고 이미지 바로 삽입 (원클릭)',
                  style: TextStyle(
                    color: muted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _samplePhotoCard(
                        icon: Icons.grid_view_rounded,
                        title: '만화 4컷 콘티',
                        subtitle: '구도·트레이싱용',
                        tileBg: tileBg,
                        fg: fg,
                        muted: muted,
                        onTap: () {
                          final b64 = _generateSamplePhotoPng(kind: 'manga');
                          Navigator.of(ctx).pop();
                          onPhotoSelected(b64, '만화 4컷 콘티 레퍼런스', 4 / 3);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _samplePhotoCard(
                        icon: Icons.show_chart_rounded,
                        title: '열역학 그래프',
                        subtitle: 'P-v/T-s 선도',
                        tileBg: tileBg,
                        fg: fg,
                        muted: muted,
                        onTap: () {
                          final b64 = _generateSamplePhotoPng(kind: 'graph');
                          Navigator.of(ctx).pop();
                          onPhotoSelected(b64, '열역학 사이클 도표 사진', 4 / 3);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _samplePhotoCard(
                        icon: Icons.architecture_rounded,
                        title: '원근 투시 가이드',
                        subtitle: '2점 소실점',
                        tileBg: tileBg,
                        fg: fg,
                        muted: muted,
                        onTap: () {
                          final b64 =
                              _generateSamplePhotoPng(kind: 'perspective');
                          Navigator.of(ctx).pop();
                          onPhotoSelected(b64, '2점 투시 배경 가이드', 4 / 3);
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

Widget _samplePhotoCard({
  required IconData icon,
  required String title,
  required String subtitle,
  required Color tileBg,
  required Color fg,
  required Color muted,
  required VoidCallback onTap,
}) {
  return InkWell(
    borderRadius: BorderRadius.circular(14),
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      decoration: BoxDecoration(
        color: tileBg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Icon(icon, size: 22, color: SkyNoteColors.ghostIndigo),
          const SizedBox(height: 6),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: fg,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: muted, fontSize: 10),
          ),
        ],
      ),
    ),
  );
}

(String, double) _compressUploadedImage(Uint8List rawBytes) {
  try {
    final decoded = img.decodeImage(rawBytes);
    if (decoded != null) {
      final aspect = decoded.width / math.max(1, decoded.height);
      final resized = decoded.width > 960
          ? img.copyResize(decoded, width: 960)
          : decoded;
      final jpg = img.encodeJpg(resized, quality: 82);
      return (base64Encode(jpg), aspect.clamp(0.4, 2.5));
    }
  } catch (_) {}
  return (base64Encode(rawBytes), 4 / 3);
}

/// Generates crisp high-contrast procedural PNG studio reference photos on the fly.
String _generateSamplePhotoPng({required String kind}) {
  const w = 360;
  const h = 270;
  final canvas = img.Image(width: w, height: h);

  if (kind == 'manga') {
    img.fill(canvas, color: img.ColorRgb8(252, 253, 255));
    final border = img.ColorRgb8(20, 24, 34);
    final cyan = img.ColorRgb8(56, 189, 248);
    // Outer crop frame
    img.drawRect(canvas, x1: 12, y1: 12, x2: w - 12, y2: h - 12, color: cyan);
    // 4 dynamic manga panels
    img.drawRect(canvas,
        x1: 22, y1: 22, x2: 174, y2: 128, color: border, thickness: 3);
    img.drawRect(canvas,
        x1: 186, y1: 22, x2: w - 22, y2: 128, color: border, thickness: 3);
    img.drawRect(canvas,
        x1: 22, y1: 140, x2: 140, y2: h - 22, color: border, thickness: 3);
    img.drawRect(canvas,
        x1: 152, y1: 140, x2: w - 22, y2: h - 22, color: border, thickness: 3);
    // Speed lines in panel 4
    for (var a = 0; a < 18; a++) {
      final rad = (a / 18.0) * math.pi * 2;
      img.drawLine(
        canvas,
        x1: 245 + (math.cos(rad) * 26).round(),
        y1: 194 + (math.sin(rad) * 18).round(),
        x2: 245 + (math.cos(rad) * 82).round(),
        y2: 194 + (math.sin(rad) * 48).round(),
        color: img.ColorRgb8(100, 116, 139),
      );
    }
    img.drawCircle(canvas, x: 96, y: 74, radius: 26, color: cyan);
  } else if (kind == 'graph') {
    img.fill(canvas, color: img.ColorRgb8(248, 250, 252));
    final grid = img.ColorRgb8(226, 232, 240);
    for (var x = 40; x < w - 20; x += 30) {
      img.drawLine(canvas, x1: x, y1: 24, x2: x, y2: h - 34, color: grid);
    }
    for (var y = 30; y < h - 34; y += 30) {
      img.drawLine(canvas, x1: 40, y1: y, x2: w - 24, y2: y, color: grid);
    }
    final axis = img.ColorRgb8(30, 41, 59);
    img.drawLine(canvas,
        x1: 40, y1: h - 34, x2: w - 20, y2: h - 34, color: axis, thickness: 2);
    img.drawLine(
        canvas, x1: 40, y1: h - 34, x2: 40, y2: 20, color: axis, thickness: 2);
    // Smooth Carnot / Rankine thermodynamic curve
    final curve = img.ColorRgb8(79, 70, 229);
    var prevX = 68;
    var prevY = 62;
    for (var i = 1; i <= 40; i++) {
      final t = i / 40.0;
      final x = (68 + t * 230).round();
      final y = (54 + (1.0 - math.exp(-t * 2.8)) * 165).round();
      img.drawLine(canvas,
          x1: prevX, y1: prevY, x2: x, y2: y, color: curve, thickness: 3);
      prevX = x;
      prevY = y;
    }
    img.fillCircle(
        canvas, x: 142, y: 126, radius: 6, color: img.ColorRgb8(220, 38, 38));
  } else {
    // 2-Point Architectural Perspective Grid
    img.fill(canvas, color: img.ColorRgb8(15, 36, 66));
    final horizon = img.ColorRgb8(56, 189, 248);
    final ray = img.ColorRgb8(30, 88, 138);
    img.drawLine(canvas,
        x1: 0, y1: 135, x2: w, y2: 135, color: horizon, thickness: 2);
    for (var y = 10; y < h; y += 26) {
      img.drawLine(canvas, x1: 16, y1: 135, x2: w - 12, y2: y, color: ray);
      img.drawLine(canvas, x1: w - 16, y1: 135, x2: 12, y2: y, color: ray);
    }
    // Center 3D cube wireframe
    final white = img.ColorRgb8(248, 250, 252);
    img.drawRect(canvas,
        x1: 132, y1: 88, x2: 228, y2: 184, color: white, thickness: 2);
  }

  return base64Encode(img.encodePng(canvas));
}

/// 3. AI Paper Theme Studio Dialog (8 Curated Presets + Natural-Language AI Theme Synthesizer + Pattern Picker).
Future<void> showPaperThemeStudioDialog({
  required BuildContext context,
  required PaperTemplate currentPattern,
  required PaperThemeConfig? currentTheme,
  required List<PaperThemeConfig> customThemes,
  required AppSettingsState settings,
  required bool darkTheme,
  required void Function(
    PaperThemeConfig theme,
    PaperTemplate pattern, {
    required bool applyToAllPages,
    required bool isNewlyGenerated,
  }) onApplyTheme,
}) async {
  final promptCtrl = TextEditingController();
  var selectedPattern = currentPattern == PaperTemplate.lectureSlide
      ? PaperTemplate.grid
      : currentPattern;
  var selectedTheme =
      currentTheme ?? AiPaperThemeService.builtInPresets.first;
  var allPages = false;
  var generating = false;
  final localThemes = <PaperThemeConfig>[
    ...customThemes,
    ...AiPaperThemeService.builtInPresets,
  ];

  final fg = darkTheme ? Colors.white : const Color(0xFF141821);
  final muted = darkTheme
      ? Colors.white.withValues(alpha: 0.62)
      : const Color(0xFF64748B);
  final tileBg = darkTheme
      ? Colors.white.withValues(alpha: 0.07)
      : const Color(0xFFF3F4F8);

  await showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.30),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        Future<void> runAiPrompt(String text) async {
          if (text.trim().isEmpty) return;
          setLocal(() => generating = true);
          final generated = await AiPaperThemeService.generateFromPrompt(
            text,
            geminiApiKey: settings.geminiApiKey,
            settings: settings,
          );
          if (!ctx.mounted) return;
          setLocal(() {
            generating = false;
            localThemes.insert(0, generated);
            selectedTheme = generated;
            selectedPattern = generated.defaultPattern;
          });
        }

        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620, maxHeight: 640),
            child: AtelierSurface(
              darkTheme: darkTheme,
              borderRadius: 26,
              opacity: darkTheme ? 0.96 : 0.98,
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Pinned Header
                  Row(
                    children: [
                      Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF4F46E5), Color(0xFFEC4899)],
                          ),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.auto_awesome_rounded,
                          color: Colors.white,
                          size: 17,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '종이 테마',
                              style: TextStyle(
                                color: fg,
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              '원하는 분위기나 스타일을 입력해 종이 테마를 만들 수 있습니다.',
                              style: TextStyle(color: muted, fontSize: 10.5),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: Icon(Icons.close_rounded, color: muted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Scrollable Body
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // AI Prompt Composer Bar
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: promptCtrl,
                                  style: TextStyle(color: fg, fontSize: 12.5),
                                  decoration: InputDecoration(
                                    hintText:
                                        '예: 새벽 카페 라떼 도트 / 사이버펑크 네온 모눈 / 만화 원고지',
                                    hintStyle:
                                        TextStyle(color: muted, fontSize: 11.5),
                                    filled: true,
                                    fillColor: tileBg,
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 10,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      borderSide: BorderSide.none,
                                    ),
                                  ),
                                  onSubmitted: runAiPrompt,
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: SkyNoteColors.ghostIndigo,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 13,
                                    vertical: 10,
                                  ),
                                ),
                                onPressed: generating
                                    ? null
                                    : () => runAiPrompt(promptCtrl.text),
                                icon: generating
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.auto_awesome_rounded,
                                        size: 14,
                                      ),
                                label: const Text(
                                  'AI 생성',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 7),
                          // Quick AI Prompt Inspiration Chips
                          Wrap(
                            spacing: 5,
                            runSpacing: 5,
                            children:
                                AiPaperThemeService.aiPromptExamples.map((ex) {
                              return InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () {
                                  promptCtrl.text = ex;
                                  runAiPrompt(ex);
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: SkyNoteColors.ghostIndigo
                                        .withValues(alpha: 0.11),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    '✨ $ex',
                                    style: TextStyle(
                                      color: darkTheme
                                          ? const Color(0xFFC7D2FE)
                                          : SkyNoteColors.ghostIndigo,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),

                          const SizedBox(height: 10),
                          Text(
                            '종이 패턴',
                            style: TextStyle(
                              color: fg,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Wrap(
                            spacing: 5,
                            runSpacing: 5,
                            children: [
                              PaperTemplate.blank,
                              PaperTemplate.ruled,
                              PaperTemplate.grid,
                              PaperTemplate.dotGrid,
                              PaperTemplate.cornell,
                              PaperTemplate.isometric,
                              PaperTemplate.mangaManuscript,
                            ].map((p) {
                              final active = selectedPattern == p;
                              return InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () =>
                                    setLocal(() => selectedPattern = p),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: active
                                        ? SkyNoteColors.ghostIndigo
                                        : tileBg,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    p.label,
                                    style: TextStyle(
                                      color: active ? Colors.white : fg,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),

                          const SizedBox(height: 10),
                          Text(
                            '종이 색감 · 질감 테마 (${localThemes.length}종)',
                            style: TextStyle(
                              color: fg,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 4,
                              crossAxisSpacing: 7,
                              mainAxisSpacing: 7,
                              childAspectRatio: 1.72,
                            ),
                            itemCount: localThemes.length,
                            itemBuilder: (_, idx) {
                              final th = localThemes[idx];
                              final active = selectedTheme.id == th.id;
                              final cardFg = th.isDarkPaper
                                  ? Colors.white
                                  : const Color(0xFF141821);
                              return InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => setLocal(() {
                                  selectedTheme = th;
                                  selectedPattern = th.defaultPattern;
                                }),
                                child: Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: th.paperColor,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: active
                                          ? SkyNoteColors.ghostIndigo
                                          : th.accentColor
                                              .withValues(alpha: 0.35),
                                      width: active ? 2.4 : 1.0,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Container(
                                            width: 9,
                                            height: 9,
                                            decoration: BoxDecoration(
                                              color: th.accentColor,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Expanded(
                                            child: Text(
                                              th.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: cardFg,
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const Spacer(),
                                      Text(
                                        th.subtitle,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: cardFg.withValues(alpha: 0.72),
                                          fontSize: 9,
                                          height: 1.2,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Pinned Above-the-Fold Apply Footer (ALWAYS visible on iPad!)
                  const SizedBox(height: 10),
                  Divider(
                    height: 1,
                    color: muted.withValues(alpha: 0.16),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Checkbox(
                        visualDensity: VisualDensity.compact,
                        value: allPages,
                        onChanged: (v) =>
                            setLocal(() => allPages = v ?? false),
                      ),
                      Expanded(
                        child: Text(
                          '현재 노트 전체 페이지에 적용',
                          style: TextStyle(color: fg, fontSize: 12),
                        ),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: SkyNoteColors.ghostIndigo,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 11,
                          ),
                        ),
                        onPressed: () {
                          final isNew = selectedTheme.isAiGenerated &&
                              !customThemes
                                  .any((e) => e.id == selectedTheme.id);
                          Navigator.of(ctx).pop();
                          onApplyTheme(
                            selectedTheme,
                            selectedPattern,
                            applyToAllPages: allPages,
                            isNewlyGenerated: isNew,
                          );
                        },
                        child: const Text(
                          '테마 적용하기',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
  promptCtrl.dispose();
}

/// 4. Handwriting recognition and curve quality diagnostics dialog.
Future<void> showHandwritingDiagnosticsDialog({
  required BuildContext context,
  required HandwritingAnalysisReport report,
  Future<TimelyVisionInkResult?>? visionFuture,
  required bool darkTheme,
  required ValueChanged<String> onInsertRecognizedText,
}) async {
  final fg = darkTheme ? Colors.white : const Color(0xFF141821);
  final muted = darkTheme
      ? Colors.white.withValues(alpha: 0.62)
      : const Color(0xFF64748B);
  final tileBg = darkTheme
      ? Colors.white.withValues(alpha: 0.07)
      : const Color(0xFFF3F4F8);

  await showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.28),
    builder: (ctx) => FutureBuilder<TimelyVisionInkResult?>(
      future: visionFuture,
      builder: (ctx, snap) {
        final visionLoading =
            visionFuture != null && snap.connectionState == ConnectionState.waiting;
        final vision = snap.data;
        final hasLiveVision =
            vision != null && vision.ok && vision.recognizedText.isNotEmpty;
        final bestTextToInsert =
            hasLiveVision ? vision.recognizedText : report.recognizedPreview;

        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: AtelierSurface(
              darkTheme: darkTheme,
              borderRadius: 26,
              opacity: darkTheme ? 0.96 : 0.98,
              padding: const EdgeInsets.all(20),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.analytics_outlined,
                          color: SkyNoteColors.ghostIndigo,
                          size: 21,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '필기 인식',
                            style: TextStyle(
                              color: fg,
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: Icon(Icons.close_rounded, color: muted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _scoreTile(
                            '곡선 연속성',
                            '${report.curveSmoothnessScore}%',
                            const Color(0xFF4F46E5),
                            tileBg,
                            fg,
                            muted,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _scoreTile(
                            '코너 선명도',
                            '${report.cornerSharpnessScore}%',
                            const Color(0xFF0EA5E9),
                            tileBg,
                            fg,
                            muted,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _scoreTile(
                            '종합 인식률',
                            hasLiveVision
                                ? '${(vision.confidence * 100).round()}%'
                                : '${report.overallRecognitionScore}%',
                            const Color(0xFF059669),
                            tileBg,
                            fg,
                            muted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // 전남대 타임리 AI Vision Live OCR Card
                    if (report.totalStrokes > 0)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: hasLiveVision
                              ? SkyNoteColors.ghostIndigo.withValues(alpha: 0.12)
                              : tileBg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: hasLiveVision
                                ? SkyNoteColors.ghostIndigo
                                    .withValues(alpha: 0.40)
                                : muted.withValues(alpha: 0.14),
                          ),
                        ),
                        child: visionLoading
                            ? Row(
                                children: [
                                  const SizedBox(
                                    width: 15,
                                    height: 15,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      '전남대 타임리 AI Vision으로 손글씨·수식 정밀 판독 중...',
                                      style: TextStyle(
                                        color: fg,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            : hasLiveVision
                                ? Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          const Icon(
                                            Icons.auto_awesome_rounded,
                                            size: 14,
                                            color: SkyNoteColors.ghostIndigo,
                                          ),
                                          const SizedBox(width: 5),
                                          Text(
                                            '타임리 Vision 정밀 판독 (${vision.model}${vision.latencyMs != null ? " · ${vision.latencyMs}ms" : ""})',
                                            style: const TextStyle(
                                              color: SkyNoteColors.ghostIndigo,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        vision.recognizedText,
                                        style: TextStyle(
                                          color: fg,
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      if (vision.latexFormula.isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          '수식: ${vision.latexFormula}',
                                          style: TextStyle(
                                            color: muted,
                                            fontSize: 11.5,
                                            fontFamily: 'monospace',
                                          ),
                                        ),
                                      ],
                                      if (vision.correctionHint.isNotEmpty) ...[
                                        const SizedBox(height: 5),
                                        Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            const Icon(
                                              Icons.lightbulb_outline_rounded,
                                              size: 13.5,
                                              color: SkyNoteColors.examAmber,
                                            ),
                                            const SizedBox(width: 4),
                                            Expanded(
                                              child: Text(
                                                '교정 힌트: ${vision.correctionHint}',
                                                style: const TextStyle(
                                                  color:
                                                      SkyNoteColors.examAmber,
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                      if (vision
                                          .nextStepSuggestion.isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            const Icon(
                                              Icons.auto_awesome_rounded,
                                              size: 13.5,
                                              color:
                                                  SkyNoteColors.successEmerald,
                                            ),
                                            const SizedBox(width: 4),
                                            Expanded(
                                              child: Text(
                                                '이어쓰기 제안: ${vision.nextStepSuggestion}',
                                                style: const TextStyle(
                                                  color: SkyNoteColors
                                                      .successEmerald,
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ],
                                  )
                                : Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '온디바이스 기하 인식 (${report.clusterCount}개 / ${report.totalStrokes}획)',
                                        style: TextStyle(
                                          color: muted,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        report.recognizedPreview,
                                        style: TextStyle(
                                          color: fg,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      const SizedBox(height: 5),
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Icon(
                                            Icons.auto_awesome_outlined,
                                            size: 13,
                                            color: muted,
                                          ),
                                          const SizedBox(width: 4),
                                          Expanded(
                                            child: Text(
                                              '설정에서 AI 키를 연결하면 긴 문장과 수식까지 정밀 인식합니다.',
                                              style: TextStyle(
                                                color: muted,
                                                fontSize: 10.5,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                      ),

                    ...report.improvementNotes.map(
                      (note) => Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.check_circle_rounded,
                              size: 14,
                              color: SkyNoteColors.successEmerald,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                note,
                                style: TextStyle(color: muted, fontSize: 11.5),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (report.totalStrokes > 0)
                          OutlinedButton.icon(
                            onPressed: () {
                              Navigator.of(ctx).pop();
                              onInsertRecognizedText(bestTextToInsert);
                            },
                            icon:
                                const Icon(Icons.text_fields_rounded, size: 15),
                            label: const Text('인식 텍스트 노트에 추가'),
                          ),
                        const SizedBox(width: 8),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: SkyNoteColors.ghostIndigo,
                          ),
                          onPressed: () => Navigator.of(ctx).pop(),
                          child: const Text('확인'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

Widget _scoreTile(
  String label,
  String value,
  Color accent,
  Color tileBg,
  Color fg,
  Color muted,
) {
  return Container(
    padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
    decoration: BoxDecoration(
      color: tileBg,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      children: [
        Text(
          value,
          style: TextStyle(
            color: accent,
            fontSize: 18,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            color: muted,
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );
}
