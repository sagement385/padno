import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../theme/skynote_theme.dart';

/// Immutable geometric state of the on-canvas Precision Ruler (in 1000×680 page coordinates).
class PrecisionRulerState {
  const PrecisionRulerState({
    this.visible = false,
    this.center = const Offset(500, 340),
    this.angleDeg = 0.0,
    this.length = 640.0,
    this.thickness = 46.0,
  });

  final bool visible;
  final Offset center;
  final double angleDeg;
  final double length;
  final double thickness;

  double get angleRad => angleDeg * math.pi / 180.0;

  /// Unit vector along the ruler's length axis.
  Offset get axis => Offset(math.cos(angleRad), math.sin(angleRad));

  /// Unit vector perpendicular to the ruler (pointing toward the bottom edge).
  Offset get normal => Offset(-math.sin(angleRad), math.cos(angleRad));

  PrecisionRulerState copyWith({
    bool? visible,
    Offset? center,
    double? angleDeg,
    double? length,
    double? thickness,
  }) =>
      PrecisionRulerState(
        visible: visible ?? this.visible,
        center: center ?? this.center,
        angleDeg: angleDeg ?? this.angleDeg,
        length: length ?? this.length,
        thickness: thickness ?? this.thickness,
      );

  /// Snaps angles cleanly near architectural & comic detents (`0°, 15°, 30°, 45°, 60°, 90°...`).
  static double snapAngleDeg(double rawDeg, {double snapWindowDeg = 3.2}) {
    var norm = rawDeg % 360.0;
    if (norm > 180.0) norm -= 360.0;
    if (norm <= -180.0) norm += 360.0;

    final nearest15 = (norm / 15.0).round() * 15.0;
    if ((norm - nearest15).abs() <= snapWindowDeg) {
      return nearest15 == -180.0 ? 180.0 : nearest15;
    }
    return norm;
  }

  /// Checks whether [point] starts within magnetic range of the top (`-1`) or bottom (`+1`)
  /// straightedge of the ruler. Returns `-1`, `+1`, or `0` (freehand outside ruler range).
  int detectMagneticEdge(Offset point, {double magnetRange = 36.0}) {
    if (!visible) return 0;
    final rel = point - center;
    final along = rel.dx * axis.dx + rel.dy * axis.dy;
    final perp = rel.dx * normal.dx + rel.dy * normal.dy;

    final halfLen = length * 0.5 + 24.0;
    if (along.abs() > halfLen) return 0;

    final halfThick = thickness * 0.5;
    final distToTop = (perp - (-halfThick)).abs();
    final distToBottom = (perp - halfThick).abs();

    if (distToTop <= magnetRange && distToTop <= distToBottom) {
      return -1;
    }
    if (distToBottom <= magnetRange) {
      return 1;
    }
    return 0;
  }

  /// Projects any cursor [point] strictly onto the chosen ruler straightedge (`edgeSide = -1 | +1`),
  /// offset outward by `inkOffset` so the drawn line kisses the acrylic ruler edge crisply!
  Offset projectOntoEdge(
    Offset point,
    int edgeSide, {
    double inkOffset = 2.0,
  }) {
    final rel = point - center;
    final along = rel.dx * axis.dx + rel.dy * axis.dy;
    final signedDist = edgeSide * (thickness * 0.5 + inkOffset);
    return center + axis * along + normal * signedDist;
  }
}

/// Interactive floating acrylic precision ruler with magnetic straightedge snapping.
class PrecisionRulerWidget extends StatefulWidget {
  const PrecisionRulerWidget({
    super.key,
    required this.state,
    required this.darkTheme,
    required this.onChanged,
    required this.onClose,
    this.activeMeasurePx,
  });

  final PrecisionRulerState state;
  final bool darkTheme;
  final ValueChanged<PrecisionRulerState> onChanged;
  final VoidCallback onClose;
  final double? activeMeasurePx;

  @override
  State<PrecisionRulerWidget> createState() => _PrecisionRulerWidgetState();
}

class _PrecisionRulerWidgetState extends State<PrecisionRulerWidget> {
  double? _rotateStartPointerAngle;
  double _rotateStartRulerDeg = 0.0;

  bool get _isCardinalSnap {
    final a = widget.state.angleDeg.abs() % 15.0;
    return a < 0.05 || (15.0 - a) < 0.05;
  }

  void _setAngle(double deg) {
    var norm = deg % 360.0;
    if (norm > 180.0) norm -= 360.0;
    if (norm <= -180.0) norm += 360.0;
    widget.onChanged(widget.state.copyWith(angleDeg: norm));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    if (!s.visible) return const SizedBox.shrink();

    final isDark = widget.darkTheme;
    final accent =
        _isCardinalSnap ? SkyNoteColors.ghostIndigo : const Color(0xFF0EA5E9);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Main Rotated Translucent Acrylic Ruler Body
        // Outer 7px top & bottom straightedge lips pass pointers through to ink
        // so drawing RIGHT ON the blue edge line magnetically snaps without dragging the ruler!
        Positioned(
          left: s.center.dx - s.length * 0.5,
          top: s.center.dy - s.thickness * 0.5,
          width: s.length,
          height: s.thickness,
          child: Transform.rotate(
            angle: s.angleRad,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                // Visual Translucent Graduated Ruler Plate (pass-through on edges!)
                IgnorePointer(
                  child: CustomPaint(
                    size: Size(s.length, s.thickness),
                    painter: _AcrylicRulerPainter(
                      darkTheme: isDark,
                      accent: accent,
                    ),
                  ),
                ),
                // Inner Core Drag Strip (inset 7px from top & bottom magnetic edges!)
                Positioned(
                  left: 36,
                  right: 36,
                  top: 7,
                  bottom: 7,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanUpdate: (details) {
                      final cosA = math.cos(s.angleRad);
                      final sinA = math.sin(s.angleRad);
                      final dx =
                          details.delta.dx * cosA - details.delta.dy * sinA;
                      final dy =
                          details.delta.dx * sinA + details.delta.dy * cosA;
                      widget.onChanged(
                        s.copyWith(
                          center: Offset(
                            (s.center.dx + dx).clamp(90.0, 910.0),
                            (s.center.dy + dy).clamp(60.0, 620.0),
                          ),
                        ),
                      );
                    },
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF151924).withValues(alpha: 0.92)
                              : Colors.white.withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: accent.withValues(alpha: 0.65),
                            width: 1.2,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.straighten_rounded,
                              size: 13,
                              color: accent,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '${s.angleDeg.toStringAsFixed(1)}°',
                              style: TextStyle(
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF141821),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (widget.activeMeasurePx != null &&
                                widget.activeMeasurePx! > 2) ...[
                              const SizedBox(width: 6),
                              Text(
                                '${(widget.activeMeasurePx! / 10.0).toStringAsFixed(1)} cm',
                                style: TextStyle(
                                  color: accent,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                // Left & Right Rotation Knobs
                Positioned(
                  left: 6,
                  child: _buildRotateHandle(s, isLeft: true, accent: accent),
                ),
                Positioned(
                  right: 6,
                  child: _buildRotateHandle(s, isLeft: false, accent: accent),
                ),
              ],
            ),
          ),
        ),

        // Non-Rotated Crisp Quick-Angle Micro Control Bar right beneath ruler center
        Positioned(
          left: (s.center.dx - 132).clamp(24.0, 710.0),
          top: (s.center.dy + 34).clamp(52.0, 626.0),
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (_) {},
            child: Material(
              elevation: 6,
              borderRadius: BorderRadius.circular(16),
              color: isDark
                  ? const Color(0xFF1A202E).withValues(alpha: 0.94)
                  : Colors.white.withValues(alpha: 0.95),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: accent.withValues(alpha: 0.35),
                    width: 1,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _angleBtn('-15°', isDark, () => _setAngle(s.angleDeg - 15)),
                    _angleBtn('0°', isDark, () => _setAngle(0)),
                    _angleBtn('45°', isDark, () => _setAngle(45)),
                    _angleBtn('90°', isDark, () => _setAngle(90)),
                    _angleBtn('+15°', isDark, () => _setAngle(s.angleDeg + 15)),
                    const SizedBox(width: 2),
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: widget.onClose,
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          Icons.close_rounded,
                          size: 14,
                          color: isDark ? Colors.white70 : Colors.black54,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRotateHandle(
    PrecisionRulerState s, {
    required bool isLeft,
    required Color accent,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (details) {
        final global = details.globalPosition;
        final box = context.findRenderObject() as RenderBox?;
        if (box == null) return;
        final local = box.globalToLocal(global);
        _rotateStartPointerAngle =
            math.atan2(local.dy - s.center.dy, local.dx - s.center.dx);
        _rotateStartRulerDeg = s.angleDeg;
      },
      onPanUpdate: (details) {
        if (_rotateStartPointerAngle == null) return;
        final box = context.findRenderObject() as RenderBox?;
        if (box == null) return;
        final local = box.globalToLocal(details.globalPosition);
        final curAng =
            math.atan2(local.dy - s.center.dy, local.dx - s.center.dx);
        final deltaDeg = (curAng - _rotateStartPointerAngle!) * 180.0 / math.pi;
        final snapped =
            PrecisionRulerState.snapAngleDeg(_rotateStartRulerDeg + deltaDeg);
        widget.onChanged(s.copyWith(angleDeg: snapped));
      },
      onPanEnd: (_) => _rotateStartPointerAngle = null,
      child: Tooltip(
        message: '드래그하여 자 회전 (15° 자석 스냅)',
        child: Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: accent,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2),
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: 0.45),
                blurRadius: 6,
              ),
            ],
          ),
          child: const Icon(
            Icons.rotate_right_rounded,
            size: 14,
            color: Colors.white,
          ),
        ),
      ),
    );
  }

  Widget _angleBtn(String label, bool isDark, VoidCallback onTap) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        child: Text(
          label,
          style: TextStyle(
            color: isDark ? Colors.white : const Color(0xFF1E2430),
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _AcrylicRulerPainter extends CustomPainter {
  const _AcrylicRulerPainter({
    required this.darkTheme,
    required this.accent,
  });

  final bool darkTheme;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(6));

    // Translucent precision acrylic body
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = darkTheme
            ? const Color(0xFF1E2638).withValues(alpha: 0.72)
            : const Color(0xFFF8FAFC).withValues(alpha: 0.78),
    );

    // Highlighted glowing magnetic drawing edges (top & bottom)
    final edgePaint = Paint()
      ..color = accent.withValues(alpha: 0.85)
      ..strokeWidth = 1.6;
    canvas.drawLine(const Offset(4, 0.8), Offset(size.width - 4, 0.8), edgePaint);
    canvas.drawLine(
      Offset(4, size.height - 0.8),
      Offset(size.width - 4, size.height - 0.8),
      edgePaint,
    );

    // Border frame
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = accent.withValues(alpha: 0.40)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );

    // Architectural millimeter/10px & 50px tick marks on BOTH edges
    final tickPaint = Paint()
      ..color = darkTheme
          ? Colors.white.withValues(alpha: 0.55)
          : const Color(0xFF334155).withValues(alpha: 0.65)
      ..strokeWidth = 1.0;

    final startX = 38.0;
    final endX = size.width - 38.0;
    var step = 0;
    for (var x = startX; x <= endX; x += 10.0) {
      final isMajor = step % 5 == 0;
      final tickLen = isMajor ? 11.0 : 6.0;
      // Top edge ticks
      canvas.drawLine(Offset(x, 1), Offset(x, 1 + tickLen), tickPaint);
      // Bottom edge ticks
      canvas.drawLine(
        Offset(x, size.height - 1),
        Offset(x, size.height - 1 - tickLen),
        tickPaint,
      );
      step++;
    }
  }

  @override
  bool shouldRepaint(covariant _AcrylicRulerPainter oldDelegate) =>
      oldDelegate.darkTheme != darkTheme || oldDelegate.accent != accent;
}
