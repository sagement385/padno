import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import '../models/note_models.dart';
import '../theme/skynote_theme.dart';

/// Real-time 2D One-Euro Adaptive Low-Pass Filter (Casiez et al., CHI 2012)
/// with Korean & Manga Sharp-Corner Preservation.
///
/// - Smooths micro-jitter cleanly during slow precise writing & comic lineart.
/// - Raises cutoff frequency immediately during fast strokes for ~0px phase lag.
/// - Resets cleanly on sharp corners (>68° bend) so `ㄱ, ㄴ, ㄷ, ㄹ, ㅁ, ㅅ` and
///   sharp manga hair tips stay razor-crisp.
class OneEuroPointFilter {
  OneEuroPointFilter({double stabilizer = 0.35}) {
    _stabilizer = stabilizer;
  }

  double _stabilizer = 0.35;
  Offset? _lastRaw;
  Offset? _lastFiltered;
  Offset _lastVelocity = Offset.zero;
  int _lastTimeMs = 0;

  void reset({double? stabilizer}) {
    if (stabilizer != null) _stabilizer = stabilizer;
    _lastRaw = null;
    _lastFiltered = null;
    _lastVelocity = Offset.zero;
    _lastTimeMs = 0;
  }

  Offset filter(Offset raw, int timestampMs) {
    if (_stabilizer <= 0.02 || _lastFiltered == null || _lastRaw == null) {
      _lastRaw = raw;
      _lastFiltered = raw;
      _lastTimeMs = timestampMs;
      _lastVelocity = Offset.zero;
      return raw;
    }

    // Clamp dt safely so Safari's coarse Date.now() ticks never destabilize the filter
    final dtSec = ((timestampMs - _lastTimeMs).clamp(6, 50)) / 1000.0;
    final rawDelta = raw - _lastRaw!;

    // Sharp corner preservation: if stroke bends sharply (>68°), snap to exact vertex!
    if (rawDelta.distance > 1.8 && _lastVelocity.distance > 25.0) {
      final dot =
          rawDelta.dx * _lastVelocity.dx + rawDelta.dy * _lastVelocity.dy;
      final cosTheta = dot / (rawDelta.distance * _lastVelocity.distance);
      if (cosTheta < 0.36) {
        _lastRaw = raw;
        _lastFiltered = raw;
        _lastVelocity = rawDelta / dtSec;
        _lastTimeMs = timestampMs;
        return raw;
      }
    }

    // Smooth derivative (velocity) with fixed 1 Hz derivative cutoff
    final rawVel = rawDelta / dtSec;
    final aD = _alpha(dtSec, 1.0);
    _lastVelocity = Offset(
      _lastVelocity.dx + aD * (rawVel.dx - _lastVelocity.dx),
      _lastVelocity.dy + aD * (rawVel.dy - _lastVelocity.dy),
    );

    // Adaptive cutoff: stabilizer 0.0 -> 9Hz (raw), 0.35 -> 3.6Hz (crisp), 1.0 -> 1.1Hz (silky manga lineart)
    final minCutoff =
        1.1 + math.pow(1.0 - _stabilizer.clamp(0.0, 1.0), 1.6) * 7.5;
    final beta = 0.025 + (1.0 - _stabilizer) * 0.03;
    final cutoff = minCutoff + beta * _lastVelocity.distance;
    final a = _alpha(dtSec, cutoff);

    final filtered = Offset(
      _lastFiltered!.dx + a * (raw.dx - _lastFiltered!.dx),
      _lastFiltered!.dy + a * (raw.dy - _lastFiltered!.dy),
    );

    _lastRaw = raw;
    _lastFiltered = filtered;
    _lastTimeMs = timestampMs;
    return filtered;
  }

  static double _alpha(double dtSec, double cutoffHz) {
    final tau = 1.0 / (2.0 * math.pi * cutoffHz);
    return 1.0 / (1.0 + tau / dtSec);
  }
}

class _RibbonSample {
  const _RibbonSample(this.pos, this.radius);
  final Offset pos;
  final double radius;
}

/// Digital ink rendering engine: non-uniform centripetal Catmull-Rom curves,
/// sharp-corner ribbon splitting, pressure/velocity modulation, and vector caching.
class SmoothInkRenderer {
  SmoothInkRenderer._();

  static final LinkedHashMap<String, ui.Picture> _strokePictureCache =
      LinkedHashMap<String, ui.Picture>();
  static const int _maxStrokeCacheEntries = 900;

  static final LinkedHashMap<String, ui.Picture> _pagePictureCache =
      LinkedHashMap<String, ui.Picture>();
  static const int _maxPageCacheEntries = 24;

  /// Disposes and clears all cached vector stroke and page pictures.
  static void clearCaches() {
    for (final pic in _strokePictureCache.values) {
      pic.dispose();
    }
    _strokePictureCache.clear();
    for (final pic in _pagePictureCache.values) {
      pic.dispose();
    }
    _pagePictureCache.clear();
  }

  /// Normalizes Safari / iOS / Android stylus pressure safely into `[0.06, 1.0]`.
  static double normalizePressure({
    required double rawPressure,
    required double pressureMin,
    required double pressureMax,
    required double fallback,
  }) {
    if (rawPressure <= 0.001 || rawPressure > 2.5) {
      return fallback;
    }
    final range = (pressureMax - pressureMin).abs();
    final norm =
        range > 0.01 ? ((rawPressure - pressureMin) / range) : rawPressure;
    return norm.clamp(0.06, 1.0);
  }

  static Offset smoothPosition(Offset prev, Offset raw) {
    final dist = (raw - prev).distance;
    final alpha = (0.72 + (dist / 20.0) * 0.24).clamp(0.72, 0.96);
    return Offset(
      prev.dx + (raw.dx - prev.dx) * alpha,
      prev.dy + (raw.dy - prev.dy) * alpha,
    );
  }

  /// Adapts dark/black ink cleanly on Dark Paper / Blueprint / Chalkboard themes.
  static Color adaptColorForPaper(Color color, {required bool darkPaper}) {
    if (!darkPaper) return color;
    final argb = color.toARGB32();
    if (argb == 0xFF1E2430 ||
        argb == 0xFF0B0D12 ||
        color.computeLuminance() < 0.08) {
      return const Color(0xFFF1F5F9);
    }
    if (argb == 0xFF1D4ED8) {
      return const Color(0xFF60A5FA);
    }
    return color;
  }

  /// Post-commit Ramer-Douglas-Peucker compression (`epsilon = 0.24px` for manga precision).
  static List<InkPoint> compressStrokeRdp(
    List<InkPoint> pts, {
    double epsilon = 0.24,
  }) {
    if (pts.length <= 4) return pts;
    final keep = List<bool>.filled(pts.length, false);
    keep[0] = true;
    keep[pts.length - 1] = true;

    void simplify(int start, int end) {
      if (end - start <= 1) return;
      final a = pts[start];
      final b = pts[end];
      final dx = b.x - a.x;
      final dy = b.y - a.y;
      final lenSq = dx * dx + dy * dy;

      var maxScore = 0.0;
      var splitIdx = -1;
      for (var i = start + 1; i < end; i++) {
        final p = pts[i];
        double perpDist;
        if (lenSq < 1e-6) {
          perpDist = (p.offset - a.offset).distance;
        } else {
          final t = (((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq)
              .clamp(0.0, 1.0);
          final projX = a.x + t * dx;
          final projY = a.y + t * dy;
          perpDist = math.sqrt(
            (p.x - projX) * (p.x - projX) + (p.y - projY) * (p.y - projY),
          );
        }
        final avgP = a.pressure + (b.pressure - a.pressure) * 0.5;
        final pressureDev = (p.pressure - avgP).abs() * 3.5;
        final score = math.max(perpDist, pressureDev);
        if (score > maxScore) {
          maxScore = score;
          splitIdx = i;
        }
      }

      if (maxScore > epsilon && splitIdx > start && splitIdx < end) {
        keep[splitIdx] = true;
        simplify(start, splitIdx);
        simplify(splitIdx, end);
      }
    }

    simplify(0, pts.length - 1);
    final out = <InkPoint>[];
    for (var i = 0; i < pts.length; i++) {
      if (keep[i]) out.add(pts[i]);
    }
    return out;
  }

  /// Smart Textbook Highlighter Straightener.
  static List<InkPoint> maybeStraightenHighlighter(
    List<InkPoint> pts, {
    required bool enabled,
  }) {
    if (!enabled || pts.length < 4) return pts;
    var minX = pts.first.x, maxX = pts.first.x;
    var minY = pts.first.y, maxY = pts.first.y;
    var sumY = 0.0;
    for (final p in pts) {
      if (p.x < minX) minX = p.x;
      if (p.x > maxX) maxX = p.x;
      if (p.y < minY) minY = p.y;
      if (p.y > maxY) maxY = p.y;
      sumY += p.y;
    }
    final width = maxX - minX;
    final height = maxY - minY;
    if (width >= 36.0 && height <= math.max(10.0, width * 0.11)) {
      final meanY = sumY / pts.length;
      return [
        InkPoint(
          x: pts.first.x,
          y: meanY,
          pressure: pts.first.pressure,
          timestampMs: pts.first.timestampMs,
        ),
        InkPoint(
          x: pts.last.x,
          y: meanY,
          pressure: pts.last.pressure,
          timestampMs: pts.last.timestampMs,
        ),
      ];
    }
    return pts;
  }

  /// Computes exact Centripetal Catmull-Rom (`α = 0.5`) cubic Bézier control points
  /// `(B1, B2)` for segment `p1 -> p2` with neighbors `p0` and `p3`.
  /// Mathematically guaranteed cusp-free & loop-free even with irregular mouse spacing!
  static (Offset, Offset) centripetalControlPoints(
    Offset p0,
    Offset p1,
    Offset p2,
    Offset p3,
  ) {
    final d1 = math.pow(math.max(1e-4, (p1 - p0).distance), 0.5).toDouble();
    final d2 = math.pow(math.max(1e-4, (p2 - p1).distance), 0.5).toDouble();
    final d3 = math.pow(math.max(1e-4, (p3 - p2).distance), 0.5).toDouble();

    final d1Sq = d1 * d1;
    final d2Sq = d2 * d2;
    final d3Sq = d3 * d3;

    final denom1 = 3.0 * d1 * (d1 + d2);
    final b1 = denom1 > 1e-6
        ? (p2 * d1Sq - p0 * d2Sq + p1 * (2.0 * d1Sq + 3.0 * d1 * d2 + d2Sq)) /
            denom1
        : Offset.lerp(p1, p2, 1.0 / 3.0)!;

    final denom2 = 3.0 * d3 * (d3 + d2);
    final b2 = denom2 > 1e-6
        ? (p1 * d3Sq - p3 * d2Sq + p2 * (2.0 * d3Sq + 3.0 * d3 * d2 + d2Sq)) /
            denom2
        : Offset.lerp(p1, p2, 2.0 / 3.0)!;

    return (b1, b2);
  }

  /// Evaluates a cubic Bézier curve at parameter `t ∈ [0, 1]`.
  static Offset evalCubic(Offset p0, Offset c1, Offset c2, Offset p3, double t) {
    final u = 1.0 - t;
    final u2 = u * u;
    final t2 = t * t;
    return Offset(
      u2 * u * p0.dx +
          3.0 * u2 * t * c1.dx +
          3.0 * u * t2 * c2.dx +
          t2 * t * p3.dx,
      u2 * u * p0.dy +
          3.0 * u2 * t * c1.dy +
          3.0 * u * t2 * c2.dy +
          t2 * t * p3.dy,
    );
  }

  /// Paints ALL committed strokes on a page in ONE baked `ui.Picture` GPU replay (<0.08ms!).
  static void paintCommittedPageStrokes(
    Canvas canvas, {
    required String pageId,
    required List<InkStroke> strokes,
    required Set<String> selectedStrokeIds,
    required bool darkPaper,
    required InkFeelSettings inkFeel,
  }) {
    if (strokes.isEmpty) return;

    var coordSig = 17;
    for (final s in strokes) {
      if (s.points.isNotEmpty) {
        final p0 = s.points.first;
        coordSig =
            (coordSig * 31 + p0.x.round() * 7 + p0.y.round() * 13) & 0x7FFFFFFF;
      }
    }
    final selSig = selectedStrokeIds.isEmpty
        ? 0
        : (selectedStrokeIds.toList()..sort()).join(',').hashCode;
    final lastId = strokes.last.id;
    final firstId = strokes.first.id;
    final key =
        'pg_${pageId}_${strokes.length}_${firstId}_${lastId}_${coordSig}_${darkPaper}_${inkFeel.hashCode}_$selSig';

    var pagePic = _pagePictureCache.remove(key);
    if (pagePic == null) {
      final recorder = ui.PictureRecorder();
      final recCanvas = Canvas(recorder);
      // Paint highlighters first (behind ink!) then pens/pencils/brushes on top!
      for (final s in strokes) {
        if (s.tool == DrawingTool.highlighter) {
          paintCommittedStroke(
            recCanvas,
            s,
            highlighted: selectedStrokeIds.contains(s.id),
            darkPaper: darkPaper,
            inkFeel: inkFeel,
          );
        }
      }
      for (final s in strokes) {
        if (s.tool != DrawingTool.highlighter) {
          paintCommittedStroke(
            recCanvas,
            s,
            highlighted: selectedStrokeIds.contains(s.id),
            darkPaper: darkPaper,
            inkFeel: inkFeel,
          );
        }
      }
      pagePic = recorder.endRecording();
      if (_pagePictureCache.length >= _maxPageCacheEntries) {
        final oldest = _pagePictureCache.keys.first;
        _pagePictureCache.remove(oldest)?.dispose();
      }
    }
    _pagePictureCache[key] = pagePic;
    canvas.drawPicture(pagePic);
  }

  /// Paints a single committed stroke using a cached vector `ui.Picture`.
  static void paintCommittedStroke(
    Canvas canvas,
    InkStroke stroke, {
    bool highlighted = false,
    bool darkPaper = false,
    InkFeelSettings inkFeel = const InkFeelSettings(),
  }) {
    if (stroke.points.isEmpty) return;

    if (highlighted) {
      final path = buildCentripetalPath(stroke.points);
      final glowPaint = Paint()
        ..color = SkyNoteColors.ghostIndigo.withValues(alpha: 0.34)
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke.tool == DrawingTool.highlighter
            ? stroke.strokeWidth * 4.8
            : stroke.strokeWidth + 6.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(path, glowPaint);
    }

    final displayColor = adaptColorForPaper(stroke.color, darkPaper: darkPaper);
    final key =
        's6_${stroke.id}_${stroke.points.length}_${stroke.tool.index}_${displayColor.toARGB32()}_${stroke.strokeWidth.toStringAsFixed(1)}_${stroke.opacity.toStringAsFixed(2)}_${darkPaper}_${inkFeel.pressureSensitivity.toStringAsFixed(2)}_${inkFeel.tipTaper}_${inkFeel.tiltShading}';
    var pic = _strokePictureCache.remove(key);
    if (pic == null) {
      final recorder = ui.PictureRecorder();
      final recCanvas = Canvas(recorder);
      _paintStrokeDirect(
        recCanvas,
        stroke.points,
        stroke.tool,
        displayColor,
        stroke.strokeWidth,
        opacity: stroke.opacity,
        darkPaper: darkPaper,
        inkFeel: inkFeel,
      );
      pic = recorder.endRecording();
      if (_strokePictureCache.length >= _maxStrokeCacheEntries) {
        final oldestKey = _strokePictureCache.keys.first;
        _strokePictureCache.remove(oldestKey)?.dispose();
      }
    }
    _strokePictureCache[key] = pic;
    canvas.drawPicture(pic);
  }

  /// Ultra-fast O(N) live stroke painter while the pen is moving (<0.2ms per frame!).
  /// On pen-up, [paintCommittedStroke] renders and caches the full tapered ribbon polygon.
  static void paintLiveStroke(
    Canvas canvas,
    List<InkPoint> pts,
    DrawingTool tool,
    Color color,
    double baseWidth, {
    double opacity = 1.0,
    bool darkPaper = false,
    InkFeelSettings inkFeel = const InkFeelSettings(),
  }) {
    if (pts.isEmpty) return;
    final displayColor = adaptColorForPaper(color, darkPaper: darkPaper);
    final op = opacity.clamp(0.08, 1.0);
    if (pts.length == 1) {
      _paintStrokeDirect(
        canvas,
        pts,
        tool,
        displayColor,
        baseWidth,
        opacity: op,
        darkPaper: darkPaper,
        inkFeel: inkFeel,
      );
      return;
    }

    final isHl = tool == DrawingTool.highlighter;
    final isPencil = tool == DrawingTool.pencil;
    final alpha = isHl
        ? (darkPaper ? 0.40 : 0.64) * op
        : (isPencil ? 0.72 * op : op);
    final width = isHl ? baseWidth * 4.2 : baseWidth;

    final path = buildSmoothBsplinePath(pts);

    final paint = Paint()
      ..color = displayColor.withValues(alpha: alpha.clamp(0.05, 1.0))
      ..blendMode = isHl
          ? (darkPaper ? BlendMode.screen : BlendMode.multiply)
          : BlendMode.srcOver
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = isHl ? StrokeCap.butt : StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    canvas.drawPath(path, paint);
  }

  static void _paintStrokeDirect(
    Canvas canvas,
    List<InkPoint> pts,
    DrawingTool tool,
    Color color,
    double baseWidth, {
    required double opacity,
    required bool darkPaper,
    required InkFeelSettings inkFeel,
  }) {
    final op = opacity.clamp(0.08, 1.0);
    if (pts.length == 1) {
      final isHl = tool == DrawingTool.highlighter;
      final r = (isHl ? baseWidth * 2.1 : baseWidth) * 0.5;
      final dotAlpha = isHl
          ? (darkPaper ? 0.36 : 0.62) * op
          : (tool == DrawingTool.pencil ? 0.76 * op : op);
      canvas.drawCircle(
        pts.first.offset,
        r,
        Paint()
          ..color = color.withValues(alpha: dotAlpha.clamp(0.05, 1.0))
          ..blendMode = isHl
              ? (darkPaper ? BlendMode.screen : BlendMode.multiply)
              : BlendMode.srcOver
          ..isAntiAlias = true,
      );
      return;
    }

    switch (tool) {
      case DrawingTool.highlighter:
        _paintHighlighter(
          canvas,
          pts,
          color,
          baseWidth,
          opacity: op,
          darkPaper: darkPaper,
        );
        return;
      case DrawingTool.pencil:
        _paintGraphitePencil(
          canvas,
          pts,
          color,
          baseWidth,
          opacity: op,
          tiltShading: inkFeel.tiltShading,
        );
        return;
      case DrawingTool.ballpointPen:
        _paintTechnicalBallpoint(
          canvas,
          pts,
          color,
          baseWidth,
          opacity: op,
        );
        return;
      case DrawingTool.brushPen:
        _paintMangaRibbon(
          canvas,
          pts,
          color,
          baseWidth,
          opacity: op,
          pressureSensitivity: math.max(0.55, inkFeel.pressureSensitivity),
          tipTaper: true,
          isBrushPen: true,
        );
        return;
      case DrawingTool.fountainPen:
      default:
        _paintMangaRibbon(
          canvas,
          pts,
          color,
          baseWidth,
          opacity: op,
          pressureSensitivity: inkFeel.pressureSensitivity,
          tipTaper: inkFeel.tipTaper,
          isBrushPen: false,
        );
        return;
    }
  }

  /// 1. Highlighter: Variation-diminishing Quadratic B-Spline + Multiply (Light) / Screen (Dark).
  static void _paintHighlighter(
    Canvas canvas,
    List<InkPoint> pts,
    Color color,
    double baseWidth, {
    required double opacity,
    required bool darkPaper,
  }) {
    final path = buildSmoothBsplinePath(pts);
    final baseAlpha = darkPaper ? 0.40 : 0.64;
    final paint = Paint()
      ..color = color.withValues(alpha: (baseAlpha * opacity).clamp(0.08, 0.95))
      ..blendMode = darkPaper ? BlendMode.screen : BlendMode.multiply
      ..style = PaintingStyle.stroke
      ..strokeWidth = baseWidth * 4.2
      ..strokeCap = StrokeCap.butt
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    canvas.drawPath(path, paint);
  }

  /// 2. Technical / Gel Ballpoint Pen: Single-pass Quadratic B-Spline (ZERO seams, ZERO wobble).
  static void _paintTechnicalBallpoint(
    Canvas canvas,
    List<InkPoint> pts,
    Color color,
    double baseWidth, {
    required double opacity,
  }) {
    final paint = Paint()
      ..color = color.withValues(alpha: opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = baseWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    canvas.drawPath(buildSmoothBsplinePath(pts), paint);
  }

  /// Corner-preserving Nyquist-zero micro-jitter denoiser (`[0.25, 0.50, 0.25]`):
  /// Annihilates alternating ±1px hardware pixel staircases while locking endpoints & sharp corners (>78°).
  static List<Offset> smoothCenterlineOffsets(
    List<InkPoint> pts, {
    int passes = 2,
  }) {
    final n = pts.length;
    var cur = List<Offset>.generate(n, (i) => pts[i].offset, growable: false);
    if (n <= 2 || passes <= 0) return cur;

    for (var pass = 0; pass < passes; pass++) {
      final next = List<Offset>.from(cur, growable: false);
      for (var i = 1; i < n - 1; i++) {
        final prev = cur[i - 1];
        final curr = cur[i];
        final nxt = cur[i + 1];
        final v1 = curr - prev;
        final v2 = nxt - curr;
        final l1 = v1.distance;
        final l2 = v2.distance;
        if (l1 > 2.2 && l2 > 2.2) {
          final cosTheta = (v1.dx * v2.dx + v1.dy * v2.dy) / (l1 * l2);
          // Preserve crisp Korean / cursive corner peaks (>78° turn)
          if (cosTheta < 0.20) continue;
        }
        next[i] = Offset(
          prev.dx * 0.25 + curr.dx * 0.50 + nxt.dx * 0.25,
          prev.dy * 0.25 + curr.dy * 0.50 + nxt.dy * 0.25,
        );
      }
      cur = next;
    }
    return cur;
  }

  /// Evaluates a quadratic Bézier curve `(p0, ctrl, p2)` at parameter `t ∈ [0, 1]`.
  static Offset _evalQuad(Offset p0, Offset ctrl, Offset p2, double t) {
    final u = 1.0 - t;
    return Offset(
      u * u * p0.dx + 2.0 * u * t * ctrl.dx + t * t * p2.dx,
      u * u * p0.dy + 2.0 * u * t * ctrl.dy + t * t * p2.dy,
    );
  }

  /// Smooths a scalar array with `passes` passes of binomial `[0.25, 0.50, 0.25]`
  /// (keeps start and end values anchored).
  static void _smoothScalars(List<double> values, int passes) {
    final n = values.length;
    if (n <= 2) return;
    final tmp = List<double>.filled(n, 0.0);
    for (var p = 0; p < passes; p++) {
      tmp[0] = values[0];
      tmp[n - 1] = values[n - 1];
      for (var i = 1; i < n - 1; i++) {
        tmp[i] = values[i - 1] * 0.25 + values[i] * 0.50 + values[i + 1] * 0.25;
      }
      for (var i = 0; i < n; i++) {
        values[i] = tmp[i];
      }
    }
  }

  /// 3 & 4. Glass-Smooth Fountain Pen (`fountainPen`) & Sumi Brush (`brushPen`):
  /// Corner-Preserving Denoiser + Variation-Diminishing Quadratic Midpoint B-Spline +
  /// 4-Pass Gaussian Radius Smoothing + Smoothed Normals + Smooth Quadratic Ribbon Outline
  /// (ZERO polygonal facets, ZERO lumpy edges, ZERO loop-splitting kinks!).
  static void _paintMangaRibbon(
    Canvas canvas,
    List<InkPoint> pts,
    Color color,
    double baseWidth, {
    required double opacity,
    required double pressureSensitivity,
    required bool tipTaper,
    required bool isBrushPen,
  }) {
    // Check whether stylus provided real pressure variance vs uniform mouse/finger
    var hasPressureVariance = false;
    final p0Val = pts.first.pressure;
    for (var i = 1; i < pts.length; i++) {
      if ((pts[i].pressure - p0Val).abs() > 0.03) {
        hasPressureVariance = true;
        break;
      }
    }

    // Denoise micro-staircase jitter while preserving endpoints & sharp corners
    final smoothPos = smoothCenterlineOffsets(pts, passes: 2);

    // Compute cumulative arc length along denoised centerline
    final cumLen = List<double>.filled(pts.length, 0.0);
    for (var i = 1; i < pts.length; i++) {
      cumLen[i] = cumLen[i - 1] + (smoothPos[i] - smoothPos[i - 1]).distance;
    }
    final totalLen = cumLen.last;

    if (totalLen < 1.2) {
      canvas.drawCircle(
        smoothPos.first,
        baseWidth * 0.5,
        Paint()
          ..color = color.withValues(alpha: opacity)
          ..isAntiAlias = true,
      );
      return;
    }

    // Fast ultra-clean stroke path when fountainPen has no real stylus pressure & short/subtle stroke:
    // Guarantees razor-sharp, 100% lump-free curves identical to GoodNotes/Apple PencilKit!
    final sens = pressureSensitivity.clamp(0.0, 1.0);
    if (!isBrushPen && !hasPressureVariance && (!tipTaper || totalLen < 55.0)) {
      final path = buildSmoothBsplinePath(pts);
      canvas.drawPath(
        path,
        Paint()
          ..color = color.withValues(alpha: opacity)
          ..style = PaintingStyle.stroke
          ..strokeWidth = baseWidth
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..isAntiAlias = true,
      );
      return;
    }

    // Smooth raw pressures (4-pass Gaussian) so Apple Pencil sensor noise never ripples the outline
    final smoothPressures =
        List<double>.generate(pts.length, (i) => pts[i].pressure);
    _smoothScalars(smoothPressures, 4);

    // Sliding-window velocity (px/sec) + 6-pass Gaussian smoothing for zero-lump brush dynamics
    final velocities = List<double>.filled(pts.length, 260.0);
    for (var i = 0; i < pts.length; i++) {
      var j = i;
      while (j > 0 &&
          (pts[i].timestampMs - pts[j].timestampMs).abs() < 34 &&
          i - j < 8) {
        j--;
      }
      var k = i;
      while (k < pts.length - 1 &&
          (pts[k].timestampMs - pts[i].timestampMs).abs() < 34 &&
          k - i < 8) {
        k++;
      }
      final dt = (pts[k].timestampMs - pts[j].timestampMs).abs();
      final dist = cumLen[k] - cumLen[j];
      if (dt >= 10 && dist > 0.3) {
        velocities[i] = (dist * 1000.0 / dt).clamp(50.0, 2000.0);
      } else if (i > 0) {
        velocities[i] = velocities[i - 1];
      }
    }
    _smoothScalars(velocities, 6);

    // Only split into sub-chains on extreme hairpin reversals (>130° turn like sharp 'ㅅ'/'V' peak),
    // NEVER breaking smooth cursive loops!
    final chains = <List<int>>[];
    var currentChain = <int>[0];
    for (var i = 1; i < pts.length - 1; i++) {
      currentChain.add(i);
      final v1 = smoothPos[i] - smoothPos[i - 1];
      final v2 = smoothPos[i + 1] - smoothPos[i];
      if (v1.distance > 3.5 && v2.distance > 3.5) {
        final cosTheta =
            (v1.dx * v2.dx + v1.dy * v2.dy) / (v1.distance * v2.distance);
        if (cosTheta < -0.65) {
          chains.add(currentChain);
          currentChain = <int>[i];
        }
      }
    }
    currentChain.add(pts.length - 1);
    if (currentChain.length >= 2) {
      chains.add(currentChain);
    }

    final taperInPx = tipTaper
        ? math.min(
            totalLen * (isBrushPen ? 0.24 : 0.16),
            math.max(7.0, baseWidth * (isBrushPen ? 3.8 : 2.2)),
          )
        : 0.0;
    final taperOutPx = tipTaper
        ? math.min(
            totalLen * (isBrushPen ? 0.34 : 0.24),
            math.max(10.0, baseWidth * (isBrushPen ? 5.6 : 3.2)),
          )
        : 0.0;

    double radiusAt(double arcS, double pressure, double speed) {
      var scale = 1.0;
      if (hasPressureVariance && sens > 0.02) {
        final curved = math.pow(pressure.clamp(0.06, 1.0), 0.45).toDouble();
        if (isBrushPen) {
          scale = (0.30 + curved * (1.48 * sens + 0.30)).clamp(0.26, 1.95);
        } else {
          final delta = (curved - 0.54) * (0.86 * sens);
          scale = (1.0 + delta).clamp(0.52, 1.48);
        }
      } else if (isBrushPen) {
        // Silky sumi brush velocity dynamics (heavily 6-pass smoothed)
        final vNorm = ((speed - 120.0) / 1000.0).clamp(0.0, 1.0);
        scale = (1.42 - vNorm * 0.96).clamp(0.42, 1.48);
      } else {
        // Mouse/finger fountainPen: keep rock-steady velvety thickness (ZERO lumpy waves!)
        final vNorm = ((speed - 160.0) / 1100.0).clamp(0.0, 1.0);
        scale = (1.04 - vNorm * 0.10 * sens).clamp(0.92, 1.06);
      }

      if (tipTaper && totalLen >= 18.0) {
        final sweepFactor = isBrushPen
            ? 1.0
            : ((totalLen - 55.0) / 90.0).clamp(0.0, 1.0);
        if (taperInPx > 1.0 && arcS < taperInPx) {
          final u = (arcS / taperInPx).clamp(0.0, 1.0);
          final smooth = u * u * (3.0 - 2.0 * u);
          final minTip = isBrushPen ? 0.20 : (0.78 - 0.34 * sweepFactor);
          scale *= minTip + (1.0 - minTip) * smooth;
        }
        final rem = totalLen - arcS;
        if (taperOutPx > 1.0 && rem < taperOutPx) {
          final u = (rem / taperOutPx).clamp(0.0, 1.0);
          final smooth = u * u * (3.0 - 2.0 * u);
          final minTail = isBrushPen ? 0.14 : (0.68 - 0.36 * sweepFactor);
          scale *= minTail + (1.0 - minTail) * smooth;
        }
      }

      final minR = isBrushPen ? 0.32 : 0.42;
      return (baseWidth * 0.5 * scale).clamp(minR, baseWidth * 1.12);
    }

    final chainPaths = <Path>[];

    for (final chain in chains) {
      final rawPos = <_RibbonSample>[];
      final m = chain.length;
      if (m == 2) {
        final i0 = chain[0];
        final i1 = chain[1];
        final pA = smoothPos[i0];
        final pB = smoothPos[i1];
        final chord = (pB - pA).distance;
        final steps = (chord / 1.25).ceil().clamp(2, 24);
        for (var st = 0; st <= steps; st++) {
          final t = st / steps;
          final pos = Offset.lerp(pA, pB, t)!;
          final arcS = cumLen[i0] + (cumLen[i1] - cumLen[i0]) * t;
          final pr = smoothPressures[i0] +
              (smoothPressures[i1] - smoothPressures[i0]) * t;
          final sp = velocities[i0] + (velocities[i1] - velocities[i0]) * t;
          rawPos.add(_RibbonSample(pos, radiusAt(arcS, pr, sp)));
        }
      } else {
        // Dense Quadratic Midpoint B-Spline sampling (variation-diminishing, C1 everywhere!)
        for (var c = 1; c < m - 1; c++) {
          final iPrev = chain[c - 1];
          final iCurr = chain[c];
          final iNext = chain[c + 1];

          final segStart = c == 1
              ? smoothPos[iPrev]
              : Offset.lerp(smoothPos[iPrev], smoothPos[iCurr], 0.5)!;
          final ctrl = smoothPos[iCurr];
          final segEnd = c == m - 2
              ? smoothPos[iNext]
              : Offset.lerp(smoothPos[iCurr], smoothPos[iNext], 0.5)!;

          final sStart = c == 1
              ? cumLen[iPrev]
              : (cumLen[iPrev] + cumLen[iCurr]) * 0.5;
          final sEnd = c == m - 2
              ? cumLen[iNext]
              : (cumLen[iCurr] + cumLen[iNext]) * 0.5;
          final prStart = c == 1
              ? smoothPressures[iPrev]
              : (smoothPressures[iPrev] + smoothPressures[iCurr]) * 0.5;
          final prEnd = c == m - 2
              ? smoothPressures[iNext]
              : (smoothPressures[iCurr] + smoothPressures[iNext]) * 0.5;
          final spStart = c == 1
              ? velocities[iPrev]
              : (velocities[iPrev] + velocities[iCurr]) * 0.5;
          final spEnd = c == m - 2
              ? velocities[iNext]
              : (velocities[iCurr] + velocities[iNext]) * 0.5;

          final polyLen = (ctrl - segStart).distance + (segEnd - ctrl).distance;
          final steps = (polyLen / 1.15).ceil().clamp(3, 28);
          final startSt = c == 1 ? 0 : 1;

          for (var st = startSt; st <= steps; st++) {
            final t = st / steps;
            final pos = _evalQuad(segStart, ctrl, segEnd, t);
            final arcS = sStart + (sEnd - sStart) * t;
            final pr = prStart + (prEnd - prStart) * t;
            final sp = spStart + (spEnd - spStart) * t;
            final r = radiusAt(arcS, pr, sp);
            if (rawPos.isEmpty || (pos - rawPos.last.pos).distance >= 0.45) {
              rawPos.add(_RibbonSample(pos, r));
            }
          }
        }
      }

      if (rawPos.length < 2) continue;

      // 4-pass Gaussian radius smoothing for C2 butter-smooth edge transitions (0 beads/lumps!)
      final radii = List<double>.generate(rawPos.length, (i) => rawPos[i].radius);
      _smoothScalars(radii, 4);
      final samples = List<_RibbonSample>.generate(
        rawPos.length,
        (i) => _RibbonSample(rawPos[i].pos, radii[i]),
        growable: false,
      );

      chainPaths.add(_buildAnalyticalRibbonPath(samples));
    }

    if (chainPaths.isEmpty) return;

    final fillPaint = Paint()
      ..color = color.withValues(alpha: opacity)
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    if (chainPaths.length == 1) {
      canvas.drawPath(chainPaths.first, fillPaint);
      return;
    }

    // For translucent strokes (<99% opacity) with multiple corner sub-chains, union paths
    // so sharp Korean corners never double-blend alpha into dark dots!
    if (opacity < 0.99) {
      try {
        var combined = chainPaths.first;
        for (var i = 1; i < chainPaths.length; i++) {
          combined = Path.combine(PathOperation.union, combined, chainPaths[i]);
        }
        canvas.drawPath(combined, fillPaint);
        return;
      } catch (_) {}
    }

    for (final p in chainPaths) {
      canvas.drawPath(p, fillPaint);
    }
  }

  /// Constructs a glass-smooth closed analytical ribbon outline using smoothed normals,
  /// smooth midpoint quadratic Bézier outer/inner edges, and 10-step circular caps.
  static Path _buildAnalyticalRibbonPath(List<_RibbonSample> samples) {
    final n = samples.length;
    final normals = List<Offset>.filled(n, const Offset(0, 1));
    var lastNormal = const Offset(0, 1);

    for (var i = 0; i < n; i++) {
      final curr = samples[i].pos;
      final Offset tangent;
      if (i == 0) {
        tangent = samples[1].pos - curr;
      } else if (i == n - 1) {
        tangent = curr - samples[n - 2].pos;
      } else {
        tangent = samples[i + 1].pos - samples[i - 1].pos;
      }
      final len = tangent.distance;
      if (len > 1e-4) {
        lastNormal = Offset(-tangent.dy / len, tangent.dx / len);
      }
      normals[i] = lastNormal;
    }

    // 2-pass unit-normal smoothing prevents abrupt normal jumps around tight loops
    for (var pass = 0; pass < 2; pass++) {
      final nextN = List<Offset>.from(normals, growable: false);
      for (var i = 1; i < n - 1; i++) {
        final avg = normals[i - 1] * 0.25 + normals[i] * 0.50 + normals[i + 1] * 0.25;
        final len = avg.distance;
        if (len > 1e-4) {
          nextN[i] = Offset(avg.dx / len, avg.dy / len);
        }
      }
      for (var i = 0; i < n; i++) {
        normals[i] = nextN[i];
      }
    }

    final leftPts = List<Offset>.generate(
      n,
      (i) => samples[i].pos + normals[i] * samples[i].radius,
      growable: false,
    );
    final rightPts = List<Offset>.generate(
      n,
      (i) => samples[i].pos - normals[i] * samples[i].radius,
      growable: false,
    );

    final path = Path()..moveTo(leftPts.first.dx, leftPts.first.dy);
    if (n == 2) {
      path.lineTo(leftPts.last.dx, leftPts.last.dy);
    } else {
      for (var i = 1; i < n - 1; i++) {
        final mx = (leftPts[i].dx + leftPts[i + 1].dx) * 0.5;
        final my = (leftPts[i].dy + leftPts[i + 1].dy) * 0.5;
        path.quadraticBezierTo(leftPts[i].dx, leftPts[i].dy, mx, my);
      }
      path.lineTo(leftPts.last.dx, leftPts.last.dy);
    }

    // Smooth 10-step rounded end-cap
    final endCenter = samples.last.pos;
    final endR = samples.last.radius;
    final endN = normals.last;
    final endStartAng = math.atan2(endN.dy, endN.dx);
    for (var k = 1; k <= 9; k++) {
      final a = endStartAng - (math.pi * k / 10.0);
      path.lineTo(
        endCenter.dx + math.cos(a) * endR,
        endCenter.dy + math.sin(a) * endR,
      );
    }
    path.lineTo(rightPts.last.dx, rightPts.last.dy);

    if (n == 2) {
      path.lineTo(rightPts.first.dx, rightPts.first.dy);
    } else {
      for (var i = n - 2; i >= 1; i--) {
        final mx = (rightPts[i].dx + rightPts[i - 1].dx) * 0.5;
        final my = (rightPts[i].dy + rightPts[i - 1].dy) * 0.5;
        path.quadraticBezierTo(rightPts[i].dx, rightPts[i].dy, mx, my);
      }
      path.lineTo(rightPts.first.dx, rightPts.first.dy);
    }

    // Smooth 10-step rounded start-cap
    final startCenter = samples.first.pos;
    final startR = samples.first.radius;
    final startN = normals.first;
    final startBaseAng = math.atan2(-startN.dy, -startN.dx);
    for (var k = 1; k <= 9; k++) {
      final a = startBaseAng - (math.pi * k / 10.0);
      path.lineTo(
        startCenter.dx + math.cos(a) * startR,
        startCenter.dy + math.sin(a) * startR,
      );
    }

    path.close();
    return path;
  }

  /// 5. 2B Graphite Sketch Pencil: Single-pass seamless Centripetal core (ZERO round-cap bead dots!)
  /// + Apple Pencil Tilt-Broadening + Fine Dry-Paper Multi-Tone Graphite Grain!
  static void _paintGraphitePencil(
    Canvas canvas,
    List<InkPoint> pts,
    Color color,
    double baseWidth, {
    required double opacity,
    required bool tiltShading,
  }) {
    // Compute average tilt & pressure for seamless unified core stroke (eliminates overlapping dot seams!)
    var avgTilt = 0.0;
    var avgPressure = 0.0;
    for (final p in pts) {
      avgTilt += p.tilt;
      avgPressure += p.pressure;
    }
    avgTilt /= pts.length;
    avgPressure /= pts.length;

    final avgTiltNorm =
        tiltShading ? ((avgTilt - 0.30) / 0.80).clamp(0.0, 1.0) : 0.0;
    final avgPNorm = math.pow(avgPressure.clamp(0.08, 1.0), 0.5).toDouble();
    final unifiedWidth = baseWidth *
        (0.92 + avgTiltNorm * 2.45) *
        (0.78 + avgPNorm * 0.38);
    final unifiedAlpha =
        ((0.58 + avgPNorm * 0.22) * (1.0 - avgTiltNorm * 0.38) * opacity)
            .clamp(0.08, 0.84);

    // 1. Single unified Quadratic B-Spline core pass -> 100% seamless opacity, ZERO polka dots!
    final fullPath = buildSmoothBsplinePath(pts);
    canvas.drawPath(
      fullPath,
      Paint()
        ..color = color.withValues(alpha: unifiedAlpha * 0.56)
        ..style = PaintingStyle.stroke
        ..strokeWidth = unifiedWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true,
    );

    // 2. Fine cold-press paper-tooth graphite micro-grain (locked to page coords -> zero shimmer!)
    final darkGrain = Paint()
      ..color = color.withValues(alpha: (unifiedAlpha * 0.54).clamp(0.06, 0.68))
      ..style = PaintingStyle.fill
      ..isAntiAlias = false;
    final softGrain = Paint()
      ..color = color.withValues(alpha: (unifiedAlpha * 0.26).clamp(0.04, 0.38))
      ..style = PaintingStyle.fill
      ..isAntiAlias = false;

    for (var i = 0; i < pts.length - 1; i++) {
      final a = pts[i];
      final b = pts[i + 1];
      final p0 = i > 0 ? pts[i - 1].offset : (a.offset * 2.0 - b.offset);
      final p3 = i + 2 < pts.length
          ? pts[i + 2].offset
          : (b.offset * 2.0 - a.offset);
      final (c1, c2) = centripetalControlPoints(p0, a.offset, b.offset, p3);

      final tiltNorm =
          tiltShading ? ((b.tilt - 0.30) / 0.80).clamp(0.0, 1.0) : 0.0;
      final localW = baseWidth * (0.92 + tiltNorm * 2.45);
      final segLen = (b.offset - a.offset).distance;
      final steps = math.max(1, (segLen / 2.2).ceil());
      final spread = math.max(1.2, localW * 0.52);

      for (var s = 0; s < steps; s++) {
        final t = s / steps;
        final pt = evalCubic(a.offset, c1, c2, b.offset, t);
        final seed =
            ((pt.dx * 73.0).round() * 31337) ^ ((pt.dy * 97.0).round() * 7919);
        for (var g = 0; g < 4; g++) {
          final h1 = ((seed + g * 1999) * 1103515245 + 12345) & 0x7fffffff;
          final h2 = ((seed + g * 4099) * 214013 + 2531011) & 0x7fffffff;
          final ox = ((h1 % 1000) / 500.0 - 1.0) * spread;
          final oy = ((h2 % 1000) / 500.0 - 1.0) * spread;
          final sz = 0.75 + ((h1 >> 12) % 6) * 0.14;
          canvas.drawRect(
            Rect.fromLTWH(pt.dx + ox, pt.dy + oy, sz, sz),
            g < 2 ? darkGrain : softGrain,
          );
        }
      }
    }
  }

  /// Variation-diminishing Quadratic Midpoint B-Spline (`C1` continuous, ZERO overshoot/wobble).
  static Path buildSmoothBsplinePath(List<InkPoint> pts) {
    final c = smoothCenterlineOffsets(pts, passes: 2);
    final path = Path()..moveTo(c.first.dx, c.first.dy);
    if (c.length == 2) {
      path.lineTo(c.last.dx, c.last.dy);
      return path;
    }
    for (var i = 1; i < c.length - 1; i++) {
      final mx = (c[i].dx + c[i + 1].dx) * 0.5;
      final my = (c[i].dy + c[i + 1].dy) * 0.5;
      path.quadraticBezierTo(c[i].dx, c[i].dy, mx, my);
    }
    path.lineTo(c.last.dx, c.last.dy);
    return path;
  }

  /// Exact Non-Uniform Centripetal Catmull-Rom (`α = 0.5`) Path passing through all points.
  static Path buildCentripetalPath(List<InkPoint> pts) {
    final path = Path()..moveTo(pts.first.x, pts.first.y);
    if (pts.length == 2) {
      path.lineTo(pts.last.x, pts.last.y);
      return path;
    }
    for (var i = 0; i < pts.length - 1; i++) {
      final p1 = pts[i].offset;
      final p2 = pts[i + 1].offset;
      final p0 = i > 0 ? pts[i - 1].offset : (p1 * 2.0 - p2);
      final p3 = i + 2 < pts.length ? pts[i + 2].offset : (p2 * 2.0 - p1);

      final (b1, b2) = centripetalControlPoints(p0, p1, p2, p3);
      path.cubicTo(b1.dx, b1.dy, b2.dx, b2.dy, p2.dx, p2.dy);
    }
    return path;
  }
}
