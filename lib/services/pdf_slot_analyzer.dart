import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:uuid/uuid.dart';
import '../models/note_models.dart';

class ParsedPdfBackendResult {
  const ParsedPdfBackendResult({
    required this.pages,
    required this.glossary,
    required this.totalBlankSlots,
    required this.usedPythonPyMuPdf,
  });

  final List<NotePage> pages;
  final List<String> glossary;
  final int totalBlankSlots;
  final bool usedPythonPyMuPdf;
}

class MathGradeResult {
  const MathGradeResult({
    required this.isEquivalent,
    required this.score,
    required this.reason,
    required this.usedSymPyBackend,
  });

  final bool isEquivalent;
  final double score;
  final String reason;
  final bool usedSymPyBackend;
}

/// Dual-Mode Deep-Tech PDF Blank-Slot & SymPy Math Grading Client.
/// Mode 1: Calls Python FastAPI (`PyMuPDF` vector parsing + `SymPy` symbolic equivalence).
/// Mode 2 (100% Offline Fallback): Pure-Dart image luminance CV detects underline runs,
/// equation whitespace bands, and blank worked-example slides directly on device!
class PdfSlotAnalyzerService {
  static const _uuid = Uuid();

  /// Resolves the optional backend URL, defaulting to current origin on Web
  /// and returning empty on native platforms when unconfigured.
  static String _resolveBaseUrl(String raw) {
    final trimmed = raw.trim().replaceAll(RegExp(r'/$'), '');
    if (kIsWeb) {
      final isLocalDefault = trimmed.isEmpty ||
          trimmed.contains('10.0.2.2') ||
          trimmed.contains('127.0.0.1') ||
          trimmed.contains('localhost');
      if (isLocalDefault &&
          (Uri.base.scheme == 'http' || Uri.base.scheme == 'https')) {
        return Uri.base.origin;
      }
    }
    if (trimmed.contains('10.0.2.2') &&
        defaultTargetPlatform != TargetPlatform.android) {
      return '';
    }
    return trimmed;
  }

  /// Tries real PyMuPDF backend first; returns null cleanly if offline/unreachable.
  Future<ParsedPdfBackendResult?> tryParseWithPythonBackend({
    required Uint8List pdfBytes,
    required String fileName,
    required String backendUrl,
  }) async {
    final base = _resolveBaseUrl(backendUrl);
    if (base.isEmpty) return null;

    try {
      final req = http.MultipartRequest(
        'POST',
        Uri.parse('$base/api/parse-pdf?max_pages=80&include_rasters=true'),
      );
      req.files.add(
        http.MultipartFile.fromBytes('file', pdfBytes, filename: fileName),
      );
      final streamed = await req.send().timeout(const Duration(seconds: 25));
      if (streamed.statusCode != 200) return null;

      final body = await streamed.stream.bytesToString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final rawPages = json['pages'] as List<dynamic>? ?? const [];
      final glossary = (json['glossary'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList();

      final pages = <NotePage>[];
      for (final item in rawPages) {
        final m = item as Map<String, dynamic>;
        final slots = (m['blankSlots'] as List<dynamic>? ?? const [])
            .map((s) => SlideBlankSlot.fromJson(s as Map<String, dynamic>))
            .toList();
        pages.add(
          NotePage(
            id: _uuid.v4(),
            index: (m['pageIndex'] as num).toInt(),
            template: PaperTemplate.lectureSlide,
            cornellMarginEnabled: false,
            slideContent: SlideContent(
              slideNumber: (m['slideNumber'] as num).toInt(),
              courseCode: 'PyMuPDF 자동 파싱',
              title: m['title'] as String? ?? fileName,
              subtitle:
                  '빈칸 슬롯 ${slots.length}개 자동 감지 · 전공어 ${glossary.length}개 추출',
              bullets: (m['extractedText'] as String? ?? '')
                  .split('\n')
                  .where((l) => l.trim().isNotEmpty)
                  .take(6)
                  .toList(),
              pdfRasterBase64: m['pdfRasterBase64'] as String?,
              blankSlots: slots,
              isBlankSolutionSlide: m['isBlankSolutionSlide'] as bool? ?? false,
            ),
          ),
        );
      }

      return ParsedPdfBackendResult(
        pages: pages,
        glossary: glossary,
        totalBlankSlots: (json['totalBlankSlots'] as num?)?.toInt() ?? 0,
        usedPythonPyMuPdf: true,
      );
    } catch (_) {
      return null;
    }
  }

  /// 100% On-Device Pure-Dart Computer Vision Blank-Slot Detector on a rasterized slide PNG!
  /// Detects: (1) Horizontal underline blanks, (2) Tall whitespace equation gaps below text bands,
  /// and (3) Blank worked-example slides.
  List<SlideBlankSlot> detectBlankSlotsOnDeviceFromPng({
    required Uint8List pngBytes,
    required int pageNumber,
    required String slideTitle,
  }) {
    final decoded = img.decodePng(pngBytes);
    if (decoded == null) return const [];

    // Downscale to fast analysis grid (~250×170) for <15ms mobile latency
    final small = img.copyResize(decoded, width: 250);
    final w = small.width;
    final h = small.height;
    final sx = 1000.0 / w;
    final sy = 680.0 / h;

    // Compute per-row dark pixel density & longest continuous dark horizontal run
    final rowInkCount = List<int>.filled(h, 0);
    final rowMaxRunLen = List<int>.filled(h, 0);
    final rowMaxRunStart = List<int>.filled(h, 0);

    for (var y = 0; y < h; y++) {
      var dark = 0;
      var curRun = 0;
      var bestRun = 0;
      var curStart = 0;
      var bestStart = 0;

      for (var x = 0; x < w; x++) {
        final px = small.getPixel(x, y);
        final lum = 0.299 * px.r + 0.587 * px.g + 0.114 * px.b;
        if (lum < 185) {
          dark++;
          if (curRun == 0) curStart = x;
          curRun++;
          if (curRun > bestRun) {
            bestRun = curRun;
            bestStart = curStart;
          }
        } else {
          curRun = 0;
        }
      }
      rowInkCount[y] = dark;
      rowMaxRunLen[y] = bestRun;
      rowMaxRunStart[y] = bestStart;
    }

    final slots = <SlideBlankSlot>[];
    var seq = 0;

    // 1. Check for Blank Worked-Example Slide (very low ink below top 24% header)
    final bodyStartY = (h * 0.24).round();
    var bodyInkTotal = 0;
    for (var y = bodyStartY; y < (h * 0.92).round(); y++) {
      bodyInkTotal += rowInkCount[y];
    }
    final bodyInkRatio = bodyInkTotal / math.max(1, (h - bodyStartY) * w);
    if (bodyInkRatio < 0.012) {
      return [
        SlideBlankSlot(
          id: 'cv_p${pageNumber}_example',
          label: '백지 예제 풀이 공간 (온디바이스 CV 감지)',
          kind: BlankSlotKind.workedExample,
          x: 56,
          y: 165,
          width: 888,
          height: 450,
          expectedHandwriting: '[$slideTitle] 단계별 풀이 Ghost Ink 영역',
          keywords: [slideTitle],
        ),
      ];
    }

    // 2. Detect Horizontal Underline Runs (`_______`) in body region
    var y = (h * 0.22).round();
    while (y < (h * 0.90).round()) {
      if (rowMaxRunLen[y] >= (w * 0.16).round()) {
        // Confirm row immediately above has clean open whitespace over that span
        final aboveY = math.max(0, y - 4);
        if (rowMaxRunLen[aboveY] < (w * 0.08).round()) {
          seq++;
          final rx = (rowMaxRunStart[y] * sx).clamp(24.0, 760.0);
          final ry = ((y - 9) * sy).clamp(32.0, 610.0);
          final rw = (rowMaxRunLen[y] * sx).clamp(110.0, 520.0);
          slots.add(
            SlideBlankSlot(
              id: 'cv_p${pageNumber}_ul_$seq',
              label: '밑줄 빈칸 #$seq (온디바이스 감지)',
              kind: BlankSlotKind.underlineBlank,
              x: rx,
              y: ry,
              width: rw,
              height: 42,
              expectedHandwriting: '[$slideTitle] 빈칸 #$seq 자동 기입 대기',
              keywords: [slideTitle],
            ),
          );
          y += 10;
          if (slots.length >= 4) break;
          continue;
        }
      }
      y++;
    }

    // 3. Detect Equation Derivation Whitespace Gaps (>= 16 downscaled rows ≈ 64pt pure white below text)
    if (slots.length < 4) {
      var sawTextAbove = false;
      var whiteRunStart = -1;
      for (var r = (h * 0.18).round(); r < (h * 0.88).round(); r++) {
        final hasInk = rowInkCount[r] > 3;
        if (hasInk) {
          if (sawTextAbove && whiteRunStart >= 0) {
            final gapRows = r - whiteRunStart;
            if (gapRows >= 16) {
              seq++;
              slots.add(
                SlideBlankSlot(
                  id: 'cv_p${pageNumber}_gap_$seq',
                  label: '수식 유도 공백 #$seq (온디바이스 감지)',
                  kind: BlankSlotKind.equationGap,
                  x: 72,
                  y: (whiteRunStart * sy).clamp(90.0, 560.0),
                  width: 520,
                  height: (gapRows * sy).clamp(52.0, 120.0),
                  expectedHandwriting: '[$slideTitle] 수식 유도 Ghost Ink 대기',
                  keywords: [slideTitle],
                ),
              );
              if (slots.length >= 4) break;
            }
          }
          sawTextAbove = true;
          whiteRunStart = -1;
        } else if (sawTextAbove && whiteRunStart < 0) {
          whiteRunStart = r;
        }
      }
    }

    return slots;
  }

  /// Grades student math answer using real SymPy FastAPI backend when online,
  /// with clean local algebraic normalization fallback when offline.
  Future<MathGradeResult> gradeMathFormula({
    required String studentInput,
    required String expectedFormula,
    required String backendUrl,
  }) async {
    final base = _resolveBaseUrl(backendUrl);
    if (base.isNotEmpty) {
      try {
        final resp = await http
            .post(
              Uri.parse('$base/api/grade-math'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'studentInput': studentInput,
                'expectedFormula': expectedFormula,
              }),
            )
            .timeout(const Duration(seconds: 4));
        if (resp.statusCode == 200) {
          final data = jsonDecode(resp.body) as Map<String, dynamic>;
          return MathGradeResult(
            isEquivalent: data['isEquivalent'] as bool? ?? false,
            score: (data['score'] as num?)?.toDouble() ?? 0.0,
            reason: data['reason'] as String? ?? 'SymPy 채점 완료',
            usedSymPyBackend: true,
          );
        }
      } catch (_) {}
    }

    // Local algebraic normalization fallback (offline mode)
    String canonical(String s) => s
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), '')
        .replaceAll('−', '-')
        .replaceAll('×', '*')
        .replaceAll('·', '*')
        .replaceAll('ω', 'w')
        .replaceAll('φ', 'phi')
        .replaceAll(r'\frac', '')
        .replaceAll('{', '(')
        .replaceAll('}', ')');

    final a = canonical(studentInput);
    final b = canonical(expectedFormula.split('\n').first);
    final exact = a.isNotEmpty && (a == b || b.contains(a) || a.contains(b));

    return MathGradeResult(
      isEquivalent: exact,
      score: exact ? 1.0 : 0.0,
      reason: exact
          ? '오프라인 수식 비교 통과! (PyMuPDF/SymPy 서버 연결 시 기호 대수 동치 정밀 채점 지원)'
          : '정답 수식과 다릅니다. 정답을 탭해 확인해 보세요.',
      usedSymPyBackend: false,
    );
  }
}
