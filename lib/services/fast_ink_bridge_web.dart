import 'dart:js_interop';

@JS('window.__skyNoteSetInkConfigV4')
external void _jsSetInkConfigV4(
  JSBoolean enabled,
  JSString hexColor,
  JSNumber strokeWidth,
  JSNumber opacity,
  JSString toolName,
  JSNumber topExclusionPx,
  JSString sideExclusionSide,
  JSNumber sideExclusionPx,
  JSNumber stabilizer,
  JSNumber pressureSensitivity,
  JSBoolean tiltShading,
  JSBoolean darkPaper,
  JSBoolean palmRejection,
);

@JS('window.__skyNoteClearInkOverlay')
external void _jsClearInkOverlay();

@JS('window.__skyNoteDrainCoalesced')
external JSString _jsDrainCoalesced();

typedef CoalescedPointerSample = ({
  double x,
  double y,
  double pressure,
  double tilt,
  int tsMs,
});

/// Syncs active pen configuration to `web/skynote_fast_ink.js` for zero-lag Web ink.
class FastInkBridge {
  FastInkBridge._();

  static bool get usesExternalStylusOverlay => true;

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
  }) {
    try {
      _jsSetInkConfigV4(
        enabled.toJS,
        hexColor.toJS,
        strokeWidth.toJS,
        opacity.toJS,
        toolName.toJS,
        topExclusionPx.toJS,
        sideExclusionSide.toJS,
        sideExclusionPx.toJS,
        stabilizer.toJS,
        pressureSensitivity.toJS,
        tiltShading.toJS,
        darkPaper.toJS,
        palmRejection.toJS,
      );
    } catch (_) {}
  }

  static void clearOverlay() {
    try {
      _jsClearInkOverlay();
    } catch (_) {}
  }

  /// Drains sub-frame `getCoalescedEvents()` samples captured since the previous frame.
  static List<CoalescedPointerSample> drainCoalescedSamples() {
    try {
      final raw = _jsDrainCoalesced().toDart;
      if (raw.isEmpty) return const [];
      final parts = raw.split(';');
      final out = <CoalescedPointerSample>[];
      for (final item in parts) {
        final cols = item.split(',');
        if (cols.length < 5) continue;
        final x = double.tryParse(cols[0]);
        final y = double.tryParse(cols[1]);
        final p = double.tryParse(cols[2]) ?? 0.0;
        final t = double.tryParse(cols[3]) ?? 0.0;
        final ts = int.tryParse(cols[4]) ?? DateTime.now().millisecondsSinceEpoch;
        if (x != null && y != null) {
          out.add((x: x, y: y, pressure: p, tilt: t, tsMs: ts));
        }
      }
      return out;
    } catch (_) {
      return const [];
    }
  }
}
