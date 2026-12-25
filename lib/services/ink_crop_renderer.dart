import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';
import 'package:image/image.dart' as img;
import '../models/note_models.dart';
import '../widgets/ink_renderer.dart';

/// Ultra-fast Pure-Dart Cropped Ink PNG Rasterizer for Multimodal Vision OCR.
///
/// Converts handwritten vector [InkStroke]s into a compact, high-contrast black-on-white
/// cropped PNG (`max 640×320`, ~6–14KB) using Centripetal Catmull-Rom interpolation.
/// Works identically across Flutter Web (iPad Safari), iOS, Android, and headless tests!
class InkCropRenderer {
  InkCropRenderer._();

  /// Renders [strokes] to a tight white-padded PNG Base64 string, or returns `null` if empty.
  static String? renderStrokesToPngBase64(
    List<InkStroke> strokes, {
    int maxWidth = 640,
    int maxHeight = 320,
    int paddingPx = 22,
  }) {
    final valid = strokes
        .where((s) => s.tool != DrawingTool.highlighter && s.points.length >= 2)
        .toList();
    if (valid.isEmpty) return null;

    var minX = double.infinity;
    var maxX = -double.infinity;
    var minY = double.infinity;
    var maxY = -double.infinity;
    for (final s in valid) {
      for (final p in s.points) {
        if (p.x < minX) minX = p.x;
        if (p.x > maxX) maxX = p.x;
        if (p.y < minY) minY = p.y;
        if (p.y > maxY) maxY = p.y;
      }
    }
    if (!minX.isFinite || !minY.isFinite) return null;

    final spanW = math.max(24.0, maxX - minX);
    final spanH = math.max(24.0, maxY - minY);

    final innerMaxW = (maxWidth - paddingPx * 2).toDouble();
    final innerMaxH = (maxHeight - paddingPx * 2).toDouble();
    final scale = math.min(
      2.0,
      math.min(innerMaxW / spanW, innerMaxH / spanH),
    );

    final outW = (spanW * scale + paddingPx * 2).round().clamp(120, maxWidth);
    final outH = (spanH * scale + paddingPx * 2).round().clamp(90, maxHeight);

    final canvas = img.Image(width: outW, height: outH);
    img.fill(canvas, color: img.ColorRgb8(255, 255, 255));
    final inkColor = img.ColorRgb8(17, 24, 39);

    int toX(double x) =>
        ((x - minX) * scale + paddingPx).round().clamp(0, outW - 1);
    int toY(double y) =>
        ((y - minY) * scale + paddingPx).round().clamp(0, outH - 1);

    for (final s in valid) {
      final pts = s.points;
      final thickness = (s.strokeWidth * scale * 0.72).round().clamp(2, 5);
      if (pts.length == 2) {
        img.drawLine(
          canvas,
          x1: toX(pts[0].x),
          y1: toY(pts[0].y),
          x2: toX(pts[1].x),
          y2: toY(pts[1].y),
          color: inkColor,
          thickness: thickness,
          antialias: true,
        );
        continue;
      }

      for (var i = 0; i < pts.length - 1; i++) {
        final p1 = pts[i].offset;
        final p2 = pts[i + 1].offset;
        final p0 = i > 0 ? pts[i - 1].offset : (p1 * 2.0 - p2);
        final p3 = i + 2 < pts.length ? pts[i + 2].offset : (p2 * 2.0 - p1);
        final (b1, b2) =
            SmoothInkRenderer.centripetalControlPoints(p0, p1, p2, p3);

        final dist = (p2 - p1).distance;
        final steps = (dist / 4.0).ceil().clamp(2, 12);
        var prev = p1;
        for (var st = 1; st <= steps; st++) {
          final cur = SmoothInkRenderer.evalCubic(p1, b1, b2, p2, st / steps);
          img.drawLine(
            canvas,
            x1: toX(prev.dx),
            y1: toY(prev.dy),
            x2: toX(cur.dx),
            y2: toY(cur.dy),
            color: inkColor,
            thickness: thickness,
            antialias: true,
          );
          prev = cur;
        }
      }
    }

    return base64Encode(img.encodePng(canvas));
  }

  /// Selects the most recent spatial cluster of strokes around [focusBounds]
  /// (ideal for lightweight "next-to-my-handwriting" inline Vision calls!).
  static List<InkStroke> selectRecentCluster(
    List<InkStroke> allStrokes,
    Rect? focusBounds,
  ) {
    final valid = allStrokes
        .where((s) => s.tool != DrawingTool.highlighter && s.points.length >= 2)
        .toList();
    if (valid.isEmpty) return const [];
    if (focusBounds == null) {
      return valid.length > 18 ? valid.sublist(valid.length - 18) : valid;
    }
    final zone = focusBounds.inflate(160);
    final near = valid.where((s) => s.bounds.overlaps(zone)).toList();
    if (near.isEmpty) return valid.length > 12 ? valid.sublist(valid.length - 12) : valid;
    return near.length > 24 ? near.sublist(near.length - 24) : near;
  }
}
