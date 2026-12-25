import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../models/note_models.dart';
import '../theme/skynote_theme.dart';

/// Renders mixed Korean/English lecture handwriting AND true stacked mathematical formulas
/// (hand-drawn wobble fraction bars, lowered subscripts like `p_{v1}` / `T_{db}`,
/// overdots like `\dot{m}_a` / `ṁ_a` / `Q̇_cv`, and Greek letters) in the user's calibrated handwriting!
class HandwrittenMathText extends StatelessWidget {
  const HandwrittenMathText({
    super.key,
    required this.text,
    required this.presetId,
    required this.color,
    required this.fontSize,
    required this.calibration,
  });

  final String text;
  final String presetId;
  final Color color;
  final double fontSize;
  final HandwritingCalibration calibration;

  static final RegExp _fracRegex = RegExp(
    r'\\frac\{([^{}]+)\}\{([^{}]+)\}|([A-Za-z0-9_ωφαβθṁQ̇]+(?:\([A-Za-z0-9_]+\))?)\s*/\s*(\([^()]+\)|[A-Za-z0-9_ωφαβθṁQ̇]+(?:\([A-Za-z0-9_]+\))?)',
  );

  @override
  Widget build(BuildContext context) {
    final effectiveSlantDeg =
        calibration.slantDegrees * (1.0 - calibration.neatnessFactor * 0.45);
    final slantRad = (effectiveSlantDeg * math.pi) / 180.0;
    final lines = text.split('\n');

    return Transform(
      transform: Matrix4.skewX(slantRad * 0.24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: lines
            .map(
              (line) => Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: _buildMathLine(line),
              ),
            )
            .toList(),
      ),
    );
  }

  Widget _buildMathLine(String rawLine) {
    // Normalize LaTeX overdots, Greek letters, and braced subscripts BEFORE matching \frac
    // so nested expressions like \frac{\dot{Q}_{cv}}{\dot{m}_a} render as true stacked fractions!
    final line = rawLine
        .replaceAll(r'\dot{m}', 'ṁ')
        .replaceAll(r'\dot{Q}', 'Q̇')
        .replaceAll(r'\omega', 'ω')
        .replaceAll(r'\phi', 'φ')
        .replaceAll(r'\alpha', 'α')
        .replaceAll(r'\beta', 'β')
        .replaceAll(r'\theta', 'θ')
        .replaceAll(r'\nabla', '∇')
        .replaceAll(r'\Delta', 'Δ')
        .replaceAll(r'\cdot', '·')
        .replaceAll(r'\times', '×')
        .replaceAll(r'\leq', '≤')
        .replaceAll(r'\geq', '≥')
        .replaceAll(r'\approx', '≈')
        .replaceAllMapped(
          RegExp(r'_\{([A-Za-z0-9,+\-]+)\}'),
          (m) => '_${m.group(1)!}',
        );

    final matches = _fracRegex.allMatches(line).toList();
    if (matches.isEmpty) {
      return _buildInlineRuns(line, fontSize);
    }

    final parts = <Widget>[];
    var cursor = 0;
    for (final m in matches) {
      if (m.start > cursor) {
        final before = line.substring(cursor, m.start);
        if (before.isNotEmpty) {
          parts.add(_buildInlineRuns(before, fontSize));
        }
      }
      final isLatexFrac = m.group(1) != null;
      final rawNum = (isLatexFrac ? m.group(1)! : m.group(3)!).trim();
      var rawDen = (isLatexFrac ? m.group(2)! : m.group(4)!).trim();
      if (rawDen.startsWith('(') && rawDen.endsWith(')') && rawDen.length > 2) {
        rawDen = rawDen.substring(1, rawDen.length - 1).trim();
      }

      // Skip unit slashes like "kJ/kg" or prose slashes like "변화 / 일정" when denominator is prose
      final looksLikeFormulaFraction = isLatexFrac ||
          rawNum.contains('_') ||
          rawDen.contains('_') ||
          rawDen.contains('-') ||
          rawDen.contains('−') ||
          rawNum.contains('ṁ') ||
          rawNum.contains('Q̇') ||
          rawNum == 'H' ||
          rawNum == 'm_v' ||
          rawNum == 'M_v' ||
          rawNum == 'p_v';

      if (looksLikeFormulaFraction) {
        parts.add(_buildStackedFraction(rawNum, rawDen));
      } else {
        parts.add(_buildInlineRuns(m.group(0)!, fontSize));
      }
      cursor = m.end;
    }

    if (cursor < line.length) {
      final tail = line.substring(cursor);
      if (tail.isNotEmpty) {
        parts.add(_buildInlineRuns(tail, fontSize));
      }
    }

    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 2,
      runSpacing: 4,
      children: parts,
    );
  }

  Widget _buildStackedFraction(String numerator, String denominator) {
    final subFont = (fontSize * 0.86).clamp(11.0, 22.0);
    final wobble = (1.0 - calibration.neatnessFactor).clamp(0.15, 0.9);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      child: IntrinsicWidth(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildInlineRuns(numerator, subFont),
            CustomPaint(
              size: const Size(double.infinity, 5),
              painter: _HandDrawnFractionBarPainter(
                color: color,
                wobble: wobble,
              ),
            ),
            _buildInlineRuns(denominator, subFont),
          ],
        ),
      ),
    );
  }

  /// Renders inline text with real lowered subscripts (`p_{v1}`, `T_db`, `ω_2`) and
  /// overdots (`\dot{m}`, `ṁ`, `Q̇`) in the user's handwriting style.
  Widget _buildInlineRuns(String raw, double size) {
    final normalized = raw
        .replaceAll(r'\omega', 'ω')
        .replaceAll(r'\phi', 'φ')
        .replaceAll(r'\alpha', 'α')
        .replaceAll(r'\beta', 'β')
        .replaceAll(r'\theta', 'θ')
        .replaceAll(r'\nabla', '∇')
        .replaceAll(r'\Delta', 'Δ')
        .replaceAll(r'\cdot', '·')
        .replaceAll(r'\times', '×')
        .replaceAll(r'\leq', '≤')
        .replaceAll(r'\geq', '≥')
        .replaceAll(r'\approx', '≈')
        .replaceAll(r'\dot{m}', 'ṁ')
        .replaceAll(r'\dot{Q}', 'Q̇');

    final tokenRe = RegExp(
      r'([A-Za-zωφαβθṁQ̇])_(?:\{([A-Za-z0-9,+\-]+)\}|([A-Za-z0-9,]+))',
    );
    final spans = <InlineSpan>[];
    var cursor = 0;

    final baseStyle = SkyNoteTheme.handwritingTextStyle(
      presetId: presetId,
      color: color,
      fontSize: size,
      customLetterSpacing: calibration.letterSpacing,
    );

    for (final m in tokenRe.allMatches(normalized)) {
      if (m.start > cursor) {
        spans.add(TextSpan(
          text: normalized.substring(cursor, m.start),
          style: baseStyle,
        ));
      }
      final baseChar = m.group(1)!;
      final subText = m.group(2) ?? m.group(3)!;

      spans.add(WidgetSpan(
        alignment: PlaceholderAlignment.baseline,
        baseline: TextBaseline.alphabetic,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            _buildPossiblyDottedBase(baseChar, baseStyle),
            Transform.translate(
              offset: const Offset(0, 3.2),
              child: Text(
                subText,
                style: baseStyle.copyWith(
                  fontSize: size * 0.68,
                  height: 1.0,
                ),
              ),
            ),
          ],
        ),
      ));
      cursor = m.end;
    }

    if (cursor < normalized.length) {
      spans.add(TextSpan(
        text: normalized.substring(cursor),
        style: baseStyle,
      ));
    }

    if (spans.isEmpty) {
      return Text(normalized, style: baseStyle);
    }
    return Text.rich(TextSpan(children: spans));
  }

  Widget _buildPossiblyDottedBase(String ch, TextStyle style) {
    if (ch == 'ṁ' || ch == 'Q̇') {
      final plain = ch == 'ṁ' ? 'm' : 'Q';
      return Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: [
          Text(plain, style: style),
          Positioned(
            top: -1.5,
            child: Container(
              width: 3.2,
              height: 3.2,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ],
      );
    }
    return Text(ch, style: style);
  }
}

class _HandDrawnFractionBarPainter extends CustomPainter {
  const _HandDrawnFractionBarPainter({
    required this.color,
    required this.wobble,
  });

  final Color color;
  final double wobble;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.65
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final midY = size.height / 2;
    final path = Path()
      ..moveTo(1, midY + 0.6 * wobble)
      ..quadraticBezierTo(
        size.width * 0.45,
        midY - 1.1 * wobble,
        size.width - 1,
        midY + 0.3 * wobble,
      );
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _HandDrawnFractionBarPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.wobble != wobble;
}
