typedef CoalescedPointerSample = ({
  double x,
  double y,
  double pressure,
  double tilt,
  int tsMs,
});

/// No-op fast-ink bridge on native platforms (Impeller/Metal already renders at 120Hz).
class FastInkBridge {
  FastInkBridge._();

  static bool get usesExternalStylusOverlay => false;

  static void syncToolState({
    required bool enabled,
    required String hexColor,
    required double strokeWidth,
    double opacity = 1.0,
    required String toolName,
    required double topExclusionPx,
    required String sideExclusionSide,
    required double sideExclusionPx,
    required double stabilizer,
    required double pressureSensitivity,
    required bool tiltShading,
    required bool darkPaper,
    bool palmRejection = false,
  }) {}

  static void clearOverlay() {}

  static List<CoalescedPointerSample> drainCoalescedSamples() => const [];
}
