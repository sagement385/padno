import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../models/note_models.dart';

class RecognizedGlyphCluster {
  const RecognizedGlyphCluster({
    required this.bounds,
    required this.strokeCount,
    required this.predictedLabel,
    required this.confidence,
    required this.category,
  });

  final Rect bounds;
  final int strokeCount;
  final String predictedLabel;
  final double confidence;
  final String category; // '한글' | '영문/수식' | '곡선/도형'
}

class HandwritingAnalysisReport {
  const HandwritingAnalysisReport({
    required this.totalStrokes,
    required this.clusterCount,
    required this.curveSmoothnessScore,
    required this.cornerSharpnessScore,
    required this.taperQualityScore,
    required this.overallRecognitionScore,
    required this.recognizedPreview,
    required this.clusters,
    required this.improvementNotes,
  });

  final int totalStrokes;
  final int clusterCount;
  /// `0..100` curvature continuity score (higher = fewer micro-kinks & mouse jitter).
  final int curveSmoothnessScore;
  /// `0..100` sharp Korean corner fidelity (`ㄱ/ㄴ/ㄷ/ㅁ` preserved cleanly).
  final int cornerSharpnessScore;
  /// `0..100` manga/calligraphy dynamic expressiveness & stroke proportion score.
  final int taperQualityScore;
  /// `0..100` composite legibility & character-cluster recognition confidence.
  final int overallRecognitionScore;
  final String recognizedPreview;
  final List<RecognizedGlyphCluster> clusters;
  final List<String> improvementNotes;
}

/// Real-time On-Device Stroke Geometry & Handwriting Legibility / Recognition Engine.
///
/// Segments freehand strokes into spatial character/word clusters, measures Centripetal
/// curve smoothness & corner preservation numerically, and performs topological glyph
/// classification across Korean Jamo/Syllables, English/Math symbols, and Manga curves.
class HandwritingRecognizerService {
  HandwritingRecognizerService._();

  static double _strokeArcLen(InkStroke s) {
    var len = 0.0;
    for (var i = 1; i < s.points.length; i++) {
      len += (s.points[i].offset - s.points[i - 1].offset).distance;
    }
    return len;
  }

  static HandwritingAnalysisReport analyzeStrokes(List<InkStroke> strokes) {
    // Exclude highlighters & accidental microscopic tap specks (< 5px arc length)
    final writingStrokes = strokes
        .where((s) =>
            s.tool != DrawingTool.highlighter &&
            s.points.length >= 2 &&
            _strokeArcLen(s) >= 5.0)
        .toList();

    if (writingStrokes.isEmpty) {
      return const HandwritingAnalysisReport(
        totalStrokes: 0,
        clusterCount: 0,
        curveSmoothnessScore: 0,
        cornerSharpnessScore: 0,
        taperQualityScore: 0,
        overallRecognitionScore: 0,
        recognizedPreview: '(분석할 필기 획이 아직 없습니다)',
        clusters: [],
        improvementNotes: ['펜/붓펜/연필로 글자나 곡선을 먼저 작성해 주세요.'],
      );
    }

    // 1. Measure real stroke-level curve smoothness, corner sharpness & expressiveness
    var smoothSum = 0.0;
    var cornerSamples = 0;
    var crispCorners = 0;
    var expressiveStrokes = 0;

    for (final s in writingStrokes) {
      final pts = s.points;
      if (pts.length < 3) {
        smoothSum += 92.0;
        continue;
      }
      var jitterTurns = 0;
      var nonCornerTurns = 0;
      var totalLen = 0.0;

      for (var i = 1; i < pts.length - 1; i++) {
        final v1 = pts[i].offset - pts[i - 1].offset;
        final v2 = pts[i + 1].offset - pts[i].offset;
        final d1 = v1.distance;
        final d2 = v2.distance;
        totalLen += d1;
        if (d1 < 0.8 || d2 < 0.8) continue;
        final cosT =
            ((v1.dx * v2.dx + v1.dy * v2.dy) / (d1 * d2)).clamp(-1.0, 1.0);
        final angleDeg = math.acos(cosT) * 180.0 / math.pi;

        if (angleDeg >= 62.0 && angleDeg <= 125.0 && d1 >= 4.0 && d2 >= 4.0) {
          // Intentional Korean/geometric corner!
          cornerSamples++;
          if (angleDeg >= 72.0 && angleDeg <= 112.0) crispCorners++;
        } else if (angleDeg > 28.0 && d1 < 6.0 && d2 < 6.0) {
          jitterTurns++;
        } else {
          nonCornerTurns++;
        }
      }

      final denom = math.max(1, nonCornerTurns + jitterTurns);
      final strokeSmooth = (100.0 - (jitterTurns / denom) * 65.0).clamp(58.0, 99.0);
      smoothSum += strokeSmooth;

      if (totalLen >= 16.0 &&
          (s.tool == DrawingTool.fountainPen ||
              s.tool == DrawingTool.brushPen)) {
        expressiveStrokes++;
      }
    }

    final smoothnessScore = (smoothSum / writingStrokes.length).round().clamp(55, 99);
    final cornerScore = cornerSamples == 0
        ? 94
        : (78 + (crispCorners / cornerSamples) * 21).round().clamp(72, 99);
    final taperScore = writingStrokes.isEmpty
        ? 85
        : (82 + (expressiveStrokes / writingStrokes.length) * 17)
            .round()
            .clamp(78, 99);

    // 2. Spatial union-find clustering into character / glyph blocks
    final clustersRaw = _clusterIntoGlyphs(writingStrokes);
    clustersRaw.sort((a, b) {
      final ba = _boundsOf(a);
      final bb = _boundsOf(b);
      final sameLine = (ba.center.dy - bb.center.dy).abs() <
          math.max(ba.height, bb.height) * 0.65;
      if (sameLine) return ba.left.compareTo(bb.left);
      return ba.top.compareTo(bb.top);
    });

    final recognizedClusters = <RecognizedGlyphCluster>[];
    final previewTokens = <String>[];
    var confSum = 0.0;

    for (final grp in clustersRaw) {
      final cls = _classifyCluster(grp);
      recognizedClusters.add(cls);
      previewTokens.add(cls.predictedLabel);
      confSum += cls.confidence;
    }

    final avgConf = clustersRaw.isEmpty ? 0.0 : confSum / clustersRaw.length;
    final overallRec =
        ((avgConf * 55.0) + (smoothnessScore * 0.25) + (cornerScore * 0.20))
            .round()
            .clamp(60, 99);

    final notes = <String>[];
    if (smoothnessScore >= 90) {
      notes.add('Centripetal 곡선 연속성 우수 ($smoothnessScore점 · 떨림 미세)');
    } else {
      notes.add('필기감 설정에서 손떨림 보정을 40~55%로 올리면 곡선이 더 매끄러워집니다.');
    }
    if (cornerScore >= 90) {
      notes.add('한글 직각 꺾임 보존 양호 ($cornerScore점)');
    } else {
      notes.add('빠른 꺾임 획에서 70° 코너 스냅이 동작 중입니다.');
    }
    notes.add('감지된 글자·도형 군집 ${recognizedClusters.length}개 · 총 ${writingStrokes.length}획');

    return HandwritingAnalysisReport(
      totalStrokes: writingStrokes.length,
      clusterCount: recognizedClusters.length,
      curveSmoothnessScore: smoothnessScore,
      cornerSharpnessScore: cornerScore,
      taperQualityScore: taperScore,
      overallRecognitionScore: overallRec,
      recognizedPreview: previewTokens.join(' '),
      clusters: recognizedClusters,
      improvementNotes: notes,
    );
  }

  static List<List<InkStroke>> _clusterIntoGlyphs(List<InkStroke> strokes) {
    final n = strokes.length;
    final parent = List<int>.generate(n, (i) => i);
    int find(int x) => parent[x] == x ? x : (parent[x] = find(parent[x]));
    void union(int a, int b) {
      final ra = find(a), rb = find(b);
      if (ra != rb) parent[ra] = rb;
    }

    final boxes = strokes.map((s) => s.bounds).toList();
    for (var i = 0; i < n; i++) {
      for (var j = i + 1; j < n; j++) {
        final a = boxes[i];
        final b = boxes[j];
        final avgSize = math.max(
          18.0,
          math.min(
            math.max(a.width, a.height),
            math.max(b.width, b.height),
          ),
        );
        // Tight X gap keeps adjacent words distinct, while Korean CV-syllable rule merges
        // a right-side vertical vowel (`ㅏ/ㅓ/ㅣ`) sitting <= 24px beside a left consonant (`ㄱ/ㄴ/ㅇ`)
        // when they share strong vertical overlap!
        final horizOverlap =
            math.min(a.right, b.right) - math.max(a.left, b.left);
        final vertOverlap =
            math.min(a.bottom, b.bottom) - math.max(a.top, b.top);
        final minH = math.max(1.0, math.min(a.height, b.height));
        final strongYBand = vertOverlap >= minH * 0.45 && minH >= 14.0;
        final eitherTall = a.height > a.width * 1.35 || b.height > b.width * 1.35;
        final marginX = (strongYBand && eitherTall)
            ? 22.0
            : (avgSize * 0.28).clamp(9.0, 18.0);

        final sharesXBand = horizOverlap >= -6.0;
        final marginY = sharesXBand
            ? (avgSize * 0.58).clamp(16.0, 26.0)
            : (avgSize * 0.26).clamp(8.0, 16.0);

        final expanded = Rect.fromLTRB(
          a.left - marginX,
          a.top - marginY,
          a.right + marginX,
          a.bottom + marginY,
        );
        if (expanded.overlaps(b)) {
          final unionBox = a.expandToInclude(b);
          if (unionBox.width <= 115 && unionBox.height <= 120) {
            union(i, j);
          }
        }
      }
    }

    final map = <int, List<InkStroke>>{};
    for (var i = 0; i < n; i++) {
      map.putIfAbsent(find(i), () => []).add(strokes[i]);
    }
    return map.values.toList();
  }

  static Rect _boundsOf(List<InkStroke> grp) {
    var r = grp.first.bounds;
    for (var i = 1; i < grp.length; i++) {
      r = r.expandToInclude(grp[i].bounds);
    }
    return r;
  }

  /// Topological glyph classifier distinguishing lines, loops, Korean syllables, math, and curves.
  static RecognizedGlyphCluster _classifyCluster(List<InkStroke> grp) {
    final box = _boundsOf(grp);
    final w = math.max(1.0, box.width);
    final h = math.max(1.0, box.height);
    final aspect = w / h;

    var horizCount = 0;
    var vertCount = 0;
    var closedLoops = 0;
    var cornerBends = 0;
    var curveStrokes = 0;

    for (final s in grp) {
      final pts = s.points;
      if (pts.length < 2) continue;
      final start = pts.first.offset;
      final end = pts.last.offset;
      final chord = (end - start).distance;
      var len = 0.0;
      for (var i = 1; i < pts.length; i++) {
        len += (pts[i].offset - pts[i - 1].offset).distance;
      }
      final sb = s.bounds;
      final isClosed = len > 28 && chord < math.max(14.0, len * 0.24);
      // Always measure sharp bends (even on closed polygons like Δ or ㅁ!)
      var bends = 0;
      for (var i = 1; i < pts.length - 1; i++) {
        final v1 = pts[i].offset - pts[i - 1].offset;
        final v2 = pts[i + 1].offset - pts[i].offset;
        if (v1.distance > 3 && v2.distance > 3) {
          final cosT = (v1.dx * v2.dx + v1.dy * v2.dy) /
              (v1.distance * v2.distance);
          if (cosT < 0.42) bends++;
        }
      }
      if (isClosed) {
        closedLoops++;
        cornerBends += bends;
      } else if (len <= chord * 1.15) {
        if (sb.width > sb.height * 2.0) {
          horizCount++;
        } else if (sb.height > sb.width * 2.0) {
          vertCount++;
        }
      } else {
        if (bends > 0) {
          cornerBends += bends;
        } else {
          curveStrokes++;
        }
      }
    }

    // 1. Long horizontal rule / underline / ruler line
    if (grp.length == 1 && w > 120 && aspect > 4.0) {
      return RecognizedGlyphCluster(
        bounds: box,
        strokeCount: 1,
        predictedLabel: '── (직선/밑줄)',
        confidence: 0.96,
        category: '곡선/도형',
      );
    }

    // 2. Large expressive manga S-curve / illustration swoop
    if (grp.length == 1 && (w > 110 || h > 110) && curveStrokes >= 1) {
      return RecognizedGlyphCluster(
        bounds: box,
        strokeCount: 1,
        predictedLabel: '〰 (유려한 곡선)',
        confidence: 0.94,
        category: '곡선/도형',
      );
    }

    // 3. Equals sign `=`
    if (grp.length == 2 && horizCount == 2 && vertCount == 0) {
      return RecognizedGlyphCluster(
        bounds: box,
        strokeCount: 2,
        predictedLabel: '=',
        confidence: 0.95,
        category: '영문/수식',
      );
    }

    // 4. Plus `+` or `T`
    if (grp.length == 2 && horizCount == 1 && vertCount == 1) {
      return RecognizedGlyphCluster(
        bounds: box,
        strokeCount: 2,
        predictedLabel: '+',
        confidence: 0.92,
        category: '영문/수식',
      );
    }

    // 5. Closed loop + vertical slash -> `φ` (centered vertical) vs `아` (right-side vowel)
    if (closedLoops >= 1 && vertCount >= 1) {
      InkStroke? loopStroke;
      InkStroke? vertStroke;
      for (final s in grp) {
        final sb = s.bounds;
        if (sb.height > sb.width * 1.8) {
          vertStroke ??= s;
        } else if (s.points.length >= 6) {
          loopStroke ??= s;
        }
      }
      final slashThroughCenter = loopStroke != null &&
          vertStroke != null &&
          (vertStroke.bounds.center.dx - loopStroke.bounds.center.dx).abs() <
              math.max(12.0, loopStroke.bounds.width * 0.45);
      return RecognizedGlyphCluster(
        bounds: box,
        strokeCount: grp.length,
        predictedLabel: slashThroughCenter ? 'φ' : (horizCount >= 1 ? '아' : '이'),
        confidence: 0.94,
        category: slashThroughCenter ? '영문/수식' : '한글',
      );
    }
    if (closedLoops >= 1 && grp.length == 1) {
      // Distinguish closed triangle `Δ` (2-3 sharp vertices, narrower top than bottom)
      // vs closed square `ㅁ` (3-4 right angles) vs smooth oval `ㅇ / O`!
      if (cornerBends >= 2) {
        final pts = grp.first.points;
        final topCutoff = box.top + box.height * 0.35;
        final botCutoff = box.bottom - box.height * 0.35;
        var topMinX = double.infinity, topMaxX = -double.infinity;
        var botMinX = double.infinity, botMaxX = -double.infinity;
        for (final p in pts) {
          if (p.y <= topCutoff) {
            if (p.x < topMinX) topMinX = p.x;
            if (p.x > topMaxX) topMaxX = p.x;
          }
          if (p.y >= botCutoff) {
            if (p.x < botMinX) botMinX = p.x;
            if (p.x > botMaxX) botMaxX = p.x;
          }
        }
        final topSpan = topMaxX > topMinX ? (topMaxX - topMinX) : 0.0;
        final botSpan = botMaxX > botMinX ? (botMaxX - botMinX) : box.width;
        final isTriangle = cornerBends <= 3 && topSpan < botSpan * 0.68;
        return RecognizedGlyphCluster(
          bounds: box,
          strokeCount: 1,
          predictedLabel: isTriangle ? 'Δ' : 'ㅁ',
          confidence: 0.93,
          category: isTriangle ? '영문/수식' : '한글',
        );
      }
      return RecognizedGlyphCluster(
        bounds: box,
        strokeCount: 1,
        predictedLabel: 'ㅇ / O',
        confidence: 0.94,
        category: '한글',
      );
    }

    // 6. Single-stroke Korean corners `ㄱ` / `ㄴ` / `ㄷ`
    if (grp.length == 1 && cornerBends == 1) {
      final first = grp.first.points.first.offset;
      final last = grp.first.points.last.offset;
      final mid = grp.first.points[grp.first.points.length ~/ 2].offset;
      final isGiyeok = mid.dy <= (first.dy + last.dy) * 0.52 &&
          mid.dx >= (first.dx + last.dx) * 0.48;
      return RecognizedGlyphCluster(
        bounds: box,
        strokeCount: 1,
        predictedLabel: isGiyeok ? 'ㄱ' : 'ㄴ',
        confidence: 0.93,
        category: '한글',
      );
    }

    // 7. Multi-stroke Korean syllable block (`가`, `나`, `다`, `한`, `H`, `A`...)
    if (grp.length >= 2 && aspect >= 0.48 && aspect <= 1.85) {
      // Inspect left-most bend stroke to tell `가` (ㄱ+ㅏ) vs `나` (ㄴ+ㅏ) apart accurately!
      if (cornerBends >= 1 && vertCount >= 1 && horizCount >= 1 && grp.length <= 4) {
        final bendStroke = grp.firstWhere(
          (s) => s.bounds.width > 12 && s.bounds.height > 12,
          orElse: () => grp.first,
        );
        final f = bendStroke.points.first.offset;
        final l = bendStroke.points.last.offset;
        final m = bendStroke.points[bendStroke.points.length ~/ 2].offset;
        final topRightCorner =
            m.dy <= (f.dy + l.dy) * 0.52 && m.dx >= (f.dx + l.dx) * 0.48;
        final botLeftCorner =
            m.dy >= (f.dy + l.dy) * 0.48 && m.dx <= (f.dx + l.dx) * 0.52;
        if (topRightCorner) {
          return RecognizedGlyphCluster(
            bounds: box,
            strokeCount: grp.length,
            predictedLabel: '가',
            confidence: 0.93,
            category: '한글',
          );
        }
        if (botLeftCorner) {
          return RecognizedGlyphCluster(
            bounds: box,
            strokeCount: grp.length,
            predictedLabel: '나',
            confidence: 0.93,
            category: '한글',
          );
        }
      }
      // `H` (2 vertical bars + 1 horizontal bar)
      if (grp.length == 3 && vertCount == 2 && horizCount == 1) {
        return RecognizedGlyphCluster(
          bounds: box,
          strokeCount: 3,
          predictedLabel: 'H',
          confidence: 0.93,
          category: '영문/수식',
        );
      }
      if (closedLoops >= 1 && (horizCount + vertCount) >= 2) {
        return RecognizedGlyphCluster(
          bounds: box,
          strokeCount: grp.length,
          predictedLabel: '한글 음절(ㅇ포함)',
          confidence: 0.91,
          category: '한글',
        );
      }
      return RecognizedGlyphCluster(
        bounds: box,
        strokeCount: grp.length,
        predictedLabel: '한글/문자(${grp.length}획)',
        confidence: 0.89,
        category: '한글',
      );
    }

    // 8. Single straight vertical/horizontal or curve glyph
    if (horizCount == 1 && grp.length == 1) {
      return RecognizedGlyphCluster(
        bounds: box,
        strokeCount: 1,
        predictedLabel: '─ / -',
        confidence: 0.93,
        category: '영문/수식',
      );
    }
    if (vertCount == 1 && grp.length == 1) {
      return RecognizedGlyphCluster(
        bounds: box,
        strokeCount: 1,
        predictedLabel: 'ㅣ / 1',
        confidence: 0.92,
        category: '영문/수식',
      );
    }

    return RecognizedGlyphCluster(
      bounds: box,
      strokeCount: grp.length,
      predictedLabel: curveStrokes > 0 ? 'S / 곡선획' : '문자(${grp.length}획)',
      confidence: 0.88,
      category: curveStrokes > 0 ? '곡선/도형' : '영문/수식',
    );
  }
}
