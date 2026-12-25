import 'package:material_ui/material_ui.dart';

/// Vector brand mark matching the Padno Concept-A app icon:
/// folded ivory sheet, calligraphic cobalt ink curve, and studio fountain pen nib.
class PadnoBrandMark extends StatelessWidget {
  const PadnoBrandMark({super.key, this.size = 36});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.26),
        child: CustomPaint(painter: _PadnoMarkPainter()),
      ),
    );
  }
}

class _PadnoMarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 100.0;

    // Midnight-slate editorial backdrop
    final bgRect = Offset.zero & size;
    final bgPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF111827), Color(0xFF1E293B)],
      ).createShader(bgRect);
    canvas.drawRect(bgRect, bgPaint);

    // Folded warm ivory sheet
    final sheet = Path()
      ..moveTo(20 * s, 24 * s)
      ..quadraticBezierTo(20 * s, 18 * s, 26 * s, 18 * s)
      ..lineTo(60 * s, 18 * s)
      ..lineTo(75 * s, 33 * s)
      ..lineTo(75 * s, 77 * s)
      ..quadraticBezierTo(75 * s, 83 * s, 69 * s, 83 * s)
      ..lineTo(26 * s, 83 * s)
      ..quadraticBezierTo(20 * s, 83 * s, 20 * s, 77 * s)
      ..close();
    canvas.drawPath(sheet, Paint()..color = const Color(0xFFFAF7F0));

    // Dog-ear fold
    final fold = Path()
      ..moveTo(60 * s, 18 * s)
      ..lineTo(60 * s, 30 * s)
      ..quadraticBezierTo(60 * s, 33 * s, 63 * s, 33 * s)
      ..lineTo(75 * s, 33 * s)
      ..close();
    canvas.drawPath(fold, Paint()..color = const Color(0xFFE6DFD1));

    // Minimalist top note lines
    final rulePaint = Paint()
      ..color = const Color(0xFFCBD5E1)
      ..strokeWidth = 2.4 * s
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(29 * s, 32 * s), Offset(52 * s, 32 * s), rulePaint);
    canvas.drawLine(Offset(29 * s, 41 * s), Offset(47 * s, 41 * s), rulePaint);

    // Graceful cobalt ink S-curve
    final curve = Path()
      ..moveTo(27 * s, 70 * s)
      ..cubicTo(36 * s, 76 * s, 42 * s, 58 * s, 54 * s, 60 * s);
    canvas.drawPath(
      curve,
      Paint()
        ..color = const Color(0xFF2563EB)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.6 * s
        ..strokeCap = StrokeCap.round,
    );

    // Studio fountain pen barrel + champagne gold collar + platinum nib
    canvas.save();
    canvas.translate(54 * s, 60 * s);
    canvas.rotate(-0.785398); // -45 deg

    final nib = Path()
      ..moveTo(0, 0)
      ..lineTo(13 * s, -5.5 * s)
      ..lineTo(20 * s, -4.4 * s)
      ..lineTo(20 * s, 4.4 * s)
      ..lineTo(13 * s, 5.5 * s)
      ..close();
    canvas.drawPath(nib, Paint()..color = const Color(0xFFF1F5F9));

    canvas.drawLine(
      Offset.zero,
      Offset(10 * s, 0),
      Paint()
        ..color = const Color(0xFF0F172A)
        ..strokeWidth = 1.6 * s
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(
      Offset(10 * s, 0),
      1.9 * s,
      Paint()..color = const Color(0xFF0F172A),
    );

    canvas.drawRect(
      Rect.fromLTWH(20 * s, -4.7 * s, 4.2 * s, 9.4 * s),
      Paint()..color = const Color(0xFFF59E0B),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(24 * s, -4.8 * s, 21 * s, 9.6 * s),
        Radius.circular(4.8 * s),
      ),
      Paint()..color = const Color(0xFF1E293B),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
